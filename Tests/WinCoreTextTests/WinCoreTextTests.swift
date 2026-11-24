import Testing
@testable import WinCoreText

@Suite("WinCoreTextTests")
struct WinCoreTextTests {
    @Test
    func testFontAndLineMetrics() {
        let font = CTFontCreate(name: "Arial", size: 16)
        #expect(font != nil)
    }
}
