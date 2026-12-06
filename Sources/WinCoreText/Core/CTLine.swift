import Foundation
import WinCoreGraphics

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

public struct CTLine: Sendable {
    public let text: String
    public let font: CTFont
    public let alignment: CTTextAlignment

    public init(text: String, font: CTFont = CTFont(), alignment: CTTextAlignment = .left) {
        self.text = text
        self.font = font
        self.alignment = alignment
    }

    public func typographicBounds() -> CGSize {
        #if canImport(WinSDK)
        let charWidthRatio = (font.name.contains("Variable") || font.name.contains("Segoe")) ? 0.52 : 0.55
        let width = Double(text.count) * (font.size * charWidthRatio)
        return CGSize(width: width, height: font.lineHeight)
        #else
        let charWidthRatio = 0.52
        let width = Double(text.count) * (font.size * charWidthRatio)
        return CGSize(width: width, height: font.lineHeight)
        #endif
    }

    public func draw(in context: CGContext, at point: CGPoint = .zero) {
        context.showTextAtPoint(x: point.x, y: point.y, text: text, fontName: font.name, fontSize: font.size)
    }
}
