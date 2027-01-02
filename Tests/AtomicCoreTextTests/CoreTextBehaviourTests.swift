// The same tests on both systems, written only with the API of CoreText: on the Mac they run on CoreText itself and tell
// what it does; on Windows they run on AtomicCoreText and ask it to do the same. Fonts differ between the two (Menlo is
// Cascadia Mono or Consolas on Windows), so the tests measure with the font they get. Each test says which test of
// `LineLayoutAgainstCoreTextTests` holds the same behaviour against CoreText character by character.
#if os(Windows)
import class Foundation.NSAttributedString
import class Foundation.NSMutableAttributedString
import class Foundation.NSNumber
#else
import Foundation
#endif
import AtomicCoreText
import Testing

@Suite("CoreText behaviour", .serialized)
struct CoreTextBehaviourTests {
    static func font(_ size: Double = 14) -> CTFont { CTFontCreateWithName("Menlo" as CFString, size, nil) }

    static func string(_ text: String, font: CTFont = font(), extra: [NSAttributedString.Key: Any] = [:]) -> NSAttributedString {
        var attributes = extra
        attributes[NSAttributedString.Key(kCTFontAttributeName as String)] = font
        return NSAttributedString(string: text, attributes: attributes)
    }

    static func line(_ text: String) -> CTLine { CTLineCreateWithAttributedString(string(text) as CFAttributedString) }

    /// The advance of a character in the font.
    static func advance(of character: UInt16, in font: CTFont = font()) -> Double {
        var unit = character
        var glyph: CGGlyph = 0
        _ = CTFontGetGlyphsForCharacters(font, &unit, &glyph, 1)
        return Double(CTFontGetAdvancesForGlyphs(font, .horizontal, &glyph, nil, 1))
    }

    static func width(_ line: CTLine) -> Double { Double(CTLineGetTypographicBounds(line, nil, nil, nil)) }

    static func offset(_ line: CTLine, _ index: Int) -> (Double, Double) {
        var secondary = 0.0 as AtomicCoreTextFloat
        let primary = CTLineGetOffsetForStringIndex(line, index, &secondary)
        return (Double(primary), Double(secondary))
    }

    static func index(_ line: CTLine, _ x: Double) -> Int {
        CTLineGetStringIndexForPosition(line, AtomicCoreTextPoint(x: AtomicCoreTextFloat(x), y: 0))
    }

    static func close(_ a: Double, _ b: Double, _ tolerance: Double = 0.01) -> Bool { abs(a - b) <= tolerance }

    // Mirrors `metricsAndCaretsMatch` for the plain strings: width, metrics and bounds of a line of code.
    @Test func lineMetricsAndBounds() {
        let font = Self.font()
        let a = Self.advance(of: 0x30)
        let line = Self.line("let x = 42")
        var ascent = 0.0 as AtomicCoreTextFloat, descent = 0.0 as AtomicCoreTextFloat, leading = 0.0 as AtomicCoreTextFloat
        let width = Double(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
        #expect(Self.close(width, 10 * a))
        #expect(CTLineGetGlyphCount(line) == 10)
        #expect(Self.close(Double(ascent), Double(CTFontGetAscent(font))))
        #expect(Self.close(Double(descent), Double(CTFontGetDescent(font))))
        #expect(Self.close(Double(leading), Double(CTFontGetLeading(font))))
        let range = CTLineGetStringRange(line)
        #expect(range.location == 0 && range.length == 10)

        let bounds = CTLineGetBoundsWithOptions(line, [])
        #expect(Self.close(Double(bounds.origin.x), 0) && Self.close(Double(bounds.origin.y), -Double(descent)))
        #expect(Self.close(Double(bounds.size.width), width))
        #expect(Self.close(Double(bounds.size.height), Double(ascent + descent + leading)))

        let spaced = Self.line("ab  ")
        #expect(Self.close(Double(CTLineGetTrailingWhitespaceWidth(spaced)), 2 * a))
        #expect(Self.close(Double(CTLineGetBoundsWithOptions(spaced, .useOpticalBounds).size.width), 2 * a))

        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        #expect(ink.size.width > 0 && ink.size.width <= AtomicCoreTextFloat(width))
        #expect(Double(ink.origin.y + ink.size.height) <= Double(ascent) + 0.5)

        let empty = Self.line("")
        #expect(Self.width(empty) == 0 && CTLineGetGlyphCount(empty) == 0)
        #expect(Self.index(empty, 5) == kCFNotFound)
    }

    // Mirrors `metricsAndCaretsMatch`: carets and the character under a point, one advance per character.
    @Test func caretsAndHitTesting() {
        let a = Self.advance(of: 0x30)
        let line = Self.line("hello world")
        for index in 0...11 {
            let (primary, secondary) = Self.offset(line, index)
            #expect(Self.close(primary, Double(index) * a) && Self.close(secondary, primary), "offset of \(index)")
        }
        #expect(Self.close(Self.offset(line, -3).0, 0) && Self.close(Self.offset(line, 40).0, 11 * a))
        for index in 0..<11 {
            #expect(Self.index(line, (Double(index) + 0.3) * a) == index)
            #expect(Self.index(line, (Double(index) + 0.7) * a) == index + 1)
        }
        #expect(Self.index(line, -5) == 0)
        #expect(Self.index(line, 20 * a) == 11)

        // Kern widens every character, and the caret goes to the middle of the room it makes.
        let kerned = CTLineCreateWithAttributedString(Self.string("abc", extra: [NSAttributedString.Key(kCTKernAttributeName as String): NSNumber(value: 2.0)]))
        #expect(Self.close(Self.width(kerned), 3 * (a + 2)))
        #expect(Self.close(Self.offset(kerned, 1).0, a + 1))
        #expect(Self.close(Self.offset(kerned, 3).0, 3 * (a + 2) - 2))
    }

    // Mirrors `metricsAndCaretsMatch` for "\tx\t\ty": tabs stop every 28 points from the start of the line.
    @Test func tabStops() {
        let a = Self.advance(of: 0x78)
        let line = Self.line("\tx\t\ty")
        let runs = CTLineGetGlyphRuns(line) as! [CTRun]
        var positions: [Double] = []
        for run in runs {
            var found = [AtomicCoreTextPoint](repeating: AtomicCoreTextPoint(x: 0, y: 0), count: CTRunGetGlyphCount(run))
            CTRunGetPositions(run, CFRange(), &found)
            positions += found.map { Double($0.x) }
        }
        #expect(positions.count == 5)
        for (found, expected) in zip(positions, [0, 28, 28 + a, 56, 84]) { #expect(Self.close(found, expected)) }
        #expect(Self.close(Self.width(line), 84 + a))
        #expect(Self.close(Self.offset(line, 3).0, 56))

        // A line made from the middle of a string measures its tabs from its own start.
        let typesetter = CTTypesetterCreateWithAttributedString(Self.string("x\tab\tc"))
        let part = CTTypesetterCreateLine(typesetter, CFRange(location: 3, length: 0))
        #expect(CTLineGetStringRange(part).location == 3 && CTLineGetStringRange(part).length == 3)
        #expect(Self.close(Self.width(part), 28 + Self.advance(of: 0x63)))
        #expect(Self.close(Self.offset(part, 5).0, 28))
    }

    // Mirrors `metricsAndCaretsMatch` and `breaksMatch` for "x́̂y" and the emoji: a cluster is one caret stop.
    @Test func clustersOfMarksAndEmoji() {
        let marks = Self.line("x\u{301}\u{302}y")
        let afterBase = Self.offset(marks, 3).0
        #expect(afterBase > 0)
        #expect(Self.close(Self.offset(marks, 1).0, afterBase) && Self.close(Self.offset(marks, 2).0, afterBase))
        #expect(Self.index(marks, afterBase * 0.3) == 0)
        #expect(Self.index(marks, afterBase * 0.7) == 3)
        let typesetter = CTTypesetterCreateWithAttributedString(Self.string("x\u{301}\u{302}y"))
        #expect(CTTypesetterSuggestClusterBreak(typesetter, 0, 1) == 3)

        let emoji = Self.line("👍🏽 ok")
        let afterEmoji = Self.offset(emoji, 4).0
        #expect(afterEmoji > 0)
        for inside in 1...3 { #expect(Self.close(Self.offset(emoji, inside).0, afterEmoji)) }
        let emojiTypesetter = CTTypesetterCreateWithAttributedString(Self.string("👍🏽 ok"))
        #expect(CTTypesetterSuggestClusterBreak(emojiTypesetter, 0, 1) == 4)

        let family = Self.line("👩‍👩‍👧‍👦!")
        #expect(Self.close(Self.offset(family, 5).0, Self.offset(family, 11).0))
    }

    // Mirrors `breaksMatch`: where a typesetter ends a line.
    @Test func lineAndClusterBreaks() {
        let a = Self.advance(of: 0x30)
        let code = CTTypesetterCreateWithAttributedString(Self.string("let x = 42 // done"))
        #expect(CTTypesetterSuggestLineBreak(code, 0, 5.5 * a) == 6)
        // No line breaks before "/", even after a space.
        #expect(CTTypesetterSuggestLineBreak(code, 0, 11.5 * a) == 8)
        #expect(CTTypesetterSuggestLineBreak(code, 0, 100 * a) == 18)
        #expect(CTTypesetterSuggestClusterBreak(code, 0, 5.5 * a) == 5)
        #expect(CTTypesetterSuggestClusterBreak(code, 2, 0) == 1)

        let words = CTTypesetterCreateWithAttributedString(Self.string("hello world"))
        #expect(CTTypesetterSuggestLineBreak(words, 0, 7 * a) == 6)
        #expect(CTTypesetterSuggestLineBreak(words, 0, 3 * a) == 3)
        #expect(CTTypesetterSuggestLineBreak(words, 4, 0) == 2)
        #expect(CTTypesetterSuggestLineBreak(words, 11, 50) == 0)
        #expect(CTTypesetterSuggestClusterBreak(words, 11, 0) == -12)

        let lines = CTTypesetterCreateWithAttributedString(Self.string("ab\r\ncd\nef"))
        #expect(CTTypesetterSuggestLineBreak(lines, 0, 100 * a) == 4)
        #expect(CTTypesetterSuggestLineBreak(lines, 4, 100 * a) == 3)
        #expect(CTTypesetterSuggestClusterBreak(lines, 0, 100 * a) == 3)

        let tabs = CTTypesetterCreateWithAttributedString(Self.string("ab\t\t\tcd"))
        #expect(CTTypesetterSuggestLineBreak(tabs, 0, 2 * a + 0.5) == 3)
        #expect(CTTypesetterSuggestLineBreak(tabs, 0, 30) == 4)
    }

    // Mirrors `metricsAndCaretsMatch` for "abc שלום" and "שלום abc": runs in both directions and their carets.
    @Test func rightToLeftText() {
        let a = Self.advance(of: 0x61)
        let mixed = Self.line("abc שלום")
        let runs = CTLineGetGlyphRuns(mixed) as! [CTRun]
        #expect(runs.count == 2)
        #expect(!CTRunGetStatus(runs[0]).contains(.rightToLeft) && CTRunGetStatus(runs[1]).contains(.rightToLeft))
        let width = Self.width(mixed)
        let (primary, secondary) = Self.offset(mixed, 4)
        #expect(Self.close(primary, 4 * a) && Self.close(secondary, width))
        #expect(Self.close(Self.offset(mixed, 8).0, 4 * a))
        #expect(Self.index(mixed, width - 0.5) == 4)
        #expect(Self.index(mixed, 4 * a + 0.5) == 8)

        let hebrewFirst = Self.line("שלום abc")
        let total = Self.width(hebrewFirst)
        #expect(Self.close(Self.offset(hebrewFirst, 0).0, total))
        #expect(Self.close(Self.offset(hebrewFirst, 8).0, 0) || Self.close(Self.offset(hebrewFirst, 8).1, 0))
        #expect(Self.index(hebrewFirst, -3) == 8 && Self.index(hebrewFirst, total + 3) == 0)
    }

    // Mirrors the run building of `LineLayoutAgainstCoreTextTests.layout(of:text:)`: runs, their ranges and fonts.
    @Test func runsAndFallbackFonts() {
        let font = Self.font()
        let line = Self.line("a日b")
        let runs = CTLineGetGlyphRuns(line) as! [CTRun]
        #expect(runs.count == 3)
        #expect(runs.map { CTRunGetStringRange($0).length } == [1, 1, 1])
        let fonts = runs.map { (CTRunGetAttributes($0) as! [NSAttributedString.Key: Any])[NSAttributedString.Key(kCTFontAttributeName as String)] as! CTFont }
        #expect((CTFontCopyFamilyName(fonts[0]) as String) == (CTFontCopyFamilyName(font) as String))
        #expect((CTFontCopyFamilyName(fonts[1]) as String) != (CTFontCopyFamilyName(font) as String))
        var indices = [CFIndex](repeating: -1, count: 1)
        CTRunGetStringIndices(runs[2], CFRange(), &indices)
        #expect(indices == [2])
        var ascent = 0.0 as AtomicCoreTextFloat
        let runWidth = CTRunGetTypographicBounds(runs[0], CFRange(), &ascent, nil, nil)
        #expect(Self.close(Double(runWidth), Self.advance(of: 0x61)) && Self.close(Double(ascent), Double(CTFontGetAscent(font))))

        let plain = CTLineCreateWithAttributedString(NSAttributedString(string: "x"))
        let plainFont = (CTRunGetAttributes((CTLineGetGlyphRuns(plain) as! [CTRun])[0]) as! [NSAttributedString.Key: Any])[NSAttributedString.Key(kCTFontAttributeName as String)] as! CTFont
        #expect(Double(CTFontGetSize(plainFont)) == 12)
    }

    // Drawing: the baseline goes at the text position, y up, and the text position moves past the line.
    @Test func drawingPlacesTheBaseline() throws {
        let canvas = TestCanvas(width: 200, height: 60)
        let line = Self.line("Hlg")
        canvas.context.textPosition = AtomicCoreTextPoint(x: 20, y: 25)
        let image = CTLineGetImageBounds(line, canvas.context)
        CTLineDraw(line, canvas.context)
        #expect(Self.close(Double(canvas.context.textPosition.x), 20 + Self.width(line)))
        #expect(Self.close(Double(canvas.context.textPosition.y), 25))
        let ink = try #require(canvas.inkBounds())
        // The ink is where the image bounds say, with the descender of "g" below the baseline and "H" above it.
        #expect(Self.close(ink.minX, Double(image.origin.x), 1.5) && Self.close(ink.maxX, Double(image.origin.x + image.size.width), 1.5))
        #expect(Self.close(ink.minY, Double(image.origin.y), 1.5) && Self.close(ink.maxY, Double(image.origin.y + image.size.height), 1.5))
        #expect(ink.minY < 25 && ink.maxY > 30)
        // Black unless the string says otherwise.
        #expect(canvas.inkColors().allSatisfy { $0.red < 0.05 && $0.green < 0.05 && $0.blue < 0.05 })
    }

    // Drawing as CodeEditTextView does in a flipped view: y goes down, and the text matrix turns the glyphs upright.
    @Test func drawingInAFlippedContext() throws {
        let canvas = TestCanvas(width: 200, height: 60)
        canvas.flip()
        canvas.context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        canvas.context.textPosition = AtomicCoreTextPoint(x: 20, y: 30)
        let line = Self.line("Hlg")
        CTLineDraw(line, canvas.context)
        #expect(Self.close(Double(canvas.context.textPosition.x), 20 + Self.width(line)))
        let ink = try #require(canvas.inkBounds())
        // The baseline is 30 points from the top, with more ink above it than below it.
        let baseline = 60.0 - 30
        #expect(ink.minY < baseline && ink.maxY > baseline)
        #expect(ink.maxY - baseline > 2 * (baseline - ink.minY))
        #expect(Self.close(ink.minX, 20, 2.5))
    }

    // Drawing glyphs one by one as SwiftTerm does: in the fill color, at the text position plus each position.
    @Test func drawingGlyphsOfAFont() throws {
        let font = Self.font(40)
        var unit: UInt16 = 0x49
        var glyph: CGGlyph = 0
        #expect(CTFontGetGlyphsForCharacters(font, &unit, &glyph, 1))
        #expect(CTFontGetGlyphWithName(font, "I" as CFString) == glyph)
        let canvas = TestCanvas(width: 160, height: 60)
        canvas.context.setFillColor(AtomicCoreTextColor.make(red: 1, green: 0, blue: 0))
        canvas.context.textPosition = AtomicCoreTextPoint(x: 10, y: 12)
        var glyphs = [glyph, glyph]
        var positions = [AtomicCoreTextPoint(x: 0, y: 0), AtomicCoreTextPoint(x: 80, y: 0)]
        CTFontDrawGlyphs(font, &glyphs, &positions, 2, canvas.context)
        let ink = try #require(canvas.inkBounds())
        #expect(ink.minX > 10 && ink.minX < 30 && ink.maxX > 90 && ink.maxX < 120)
        #expect(ink.minY >= 11 && ink.minY <= 13.5)
        let colors = canvas.inkColors()
        #expect(!colors.isEmpty && colors.allSatisfy { $0.red > 0.9 && $0.blue < 0.1 })
    }

    @Test func drawingColors() throws {
        let red = AtomicCoreTextColor.make(red: 1, green: 0, blue: 0)
        let canvas = TestCanvas(width: 180, height: 60)
        canvas.context.setFillColor(AtomicCoreTextColor.make(red: 0, green: 0, blue: 1))
        let big = Self.font(40)
        canvas.context.textPosition = AtomicCoreTextPoint(x: 10, y: 12)
        CTLineDraw(CTLineCreateWithAttributedString(Self.string("I", font: big, extra: [NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true])), canvas.context)
        canvas.context.textPosition = AtomicCoreTextPoint(x: 80, y: 12)
        CTLineDraw(CTLineCreateWithAttributedString(Self.string("I", font: big, extra: [NSAttributedString.Key(kCTForegroundColorAttributeName as String): red])), canvas.context)
        let colors = canvas.inkColors()
        #expect(colors.contains { $0.red > 0.9 && $0.blue < 0.1 })
        #expect(colors.contains { $0.blue > 0.9 && $0.red < 0.1 })
        // The context is left with the color of the last glyphs it drew.
        canvas.context.textPosition = AtomicCoreTextPoint(x: 130, y: 12)
        CTLineDraw(CTLineCreateWithAttributedString(Self.string("I", font: big, extra: [NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true])), canvas.context)
        let right = canvas.inkColors(fromColumn: 125)
        #expect(!right.isEmpty && right.allSatisfy { $0.red > 0.8 && $0.blue < 0.2 })
    }

    /// Lays out and draws some lines of colored code, the way an editor does, and saves them as a picture.
    @Test func drawsColoredCode() throws {
        let code = [
            ("struct", "keyword"), (" Point ", "plain"), ("{", "plain"), ("\n", "plain"),
            ("    let", "keyword"), (" x: ", "plain"), ("Double", "type"), (" = ", "plain"), ("4.2", "number"), ("\n", "plain"),
            ("    // x́ café 日本 👍🏽 שלום", "comment"), ("\n", "plain"),
            ("    func", "keyword"), (" label() -> ", "plain"), ("String", "type"), (" { ", "plain"), ("\"\\t(\\(x))\"", "string"),
            (" }", "plain"), ("\n", "plain"), ("}", "plain"),
        ]
        let palette: [String: (Double, Double, Double)] = [
            "keyword": (0.61, 0.14, 0.58), "type": (0.11, 0.43, 0.54), "number": (0.11, 0.0, 0.81),
            "comment": (0.36, 0.42, 0.47), "string": (0.77, 0.10, 0.09), "plain": (0.1, 0.1, 0.1),
        ]
        let text = NSMutableAttributedString(string: "")
        for (piece, kind) in code {
            let (r, g, b) = palette[kind]!
            text.append(Self.string(piece, font: Self.font(13), extra: [
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): AtomicCoreTextColor.make(red: r, green: g, blue: b),
            ]))
        }
        let canvas = TestCanvas(width: 520, height: 150, background: (1, 1, 1))
        let typesetter = CTTypesetterCreateWithAttributedString(text)
        let length = (text.string as String).utf16.count
        var start = 0
        var baseline = 150.0 - 24
        while start < length {
            let count = CTTypesetterSuggestLineBreak(typesetter, start, 500)
            #expect(count > 0)
            guard count > 0 else { break }
            let line = CTTypesetterCreateLine(typesetter, CFRange(location: start, length: count))
            var ascent = 0.0 as AtomicCoreTextFloat, descent = 0.0 as AtomicCoreTextFloat, leading = 0.0 as AtomicCoreTextFloat
            _ = CTLineGetTypographicBounds(line, &ascent, &descent, &leading)
            canvas.context.textPosition = AtomicCoreTextPoint(x: 10, y: AtomicCoreTextFloat(baseline))
            CTLineDraw(line, canvas.context)
            baseline -= Double(ascent + descent + leading) + 4
            start += count
        }
        #expect(start == length)
        #expect(canvas.inkBounds() != nil)
        try canvas.save(as: "coretext-code")
    }
}
