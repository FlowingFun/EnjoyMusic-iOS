import XCTest

@MainActor
final class GestureTests: XCTestCase {
    private func launch(_ screen: String) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["GALLERY_SCREEN"] = screen
        app.launch()
        return app
    }

    private func drag(_ app: XCUIApplication, from: XCUICoordinate, x: CGFloat, y: CGFloat) {
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
        from.press(forDuration: 0.10, thenDragTo: end, withVelocity: XCUIGestureVelocity(rawValue: 240), thenHoldForDuration: 0.45)
    }

    func testArtistEdgeCancelDismissAndTap() {
        let app = launch("immersive")
        let artist = app.buttons["artistLink"].firstMatch
        let mini = app.buttons["miniOpen"].firstMatch
        XCTAssertTrue(artist.waitForExistence(timeout: 60))
        sleep(8)
        let original = artist.frame
        let y = original.midY / app.frame.height
        let start = artist.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5))
        XCTAssertLessThan(start.screenPoint.x, 44)
        drag(app, from: start, x: 0.19, y: y)
        XCTAssertTrue(artist.waitForExistence(timeout: 10))
        XCTAssertEqual(artist.frame.minY, original.minY, accuracy: 2)
        XCTAssertFalse(app.buttons["查看简介"].firstMatch.exists)
        drag(app, from: start, x: 0.75, y: y)
        XCTAssertTrue(mini.waitForExistence(timeout: 24))
        XCTAssertTrue(app.buttons["个人设置"].firstMatch.waitForExistence(timeout: 16))
        XCTAssertFalse(app.buttons["查看简介"].firstMatch.exists)
        mini.tap()
        XCTAssertTrue(artist.waitForExistence(timeout: 16))
        artist.tap()
        XCTAssertTrue(app.buttons["查看简介"].firstMatch.waitForExistence(timeout: 35))
    }

    func testClassicEdgeReopenAndPullDown() {
        let app = launch("classic")
        let close = app.buttons["收起播放页"].firstMatch
        let mini = app.buttons["miniOpen"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 50))
        drag(app, from: app.coordinate(withNormalizedOffset: CGVector(dx: 0.015, dy: 0.34)), x: 0.82, y: 0.35)
        XCTAssertTrue(mini.waitForExistence(timeout: 16))
        XCTAssertFalse(close.exists)
        mini.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 16))
        drag(app, from: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.18)), x: 0.5, y: 0.71)
        XCTAssertTrue(mini.waitForExistence(timeout: 16))
        XCTAssertFalse(close.exists)
    }

    func testLyricsAndButtonDismiss() {
        let app = launch("lyrics")
        let back = app.buttons["返回大封面"].firstMatch
        let mini = app.buttons["miniOpen"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 50))
        drag(app, from: app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.33)), x: 0.75, y: 0.34)
        XCTAssertTrue(mini.waitForExistence(timeout: 16))
        XCTAssertFalse(back.exists)
        mini.tap()
        XCTAssertTrue(back.waitForExistence(timeout: 16))
        back.tap()
        let close = app.buttons["收起播放页"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 16))
        close.tap()
        XCTAssertTrue(mini.waitForExistence(timeout: 16))
    }
}
