// Where a typesetter suggests ending a line that starts at some character and has some width
// (`CTTypesetterSuggestClusterBreak` and `CTTypesetterSuggestLineBreak`), worked out from the clusters of the whole
// paragraph laid out once.

extension LineLayout {
    /// How many characters from `start` fit in `width` without cutting a cluster: at least one cluster, and no further
    /// than a line break.
    public func suggestClusterBreak(from start: Int, width: Double, tabInterval: Double = 28) -> Int {
        walk(from: start, width: width, tabInterval: tabInterval, breaksWords: false, canBreakAfter: { _ in false })
    }

    /// As `suggestClusterBreak`, but going back to the last place where a line may break, and keeping the spaces that
    /// follow on the line. `canBreakAfter` tells whether a line may break after a character.
    public func suggestLineBreak(from start: Int, width: Double, tabInterval: Double = 28,
                                 canBreakAfter: (Int) -> Bool = LineLayout.canBreakAfter(in: [])) -> Int {
        walk(from: start, width: width, tabInterval: tabInterval, breaksWords: true, canBreakAfter: canBreakAfter)
    }

    private func walk(from start: Int, width: Double, tabInterval: Double, breaksWords: Bool,
                      canBreakAfter: (Int) -> Bool) -> Int {
        guard start < range.upperBound else {
            // CoreText counts from a break that it does not find here, unless there is room.
            return breaksWords || width > 0 ? 0 : -1 - start
        }
        guard let first = clusterPosition(containing: max(start, range.lowerBound)) else { return 0 }
        var x = 0.0
        var end = start
        var k = first
        var isForced = false
        func advance(of cluster: LineLayout.Cluster) -> Double {
            if cluster.range.count == 1, text[cluster.range.lowerBound] == 0x09, tabInterval > 0 {
                return tabInterval - x.truncatingRemainder(dividingBy: tabInterval)
            }
            return cluster.right - cluster.left
        }
        func endsLine(_ cluster: LineLayout.Cluster) -> Bool { cluster.range.contains { Self.isHardBreak(text[$0]) } }
        func isBlank(_ cluster: LineLayout.Cluster) -> Bool { cluster.range.allSatisfy { Self.isWhitespace(text[$0]) } }
        /// A line keeps the line feed that goes with its carriage return.
        func keepLineFeed() {
            if breaksWords, text[end - 1] == 0x0D, k < logicalClusters.count, text[logicalClusters[k].range.lowerBound] == 0x0A {
                end = logicalClusters[k].range.upperBound
            }
        }
        while k < logicalClusters.count {
            let cluster = logicalClusters[k]
            let step = advance(of: cluster)
            if end > start, x + step > width { break }
            if end == start, step > width, let scalar = Unicode.Scalar(text[cluster.range.lowerBound]) ?? Self.scalar(at: cluster.range.lowerBound, in: text) {
                // CoreText keeps no white space after an emoji that it takes because nothing fits.
                isForced = scalar.properties.isEmojiPresentation
            }
            x += step
            end = cluster.range.upperBound
            k += 1
            if endsLine(cluster) {
                keepLineFeed()
                return end - start
            }
        }
        guard breaksWords, k < logicalClusters.count, !isForced else { return end - start }
        // The white space after what fits stays on the line, up to where a line may break, and a line break after it too.
        if isBlank(logicalClusters[k]) {
            while k < logicalClusters.count, isBlank(logicalClusters[k]) {
                let cluster = logicalClusters[k]
                end = cluster.range.upperBound
                k += 1
                if endsLine(cluster) {
                    keepLineFeed()
                    break
                }
                if canBreakAfter(end - 1) { break }
            }
            return end - start
        }
        // What fits ends where a line may break: the line ends there.
        if canBreakAfter(end - 1) { return end - start }
        // Otherwise the line goes back to the last place where it may break, if there is one.
        var back = k - 2
        while back >= first, logicalClusters[back].range.upperBound > start {
            if canBreakAfter(logicalClusters[back].range.upperBound - 1) { return logicalClusters[back].range.upperBound - start }
            back -= 1
        }
        return end - start
    }

    /// Where a line may break when nothing better is known: after white space, and between ideographs. `opportunities`,
    /// when it is not empty, says it for each character instead.
    public static func canBreakAfter(in opportunities: [Bool]) -> (Int) -> Bool {
        { index in index < opportunities.count ? opportunities[index] : false }
    }

    /// The places where a line may break by the rules of Unicode line breaking that matter in code: after white space
    /// and after a line break, after an ideograph or an emoji, and before an ideograph; never before white space, a line
    /// break or a closing mark such as `)`, `;`, `,`, `.` or `/`, and never between a carriage return and its line feed.
    public static func simpleBreakOpportunities(_ text: [UInt16]) -> [Bool] {
        func scalar(endingAt index: Int) -> Unicode.Scalar? {
            let unit = text[index]
            if UTF16.isTrailSurrogate(unit), index > 0, UTF16.isLeadSurrogate(text[index - 1]) {
                return Unicode.Scalar(0x10000 + (UInt32(text[index - 1]) - 0xD800) << 10 + (UInt32(unit) - 0xDC00))
            }
            return Unicode.Scalar(unit)
        }
        func scalar(startingAt index: Int) -> Unicode.Scalar? {
            let unit = text[index]
            if UTF16.isLeadSurrogate(unit), index + 1 < text.count, UTF16.isTrailSurrogate(text[index + 1]) {
                return Unicode.Scalar(0x10000 + (UInt32(unit) - 0xD800) << 10 + (UInt32(text[index + 1]) - 0xDC00))
            }
            return Unicode.Scalar(unit)
        }
        func staysBefore(_ unit: UInt16) -> Bool {
            unit == 0x20 || isHardBreak(unit) || [0x21, 0x29, 0x2C, 0x2E, 0x2F, 0x3A, 0x3B, 0x3F, 0x5D, 0x7D].contains(unit)
        }
        return text.indices.map { index in
            let unit = text[index]
            guard index + 1 < text.count else { return true }
            let next = text[index + 1]
            if isHardBreak(unit) { return !(unit == 0x0D && next == 0x0A) }
            if staysBefore(next) { return false }
            if isWhitespace(unit) { return true }
            if let scalar = scalar(endingAt: index), isPictographic(scalar) { return true }
            if let following = scalar(startingAt: index + 1), isIdeographic(following) { return true }
            return false
        }
    }

    /// The character that starts at `index`, with both halves of a surrogate pair.
    static func scalar(at index: Int, in text: [UInt16]) -> Unicode.Scalar? {
        let unit = text[index]
        if UTF16.isLeadSurrogate(unit), index + 1 < text.count, UTF16.isTrailSurrogate(text[index + 1]) {
            return Unicode.Scalar(0x10000 + (UInt32(unit) - 0xD800) << 10 + (UInt32(text[index + 1]) - 0xDC00))
        }
        return Unicode.Scalar(unit)
    }

    /// Ideographs, kana and the syllables of Hangul, between which a line may break.
    public static func isIdeographic(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x2E80...0x2FFF, 0x3040...0x30FF, 0x3100...0x9FFF, 0xAC00...0xD7AF, 0xF900...0xFAFF, 0x20000...0x3FFFF: return true
        default: return false
        }
    }

    /// Ideographs and emoji.
    public static func isPictographic(_ scalar: Unicode.Scalar) -> Bool {
        isIdeographic(scalar) || scalar.properties.isEmojiPresentation || (scalar.properties.isEmoji && scalar.value >= 0x2000)
    }
}
