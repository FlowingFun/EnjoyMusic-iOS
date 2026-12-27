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

    func testArtworkHeldCancelTapAndDismiss() {
        let app = launch("immersive")
        let poster = app.buttons["展开完整歌词"].firstMatch
        let mini = app.buttons["miniOpen"].firstMatch
        let header = app.buttons["返回大封面"].firstMatch
        func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
            app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
        }
        func swipe(_ endX: CGFloat) {
            point(0.02, 0.32).press(forDuration: 0.25, thenDragTo: point(endX, 0.32),
                withVelocity: XCUIGestureVelocity(rawValue: 150), thenHoldForDuration: 3.0)
        }
        func snapshot(_ name: String) {
            let item = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            item.name = name
            item.lifetime = .keepAlways
            add(item)
        }
        XCTAssertTrue(poster.waitForExistence(timeout: 60))
        sleep(3)
        let start = poster.frame
        snapshot("rest")
        swipe(0.18)
        XCTAssertTrue(poster.waitForExistence(timeout: 15))
        XCTAssertEqual(poster.frame.minY, start.minY, accuracy: 2)
        XCTAssertEqual(poster.frame.width, start.width, accuracy: 1)
        XCTAssertFalse(header.exists)
        snapshot("cancelled")
        point(0.56, 0.32).tap()
        XCTAssertTrue(header.waitForExistence(timeout: 15))
        header.tap()
        XCTAssertTrue(poster.waitForExistence(timeout: 15))
        swipe(0.36)
        XCTAssertTrue(mini.waitForExistence(timeout: 24))
        XCTAssertTrue(app.buttons["个人设置"].firstMatch.waitForExistence(timeout: 16))
        XCTAssertFalse(header.exists)
        mini.tap()
        XCTAssertTrue(poster.waitForExistence(timeout: 16))
        point(0.5, 0.25).press(forDuration: 0.2, thenDragTo: point(0.5, 0.39),
                            withVelocity: XCUIGestureVelocity(rawValue: 180), thenHoldForDuration: 3.0)
        XCTAssertTrue(poster.waitForExistence(timeout: 15))
        XCTAssertFalse(header.exists)
        XCTAssertEqual(poster.frame.minY, start.minY, accuracy: 2)
    }

    func testHomeScrollRestoresBothAxesAfterPlayer() {
        let app = launch("home-scroll")
        let mini = app.buttons["miniOpen"].firstMatch
        let first = app.buttons["初夏，林夏"].firstMatch
        let second = app.buttons["山色，林夏"].firstMatch
        let playlists = app.staticTexts["推荐歌单"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 60))
        sleep(4)
        func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
            app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
        }
        drag(app, from: point(0.84, 0.36), x: 0.12, y: 0.36)
        XCTAssertTrue(second.waitForExistence(timeout: 20))
        XCTAssertTrue(second.isHittable)
        drag(app, from: point(0.54, 0.72), x: 0.54, y: 0.13)
        if !playlists.isHittable { drag(app, from: point(0.51, 0.68), x: 0.51, y: 0.36) }
        XCTAssertTrue(playlists.isHittable)
        let top = playlists.frame.minY
        mini.tap()
        XCTAssertTrue(app.buttons["收起播放页"].firstMatch.waitForExistence(timeout: 20))
        drag(app, from: point(0.018, 0.3), x: 0.65, y: 0.3)
        XCTAssertTrue(mini.waitForExistence(timeout: 20))
        XCTAssertTrue(playlists.isHittable)
        XCTAssertEqual(playlists.frame.minY, top, accuracy: 3)
        drag(app, from: point(0.54, 0.14), x: 0.54, y: 0.76)
        if !second.isHittable { drag(app, from: point(0.54, 0.2), x: 0.54, y: 0.68) }
        XCTAssertTrue(second.isHittable)
        drag(app, from: point(0.13, 0.36), x: 0.86, y: 0.36)
        XCTAssertTrue(first.isHittable)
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
