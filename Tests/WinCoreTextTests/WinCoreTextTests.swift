import Testing
import WinCoreText

@Suite("WinCoreTextTests")
struct WinCoreTextTests {

    @Test
    func testFontCreation() {
        let font = CTFontCreate(name: "Arial", size: 16)
        #expect(font != nil)
    }

    #if !canImport(Darwin)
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
    #endif
}
