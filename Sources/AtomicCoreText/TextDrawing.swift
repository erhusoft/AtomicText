// How CoreText paints into a CGContext of AtomicGraphics: each glyph is its outline, filled in the color of its run.
// A glyph goes from text space to the context through the text matrix, whose translation is the text position, and then
// through the transform of the context, as in Core Graphics.
#if os(Windows)
import AtomicGraphics
import Foundation

extension CGContext {
    /// How text space is put in the space of the context (`CoreGraphics.CGContext.textMatrix`). As in Core Graphics it
    /// is not part of the saved state, and its translation is the text position.
    public var textMatrix: CGAffineTransform {
        get { TextStates.shared.matrix(of: self) }
        set { TextStates.shared.set(newValue, for: self) }
    }

    /// Where the next text is drawn (`CoreGraphics.CGContext.textPosition`).
    public var textPosition: AtomicGraphics.CGPoint {
        get {
            let matrix = textMatrix
            return AtomicGraphics.CGPoint(x: matrix.tx, y: matrix.ty)
        }
        set {
            var matrix = textMatrix
            (matrix.tx, matrix.ty) = (newValue.x, newValue.y)
            textMatrix = matrix
        }
    }
}

/// The text matrix of each context, which AtomicGraphics does not keep.
final class TextStates: @unchecked Sendable {
    static let shared = TextStates()
    private struct Entry {
        weak var context: CGContext?
        var matrix: CGAffineTransform
    }
    private let lock = NSLock()
    private var entries: [ObjectIdentifier: Entry] = [:]

    func matrix(of context: CGContext) -> CGAffineTransform {
        lock.lock()
        defer { lock.unlock() }
        guard let entry = entries[ObjectIdentifier(context)], entry.context === context else { return .identity }
        return entry.matrix
    }

    func set(_ matrix: CGAffineTransform, for context: CGContext) {
        lock.lock()
        defer { lock.unlock() }
        if entries.count > 64 { entries = entries.filter { $0.value.context != nil } }
        entries[ObjectIdentifier(context)] = Entry(context: context, matrix: matrix)
    }
}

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
        let toContext = context.textMatrix.concatenating(context.transform)
        // As CoreText does, the context keeps the color of the last glyphs as its fill color.
        context.setFillColor(color)
        for (glyph, position) in zip(glyphs, positions) {
            let outline = font.outline(of: glyph)
            guard !outline.elements.isEmpty else { continue }
            let place = CGAffineTransform(translationX: position.x + offset.x, y: position.y + offset.y).concatenating(toContext)
            context.fillPath(path(outline, transformedBy: place))
        }
    }
}
#endif
