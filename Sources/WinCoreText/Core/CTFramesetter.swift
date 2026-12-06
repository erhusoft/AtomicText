import Foundation
import WinCoreGraphics

public final class CTFramesetter: @unchecked Sendable {
    public let text: String
    public let font: CTFont
    public let lineBreakMode: CTLineBreakMode

    public init(text: String, font: CTFont = CTFont(), lineBreakMode: CTLineBreakMode = .byWordWrapping) {
        self.text = text
        self.font = font
        self.lineBreakMode = lineBreakMode
    }

    public func suggestFrameSize(constraints: CGSize) -> CGSize {
        let singleLine = CTLine(text: text, font: font)
        let singleBounds = singleLine.typographicBounds()

        if constraints.width <= 0 || singleBounds.width <= constraints.width {
            return singleBounds
        }

        let charsPerLine = max(1, Int(constraints.width / (font.size * 0.52)))
        let lineCount = max(1, (text.count + charsPerLine - 1) / charsPerLine)
        let totalHeight = Double(lineCount) * font.lineHeight

        let resolvedWidth = min(singleBounds.width, constraints.width)
        return CGSize(width: resolvedWidth, height: totalHeight)
    }
}
