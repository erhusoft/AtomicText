import Testing
import WinCoreText

@Suite("WinCoreTextTests")
struct WinCoreTextTests {

    @Test
    func testFontCreation() {
        let font = CTFontCreate(name: "Arial", size: 16)
        #expect(font != nil)
    }

    #if !canImport(Darwin) || STANDALONE
    @Test
    func testLineTypographicBoundsAndDraw() {
        let font = CTFont(name: "Segoe UI Variable", size: 14.0)
        let line = CTLine(text: "DirectWrite Line", font: font)
        let bounds = line.typographicBounds()
        #expect(bounds.width > 0)
        #expect(bounds.height > 0)

        let ctx = CGContext(bounds: CGRect(x: 0, y: 0, width: 300, height: 100))
        line.draw(in: ctx, at: CGPoint(x: 10, y: 10))
        #expect(ctx.drawingCommands.count == 1)
        if case .drawText(let t, _, _, let sz, _) = ctx.drawingCommands[0] {
            #expect(t == "DirectWrite Line")
            #expect(sz == 14.0)
        } else {
            Issue.record("Expected drawText in CGContext")
        }
    }

    @Test
    func testFramesetterMultitlineLayout() {
        let font = CTFont(name: "Segoe UI", size: 12.0)
        let text = "This is a longer text that will definitely wrap across multiple lines when constrained to a narrow width."
        let framesetter = CTFramesetter(text: text, font: font)
        
        let narrowBounds = framesetter.suggestFrameSize(constraints: CGSize(width: 80, height: 1000))
        let wideBounds = framesetter.suggestFrameSize(constraints: CGSize(width: 800, height: 1000))

        #expect(narrowBounds.height > wideBounds.height)
        #expect(narrowBounds.width <= 80)
        #expect(wideBounds.width <= 800)
    }
    #endif
}
