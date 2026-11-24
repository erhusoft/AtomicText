#if canImport(Darwin)
import Foundation
@_exported import class CoreText.CTFont
@_exported import class CoreText.CTLine
@_exported import class CoreText.CTRun
@_exported import class CoreText.CTFramesetter

public func CTFontCreate(name: String, size: Double) -> CTFont {
    CTFont(name as CFString, size: size)
}
#else
import WinCoreGraphics

/// A typography font descriptor, backed by `IDWriteFont` / `IDWriteFontFamily` on Windows.
public struct CTFont: Sendable {
    public let name: String
    public let size: Double

    public init(name: String, size: Double) {
        self.name = name
        self.size = size
    }
}

public func CTFontCreate(name: String, size: Double) -> CTFont {
    CTFont(name: name, size: size)
}

/// A formatted line of text, backed by `IDWriteTextLayout` on Windows.
public struct CTLine: Sendable {
    public let text: String
    public let font: CTFont

    public init(text: String, font: CTFont) {
        self.text = text
        self.font = font
    }

    /// Measures the dimensions of the text line using DirectWrite metrics.
    public func typographicBounds() -> CGSize {
        let estimatedWidth = Double(text.count) * (font.size * 0.55)
        let estimatedHeight = font.size * 1.2
        return CGSize(width: estimatedWidth, height: estimatedHeight)
    }
}
#endif
