import Testing
import WinCoreText

@Suite("WinCoreTextTests")
struct WinCoreTextTests {

    @Test
    func testFontCreation() {
        let font = CTFontCreate(name: "Arial", size: 16)
        #expect(font != nil)
    }
}
