import CoreGraphics
import XCTest

/// A sheet that opened as toolbar and backdrop only: when it counts as blank.
final class LayoutGlitchTests: XCTestCase {
    private let sheet = CGSize(width: 402, height: 780)

    func testBlankMeansNothingToShowInView() {
        XCTAssertTrue(LayoutGlitch.isBlank(nil, visible: sheet), "never laid out")
        XCTAssertTrue(LayoutGlitch.isBlank(CGRect(x: 0, y: 0, width: 0, height: 1_400), visible: sheet), "no width")
        XCTAssertTrue(LayoutGlitch.isBlank(CGRect(x: 0, y: 2_000, width: 402, height: 1_400), visible: sheet),
                      "laid out below everything the sheet shows")
        XCTAssertFalse(LayoutGlitch.isBlank(CGRect(x: 0, y: 0, width: 402, height: 1_400), visible: sheet))
        XCTAssertFalse(LayoutGlitch.isBlank(CGRect(x: 0, y: -600, width: 402, height: 1_400), visible: sheet),
                       "scrolled, still on screen")
        XCTAssertFalse(LayoutGlitch.isBlank(CGRect(x: 0, y: 0, width: 402, height: 900), visible: nil),
                       "a sized body with no known space is given the benefit of the doubt")
    }
}
