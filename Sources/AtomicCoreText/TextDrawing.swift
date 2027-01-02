// How CoreText paints into a CGContext of AtomicGraphics: each glyph is its outline, filled in the color of its run.
// A glyph goes from text space to user space through the text matrix of the context, whose translation is the text
// position; the context then applies its own transform to what it records, as in Core Graphics.
#if os(Windows)
import AtomicGraphics
import Foundation

enum TextDrawing {
    static func path(_ path: CGPath, transformedBy transform: CGAffineTransform) -> CGPath {
        let moved = CGMutablePath()
        func map(_ point: AtomicGraphics.CGPoint) -> AtomicGraphics.CGPoint { point.applying(transform) }
        for element in path.elements {
            switch element {
            case let .moveToPoint(p): moved.move(to: map(p))
            case let .addLineToPoint(p): moved.addLine(to: map(p))
            case let .addQuadCurveToPoint(c, p): moved.addQuadCurve(to: map(p), control: map(c))
            case let .addCurveToPoint(a, b, p): moved.addCurve(to: map(p), control1: map(a), control2: map(b))
            case .closeSubpath: moved.closeSubpath()
            }
        }
        return moved
    }

    /// Paints glyphs of a font at places of text space, each glyph as its own filled outline.
    static func draw(font: CTFont, glyphs: UnsafeBufferPointer<CGGlyph>, positions: UnsafeBufferPointer<AtomicGraphics.CGPoint>,
                     color: CGColor, offset: AtomicGraphics.CGPoint = AtomicGraphics.CGPoint(x: 0, y: 0), in context: CGContext) {
        let toUser = context.textMatrix
        // As CoreText does, the context keeps the color of the last glyphs as its fill color.
        context.setFillColor(color)
        for (glyph, position) in zip(glyphs, positions) {
            let outline = font.outline(of: glyph)
            guard !outline.elements.isEmpty else { continue }
            let place = CGAffineTransform(translationX: position.x + offset.x, y: position.y + offset.y).concatenating(toUser)
            context.fillPath(path(outline, transformedBy: place))
        }
    }
}
#endif
