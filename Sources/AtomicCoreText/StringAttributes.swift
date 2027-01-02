// The attributes of a string that CoreText reads, under the same keys as on the Mac, and how their values are read
// without AtomicKit: a font is a CTFont (AtomicKit's NSFont is one, as on the Mac), and a color is a CGColor or anything
// that gives one (AtomicKit's NSColor).
#if os(Windows)
import AtomicGraphics
import Foundation

public let kCTFontAttributeName: CFString = "NSFont"
public let kCTForegroundColorAttributeName: CFString = "CTForegroundColor"
public let kCTForegroundColorFromContextAttributeName: CFString = "CTForegroundColorFromContext"
public let kCTKernAttributeName: CFString = "NSKern"
public let kCTLigatureAttributeName: CFString = "NSLigature"
public let kCTParagraphStyleAttributeName: CFString = "NSParagraphStyle"
public let kCTUnderlineStyleAttributeName: CFString = "NSUnderline"
public let kCTUnderlineColorAttributeName: CFString = "CTUnderlineColor"
public let kCTBaselineOffsetAttributeName: CFString = "CTBaselineOffset"

/// A color that CoreText can paint text with, besides a CGColor: AtomicKit's NSColor adopts it, as CoreText takes an
/// NSColor on the Mac.
public protocol CTColorProviding {
    var cgColor: CGColor { get }
}

extension CGColor: CTColorProviding {
    public var cgColor: CGColor { self }
}

enum TextAttributes {
    static let font = NSAttributedString.Key(kCTFontAttributeName)
    /// `.foregroundColor` of AppKit.
    static let color = NSAttributedString.Key("NSColor")
    static let coreTextColor = NSAttributedString.Key(kCTForegroundColorAttributeName)
    static let colorFromContext = NSAttributedString.Key(kCTForegroundColorFromContextAttributeName)
    static let kern = NSAttributedString.Key(kCTKernAttributeName)

    /// The font of some characters: Helvetica of 12 points, as CoreText takes, when they have none.
    static func font(in attributes: [NSAttributedString.Key: Any]) -> CTFont {
        (attributes[font] as? CTFont) ?? CTFont.standard
    }

    static func number(_ value: Any?) -> Double? {
        switch value {
        case let value as Double: return value
        case let value as Float: return Double(value)
        case let value as Int: return Double(value)
        case let value as NSNumber: return value.doubleValue
        default: return nil
        }
    }

    static func kern(in attributes: [NSAttributedString.Key: Any]) -> Double { number(attributes[kern]) ?? 0 }

    static func color(_ value: Any?) -> CGColor? {
        (value as? CTColorProviding)?.cgColor
    }

    /// The color that the glyphs of some characters are painted with: black when they say none, as in CoreText.
    static func foreground(in attributes: [NSAttributedString.Key: Any], context: CGContext) -> CGColor {
        let fromContext = attributes[colorFromContext]
        if (fromContext as? Bool) == true || (number(fromContext) ?? 0) != 0 { return context.fillColor }
        return color(attributes[coreTextColor]) ?? color(attributes[color]) ?? .black
    }

    /// The parts of a string with the same attributes, from `range`.
    static func spans(of string: NSAttributedString, in range: Range<Int>) -> [(range: Range<Int>, attributes: [NSAttributedString.Key: Any])] {
        var spans: [(range: Range<Int>, attributes: [NSAttributedString.Key: Any])] = []
        var location = range.lowerBound
        let whole = NSRange(location: range.lowerBound, length: range.count)
        while location < range.upperBound {
            var found = NSRange()
            let attributes = string.attributes(at: location, longestEffectiveRange: &found, in: whole)
            let end = max(location + 1, min(found.location + found.length, range.upperBound))
            spans.append((location..<end, attributes))
            location = end
        }
        return spans
    }
}
#endif
