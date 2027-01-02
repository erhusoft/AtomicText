// What a CTLine answers once its glyphs are known: where the caret goes for a character, which character is under a
// point, how wide and tall the line is. The shaping that gives the glyphs differs on each system (CoreText on the Mac,
// DirectWrite on Windows); these answers are worked out here in the same way for both, following what CoreText does.

/// A shaped line: its runs of glyphs from left to right, and the characters they stand for.
public struct LineLayout: Sendable {
    /// Glyphs of one font and one direction, from left to right.
    public struct Run: Sendable {
        /// The characters of the run, in the whole string.
        public var stringRange: Range<Int>
        public var isRightToLeft: Bool
        public var glyphs: [UInt16]
        /// For each glyph, the character it comes from.
        public var stringIndices: [Int]
        /// How far each glyph moves the pen, with its kern.
        public var advances: [Double]
        /// The part of each advance that the glyph does not have by itself: the kerning of the font and the kern of the
        /// string, added after it.
        public var kerns: [Double]
        /// How far each glyph is moved from the pen, along and across the line (y up).
        public var xOffsets: [Double]
        public var yOffsets: [Double]
        /// The metrics of the font of the run.
        public var ascent: Double
        public var descent: Double
        public var leading: Double
        /// Whatever the maker of the layout needs to find the font and attributes of the run again.
        public var tag: Int

        public init(stringRange: Range<Int>, isRightToLeft: Bool, glyphs: [UInt16], stringIndices: [Int], advances: [Double],
                    kerns: [Double]? = nil, xOffsets: [Double]? = nil, yOffsets: [Double]? = nil,
                    ascent: Double, descent: Double, leading: Double, tag: Int = 0) {
            self.stringRange = stringRange
            self.isRightToLeft = isRightToLeft
            self.glyphs = glyphs
            self.stringIndices = stringIndices
            self.advances = advances
            self.kerns = kerns ?? Array(repeating: 0, count: glyphs.count)
            self.xOffsets = xOffsets ?? Array(repeating: 0, count: glyphs.count)
            self.yOffsets = yOffsets ?? Array(repeating: 0, count: glyphs.count)
            (self.ascent, self.descent, self.leading, self.tag) = (ascent, descent, leading, tag)
        }
    }

    /// Characters that the caret and the breaks take as one: a grapheme cluster, or more when a glyph stands for more.
    public struct Cluster: Sendable, Equatable {
        public var range: Range<Int>
        /// Where its glyphs start and end along the line.
        public var left: Double
        public var right: Double
        public var isRightToLeft: Bool
        /// The kern of its glyphs, which is room at its right whatever its direction.
        public var kern: Double

        /// Where the caret goes before the cluster, in its direction; `kerned` leaves the room of its kern out.
        public func leadingEdge(kerned: Bool = true) -> Double { isRightToLeft ? (kerned ? right - kern : right) : left }
        /// Where the caret goes after the cluster, in its direction.
        public func trailingEdge(kerned: Bool = true) -> Double { isRightToLeft ? left : (kerned ? right - kern : right) }
    }

    /// The whole string that the line is part of, in UTF-16.
    public let text: [UInt16]
    /// The characters of the line.
    public let range: Range<Int>
    /// Whether the paragraph goes from right to left.
    public let isRightToLeft: Bool
    public private(set) var runs: [Run]
    /// For each run, where its glyphs stand along the line.
    public private(set) var positions: [[Double]] = []
    public private(set) var width: Double = 0
    /// The clusters from left to right.
    public private(set) var visualClusters: [Cluster] = []
    /// The clusters in the order of the string.
    public private(set) var logicalClusters: [Cluster] = []

    /// - Parameters:
    ///   - boundaries: For each place in `text` (one more than its count), whether a grapheme cluster starts there.
    ///   - tabInterval: How far apart the tab stops are, from the start of the line. Tabs and line breaks get the advance
    ///     that CoreText gives them, whatever the shaping gave.
    public init(text: [UInt16], range: Range<Int>, runs: [Run], isRightToLeft: Bool, boundaries: [Bool]? = nil,
                tabInterval: Double = 28) {
        self.text = text
        self.range = range
        self.runs = runs
        self.isRightToLeft = isRightToLeft
        place(tabInterval: tabInterval)
        makeClusters(boundaries: boundaries ?? Self.graphemeBoundaries(text))
        fitRunRanges()
    }

    /// The place in `logicalClusters` of the cluster with a character.
    public func clusterPosition(containing index: Int) -> Int? {
        var low = 0, high = logicalClusters.count - 1
        while low <= high {
            let middle = (low + high) / 2
            let found = logicalClusters[middle].range
            if found.upperBound <= index { low = middle + 1 } else if found.lowerBound > index { high = middle - 1 } else { return middle }
        }
        return nil
    }

    /// Each run takes the characters of the clusters of its glyphs.
    private mutating func fitRunRanges() {
        for r in runs.indices {
            var lower = Int.max, upper = Int.min
            for index in runs[r].stringIndices {
                guard let position = clusterPosition(containing: index) else { continue }
                let cluster = logicalClusters[position]
                lower = min(lower, cluster.range.lowerBound)
                upper = max(upper, cluster.range.upperBound)
            }
            if lower < upper { runs[r].stringRange = lower..<upper }
        }
    }

    // MARK: Metrics

    public var glyphCount: Int { runs.reduce(0) { $0 + $1.glyphs.count } }
    public var ascent: Double { runs.map(\.ascent).max() ?? 0 }
    public var descent: Double { runs.map(\.descent).max() ?? 0 }
    public var leading: Double { runs.map(\.leading).max() ?? 0 }

    /// The width of the white space at the end of the line.
    public var trailingWhitespaceWidth: Double {
        var total = 0.0
        for cluster in logicalClusters.reversed() {
            guard cluster.range.allSatisfy({ Self.isWhitespace(text[$0]) }) else { break }
            total += cluster.right - cluster.left
        }
        return total
    }

    /// The kern after the last character.
    public var trailingKern: Double { logicalClusters.last?.kern ?? 0 }

    // MARK: Caret

    /// Where the caret goes for the character at `index`: the primary place, and the secondary one where the direction
    /// changes (`CTLineGetOffsetForStringIndex`).
    public func offset(forStringIndex index: Int) -> (primary: Double, secondary: Double) {
        guard !logicalClusters.isEmpty else { return (0, 0) }
        let index = min(max(index, range.lowerBound), range.upperBound)
        if index == range.upperBound { return edge(after: logicalClusters.last!, before: nil) }
        guard let position = clusterPosition(containing: index) else { return (0, 0) }
        let cluster = logicalClusters[position]
        guard cluster.range.lowerBound == index else {
            // Inside a cluster CoreText gives the place of the cluster after it, or nothing at the end of the line.
            guard position + 1 < logicalClusters.count else { return (0, 0) }
            return offset(forStringIndex: logicalClusters[position + 1].range.lowerBound)
        }
        return edge(after: position > 0 ? logicalClusters[position - 1] : nil, before: cluster)
    }

    /// The caret between two clusters in the order of the string; `nil` stands for the start or the end of the paragraph.
    /// Between clusters of one direction it is in the middle of the kern; where the direction changes, each side is at
    /// the edge of its cluster.
    private func edge(after previous: Cluster?, before next: Cluster?) -> (primary: Double, secondary: Double) {
        let paragraphStart = isRightToLeft ? width : 0, paragraphEnd = isRightToLeft ? 0 : width
        switch (previous, next) {
        case let (previous?, next?) where previous.isRightToLeft == next.isRightToLeft:
            let middle = (previous.trailingEdge() + next.leadingEdge()) / 2
            return (middle, middle)
        case let (previous?, next?):
            let (after, before) = (previous.trailingEdge(kerned: false), next.leadingEdge(kerned: false))
            return isRightToLeft ? (before, after) : (after, before)
        case let (nil, next?):
            if next.isRightToLeft == isRightToLeft { return (next.leadingEdge(), next.leadingEdge()) }
            let before = next.leadingEdge(kerned: false)
            return isRightToLeft ? (before, paragraphStart) : (paragraphStart, before)
        case let (previous?, nil):
            if previous.isRightToLeft == isRightToLeft { return (previous.trailingEdge(), previous.trailingEdge()) }
            let after = previous.trailingEdge(kerned: false)
            return isRightToLeft ? (paragraphEnd, after) : (after, paragraphEnd)
        case (nil, nil):
            return (0, 0)
        }
    }

    /// The character whose caret is nearest to `x` (`CTLineGetStringIndexForPosition`): -1 when the line is empty.
    public func stringIndex(forPosition x: Double) -> Int {
        guard !visualClusters.isEmpty else { return -1 }
        if x < 0 { return isRightToLeft ? range.upperBound : range.lowerBound }
        if x >= width { return isRightToLeft ? range.lowerBound : range.upperBound }
        // A cluster without width (a line break) goes with the one after it.
        var hits: [Cluster] = []
        var pending: Range<Int>?
        for cluster in visualClusters {
            if cluster.right - cluster.left <= 0 {
                pending = pending.map { min($0.lowerBound, cluster.range.lowerBound)..<max($0.upperBound, cluster.range.upperBound) } ?? cluster.range
                continue
            }
            var hit = cluster
            if let merged = pending {
                hit.range = min(merged.lowerBound, cluster.range.lowerBound)..<max(merged.upperBound, cluster.range.upperBound)
                pending = nil
            }
            hits.append(hit)
        }
        // Each cluster answers from the middle of the kern at its left to the middle of the kern at its right; the kern
        // at the end of the line answers for the end.
        func boundary(after k: Int) -> Double {
            hits[k].right - (k + 1 < hits.count ? hits[k].kern / 2 : hits[k].kern)
        }
        guard let last = hits.indices.last, x < boundary(after: last) else {
            return isRightToLeft ? range.lowerBound : range.upperBound
        }
        guard let k = hits.indices.first(where: { x < boundary(after: $0) }) else { return range.upperBound }
        let cluster = hits[k]
        let left = k > 0 ? boundary(after: k - 1) : cluster.left
        let isLeftHalf = x < (left + boundary(after: k)) / 2
        return isLeftHalf != cluster.isRightToLeft ? cluster.range.lowerBound : cluster.range.upperBound
    }

    // MARK: Building

    private mutating func place(tabInterval: Double) {
        var pen = 0.0
        positions = []
        for r in runs.indices {
            var xs = [Double]()
            xs.reserveCapacity(runs[r].glyphs.count)
            // CoreText can give a carriage return the kern of its line feed too: each takes its own half.
            for g in runs[r].glyphs.indices.dropLast() {
                let (index, next) = (runs[r].stringIndices[g], runs[r].stringIndices[g + 1])
                guard index >= 0, next == index + 1, next < text.count, text[index] == 0x0D, text[next] == 0x0A else { continue }
                let half = (runs[r].kerns[g] + runs[r].kerns[g + 1]) / 2
                (runs[r].kerns[g], runs[r].kerns[g + 1]) = (half, half)
            }
            for g in runs[r].glyphs.indices {
                let index = runs[r].stringIndices[g]
                if index >= 0, index < text.count {
                    let unit = text[index]
                    if Self.isHardBreak(unit) {
                        // A line break has no width of its own, only the kern of the string.
                        (runs[r].advances[g], runs[r].kerns[g]) = (runs[r].kerns[g], 0)
                    } else if unit == 0x09, tabInterval > 0 {
                        runs[r].advances[g] = tabInterval - pen.truncatingRemainder(dividingBy: tabInterval)
                        runs[r].kerns[g] = 0
                    }
                }
                xs.append(pen + runs[r].xOffsets[g])
                pen += runs[r].advances[g]
            }
            positions.append(xs)
        }
        width = pen
    }

    private mutating func makeClusters(boundaries: [Bool]) {
        guard !range.isEmpty, !runs.isEmpty else { return }
        // A cluster starts where a grapheme cluster starts and a glyph starts, and between a carriage return and its line
        // feed, which CoreText keeps apart.
        var starts = Set(runs.flatMap(\.stringIndices).filter { range.contains($0) })
        starts.insert(range.lowerBound)
        let sorted = starts.filter { index in
            index == range.lowerBound || (index < boundaries.count && boundaries[index])
                || (index > 0 && text[index - 1] == 0x0D && text[index] == 0x0A)
        }.sorted()
        var ranges: [Range<Int>] = []
        for (k, start) in sorted.enumerated() {
            ranges.append(start..<(k + 1 < sorted.count ? sorted[k + 1] : range.upperBound))
        }
        func clusterIndex(of index: Int) -> Int? {
            var low = 0, high = ranges.count - 1
            while low <= high {
                let middle = (low + high) / 2
                if ranges[middle].upperBound <= index { low = middle + 1 } else if ranges[middle].lowerBound > index { high = middle - 1 } else { return middle }
            }
            return nil
        }
        var boxes = [Cluster?](repeating: nil, count: ranges.count)
        var order: [Int] = []
        var pen = 0.0
        for run in runs {
            for g in run.glyphs.indices {
                let start = pen, end = pen + run.advances[g]
                pen = end
                guard let k = clusterIndex(of: run.stringIndices[g]) else { continue }
                if var box = boxes[k] {
                    // The glyphs of a cluster come one after the other: it goes from the pen before the first to the
                    // pen after the last, whatever the advances of the marks between them.
                    // CoreText puts no kern between the carets of a cluster of several glyphs.
                    box.kern = 0
                    box.right = end
                    boxes[k] = box
                } else {
                    boxes[k] = Cluster(range: ranges[k], left: start, right: end, isRightToLeft: run.isRightToLeft, kern: run.kerns[g])
                    order.append(k)
                }
            }
        }
        // Characters without a glyph take no room, at the end of the cluster before them.
        var last: Cluster?
        for k in ranges.indices {
            if boxes[k] == nil {
                let place = last.map { $0.isRightToLeft ? $0.left : $0.right } ?? (isRightToLeft ? width : 0)
                boxes[k] = Cluster(range: ranges[k], left: place, right: place, isRightToLeft: last?.isRightToLeft ?? isRightToLeft, kern: 0)
                order.append(k)
            }
            last = boxes[k]
        }
        logicalClusters = boxes.map { $0! }
        visualClusters = order.map { boxes[$0]! }.enumerated().sorted {
            ($0.element.left, $0.offset) < ($1.element.left, $1.offset)
        }.map(\.element)
    }

    // MARK: Characters

    /// For each place in `text`, and one past its end, whether a grapheme cluster starts there.
    public static func graphemeBoundaries(_ text: [UInt16]) -> [Bool] {
        var boundaries = [Bool](repeating: false, count: text.count + 1)
        boundaries[text.count] = true
        let string = String(decoding: text, as: UTF16.self)
        var offset = 0
        for character in string {
            boundaries[offset] = true
            offset += character.utf16.count
        }
        return boundaries
    }

    /// The characters that end a line whatever its width.
    public static func isHardBreak(_ unit: UInt16) -> Bool {
        switch unit {
        case 0x0A, 0x0B, 0x0C, 0x0D, 0x85, 0x2028, 0x2029: return true
        default: return false
        }
    }

    public static func isWhitespace(_ unit: UInt16) -> Bool {
        switch unit {
        case 0x09, 0x20, 0x1680, 0x2000...0x2006, 0x2008...0x200A, 0x205F, 0x3000: return true
        default: return isHardBreak(unit)
        }
    }
}

extension LineLayout {
    /// Whether a paragraph goes from right to left: whether its first letter with a direction is of a script written
    /// from right to left, as CoreText decides it when nothing says otherwise.
    public static func isRightToLeftParagraph(_ text: [UInt16], in range: Range<Int>? = nil) -> Bool {
        let range = range ?? 0..<text.count
        for scalar in String(decoding: text[range], as: UTF16.self).unicodeScalars {
            let value = scalar.value
            switch value {
            case 0x0590...0x05FF, 0x0608, 0x060B, 0x060D, 0x061B...0x064A, 0x066D...0x06D5, 0x06E5, 0x06E6, 0x06EE, 0x06EF,
                 0x06FA...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF, 0x10800...0x10FFF, 0x1E800...0x1EFFF:
                return true
            default:
                let properties = scalar.properties
                if properties.isAlphabetic, !properties.isDiacritic || properties.generalCategory != .nonspacingMark {
                    switch properties.generalCategory {
                    case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .spacingMark, .letterNumber:
                        return false
                    default: break
                    }
                }
            }
        }
        return false
    }
}
