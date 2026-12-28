import XCTest

@MainActor final class ScreenTests: XCTestCase {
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
        XCTAssertNotEqual(cover.value as? String,caption)
        button("服务器设置").tap()
        let close = button("关闭")
        XCTAssertTrue(close.waitForExistence(timeout:6))
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout:5))
    }
    func testTrackPanel(){
        launch("library")
        button("更多操作").tap()
        let close = button("关闭")
        XCTAssertTrue(close.waitForExistence(timeout:6))
        drag(150,close.frame.midY,0,45)
        XCTAssertTrue(close.isHittable)
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout:5))
        XCTAssertTrue(button("听歌统计").isHittable)
    }
    func testPlaylistDirectory(){
        launch("library")
        button("歌单").tap()
        button("新建歌单").tap()
        let close = button("关闭")
        XCTAssertTrue(close.waitForExistence(timeout:5))
        close.tap()
        checkPop(button("新建歌单"))
    }
    func testArtist(){ launch("artist");checkPop(button("查看简介")) }
    func testAlbum(){ launch("album");checkPop(button("查看简介")) }
    func testPlaylist(){ launch("playlist");checkPop(button("查看简介")) }
    func testNested(){
        launch("library")
        button("歌手").tap()
        button("林夏").tap()
        button("查看全部").tap()
        checkPop(app.navigationBars["全部歌曲"].firstMatch)
        checkPop(button("查看简介"))
        checkPop(app.navigationBars["收藏的歌手"].firstMatch)
        XCTAssertTrue(button("听歌统计").isHittable)
    }
    func testInvites(){
        launch("settings")
        button("邀请码管理").tap()
        checkPop(app.navigationBars["邀请码管理"].firstMatch)
    }
    func testLibrary(){
        launch("library")
        button("听歌统计").tap()
        checkPop(app.navigationBars["听歌统计"].firstMatch)
    }
    func testExplore(){
        launch("explore")
        let search = button("搜索，林夏")
        XCTAssertTrue(search.waitForExistence(timeout:10))
        let f = search.frame
        drag(f.midX,f.midY,60,2)
        XCTAssertTrue(search.isHittable)
    }
    func testHome(){
        launch("home")
        let first = button("风停以前，林夏")
        XCTAssertTrue(first.waitForExistence(timeout:10))
        drag(310,285,-260,3)
        XCTAssertTrue(button("山色，林夏").isHittable)
        drag(56,286,265,-2)
        XCTAssertTrue(first.isHittable)
        drag(160,292,2,142)
        XCTAssertFalse(button("查看简介").exists)
        XCTAssertFalse(button("收起播放页").exists)
    }
    func testSettings(){
        launch("settings")
        button("主题色").tap()
        let close = button("关闭")
        XCTAssertTrue(close.waitForExistence(timeout:10))
        drag(160,close.frame.midY,2,app.frame.height*0.43)
        XCTAssertTrue(close.waitForNonExistence(timeout:6))
        XCTAssertTrue(button("主题色").isHittable)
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
