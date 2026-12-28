import XCTest

final class PlayerTouchTests: XCTestCase {
    @MainActor func testTouches() {
        let app = XCUIApplication()
        app.launchEnvironment["GALLERY_SCREEN"] = "immersive"
        app.launch()
        let close = app.buttons["收起播放页"].firstMatch
        guard close.waitForExistence(timeout: 40) else { XCTFail("missing player"); return }
        let origin = app.coordinate(withNormalizedOffset: .zero)
        func drag(_ x: CGFloat, _ y: CGFloat, _ dx: CGFloat) {
            origin.withOffset(CGVector(dx:x,dy:y)).press(forDuration:0.08, thenDragTo:origin.withOffset(CGVector(dx:x+dx,dy:y)), withVelocity:.slow, thenHoldForDuration:0.3)
        }
        let more = app.buttons["播放页更多操作"].firstMatch
        let y = app.buttons["林夏"].firstMatch.frame.midY
        drag(29,y,48)
        XCTAssertTrue(more.isHittable)
        for text in ["林夏","往夏天去","收藏歌曲","播放页更多操作","播放模式","上一首","暂停","下一首","播放队列","歌词","标准品质","播放进度"] {
            let item = app.descendants(matching:.any).matching(NSPredicate(format:"label BEGINSWITH %@",text)).firstMatch
            guard item.exists else { XCTFail("missing " + text); continue }
            let label = item.label
            let frame = item.frame
            print("gesture:", text, frame)
            if text == "播放进度" {
                drag(frame.minX+6, frame.midY, app.frame.width*0.55)
            } else {
                drag(frame.midX,frame.midY,frame.midX > app.frame.midX ? -18 : 18)
            }
            XCTAssertEqual(item.label,label,text)
            XCTAssertTrue(more.isHittable,text)
            XCTAssertTrue(app.staticTexts["风停以前"].firstMatch.exists,text)
        }
        app.buttons["歌词"].firstMatch.tap()
        let small = app.buttons["返回大封面"].firstMatch
        XCTAssertTrue(small.waitForExistence(timeout:4))
        drag(8,app.frame.midY,48)
        XCTAssertTrue(small.isHittable)
        small.tap()
        XCTAssertTrue(more.waitForExistence(timeout:5))
        drag(30,app.buttons["林夏"].firstMatch.frame.midY,185)
        XCTAssertTrue(close.waitForNonExistence(timeout:5))
        XCTAssertFalse(app.staticTexts["热门歌曲"].firstMatch.exists)
    }
}
