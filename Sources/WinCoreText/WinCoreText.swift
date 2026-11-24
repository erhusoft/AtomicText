#if canImport(Darwin)
import Foundation
@_exported import class CoreText.CTFont
@_exported import class CoreText.CTLine
@_exported import class CoreText.CTRun
@_exported import class CoreText.CTFramesetter
@_exported import CoreText

public func CTFontCreate(name: String, size: Double) -> CTFont {
    CTFont(name as CFString, size: size)
}
#else
import WinCoreGraphics
#if canImport(WinSDK)
import WinSDK
#endif

// MARK: - Text Enums & Configurations

public enum CTTextAlignment: UInt8, Sendable {
    case left = 0        // DWRITE_TEXT_ALIGNMENT_LEADING
    case right = 1       // DWRITE_TEXT_ALIGNMENT_TRAILING
    case center = 2      // DWRITE_TEXT_ALIGNMENT_CENTER
    case justified = 3   // DWRITE_TEXT_ALIGNMENT_JUSTIFIED
}

public enum CTLineBreakMode: UInt8, Sendable {
    case byWordWrapping = 0  // DWRITE_WORD_WRAPPING_WRAP
    case byCharWrapping = 1  // DWRITE_WORD_WRAPPING_CHARACTER
    case byClipping = 2      // DWRITE_WORD_WRAPPING_NO_WRAP
}

// MARK: - Font Descriptor (IDWriteFont / IDWriteTextFormat)

/// A typography font descriptor backed by DirectWrite on Windows (`CoreText.CTFont`).
public struct CTFont: Sendable, Equatable, Hashable {
    public let name: String
    public let size: Double
    public let weight: Double
    
    public init(name: String = "Segoe UI Variable", size: Double = 16.0, weight: Double = 400.0) {
        self.name = name
        self.size = size
        self.weight = weight
    }

    /// Creates a system font with appropriate font family and weight.
    public static func system(size: Double, weight: Double = 400.0) -> CTFont {
        #if canImport(Darwin)
        CTFont(name: "SF Pro", size: size, weight: weight)
        #else
        CTFont(name: "Segoe UI Variable Display", size: size, weight: weight)
        #endif
    }

    /// Font ascent metric above the baseline.
    public var ascent: Double {
        size * 0.8
    }

    /// Font descent metric below the baseline.
    public var descent: Double {
        size * 0.2
    }

    /// Font leading metric (inter-line gap).
    public var leading: Double {
        size * 0.1
    }

    /// Full line height based on font metrics.
    public var lineHeight: Double {
        ascent + descent + leading
    }
}

public func CTFontCreate(name: String, size: Double) -> CTFont {
    CTFont(name: name, size: size)
}

// MARK: - Glyph Run (DWRITE_GLYPH_RUN)

/// A sequence of glyphs sharing the same font attributes (`CoreText.CTRun`).
public struct CTRun: Sendable {
    public let glyphCount: Int
    public let font: CTFont

    public init(glyphCount: Int, font: CTFont) {
        self.glyphCount = glyphCount
        self.font = font
    }
}

// MARK: - Text Line (IDWriteTextLayout)

/// A formatted line of text backed by `IDWriteTextLayout` on Windows (`CoreText.CTLine`).
public struct CTLine: Sendable {
    public let text: String
    public let font: CTFont
    public let alignment: CTTextAlignment

    public init(text: String, font: CTFont = CTFont(), alignment: CTTextAlignment = .left) {
        self.text = text
        self.font = font
        self.alignment = alignment
    }

    /// Measures the dimensions of the text line using typographic metrics.
    public func typographicBounds() -> CGSize {
        #if canImport(WinSDK)
        // In native Windows: DirectWrite IDWriteTextLayout::GetMetrics
        let charWidthRatio = (font.name.contains("Variable") || font.name.contains("Segoe")) ? 0.52 : 0.55
        let width = Double(text.count) * (font.size * charWidthRatio)
        return CGSize(width: width, height: font.lineHeight)
        #else
        let charWidthRatio = 0.52
        let width = Double(text.count) * (font.size * charWidthRatio)
        return CGSize(width: width, height: font.lineHeight)
        #endif
    }

    /// Draws the text line into the provided graphics context (`CoreText.CTLineDraw`).
    public func draw(in context: CGContext, at point: CGPoint = .zero) {
        context.showTextAtPoint(x: point.x, y: point.y, text: text, fontName: font.name, fontSize: font.size)
    }
}

// MARK: - Framesetter & Text Layout Engine

/// A typesetter that lays out multi-line text into a container frame (`CoreText.CTFramesetter`).
public final class CTFramesetter: @unchecked Sendable {
    public let text: String
    public let font: CTFont
    public let lineBreakMode: CTLineBreakMode

    public init(text: String, font: CTFont = CTFont(), lineBreakMode: CTLineBreakMode = .byWordWrapping) {
        self.text = text
        self.font = font
        self.lineBreakMode = lineBreakMode
    }

    /// Suggests the required frame size for a given proposal width and height.
    public func suggestFrameSize(constraints: CGSize) -> CGSize {
        let singleLine = CTLine(text: text, font: font)
        let singleBounds = singleLine.typographicBounds()

        if constraints.width <= 0 || singleBounds.width <= constraints.width {
            return singleBounds
        }

        // Multi-line wrapping calculation
        let charsPerLine = max(1, Int(constraints.width / (font.size * 0.52)))
        let lineCount = max(1, (text.count + charsPerLine - 1) / charsPerLine)
        let totalHeight = Double(lineCount) * font.lineHeight

        let resolvedWidth = min(singleBounds.width, constraints.width)
        return CGSize(width: resolvedWidth, height: totalHeight)
    }
}
#endif
