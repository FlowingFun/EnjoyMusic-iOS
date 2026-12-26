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

    private func drag(_ app: XCUIApplication, x: CGFloat, y: CGFloat, toX: CGFloat, toY: CGFloat) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: toX, dy: toY))
        start.press(forDuration: 0.08, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0.12)
    }

    func testAlbumPop() {
        let app = launch("home-purple")
        let cover = app.buttons["查看专辑，风停以前"].firstMatch
        XCTAssertTrue(cover.waitForExistence(timeout: 50))
        cover.tap()
        XCTAssertTrue(app.buttons["查看简介"].firstMatch.waitForExistence(timeout: 30))
        drag(app, x: 0.005, y: 0.36, toX: 0.8, toY: 0.36)
        XCTAssertTrue(cover.waitForExistence(timeout: 18))
        XCTAssertFalse(app.buttons["查看简介"].firstMatch.exists)
    }

    func testPlayerEdgeAndReopen() {
        let app = launch("classic")
        let close = app.buttons["收起播放页"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 50))
        drag(app, x: 0.015, y: 0.34, toX: 0.82, toY: 0.35)
        XCTAssertTrue(app.buttons["个人设置"].firstMatch.waitForExistence(timeout: 16))
        XCTAssertFalse(close.exists)
        app.buttons["miniOpen"].firstMatch.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 16))
        drag(app, x: 0.5, y: 0.18, toX: 0.5, toY: 0.71)
        XCTAssertTrue(app.buttons["个人设置"].firstMatch.waitForExistence(timeout: 16))
        XCTAssertFalse(close.exists)
    }

    func testQueueLyricsAndBack() {
        let app = launch("immersive")
        let queue = app.buttons["播放队列"].firstMatch
        XCTAssertTrue(queue.waitForExistence(timeout: 50))
        queue.tap()
        let close = app.buttons["关闭"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 16))
        close.tap()
        let lyrics = app.buttons["歌词"].firstMatch
        XCTAssertTrue(lyrics.waitForExistence(timeout: 16))
        lyrics.tap()
        let back = app.buttons["返回大封面"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 16))
        back.tap()
        XCTAssertTrue(app.buttons["收起播放页"].firstMatch.waitForExistence(timeout: 16))
    }
}
