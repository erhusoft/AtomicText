import Testing
import CoreGraphics
@testable import CoreText

@Suite("CoreTextTests")
struct CoreTextTests {
    @Test
    func testFontAndLineMetrics() {
        let font = CTFontCreate(name: "Arial", size: 16)
        #expect(font != nil)
    }
}
