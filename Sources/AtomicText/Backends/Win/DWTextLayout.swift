#if os(Windows)
import CDirectWrite

/// A font as DirectWrite looks for it: what a CTFont is on the Mac.
public struct DWTextFont: Hashable, Sendable {
    public var family: String
    public var size: Double
    /// From 100 to 900.
    public var weight: Double
    public var isItalic = false
    /// From 1, the narrowest, to 9: 5 is the normal one.
    public var stretch = 5
    public var kerning = 0.0
    public var hasEvenDigits = false
    public var hasLowercaseSmallCaps = false
    public var hasUppercaseSmallCaps = false
    public var isUnderlined = false
    public var isStruck = false

    public init(family: String, size: Double, weight: Double = 400) {
        self.family = family
        self.size = size
        self.weight = weight
    }

    fileprivate func with<T>(_ body: (inout DWFont) -> T) -> T {
        family.withUTF16 { name in
            var font = DWFont()
            font.family = name
            (font.size, font.weight, font.isItalic, font.stretch, font.kerning) = (size, weight, isItalic, Int32(stretch), kerning)
            (font.hasEvenDigits, font.hasLowercaseSmallCaps, font.hasUppercaseSmallCaps) = (hasEvenDigits, hasLowercaseSmallCaps, hasUppercaseSmallCaps)
            (font.isUnderlined, font.isStruck) = (isUnderlined, isStruck)
            return body(&font)
        }
    }

    /// How far the letters go, for a font of this size.
    public var metrics: (ascent: Double, descent: Double, lineGap: Double, capHeight: Double, xHeight: Double) {
        let found = with { DWGetFontMetrics(&$0) }
        return (found.ascent * size, found.descent * size, found.lineGap * size, found.capHeight * size, found.xHeight * size)
    }

    public static func isInstalled(_ family: String) -> Bool { family.withUTF16 { DWHasFamily($0) } }
}

/// A text set in lines: what a CTFrame is on the Mac.
public final class DWTextLayout: @unchecked Sendable {
    public enum Alignment: Int32, Sendable { case leading, trailing, center }
    public struct Line: Sendable {
        public var location: Int
        public var length: Int
        /// How many characters at its end are spaces, with those of the break.
        public var trailing: Int
        public var isTrimmed: Bool
    }
    public struct Area: Sendable {
        public var x, y, width, height: Double
        public var location, length: Int
        public var isRightToLeft: Bool
    }

    /// The IDWriteTextLayout.
    public let native: UnsafeMutableRawPointer
    public let length: Int

    /// Without a width there is a line for each paragraph.
    public init?(_ text: String, font: DWTextFont, width: Double? = nil, alignment: Alignment = .leading) {
        let units = Array(text.utf16)
        let made = font.with { font in
            units.withUnsafeBufferPointer { units in
                var none: UInt16 = 0
                return DWLayoutCreate(units.baseAddress ?? withUnsafePointer(to: &none) { $0 }, UInt32(units.count), &font, width ?? .infinity, 1e6, alignment.rawValue)
            }
        }
        guard let made else { return nil }
        native = made
        length = units.count
    }

    deinit { DWLayoutRelease(native) }

    public func set(_ font: DWTextFont, from location: Int, length: Int) {
        font.with { DWLayoutSetFont(native, &$0, UInt32(location), UInt32(length)) }
    }
    public func setLocale(_ locale: String, from location: Int, length: Int) {
        guard length > 0, !locale.isEmpty else { return }
        let units = Array(locale.utf16) + [0]
        units.withUnsafeBufferPointer { DWLayoutSetLocale(native, $0.baseAddress, UInt32(location), UInt32(length)) }
    }
    /// Keeps room for something in place of the character at `location`.
    public func setObject(at location: Int, width: Double, height: Double, baseline: Double) {
        DWLayoutSetObject(native, UInt32(location), width, height, baseline)
    }
    public func setLines(pitch: Double, baseline: Double) { DWLayoutSetLines(native, pitch, baseline) }
    /// Shows only what has room in `height`, and an ellipsis after it.
    public func truncate(width: Double, height: Double) {
        DWLayoutSetWidth(native, width)
        DWLayoutSetHeight(native, height)
        DWLayoutSetEllipsis(native)
    }
    /// The width of the box that the lines are aligned in.
    public func setWidth(_ width: Double) { DWLayoutSetWidth(native, width) }

    public var size: (width: Double, height: Double, lines: Int) {
        var width = 0.0, height = 0.0, lines: UInt32 = 0
        DWLayoutGetSize(native, &width, &height, &lines)
        return (width, height, Int(lines))
    }

    public var lines: [Line] {
        var found = [DWLine](repeating: DWLine(), count: Int(DWLayoutGetLines(native, nil, 0)))
        _ = DWLayoutGetLines(native, &found, UInt32(found.count))
        var location = 0
        return found.map { line in
            defer { location += Int(line.length) }
            return Line(location: location, length: Int(line.length), trailing: Int(line.trailing), isTrimmed: line.isTrimmed)
        }
    }

    /// The areas that some characters take, line by line.
    public func areas(from location: Int, length: Int) -> [Area] {
        guard length > 0 else { return [] }
        let count = DWLayoutGetAreas(native, UInt32(location), UInt32(length), nil, 0)
        var found = [DWArea](repeating: DWArea(), count: Int(count))
        _ = DWLayoutGetAreas(native, UInt32(location), UInt32(length), &found, count)
        return found.map {
            Area(x: $0.x, y: $0.y, width: $0.width, height: $0.height, location: Int($0.location), length: Int($0.length), isRightToLeft: $0.isRightToLeft)
        }
    }

    /// How far what is drawn goes past the box, at each side.
    public var overhang: (left: Double, top: Double, right: Double, bottom: Double) {
        var sides = [0.0, 0, 0, 0]
        DWLayoutGetOverhang(native, &sides)
        return (sides[0], sides[1], sides[2], sides[3])
    }
}

private extension String {
    /// The characters of the text, with a zero at the end.
    func withUTF16<T>(_ body: (UnsafePointer<UInt16>) -> T) -> T {
        var units = Array(utf16)
        units.append(0)
        return units.withUnsafeBufferPointer { body($0.baseAddress!) }
    }
}
#endif
