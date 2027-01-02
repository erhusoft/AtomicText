// The parts of CoreFoundation that the API of CoreText is written in. Windows has no CoreFoundation, so each is the
// Swift or Foundation type that stands for it on the Mac: a CFAttributedString is an NSAttributedString there (they are
// the same object), a CFString a String, a CFDictionary a dictionary and a CFArray an array. Code written for the Mac,
// such as `CTLineCreateWithAttributedString(string as CFAttributedString)` or `CTLineGetGlyphRuns(line) as? [CTRun]`,
// compiles here unchanged. These names shadow any that Foundation brings.
#if os(Windows)
import Foundation
@_exported import AtomicGraphics

public typealias CFIndex = Int
public typealias CFTypeRef = AnyObject
public typealias CFString = String
public typealias CFAttributedString = NSAttributedString
public typealias CFMutableAttributedString = NSMutableAttributedString
public typealias CFDictionary = [AnyHashable: Any]
public typealias CFArray = [Any]
public typealias UniChar = UInt16
/// The number of a glyph in its font (`CoreGraphics.CGGlyph`).
public typealias CGGlyph = UInt16

/// What a search gives when it finds nothing.
public let kCFNotFound: CFIndex = -1

/// Some characters of a string: where they start and how many they are.
public struct CFRange: Equatable, Hashable, Sendable {
    public var location: CFIndex
    public var length: CFIndex

    public init() { (location, length) = (0, 0) }
    public init(location: CFIndex, length: CFIndex) { (self.location, self.length) = (location, length) }
}

public func CFRangeMake(_ location: CFIndex, _ length: CFIndex) -> CFRange { CFRange(location: location, length: length) }
#endif
