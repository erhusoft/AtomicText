// The names of glyphs, for CTFontGetGlyphWithName: those that the 'post' table of a font gives beyond the standard
// ones, `uniXXXX` and `uXXXX`, the common names of the characters of ASCII, and single characters.
#if os(Windows)
import AtomicGraphics
import Foundation

enum GlyphNames {
    /// The characters of ASCII that have a name of their own, by that name.
    static let ascii: [String: UInt32] = [
        "space": 0x20, "exclam": 0x21, "quotedbl": 0x22, "numbersign": 0x23, "dollar": 0x24, "percent": 0x25,
        "ampersand": 0x26, "quotesingle": 0x27, "parenleft": 0x28, "parenright": 0x29, "asterisk": 0x2A, "plus": 0x2B,
        "comma": 0x2C, "hyphen": 0x2D, "period": 0x2E, "slash": 0x2F, "zero": 0x30, "one": 0x31, "two": 0x32,
        "three": 0x33, "four": 0x34, "five": 0x35, "six": 0x36, "seven": 0x37, "eight": 0x38, "nine": 0x39,
        "colon": 0x3A, "semicolon": 0x3B, "less": 0x3C, "equal": 0x3D, "greater": 0x3E, "question": 0x3F, "at": 0x40,
        "bracketleft": 0x5B, "backslash": 0x5C, "bracketright": 0x5D, "asciicircum": 0x5E, "underscore": 0x5F,
        "grave": 0x60, "braceleft": 0x7B, "bar": 0x7C, "braceright": 0x7D, "asciitilde": 0x7E,
    ]

    private static let lock = NSLock()
    nonisolated(unsafe) private static var tables: [ObjectIdentifier: [String: CGGlyph]] = [:]

    static func glyph(named name: String, in font: CTFont) -> CGGlyph {
        if name == ".notdef" { return 0 }
        if let glyph = fromPost(name, in: font) { return glyph }
        var codePoint: UInt32?
        if let value = ascii[name] {
            codePoint = value
        } else if name.hasPrefix("uni"), name.count == 7, let value = UInt32(name.dropFirst(3), radix: 16) {
            codePoint = value
        } else if name.hasPrefix("u"), (5...7).contains(name.count), let value = UInt32(name.dropFirst(1), radix: 16) {
            codePoint = value
        } else if name.unicodeScalars.count == 1 {
            codePoint = name.unicodeScalars.first!.value
        }
        guard let codePoint else { return 0 }
        return font.glyphs(for: [codePoint])[0]
    }

    /// The names that a 'post' table of format 2 gives to glyphs, past the 258 standard ones.
    private static func fromPost(_ name: String, in font: CTFont) -> CGGlyph? {
        let key = ObjectIdentifier(font.face)
        lock.lock()
        let known = tables[key]
        lock.unlock()
        let table = known ?? read(font)
        if known == nil {
            lock.lock()
            tables[key] = table
            lock.unlock()
        }
        return table[name]
    }

    private static func read(_ font: CTFont) -> [String: CGGlyph] {
        FontTables.withTable("post", of: font.face) { post -> [String: CGGlyph]? in
            guard post.count > 34, post[0] == 0, post[1] == 2, post[2] == 0, post[3] == 0,
                  let count = FontTables.uint16(post, 32) else { return nil }
            var indices: [Int] = []
            var at = 34
            for _ in 0..<count {
                guard let index = FontTables.uint16(post, at) else { return nil }
                indices.append(index)
                at += 2
            }
            var names: [String] = []
            while at < post.count {
                let length = Int(post[at])
                guard at + 1 + length <= post.count else { break }
                names.append(String(decoding: post[(at + 1)..<(at + 1 + length)], as: UTF8.self))
                at += 1 + length
            }
            var table: [String: CGGlyph] = [:]
            for (glyph, index) in indices.enumerated() where index >= 258 && index - 258 < names.count {
                table[names[index - 258]] = CGGlyph(glyph)
            }
            return table
        } ?? [:]
    }
}
#endif
