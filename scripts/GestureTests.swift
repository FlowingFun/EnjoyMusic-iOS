import XCTest

@MainActor final class GestureTests: XCTestCase {
    lazy var app = XCUIApplication()
    func launch(_ screen: String) {
        app.launchEnvironment["GALLERY_SCREEN"] = screen
        app.launch()
        print("checks:",screen)
    }
    func drag(_ x: CGFloat, _ y: CGFloat, _ dx: CGFloat, _ dy: CGFloat = 0) {
        let origin = app.coordinate(withNormalizedOffset: .zero)
        origin.withOffset(CGVector(dx:x,dy:y)).press(forDuration:0.06, thenDragTo:origin.withOffset(CGVector(dx:x+dx,dy:y+dy)), withVelocity:.slow, thenHoldForDuration:0.3)
    }
    func button(_ s:String) -> XCUIElement { app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@",s)).firstMatch }
    func checkPop(_ marker:XCUIElement) {
        guard marker.waitForExistence(timeout:12) else { XCTFail("missing marker"); return }
        let y = app.frame.height * 0.56
        drag(4,y,46)
        XCTAssertTrue(marker.isHittable,"cancel")
        drag(4,y,app.frame.width*0.8)
        XCTAssertTrue(marker.waitForNonExistence(timeout:5),"pop")
    }
    func testLogin(){
        launch("login")
        let cover = app.descendants(matching:.any).matching(NSPredicate(format:"label == %@", "专辑封面")).firstMatch
        XCTAssertTrue(cover.waitForExistence(timeout:10))
        let caption = cover.value as? String
        drag(125,245,74,69)
        XCTAssertEqual(cover.value as? String,caption)
        drag(265,245,-138,5)
        sleep(2)
        XCTAssertEqual(cover.value as? String, "林俊杰 · 光阴副本")
        button("服务器设置").tap()
        let close = button("关闭")
        XCTAssertTrue(close.waitForExistence(timeout:6))
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout:5))
    }

    func testAlbum(){
        launch("album")
        let info = button("查看简介")
        XCTAssertTrue(info.waitForExistence(timeout:40))
        let y = app.frame.height * 0.56
        drag(4,y,46)
        XCTAssertTrue(info.wait(for: \.isHittable, toEqual:true, timeout:6))
        info.tap()
        let close = button("关闭")
        XCTAssertTrue(close.waitForExistence(timeout:6))
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout:5))
        drag(4,y,app.frame.width*0.8)
        XCTAssertTrue(info.waitForNonExistence(timeout:5))
    }
    func testMini(){
        launch("library")
        let mini = button("风停以前，林夏")
        guard mini.waitForExistence(timeout:10) else { XCTFail("mini");return }
        let y = mini.frame.midY
        drag(34,y,135)
        XCTAssertFalse(button("收起播放页").exists,"cover swipe")
        guard mini.isHittable else { return }
        for name in ["收藏","播放"] {
            let key = app.buttons[name].firstMatch
            let f = key.frame
            drag(f.midX,f.midY,16)
            XCTAssertTrue(key.exists,name)
        }
        mini.tap()
        XCTAssertTrue(button("收起播放页").waitForExistence(timeout:6))
    }
}
