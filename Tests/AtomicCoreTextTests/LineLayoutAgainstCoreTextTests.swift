// The answers of LineLayout, fed with the glyphs of real CoreText, against what CoreText answers itself. Windows feeds
// LineLayout with the glyphs of DirectWrite, so this is what makes its CTLine behave as the one of the Mac.
#if canImport(CoreText)
import AtomicCoreText
import AtomicCoreTextLayout
import Foundation
import Testing

/// The strings every reference test goes through: ASCII, accents precomposed and combining, emoji with ZWJ and skin
/// tones, CJK, Hebrew and Arabic, tabs, nothing, and line ends.
let referenceStrings = [
    "hello world", "W", "caf\u{E9}", "cafe\u{301}", "x\u{301}\u{302}y", "👩‍👩‍👧‍👦 ok 👍🏽", "日本語テキスト",
    "abc שלום def", "abc שלום", "שלום abc", "שלום abc שלום", "مرحبا بالعالم", "a\tb\tc", "\t", "\tx\t\ty", "",
    "abc\n", "ab\ncd", "ab\r\ncd", "ab \n", "a  ", "fi fl", "let x = 42 // done", "\r", "\n\n",
]

@Suite("LineLayout against CoreText", .serialized)
struct LineLayoutAgainstCoreTextTests {
    static var font: CTFont { CTFontCreateWithName("Menlo" as CFString, 14, nil) }

    static func attributed(_ string: String, kern: Double? = nil) -> NSAttributedString {
        var attributes: [NSAttributedString.Key: Any] = [NSAttributedString.Key(kCTFontAttributeName as String): font]
        if let kern { attributes[NSAttributedString.Key(kCTKernAttributeName as String)] = kern }
        return NSAttributedString(string: string, attributes: attributes)
    }

    /// The layout made of the runs of a real CTLine.
    static func layout(of line: CTLine, text: [UInt16]) -> LineLayout {
        var runs: [LineLayout.Run] = []
        var pen = 0.0
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var indices = [CFIndex](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            var advances = [CGSize](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(), &glyphs)
            CTRunGetStringIndices(run, CFRange(), &indices)
            CTRunGetPositions(run, CFRange(), &positions)
            CTRunGetAdvances(run, CFRange(), &advances)
            let attributes = CTRunGetAttributes(run) as! [String: Any]
            let runFont = attributes[kCTFontAttributeName as String] as! CTFont
            // The kern of a cluster is what its advances have beyond the advance of its first glyph in the font (a line
            // break has none); it goes with the first of its glyphs.
            var nominal = [CGSize](repeating: .zero, count: count)
            CTFontGetAdvancesForGlyphs(runFont, .horizontal, glyphs, &nominal, count)
            let boundaries = LineLayout.graphemeBoundaries(text)
            func clusterStart(_ index: Int) -> Int {
                var at = min(max(index, 0), text.count)
                while at > 0, !boundaries[at] { at -= 1 }
                return at
            }
            var kerns = [Double](repeating: 0, count: count)
            var g = 0
            while g < count {
                var end = g + 1
                while end < count, clusterStart(indices[end]) == clusterStart(indices[g]) { end += 1 }
                let first = (g..<end).min { indices[$0] < indices[$1] }!
                let own = LineLayout.isHardBreak(text[indices[first]]) ? 0 : Double(nominal[first].width)
                kerns[g] = (g..<end).reduce(0) { $0 + Double(advances[$1].width) } - own
                g = end
            }
            var xOffsets: [Double] = []
            for g in 0..<count {
                xOffsets.append(Double(positions[g].x) - pen)
                pen += Double(advances[g].width)
            }
            let range = CTRunGetStringRange(run)
            runs.append(LineLayout.Run(
                stringRange: range.location..<(range.location + range.length),
                isRightToLeft: CTRunGetStatus(run).contains(.rightToLeft), glyphs: glyphs, stringIndices: indices,
                advances: advances.map { Double($0.width) }, kerns: kerns, xOffsets: xOffsets,
                yOffsets: positions.map { Double($0.y) }, ascent: Double(CTFontGetAscent(runFont)),
                descent: Double(CTFontGetDescent(runFont)), leading: Double(CTFontGetLeading(runFont))))
        }
        let range = CTLineGetStringRange(line)
        let lineRange = range.location..<(range.location + range.length)
        return LineLayout(text: text, range: lineRange, runs: runs,
                          isRightToLeft: LineLayout.isRightToLeftParagraph(text))
    }

    static func close(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.01 }

    @Test(arguments: referenceStrings)
    func metricsAndCaretsMatch(_ string: String) {
        let text = Array(string.utf16)
        for kern in [nil, 2.0] {
            let line = CTLineCreateWithAttributedString(Self.attributed(string, kern: kern))
            let layout = Self.layout(of: line, text: text)
            var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
            let width = CTLineGetTypographicBounds(line, &ascent, &descent, &leading)
            #expect(Self.close(layout.width, width), "width of \(string.debugDescription)")
            #expect(Self.close(layout.ascent, ascent) && Self.close(layout.descent, descent) && Self.close(layout.leading, leading))
            #expect(Self.close(layout.trailingWhitespaceWidth, CTLineGetTrailingWhitespaceWidth(line)),
                    "trailing white space of \(string.debugDescription)")
            #expect(layout.glyphCount == CTLineGetGlyphCount(line))
            for index in -1...(text.count + 1) {
                var secondary: CGFloat = 0
                let primary = CTLineGetOffsetForStringIndex(line, index, &secondary)
                let found = layout.offset(forStringIndex: index)
                #expect(Self.close(found.primary, primary) && Self.close(found.secondary, secondary),
                        "offset of \(index) in \(string.debugDescription) kern \(kern ?? 0): \(found) and not \((primary, secondary))")
            }
            for x in stride(from: -10.0, through: width + 12, by: 1.3) {
                let expected = CTLineGetStringIndexForPosition(line, CGPoint(x: x, y: 0))
                #expect(layout.stringIndex(forPosition: x) == expected,
                        "index at \(x) in \(string.debugDescription) kern \(kern ?? 0)")
            }
        }
    }

    @Test(arguments: referenceStrings)
    func breaksMatch(_ string: String) {
        let text = Array(string.utf16)
        let attributed = Self.attributed(string)
        let typesetter = CTTypesetterCreateWithAttributedString(attributed)
        let layout = Self.layout(of: CTLineCreateWithAttributedString(attributed), text: text)
        let opportunities = LineLayout.canBreakAfter(in: LineLayout.simpleBreakOpportunities(text))
        // Starting inside a grapheme cluster CoreText lays out a piece of it again, which no layout of the whole
        // string knows; the editor only starts at clusters.
        let boundaries = LineLayout.graphemeBoundaries(text)
        for start in 0...text.count where boundaries[start] {
            for width in [0.0, 1, 5, 9, 17, 20, 30, 50, 100, 1000] {
                let cluster = CTTypesetterSuggestClusterBreak(typesetter, start, width)
                #expect(layout.suggestClusterBreak(from: start, width: width) == cluster,
                        "cluster break from \(start) in \(width) of \(string.debugDescription)")
                let line = CTTypesetterSuggestLineBreak(typesetter, start, width)
                #expect(layout.suggestLineBreak(from: start, width: width, canBreakAfter: opportunities) == line,
                        "line break from \(start) in \(width) of \(string.debugDescription)")
            }
        }
    }
}
#endif
