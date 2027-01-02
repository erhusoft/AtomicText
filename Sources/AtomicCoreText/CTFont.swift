// CTFont over DirectWrite. The fonts of the Mac that Windows lacks are taken by the nearest ones of Windows: SF Mono,
// Menlo and Monaco by Cascadia Mono (or Consolas), the font of the system by Segoe UI Variable (or Segoe UI), Helvetica
// by Arial, as CoreText takes Helvetica for a name it does not know.
#if os(Windows)
import CAtomicCoreText
import AtomicGraphics
import Foundation

/// A font of a size (`CoreText.CTFont`). It can be subclassed: AtomicKit's NSFont is one, so that a font is an NSFont
/// and an NSFont a CTFont, as on the Mac.
open class CTFont: NSObject, @unchecked Sendable {
    /// What a font is asked for by.
    public struct Specification: Hashable, Sendable {
        /// A family, a PostScript name or a name of the Mac.
        public var name: String
        public var size: AtomicGraphics.CGFloat
        /// From 1 to 999: 400 is regular and 700 bold.
        public var weight: Int
        public var isItalic: Bool
        /// From 1, the narrowest, to 9: 5 is normal.
        public var stretch: Int

        public init(name: String, size: AtomicGraphics.CGFloat, weight: Int = 400, isItalic: Bool = false, stretch: Int = 5) {
            (self.name, self.size, self.weight, self.isItalic, self.stretch) = (name, size, weight, isItalic, stretch)
        }
    }

    /// The class of the fonts that CoreText makes by itself, such as those it takes for characters that a font lacks.
    /// AtomicKit sets NSFont here, so that the font of every run is an NSFont, as on the Mac.
    nonisolated(unsafe) public static var fontClass: CTFont.Type = CTFont.self {
        didSet { FontCache.shared.removeAll() }
    }

    public let specification: Specification
    let face: Face
    /// The family of Windows that the font is of.
    public let familyName: String
    let metrics: ACTFaceMetrics
    /// The ascent, descent and leading of one unit of size, as CoreText measures them.
    let lineMetrics: (ascent: Double, descent: Double, leading: Double)

    /// The font nearest to `specification` among those of the system.
    public required init(specification: Specification) {
        var specification = specification
        if specification.size <= 0 { specification.size = 12 }
        let resolved = FontNames.resolve(specification)
        self.specification = specification
        self.face = resolved.face
        self.familyName = resolved.family
        var metrics = ACTFaceMetrics()
        ACTFaceGetMetrics(resolved.face.native, &metrics)
        self.metrics = metrics
        self.lineMetrics = FontTables.lineMetrics(of: resolved.face, metrics: metrics)
        super.init()
    }

    open override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? CTFont else { return false }
        return other.specification.size == specification.size && ACTFaceIsSame(face.native, other.face.native)
    }

    open override var hash: Int { familyName.hashValue ^ specification.size.hashValue }

    open override var description: String { "\(familyName) \(specification.size) pt" }

    var size: Double { specification.size }
    var scale: Double { size / Double(max(metrics.unitsPerEm, 1)) }

    /// A font that CoreText makes by itself, of the class that AtomicKit says.
    static func make(_ specification: Specification) -> CTFont {
        FontCache.shared.font(for: specification)
    }

    /// Helvetica of 12 points, for characters without a font.
    static var standard: CTFont { make(Specification(name: "Helvetica", size: 12)) }

    /// The font of a face that DirectWrite took for some characters.
    static func make(face: Face, size: Double) -> CTFont {
        var metrics = ACTFaceMetrics()
        ACTFaceGetMetrics(face.native, &metrics)
        let family = face.name(0)
        return make(Specification(name: family.isEmpty ? "Arial" : family, size: size, weight: Int(metrics.weight),
                                  isItalic: metrics.style != 0, stretch: Int(metrics.stretch)))
    }

    /// The font with the same face in another size.
    func resized(_ size: Double) -> CTFont {
        var specification = self.specification
        specification.size = size
        specification.name = familyName
        specification.weight = Int(metrics.weight)
        specification.isItalic = metrics.style != 0
        return CTFont.make(specification)
    }

    // MARK: Glyphs

    func glyphs(for codePoints: [UInt32]) -> [CGGlyph] {
        var glyphs = [CGGlyph](repeating: 0, count: codePoints.count)
        codePoints.withUnsafeBufferPointer { ACTFaceGetGlyphs(face.native, $0.baseAddress, UInt32($0.count), &glyphs) }
        return glyphs
    }

    func advances(of glyphs: UnsafePointer<CGGlyph>, count: Int) -> [Double] {
        var units = [Int32](repeating: 0, count: count)
        ACTFaceGetAdvances(face.native, glyphs, UInt32(count), &units)
        return units.map { Double($0) * scale }
    }

    /// The box of the ink of each glyph from its origin, y up.
    func bounds(of glyphs: UnsafePointer<CGGlyph>, count: Int) -> [AtomicGraphics.CGRect] {
        var boxes = [Int32](repeating: 0, count: count * 4)
        ACTFaceGetBounds(face.native, glyphs, UInt32(count), &boxes)
        return (0..<count).map { g in
            let left = Double(boxes[g * 4]), bottom = Double(boxes[g * 4 + 1])
            let right = Double(boxes[g * 4 + 2]), top = Double(boxes[g * 4 + 3])
            guard right > left, top > bottom else { return AtomicGraphics.CGRect(x: 0, y: 0, width: 0, height: 0) }
            return AtomicGraphics.CGRect(x: left * scale, y: bottom * scale, width: (right - left) * scale, height: (top - bottom) * scale)
        }
    }

    /// The outline of a glyph, y up, without parts over each other, so that filling it either way gives the same.
    func outline(of glyph: CGGlyph) -> CGPath {
        GlyphOutlines.shared.outline(of: glyph, in: self)
    }
}

/// A face of DirectWrite, kept alive as long as a font or a run needs it.
final class Face: @unchecked Sendable {
    let native: OpaquePointer

    init(retaining native: OpaquePointer) {
        ACTFaceRetain(native)
        self.native = native
    }

    init(adopting native: OpaquePointer) { self.native = native }

    deinit { ACTFaceRelease(native) }

    func name(_ kind: Int32) -> String {
        let count = Int(ACTFaceGetName(native, kind, nil, 0))
        guard count > 0 else { return "" }
        var buffer = [UInt16](repeating: 0, count: count + 1)
        _ = ACTFaceGetName(native, kind, &buffer, UInt32(buffer.count))
        return String(decoding: buffer.prefix(count), as: UTF16.self)
    }
}

/// The fonts already made, by what they were asked for, as CoreText keeps them.
final class FontCache: @unchecked Sendable {
    static let shared = FontCache()
    private let lock = NSLock()
    private var fonts: [CTFont.Specification: CTFont] = [:]

    func font(for specification: CTFont.Specification) -> CTFont {
        lock.lock()
        if let found = fonts[specification] {
            lock.unlock()
            return found
        }
        lock.unlock()
        let made = CTFont.fontClass.init(specification: specification)
        lock.lock()
        if fonts.count > 512 { fonts.removeAll() }
        fonts[specification] = made
        lock.unlock()
        return made
    }

    func removeAll() {
        lock.lock()
        fonts.removeAll()
        lock.unlock()
    }
}

/// How the names of the Mac become families of Windows.
enum FontNames {
    static let monospaced = ["Cascadia Mono", "Consolas", "Courier New"]
    static let system = ["Segoe UI Variable Text", "Segoe UI"]

    /// The families of Windows for a family of the Mac, the first that is there being the one.
    static let equivalents: [String: [String]] = {
        var table: [String: [String]] = [:]
        for name in ["sfmono", ".sfnsmono", ".applesystemuifontmonospaced", "menlo", "monaco", "sfmonoregular"] {
            table[name] = monospaced
        }
        for name in [".applesystemuifont", ".sfns", ".sfnstext", "sfpro", "sfprotext", "systemfont", "helveticaneue",
                     "lucidagrande", ".helveticaneuedeskinterface", ".sfui", ".sfuitext"] {
            table[name] = system
        }
        for name in [".sfnsdisplay", "sfprodisplay", ".sfuidisplay"] { table[name] = ["Segoe UI Variable Display", "Segoe UI"] }
        table["helvetica"] = ["Arial"]
        table["times"] = ["Times New Roman"]
        table["timesroman"] = ["Times New Roman"]
        table["courier"] = ["Courier New"]
        table["applecoloremoji"] = ["Segoe UI Emoji"]
        table["pingfangsc"] = ["Microsoft YaHei UI", "Microsoft YaHei"]
        table["pingfangtc"] = ["Microsoft JhengHei UI", "Microsoft JhengHei"]
        table["hiraginosans"] = ["Yu Gothic UI", "Meiryo"]
        table["applesdgothicneo"] = ["Malgun Gothic"]
        return table
    }()

    /// The style that the end of a PostScript name says, as in `Menlo-BoldItalic`.
    static func style(_ suffix: String) -> (weight: Int?, isItalic: Bool) {
        let word = suffix.lowercased()
        let isItalic = word.contains("italic") || word.contains("oblique")
        let weights: [(String, Int)] = [("extralight", 200), ("ultralight", 200), ("thin", 100), ("semibold", 600),
                                        ("demibold", 600), ("extrabold", 800), ("ultrabold", 800), ("heavy", 800),
                                        ("black", 900), ("bold", 700), ("medium", 500), ("light", 300),
                                        ("regular", 400), ("roman", 400), ("book", 400)]
        return (weights.first { word.contains($0.0) }?.1, isItalic)
    }

    static func key(_ name: String) -> String { name.lowercased().replacingOccurrences(of: " ", with: "") }

    static func exists(_ family: String) -> Bool {
        var units = Array(family.utf16) + [0]
        guard let face = ACTFaceCreate(&units, 400, 0, 5) else { return false }
        ACTFaceRelease(face)
        return true
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var found: [String: String] = [:]

    /// The family of Windows for a name, and the style the name says.
    static func family(for name: String) -> (family: String, weight: Int?, isItalic: Bool) {
        var base = name
        var weight: Int?
        var isItalic = false
        if let dash = name.lastIndex(of: "-"), dash != name.startIndex {
            base = String(name[..<dash])
            (weight, isItalic) = style(String(name[name.index(after: dash)...]))
        }
        lock.lock()
        let known = found[name]
        lock.unlock()
        if let known { return (known, weight, isItalic) }
        let family: String
        if exists(name) {
            family = name
            (weight, isItalic) = (nil, false)
        } else if base != name, exists(base) {
            family = base
        } else if let candidates = equivalents[key(base)] ?? equivalents[key(name)], let first = candidates.first(where: exists) {
            family = first
        } else {
            family = exists("Arial") ? "Arial" : "Segoe UI"
        }
        lock.lock()
        found[name] = family
        lock.unlock()
        return (family, weight, isItalic)
    }

    static func resolve(_ specification: CTFont.Specification) -> (face: Face, family: String) {
        let named = family(for: specification.name)
        let weight = named.weight.map { max($0, specification.weight == 400 ? 0 : specification.weight) } ?? specification.weight
        let isItalic = named.isItalic || specification.isItalic
        var units = Array(named.family.utf16) + [0]
        if let made = ACTFaceCreate(&units, Int32(weight), isItalic ? 2 : 0, Int32(specification.stretch)) {
            return (Face(adopting: made), named.family)
        }
        for fallback in ["Arial", "Segoe UI"] {
            var units = Array(fallback.utf16) + [0]
            if let made = ACTFaceCreate(&units, Int32(weight), isItalic ? 2 : 0, 5) { return (Face(adopting: made), fallback) }
        }
        fatalError("AtomicCoreText: Windows has no fonts")
    }
}

/// What the tables of a font say that DirectWrite does not.
enum FontTables {
    static func tag(_ name: String) -> UInt32 { name.utf8.reduce(0) { $0 << 8 | UInt32($1) } }

    static func withTable<T>(_ name: String, of face: Face, _ body: (UnsafeBufferPointer<UInt8>) -> T?) -> T? {
        var data: UnsafePointer<UInt8>?
        var size: UInt32 = 0
        var context: UnsafeMutableRawPointer?
        guard ACTFaceGetTable(face.native, tag(name), &data, &size, &context), let data else { return nil }
        defer { ACTFaceReleaseTable(face.native, context) }
        return body(UnsafeBufferPointer(start: data, count: Int(size)))
    }

    static func int16(_ bytes: UnsafeBufferPointer<UInt8>, _ at: Int) -> Int? {
        guard at + 1 < bytes.count else { return nil }
        return Int(Int16(bitPattern: UInt16(bytes[at]) << 8 | UInt16(bytes[at + 1])))
    }

    static func uint16(_ bytes: UnsafeBufferPointer<UInt8>, _ at: Int) -> Int? {
        guard at + 1 < bytes.count else { return nil }
        return Int(UInt16(bytes[at]) << 8 | UInt16(bytes[at + 1]))
    }

    /// The ascent, descent and leading of one unit of size: from the typographic metrics when the font asks for them,
    /// or else from its horizontal header, as CoreText takes them; DirectWrite's own when the font has neither.
    static func lineMetrics(of face: Face, metrics: ACTFaceMetrics) -> (ascent: Double, descent: Double, leading: Double) {
        let units = Double(max(metrics.unitsPerEm, 1))
        let typographic: (Int, Int, Int)? = withTable("OS/2", of: face) { os2 in
            guard let version = uint16(os2, 0), version >= 4, let selection = uint16(os2, 62), selection & 0x80 != 0,
                  let ascender = int16(os2, 68), let descender = int16(os2, 70), let gap = int16(os2, 72) else { return nil }
            return (ascender, descender, gap)
        }
        let header: (Int, Int, Int)? = typographic ?? withTable("hhea", of: face) { hhea in
            guard let ascender = int16(hhea, 4), let descender = int16(hhea, 6), let gap = int16(hhea, 8), ascender != 0 else { return nil }
            return (ascender, descender, gap)
        }
        if let (ascender, descender, gap) = header {
            return (Double(ascender) / units, Double(-descender) / units, Double(max(gap, 0)) / units)
        }
        return (Double(metrics.ascent) / units, Double(metrics.descent) / units, Double(metrics.lineGap) / units)
    }
}

/// The outlines of glyphs already asked for.
final class GlyphOutlines: @unchecked Sendable {
    static let shared = GlyphOutlines()
    private struct Key: Hashable {
        let face: ObjectIdentifier
        let size: Double
        let glyph: CGGlyph
    }
    private let lock = NSLock()
    private var outlines: [Key: CGPath] = [:]

    func outline(of glyph: CGGlyph, in font: CTFont) -> CGPath {
        let key = Key(face: ObjectIdentifier(font.face), size: font.size, glyph: glyph)
        lock.lock()
        if let found = outlines[key] {
            lock.unlock()
            return found
        }
        lock.unlock()
        var pointCount: UInt32 = 0
        let verbCount = ACTFaceGetOutline(font.face.native, glyph, font.size, nil, 0, nil, 0, &pointCount)
        var verbs = [UInt8](repeating: 0, count: Int(verbCount))
        var points = [Double](repeating: 0, count: Int(pointCount) * 2)
        _ = ACTFaceGetOutline(font.face.native, glyph, font.size, &verbs, verbCount, &points, pointCount, &pointCount)
        let path = CGMutablePath()
        var p = 0
        func point() -> AtomicGraphics.CGPoint {
            defer { p += 2 }
            return AtomicGraphics.CGPoint(x: points[p], y: points[p + 1])
        }
        for verb in verbs {
            switch verb {
            case 0: path.move(to: point())
            case 1: path.addLine(to: point())
            case 2:
                let (a, b, c) = (point(), point(), point())
                path.addCurve(to: c, control1: a, control2: b)
            default: path.closeSubpath()
            }
        }
        // Filled each on its own, the outlines of glyphs of variable fonts overlap; without that it does not matter
        // which rule fills them.
        let outline: CGPath = path.elements.isEmpty ? path : path.normalized(using: .winding)
        lock.lock()
        if outlines.count > 20_000 { outlines.removeAll() }
        outlines[key] = outline
        lock.unlock()
        return outline
    }
}

// MARK: - Functions

public struct CTFontSymbolicTraits: OptionSet, Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }
    public static let traitItalic = CTFontSymbolicTraits(rawValue: 1 << 0)
    public static let traitBold = CTFontSymbolicTraits(rawValue: 1 << 1)
    public static let traitExpanded = CTFontSymbolicTraits(rawValue: 1 << 5)
    public static let traitCondensed = CTFontSymbolicTraits(rawValue: 1 << 6)
    public static let traitMonoSpace = CTFontSymbolicTraits(rawValue: 1 << 10)
    public static let traitVertical = CTFontSymbolicTraits(rawValue: 1 << 11)
    public static let traitUIOptimized = CTFontSymbolicTraits(rawValue: 1 << 12)
    public static let traitColorGlyphs = CTFontSymbolicTraits(rawValue: 1 << 13)
    public static let traitComposite = CTFontSymbolicTraits(rawValue: 1 << 14)
}

public enum CTFontOrientation: UInt32, Sendable {
    case `default` = 0, horizontal = 1, vertical = 2
}

public enum CTFontUIFontType: UInt32, Sendable {
    case none = 4294967295
    case user = 0, userFixedPitch = 1, system = 2, emphasizedSystem = 3, smallSystem = 4, smallEmphasizedSystem = 5
    case miniSystem = 6, miniEmphasizedSystem = 7, views = 8, application = 9, label = 10, menuTitle = 11, menuItem = 12
    case menuItemMark = 13, menuItemCmdKey = 14, windowTitle = 15, pushButton = 16, utilityWindowTitle = 17
    case alertHeader = 18, systemDetail = 19, emphasizedSystemDetail = 20, toolbar = 21, smallToolbar = 22
    case message = 23, palette = 24, toolTip = 25, controlContent = 26
}

/// A font by its name, of `size` points (12 when it is 0). The matrix is not taken into account.
public func CTFontCreateWithName(_ name: CFString, _ size: AtomicGraphics.CGFloat, _ matrix: UnsafePointer<CGAffineTransform>?) -> CTFont {
    CTFont.make(CTFont.Specification(name: name, size: size))
}

/// The font that the system uses for some part of its interface.
public func CTFontCreateUIFontForLanguage(_ uiType: CTFontUIFontType, _ size: AtomicGraphics.CGFloat, _ language: CFString?) -> CTFont? {
    switch uiType {
    case .userFixedPitch:
        return CTFont.make(CTFont.Specification(name: "SF Mono", size: size > 0 ? size : 10))
    case .emphasizedSystem, .smallEmphasizedSystem, .miniEmphasizedSystem, .alertHeader, .emphasizedSystemDetail:
        return CTFont.make(CTFont.Specification(name: ".AppleSystemUIFont", size: size > 0 ? size : 13, weight: 700))
    case .user:
        return CTFont.make(CTFont.Specification(name: "Helvetica", size: size > 0 ? size : 12))
    case .smallSystem, .label, .toolTip, .smallToolbar:
        return CTFont.make(CTFont.Specification(name: ".AppleSystemUIFont", size: size > 0 ? size : 11))
    case .miniSystem:
        return CTFont.make(CTFont.Specification(name: ".AppleSystemUIFont", size: size > 0 ? size : 9))
    default:
        return CTFont.make(CTFont.Specification(name: ".AppleSystemUIFont", size: size > 0 ? size : 13))
    }
}

/// The same font with some traits, such as bold or italic, set or cleared; of `size` points, or of its own with 0.
public func CTFontCreateCopyWithSymbolicTraits(_ font: CTFont, _ size: AtomicGraphics.CGFloat, _ matrix: UnsafePointer<CGAffineTransform>?,
                                               _ symTraitValue: CTFontSymbolicTraits, _ symTraitMask: CTFontSymbolicTraits) -> CTFont? {
    var specification = font.specification
    specification.name = font.familyName
    specification.weight = Int(font.metrics.weight)
    specification.isItalic = font.metrics.style != 0
    if size > 0 { specification.size = size }
    if symTraitMask.contains(.traitBold) { specification.weight = symTraitValue.contains(.traitBold) ? 700 : 400 }
    if symTraitMask.contains(.traitItalic) { specification.isItalic = symTraitValue.contains(.traitItalic) }
    return CTFont.make(specification)
}

public func CTFontGetSize(_ font: CTFont) -> AtomicGraphics.CGFloat { font.size }
public func CTFontGetAscent(_ font: CTFont) -> AtomicGraphics.CGFloat { font.lineMetrics.ascent * font.size }
public func CTFontGetDescent(_ font: CTFont) -> AtomicGraphics.CGFloat { font.lineMetrics.descent * font.size }
public func CTFontGetLeading(_ font: CTFont) -> AtomicGraphics.CGFloat { font.lineMetrics.leading * font.size }
public func CTFontGetUnitsPerEm(_ font: CTFont) -> UInt32 { UInt32(font.metrics.unitsPerEm) }
public func CTFontGetGlyphCount(_ font: CTFont) -> CFIndex { CFIndex(font.metrics.glyphCount) }
public func CTFontGetCapHeight(_ font: CTFont) -> AtomicGraphics.CGFloat { Double(font.metrics.capHeight) * font.scale }
public func CTFontGetXHeight(_ font: CTFont) -> AtomicGraphics.CGFloat { Double(font.metrics.xHeight) * font.scale }
public func CTFontGetUnderlinePosition(_ font: CTFont) -> AtomicGraphics.CGFloat { Double(font.metrics.underlinePosition) * font.scale }
public func CTFontGetUnderlineThickness(_ font: CTFont) -> AtomicGraphics.CGFloat { Double(font.metrics.underlineThickness) * font.scale }

public func CTFontGetSymbolicTraits(_ font: CTFont) -> CTFontSymbolicTraits {
    var traits: CTFontSymbolicTraits = []
    if font.metrics.style != 0 || font.metrics.isSimulatedOblique { traits.insert(.traitItalic) }
    if font.metrics.weight >= 600 || font.metrics.isSimulatedBold { traits.insert(.traitBold) }
    if font.metrics.stretch > 5 { traits.insert(.traitExpanded) }
    if font.metrics.stretch < 5 { traits.insert(.traitCondensed) }
    if font.metrics.isMonospaced { traits.insert(.traitMonoSpace) }
    if font.metrics.isColor { traits.insert(.traitColorGlyphs) }
    return traits
}

public func CTFontCopyFamilyName(_ font: CTFont) -> CFString { font.familyName }
public func CTFontCopyPostScriptName(_ font: CTFont) -> CFString {
    let name = font.face.name(1)
    return name.isEmpty ? font.familyName.replacingOccurrences(of: " ", with: "") : name
}
public func CTFontCopyFullName(_ font: CTFont) -> CFString {
    let name = font.face.name(2)
    return name.isEmpty ? font.familyName : name
}
public func CTFontCopyDisplayName(_ font: CTFont) -> CFString { CTFontCopyFullName(font) }

/// The glyph of each character; the second of a surrogate pair gets 0. False when some character has none.
public func CTFontGetGlyphsForCharacters(_ font: CTFont, _ characters: UnsafePointer<UniChar>,
                                         _ glyphs: UnsafeMutablePointer<CGGlyph>, _ count: CFIndex) -> Bool {
    var codePoints: [UInt32] = []
    var places: [Int] = []
    var i = 0
    while i < count {
        let unit = characters[i]
        if UTF16.isLeadSurrogate(unit), i + 1 < count, UTF16.isTrailSurrogate(characters[i + 1]) {
            codePoints.append(0x10000 + (UInt32(unit - 0xD800) << 10) + UInt32(characters[i + 1] - 0xDC00))
            places.append(i)
            glyphs[i + 1] = 0
            i += 2
        } else {
            codePoints.append(UInt32(unit))
            places.append(i)
            i += 1
        }
    }
    let found = font.glyphs(for: codePoints)
    for (k, place) in places.enumerated() { glyphs[place] = found[k] }
    return !found.contains(0)
}

/// The glyph with a name: one of the names of the font, `uniXXXX`, `uXXXX`, or a character.
public func CTFontGetGlyphWithName(_ font: CTFont, _ glyphName: CFString) -> CGGlyph {
    GlyphNames.glyph(named: glyphName, in: font)
}

/// How far each glyph moves the pen, and the sum of them. Vertical advances are taken as horizontal ones.
@discardableResult
public func CTFontGetAdvancesForGlyphs(_ font: CTFont, _ orientation: CTFontOrientation, _ glyphs: UnsafePointer<CGGlyph>,
                                       _ advances: UnsafeMutablePointer<AtomicGraphics.CGSize>?, _ count: CFIndex) -> Double {
    let found = font.advances(of: glyphs, count: count)
    if let advances { for i in 0..<count { advances[i] = AtomicGraphics.CGSize(width: found[i], height: 0) } }
    return found.reduce(0, +)
}

/// The box of the ink of each glyph from its origin, and the box of all of them.
@discardableResult
public func CTFontGetBoundingRectsForGlyphs(_ font: CTFont, _ orientation: CTFontOrientation, _ glyphs: UnsafePointer<CGGlyph>,
                                            _ boundingRects: UnsafeMutablePointer<AtomicGraphics.CGRect>?, _ count: CFIndex) -> AtomicGraphics.CGRect {
    let found = font.bounds(of: glyphs, count: count)
    if let boundingRects { for i in 0..<count { boundingRects[i] = found[i] } }
    return found.filter { $0.size.width > 0 }.reduce(nil as AtomicGraphics.CGRect?) { total, box in total.map { $0.union(box) } ?? box }
        ?? AtomicGraphics.CGRect(x: 0, y: 0, width: 0, height: 0)
}

/// The outline of a glyph, y up, moved by `matrix` if there is one.
public func CTFontCreatePathForGlyph(_ font: CTFont, _ glyph: CGGlyph, _ matrix: UnsafePointer<CGAffineTransform>?) -> CGPath? {
    let outline = font.outline(of: glyph)
    guard !outline.elements.isEmpty else { return nil }
    guard let matrix else { return outline }
    return TextDrawing.path(outline, transformedBy: matrix.pointee)
}

/// Paints glyphs at some places of the text space, with the fill color of the context (`CTFontDrawGlyphs`).
public func CTFontDrawGlyphs(_ font: CTFont, _ glyphs: UnsafePointer<CGGlyph>, _ positions: UnsafePointer<AtomicGraphics.CGPoint>,
                             _ count: Int, _ context: CGContext) {
    TextDrawing.draw(font: font, glyphs: UnsafeBufferPointer(start: glyphs, count: count),
                     positions: UnsafeBufferPointer(start: positions, count: count), color: context.fillColor, in: context)
}
#endif
