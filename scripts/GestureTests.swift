import XCTest

@MainActor
final class GestureTests: XCTestCase {
    func testPulls() {
        for tab in ["home", "explore", "library"] {
            let app = XCUIApplication()
            app.launchEnvironment["GALLERY_SCREEN"] = tab
            app.launch()
            let mini = app.buttons["miniOpen"].firstMatch
            XCTAssertTrue(mini.waitForExistence(timeout: 70))
            func point(_ y: CGFloat) -> XCUICoordinate {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.61, dy: y))
            }
            sleep(2)
            point(0.31).press(forDuration: 0.12, thenDragTo: point(0.38),
                withVelocity: XCUIGestureVelocity(rawValue: 90), thenHoldForDuration: 0.55)
            sleep(1)
            point(0.31).press(forDuration: 0.12, thenDragTo: point(0.80),
                withVelocity: XCUIGestureVelocity(rawValue: 230), thenHoldForDuration: 0.55)
            sleep(3)
            XCTAssertTrue(mini.exists)
            app.terminate()
        }
    }
}
