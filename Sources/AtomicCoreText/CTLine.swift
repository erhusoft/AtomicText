// CTTypesetter, CTLine and CTRun over DirectWrite: DirectWrite shapes the characters into glyphs, and LineLayout answers
// for them as CoreText does on the Mac.
#if os(Windows)
import AtomicCoreTextLayout
import CAtomicCoreText
import AtomicGraphics
import Foundation

/// A string shaped into one line.
enum Shaper {
    struct Result {
        var layout: LineLayout
        var runs: [CTRun]
        /// Whether a line may break after each character of the range, as DirectWrite finds it.
        var breaks: [Bool]
    }

    static func shape(_ string: NSAttributedString, text: [UInt16], range: Range<Int>, isRightToLeft: Bool,
                      boundaries: [Bool]) -> Result {
        let spans = TextAttributes.spans(of: string, in: range)
        let fonts = spans.map { TextAttributes.font(in: $0.attributes) }
        let kerns = spans.map { TextAttributes.kern(in: $0.attributes) }
        let families: [UnsafeMutablePointer<UInt16>] = fonts.map { font in
            let units = Array(font.familyName.utf16) + [0]
            let copy = UnsafeMutablePointer<UInt16>.allocate(capacity: units.count)
            copy.initialize(from: units, count: units.count)
            return copy
        }
        defer { families.forEach { $0.deallocate() } }
        let cSpans: [ACTSpan] = spans.indices.map { s in
            let font = fonts[s]
            return ACTSpan(location: UInt32(spans[s].range.lowerBound - range.lowerBound), length: UInt32(spans[s].range.count),
                           family: UnsafePointer(families[s]), weight: font.metrics.weight, style: font.metrics.style,
                           stretch: font.metrics.stretch, size: font.size, kern: kerns[s], tag: Int32(s))
        }
        let units = Array(text[range])
        guard let line = units.withUnsafeBufferPointer({ units in
            cSpans.withUnsafeBufferPointer { ACTLineCreate(units.baseAddress, UInt32(units.count), $0.baseAddress, UInt32($0.count), isRightToLeft, nil) }
        }) else {
            return Result(layout: LineLayout(text: text, range: range, runs: [], isRightToLeft: isRightToLeft, boundaries: boundaries),
                          runs: [], breaks: [])
        }
        defer { ACTLineRelease(line) }
        var breaks = [Bool](repeating: false, count: units.count)
        if !units.isEmpty { ACTLineGetBreakOpportunities(line, &breaks) }
        if units.contains(0x09) {
            // DirectWrite saw the tabs as spaces; CoreText may break after each tab, and before it.
            let simple = LineLayout.simpleBreakOpportunities(units)
            for i in units.indices where units[i] == 0x09 || (i + 1 < units.count && units[i + 1] == 0x09) { breaks[i] = simple[i] }
        }

        let glyphCount = Int(ACTLineGetGlyphCount(line))
        let glyphs = glyphCount > 0 ? Array(UnsafeBufferPointer(start: ACTLineGetGlyphs(line), count: glyphCount)) : []
        let advances = glyphCount > 0 ? Array(UnsafeBufferPointer(start: ACTLineGetAdvances(line), count: glyphCount)) : []
        let offsets = glyphCount > 0 ? Array(UnsafeBufferPointer(start: ACTLineGetOffsets(line), count: glyphCount * 2)) : []
        let indices = glyphCount > 0 ? Array(UnsafeBufferPointer(start: ACTLineGetStringIndices(line), count: glyphCount)) : []

        var layoutRuns: [LineLayout.Run] = []
        var runFonts: [CTFont] = []
        var runAttributes: [[NSAttributedString.Key: Any]] = []
        for r in 0..<Int(ACTLineGetRunCount(line)) {
            var found = ACTRun()
            ACTLineGetRun(line, UInt32(r), &found)
            let span = min(max(Int(found.tag), 0), max(spans.count - 1, 0))
            var font = fonts[span]
            var attributes = spans[span].attributes
            if let face = found.face, !(ACTFaceIsSame(face, font.face.native) && abs(found.emSize - font.size) < 0.001) {
                // Characters that the font lacks: CoreText gives the run the font it took for them.
                font = CTFont.make(face: Face(retaining: face), size: found.emSize)
            }
            // A run always says its font, even when the string has none.
            attributes[TextAttributes.font] = font
            let start = Int(found.glyphStart), end = start + Int(found.glyphCount)
            let ascent = CTFontGetAscent(font), descent = CTFontGetDescent(font), leading = CTFontGetLeading(font)
            layoutRuns.append(LineLayout.Run(
                stringRange: range, isRightToLeft: found.isRightToLeft, glyphs: Array(glyphs[start..<end]),
                stringIndices: indices[start..<end].map { Int($0) + range.lowerBound },
                advances: advances[start..<end].map { Double($0) },
                kerns: Array(repeating: kerns[span], count: end - start),
                xOffsets: (start..<end).map { Double(offsets[$0 * 2]) }, yOffsets: (start..<end).map { Double(offsets[$0 * 2 + 1]) },
                ascent: ascent, descent: descent, leading: leading, tag: r))
            runFonts.append(font)
            runAttributes.append(attributes)
        }
        let layout = LineLayout(text: text, range: range, runs: layoutRuns, isRightToLeft: isRightToLeft, boundaries: boundaries)
        let runs = layout.runs.indices.map { CTRun(layout: layout, index: $0, font: runFonts[$0], attributes: runAttributes[$0]) }
        return Result(layout: layout, runs: runs, breaks: breaks)
    }
}

/// Glyphs of one font, one direction and the same attributes, from left to right (`CoreText.CTRun`).
public final class CTRun: @unchecked Sendable {
    let run: LineLayout.Run
    let font: CTFont
    let attributes: [NSAttributedString.Key: Any]
    let positions: [AtomicGraphics.CGPoint]

    init(layout: LineLayout, index: Int, font: CTFont, attributes: [NSAttributedString.Key: Any]) {
        run = layout.runs[index]
        self.font = font
        self.attributes = attributes
        positions = zip(layout.positions[index], run.yOffsets).map { AtomicGraphics.CGPoint(x: $0, y: $1) }
    }

    var range: CFRange { CFRange(location: run.stringRange.lowerBound, length: run.stringRange.count) }

    /// The glyphs of `range` of the run: all of them when its length is 0.
    func part(_ range: CFRange) -> Range<Int> {
        let count = run.glyphs.count
        let start = min(max(range.location, 0), count)
        let end = range.length <= 0 ? count : min(start + range.length, count)
        return start..<end
    }
}

public struct CTRunStatus: OptionSet, Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }
    public static let rightToLeft = CTRunStatus(rawValue: 1 << 0)
    public static let nonMonotonic = CTRunStatus(rawValue: 1 << 1)
    public static let hasNonIdentityMatrix = CTRunStatus(rawValue: 1 << 2)
}

/// A line of glyphs (`CoreText.CTLine`).
public final class CTLine: @unchecked Sendable {
    let layout: LineLayout
    let runs: [CTRun]

    init(_ shaped: Shaper.Result) {
        layout = shaped.layout
        runs = shaped.runs
    }
}

/// A string ready to be set in lines (`CoreText.CTTypesetter`).
public final class CTTypesetter: @unchecked Sendable {
    let string: NSAttributedString
    let text: [UInt16]
    let boundaries: [Bool]
    let isRightToLeft: Bool
    /// The whole string on one line, for the breaks.
    private(set) lazy var whole: Shaper.Result = Shaper.shape(string, text: text, range: 0..<text.count,
                                                              isRightToLeft: isRightToLeft, boundaries: boundaries)

    init(_ string: NSAttributedString) {
        self.string = string.copy() as? NSAttributedString ?? string
        text = Array(self.string.string.utf16)
        boundaries = LineLayout.graphemeBoundaries(text)
        isRightToLeft = LineLayout.isRightToLeftParagraph(text)
    }
}

// MARK: - Typesetter

public func CTTypesetterCreateWithAttributedString(_ string: CFAttributedString) -> CTTypesetter {
    CTTypesetter(string)
}

/// A line of the characters of `stringRange`, up to the end of the string when its length is 0. Tabs are measured from
/// its start, as CoreText does.
public func CTTypesetterCreateLine(_ typesetter: CTTypesetter, _ stringRange: CFRange) -> CTLine {
    let count = typesetter.text.count
    let start = min(max(stringRange.location, 0), count)
    let end = stringRange.length <= 0 ? count : min(start + stringRange.length, count)
    if start == 0, end == count { return CTLine(typesetter.whole) }
    return CTLine(Shaper.shape(typesetter.string, text: typesetter.text, range: start..<end,
                               isRightToLeft: typesetter.isRightToLeft, boundaries: typesetter.boundaries))
}

public func CTTypesetterCreateLineWithOffset(_ typesetter: CTTypesetter, _ stringRange: CFRange, _ offset: Double) -> CTLine {
    CTTypesetterCreateLine(typesetter, stringRange)
}

/// How many characters from `startIndex` fit in `width` without cutting a cluster.
public func CTTypesetterSuggestClusterBreak(_ typesetter: CTTypesetter, _ startIndex: CFIndex, _ width: Double) -> CFIndex {
    typesetter.whole.layout.suggestClusterBreak(from: startIndex, width: width)
}

public func CTTypesetterSuggestClusterBreakWithOffset(_ typesetter: CTTypesetter, _ startIndex: CFIndex, _ width: Double,
                                                      _ offset: Double) -> CFIndex {
    CTTypesetterSuggestClusterBreak(typesetter, startIndex, width)
}

/// How many characters from `startIndex` fit in `width`, ending where a line may break.
public func CTTypesetterSuggestLineBreak(_ typesetter: CTTypesetter, _ startIndex: CFIndex, _ width: Double) -> CFIndex {
    let breaks = typesetter.whole.breaks
    return typesetter.whole.layout.suggestLineBreak(from: startIndex, width: width, canBreakAfter: LineLayout.canBreakAfter(in: breaks))
}

public func CTTypesetterSuggestLineBreakWithOffset(_ typesetter: CTTypesetter, _ startIndex: CFIndex, _ width: Double,
                                                   _ offset: Double) -> CFIndex {
    CTTypesetterSuggestLineBreak(typesetter, startIndex, width)
}

// MARK: - Line

public struct CTLineBoundsOptions: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let excludeTypographicLeading = CTLineBoundsOptions(rawValue: 1 << 0)
    public static let excludeTypographicShifts = CTLineBoundsOptions(rawValue: 1 << 1)
    public static let useHangingPunctuation = CTLineBoundsOptions(rawValue: 1 << 2)
    public static let useGlyphPathBounds = CTLineBoundsOptions(rawValue: 1 << 3)
    public static let useOpticalBounds = CTLineBoundsOptions(rawValue: 1 << 4)
    public static let includeLanguageExtents = CTLineBoundsOptions(rawValue: 1 << 5)
}

public func CTLineCreateWithAttributedString(_ attrString: CFAttributedString) -> CTLine {
    let text = Array(attrString.string.utf16)
    return CTLine(Shaper.shape(attrString, text: text, range: 0..<text.count,
                               isRightToLeft: LineLayout.isRightToLeftParagraph(text),
                               boundaries: LineLayout.graphemeBoundaries(text)))
}

public func CTLineGetStringRange(_ line: CTLine) -> CFRange {
    CFRange(location: line.layout.range.lowerBound, length: line.layout.range.count)
}

public func CTLineGetGlyphCount(_ line: CTLine) -> CFIndex { line.layout.glyphCount }

/// The runs of the line from left to right, as CTRun.
public func CTLineGetGlyphRuns(_ line: CTLine) -> CFArray { line.runs }

/// The width of the line, with the highest ascent, descent and leading of its runs.
@discardableResult
public func CTLineGetTypographicBounds(_ line: CTLine, _ ascent: UnsafeMutablePointer<AtomicGraphics.CGFloat>?,
                                       _ descent: UnsafeMutablePointer<AtomicGraphics.CGFloat>?, _ leading: UnsafeMutablePointer<AtomicGraphics.CGFloat>?) -> Double {
    ascent?.pointee = line.layout.ascent
    descent?.pointee = line.layout.descent
    leading?.pointee = line.layout.leading
    return line.layout.width
}

public func CTLineGetTrailingWhitespaceWidth(_ line: CTLine) -> Double { line.layout.trailingWhitespaceWidth }

/// Where the caret goes for a character, and where its second caret goes when the direction changes there.
public func CTLineGetOffsetForStringIndex(_ line: CTLine, _ charIndex: CFIndex, _ secondaryOffset: UnsafeMutablePointer<AtomicGraphics.CGFloat>?) -> AtomicGraphics.CGFloat {
    let found = line.layout.offset(forStringIndex: charIndex)
    secondaryOffset?.pointee = found.secondary
    return found.primary
}

/// The character whose caret is nearest to a point along the line; `kCFNotFound` when the line is empty.
public func CTLineGetStringIndexForPosition(_ line: CTLine, _ position: AtomicGraphics.CGPoint) -> CFIndex {
    line.layout.stringIndex(forPosition: position.x)
}

/// The box of the ink of the glyphs, from the origin of the line.
func glyphPathBounds(_ line: CTLine) -> AtomicGraphics.CGRect {
    var total: AtomicGraphics.CGRect?
    for run in line.runs {
        let boxes = run.run.glyphs.withUnsafeBufferPointer { run.font.bounds(of: $0.baseAddress!, count: $0.count) }
        for (box, position) in zip(boxes, run.positions) where box.size.width > 0 {
            let placed = AtomicGraphics.CGRect(x: box.origin.x + position.x, y: box.origin.y + position.y, width: box.size.width, height: box.size.height)
            total = total.map { $0.union(placed) } ?? placed
        }
    }
    return total ?? AtomicGraphics.CGRect(x: 0, y: 0, width: 0, height: 0)
}

/// The bounds of the line: from its descent to its ascent, or the ink of its glyphs with `.useGlyphPathBounds`.
/// Optical bounds leave out the white space and the kern at the end.
public func CTLineGetBoundsWithOptions(_ line: CTLine, _ options: CTLineBoundsOptions) -> AtomicGraphics.CGRect {
    if options.contains(.useGlyphPathBounds) { return glyphPathBounds(line) }
    let layout = line.layout
    let leading = options.contains(.excludeTypographicLeading) ? 0 : layout.leading
    var width = layout.width
    if options.contains(.useOpticalBounds) { width = max(width - layout.trailingWhitespaceWidth - layout.trailingKern, 0) }
    return AtomicGraphics.CGRect(x: 0, y: -layout.descent, width: width, height: layout.ascent + layout.descent + leading)
}

/// The box of the ink of the glyphs, at the text position of the context when there is one.
public func CTLineGetImageBounds(_ line: CTLine, _ context: CGContext?) -> AtomicGraphics.CGRect {
    var bounds = glyphPathBounds(line)
    if let context, bounds.size.width > 0 {
        bounds.origin.x += context.textPosition.x
        bounds.origin.y += context.textPosition.y
    }
    return bounds
}

/// Paints the line at the text position of the context, and moves the text position past it.
public func CTLineDraw(_ line: CTLine, _ context: CGContext) {
    for run in line.runs { CTRunDraw(run, context, CFRange()) }
    let matrix = context.textMatrix
    let width = line.layout.width
    context.textPosition = AtomicGraphics.CGPoint(x: matrix.tx + matrix.a * width, y: matrix.ty + matrix.b * width)
}

// MARK: - Run

public func CTRunGetGlyphCount(_ run: CTRun) -> CFIndex { run.run.glyphs.count }

/// The attributes of the characters of the run, with the font it was set in.
public func CTRunGetAttributes(_ run: CTRun) -> CFDictionary {
    var attributes: [AnyHashable: Any] = [:]
    for (key, value) in run.attributes { attributes[key] = value }
    return attributes
}

public func CTRunGetStatus(_ run: CTRun) -> CTRunStatus {
    var status: CTRunStatus = run.run.isRightToLeft ? [.rightToLeft] : []
    let indices = run.run.stringIndices
    let inOrder = run.run.isRightToLeft ? zip(indices, indices.dropFirst()).allSatisfy { $0 >= $1 }
        : zip(indices, indices.dropFirst()).allSatisfy { $0 <= $1 }
    if !inOrder { status.insert(.nonMonotonic) }
    return status
}

public func CTRunGetStringRange(_ run: CTRun) -> CFRange { run.range }

public func CTRunGetGlyphs(_ run: CTRun, _ range: CFRange, _ buffer: UnsafeMutablePointer<CGGlyph>) {
    for (k, g) in run.part(range).enumerated() { buffer[k] = run.run.glyphs[g] }
}

public func CTRunGetGlyphsPtr(_ run: CTRun) -> UnsafePointer<CGGlyph>? { nil }

/// Where each glyph is, from the origin of the line.
public func CTRunGetPositions(_ run: CTRun, _ range: CFRange, _ buffer: UnsafeMutablePointer<AtomicGraphics.CGPoint>) {
    for (k, g) in run.part(range).enumerated() { buffer[k] = run.positions[g] }
}

public func CTRunGetPositionsPtr(_ run: CTRun) -> UnsafePointer<AtomicGraphics.CGPoint>? { nil }

public func CTRunGetAdvances(_ run: CTRun, _ range: CFRange, _ buffer: UnsafeMutablePointer<AtomicGraphics.CGSize>) {
    for (k, g) in run.part(range).enumerated() { buffer[k] = AtomicGraphics.CGSize(width: run.run.advances[g], height: 0) }
}

public func CTRunGetAdvancesPtr(_ run: CTRun) -> UnsafePointer<AtomicGraphics.CGSize>? { nil }

public func CTRunGetStringIndices(_ run: CTRun, _ range: CFRange, _ buffer: UnsafeMutablePointer<CFIndex>) {
    for (k, g) in run.part(range).enumerated() { buffer[k] = run.run.stringIndices[g] }
}

public func CTRunGetStringIndicesPtr(_ run: CTRun) -> UnsafePointer<CFIndex>? { nil }

@discardableResult
public func CTRunGetTypographicBounds(_ run: CTRun, _ range: CFRange, _ ascent: UnsafeMutablePointer<AtomicGraphics.CGFloat>?,
                                      _ descent: UnsafeMutablePointer<AtomicGraphics.CGFloat>?, _ leading: UnsafeMutablePointer<AtomicGraphics.CGFloat>?) -> Double {
    ascent?.pointee = run.run.ascent
    descent?.pointee = run.run.descent
    leading?.pointee = run.run.leading
    return run.part(range).reduce(0) { $0 + run.run.advances[$1] }
}

/// Paints some glyphs of the run (all of them when the length of `range` is 0) at the text position of the context.
public func CTRunDraw(_ run: CTRun, _ context: CGContext, _ range: CFRange) {
    let part = run.part(range)
    guard !part.isEmpty else { return }
    let color = TextAttributes.foreground(in: run.attributes, context: context)
    let glyphs = Array(run.run.glyphs[part]), positions = Array(run.positions[part])
    glyphs.withUnsafeBufferPointer { glyphs in
        positions.withUnsafeBufferPointer { positions in
            TextDrawing.draw(font: run.font, glyphs: glyphs, positions: positions, color: color, in: context)
        }
    }
}
#endif
