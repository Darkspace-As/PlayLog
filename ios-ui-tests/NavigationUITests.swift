import XCTest
import CoreGraphics

#if targetEnvironment(simulator)
/// Runs only in the iPhone simulator. No web login or signed device is required.
final class NavigationUITests: XCTestCase {
    private let rootTabs = ["今天","发现","游戏库","足迹","我的"]

    @MainActor private func launch() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        return app
    }

    @MainActor private func tap(_ app:XCUIApplication,_ id:String) {
        let target = app.descendants(matching:.any).matching(identifier:id).firstMatch
        if !target.waitForExistence(timeout:5) { app.swipeUp() }
        XCTAssertTrue(target.waitForExistence(timeout:8),"Missing \(id)")
        if !target.isHittable { app.swipeUp() }
        let ready = NSPredicate(format:"exists == true AND hittable == true")
        let check = XCTNSPredicateExpectation(predicate:ready,object:target)
        XCTAssertEqual(XCTWaiter.wait(for:[check],timeout:6),.completed,"Not hittable: \(id)")
        target.tap()
    }

    @MainActor private func expectPage(_ app:XCUIApplication,_ title:String) {
        XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout:10),"Missing \(title)")
        // The system can keep a tab bar container in the accessibility tree
        // even when its tab controls are hidden by a pushed page.
        let tabs = rootTabs.map { app.tabBars.buttons[$0] }
        let hidden = NSPredicate { _,_ in !tabs.contains { $0.exists && $0.isHittable } }
        let check = XCTNSPredicateExpectation(predicate:hidden,object:nil)
        XCTAssertEqual(XCTWaiter.wait(for:[check],timeout:5),.completed,"Unexpected bottom bar on \(title)")
    }

    @MainActor private func expectRoot(_ app:XCUIApplication,_ title:String) {
        XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout:15),"Missing root page \(title)")
        let tab = app.tabBars.buttons[title]
        let ready = NSPredicate(format:"exists == true AND hittable == true")
        let check = XCTNSPredicateExpectation(predicate:ready,object:tab)
        XCTAssertEqual(XCTWaiter.wait(for:[check],timeout:8),.completed,"Missing root tab \(title)")
    }

    @MainActor private func back(_ app: XCUIApplication) {
        let button = app.navigationBars.buttons.element(boundBy:0)
        XCTAssertTrue(button.waitForExistence(timeout:5))
        button.tap()
    }

    @MainActor private func evidence(_ app:XCUIApplication,_ name:String) {
        let attachment=XCTAttachment(screenshot:app.screenshot())
        attachment.name=name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor func testV47VisualRootEvidence() {
        let app=launch()
        for title in rootTabs {
            let tab=app.tabBars.buttons[title]
            XCTAssertTrue(tab.waitForExistence(timeout:15))
            tab.tap()
            expectRoot(app,title)
            evidence(app,"V47-root-"+title)
        }
        tap(app,"profile.accounts")
        expectPage(app,"游戏账号")
        evidence(app,"V47-accounts-depth2")
        back(app)
        expectRoot(app,"我的")
    }

    @MainActor func testV47SixLayoutEvidence() {
        for value in ["journal","arena","focus","stream","cinema","studio"] {
            let app=XCUIApplication()
            app.launchArguments=["-appearanceLayout",value,"-appearanceMode","light","-appearancePalette","sea","-playlogTabMinimize","NO"]
            app.launch()
            expectRoot(app,"今天")
            evidence(app,"V47-layout-"+value)
            app.terminate()
        }
    }

    @MainActor func testV47EightPaletteEvidence() {
        for value in ["sea","blue","violet","amber","graphite","sky","jade","rose"] {
            let app=XCUIApplication()
            app.launchArguments=["-appearancePalette",value,"-appearanceMode","dark","-appearanceLayout","arena","-playlogTabMinimize","NO"]
            app.launch()
            expectRoot(app,"今天")
            evidence(app,"V47-palette-"+value)
            app.terminate()
        }
    }

    @MainActor func testRootTabsAndHelpHierarchy() {
        let app=launch()
        for title in rootTabs {
            let tab=app.tabBars.buttons[title]
            XCTAssertTrue(tab.waitForExistence(timeout:15))
            tab.tap()
            expectRoot(app,title)
        }
        tap(app,"profile.settings")
        expectPage(app,"设置")
        tap(app,"settings.help")
        expectPage(app,"帮助与常见问题")
        back(app)
        expectPage(app,"设置")
        back(app)
        expectRoot(app,"我的")
    }

    @MainActor func testLibraryToolbarAndReturn() {
        let app = launch()
        let library = app.tabBars.buttons["游戏库"]
        XCTAssertTrue(library.waitForExistence(timeout:15))
        library.tap()
        for (id,title) in [("library.versions","版本管理"),("library.shelves","收藏夹"),("library.versions","版本管理")] {
            tap(app,id)
            expectPage(app,title)
            back(app)
            expectRoot(app,"游戏库")
        }
    }

    @MainActor func testTodaySettingsAndRecordingAcrossLaunch() {
        let app=launch()
        tap(app,"today.edit")
        expectPage(app,"首页组件")
        XCTAssertTrue(app.switches["today.resume"].waitForExistence(timeout:6))
        back(app)
        tap(app,"today.record")
        let title=app.textFields["record.title"]
        if !title.exists {tap(app,"record.manual")}
        XCTAssertTrue(title.waitForExistence(timeout:10),"Manual title must be editable")
        title.tap()
        title.typeText("PlayLog Sample")
        XCTAssertTrue(app.buttons["record.save"].isEnabled)
        tap(app,"record.save")
        XCTAssertTrue(app.tabBars.buttons["今天"].waitForExistence(timeout:10))
        app.terminate()
        app.launch()
        tap(app,"today.record")
        tap(app,"record.library")
        XCTAssertTrue(app.navigationBars["选择游戏"].waitForExistence(timeout:8))
        tap(app,"record.choice")
        XCTAssertTrue(app.navigationBars["记录游玩"].waitForExistence(timeout:8))
        XCTAssertTrue(app.buttons["record.save"].isEnabled)
    }

    @MainActor func testWeeklyInstallAndPermissionControls() {
        let app=launch()
        let profile=app.tabBars.buttons["我的"]
        XCTAssertTrue(profile.waitForExistence(timeout:15))
        profile.tap()
        XCTAssertFalse(app.descendants(matching:.any).matching(identifier:"profile.week").firstMatch.exists)
        tap(app,"profile.tools")
        tap(app,"tool.demo.week")
        expectPage(app,"我的七天")
        if app.buttons["tool.install"].waitForExistence(timeout:4) {tap(app,"tool.install")}
        if !app.buttons["tool.allow"].exists && !app.buttons["tool.revoke"].exists {tap(app,"tool.enable")}
        if app.buttons["tool.allow"].waitForExistence(timeout:4) {tap(app,"tool.allow")}
        tap(app,"tool.pin")
        tap(app,"tool.revoke")
        XCTAssertTrue(app.buttons["tool.allow"].waitForExistence(timeout:5))
    }

    @MainActor func testWeeklyToolAndSettingsHaveNativeBackPaths() {
        let app = launch()
        let profile = app.tabBars.buttons["我的"]
        XCTAssertTrue(profile.waitForExistence(timeout:15))
        profile.tap()
        for (link,title,child,detail) in [
            ("profile.tools","小程序","tool.demo.week","我的七天"),
            ("profile.appearance","外观与主题","appearance.layouts","界面风格"),
            ("profile.sync","同步与备份","sync.server","个人服务器与档案")
        ] {
            tap(app,link)
            expectPage(app,title)
            tap(app,child)
            expectPage(app,detail)
            back(app)
            expectPage(app,title)
            back(app)
            XCTAssertTrue(profile.waitForExistence(timeout:5))
        }
    }
    @MainActor func testAppearanceThirdLevelAndLibraryFilters() {
        let app=launch()
        let profile=app.tabBars.buttons["我的"]
        XCTAssertTrue(profile.waitForExistence(timeout:15))
        profile.tap()
        tap(app,"profile.appearance")
        expectPage(app,"外观与主题")
        tap(app,"appearance.colors")
        expectPage(app,"配色与显示")
        for (id,title) in [("appearance.palette","主题配色"),("appearance.mode","显示模式"),("appearance.material","液态模糊")] {
            tap(app,id)
            expectPage(app,title)
            back(app)
            expectPage(app,"配色与显示")
        }
        back(app)
        expectPage(app,"外观与主题")
        back(app)
        let library=app.tabBars.buttons["游戏库"]
        XCTAssertTrue(library.waitForExistence(timeout:5))
        library.tap()
        tap(app,"library.filters")
        XCTAssertFalse(app.navigationBars["筛选游戏"].exists)
        // Selecting an action leaves the root navigation intact.
        tap(app,"清除筛选")
        expectRoot(app,"游戏库")
        tap(app,"library.presentation")
        XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"平台树").firstMatch.waitForExistence(timeout:5))
        tap(app,"平台树")
        expectRoot(app,"游戏库")
    }

    @MainActor func testDayStatisticsAndWishlistHierarchy() {
        let app=launch()
        app.tabBars.buttons["足迹"].tap()
        expectRoot(app,"足迹")
        tap(app,"footprint.day")
        expectPage(app,"当天活动")
        back(app)
        expectRoot(app,"足迹")
        app.tabBars.buttons["我的"].tap()
        tap(app,"profile.devices")
        expectPage(app,"设备与平台统计")
        back(app)
        expectRoot(app,"我的")
        tap(app,"profile.wishlist")
        expectPage(app,"收藏与发行提醒")
        XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"wishlist.region").firstMatch.waitForExistence(timeout:5))
        back(app)
        expectRoot(app,"我的")
    }

    @MainActor func testTimeEditorIsPresentedSeparately() {
        let app=launch()
        app.tabBars.buttons["今天"].tap()
        tap(app,"today.record")
        tap(app,"record.start")
        XCTAssertTrue(app.navigationBars["开始时间"].waitForExistence(timeout:8))
        app.navigationBars["开始时间"].buttons["取消"].tap()
        XCTAssertTrue(app.navigationBars["记录游玩"].waitForExistence(timeout:8))
    }

    @MainActor func testDiscoverHasSeparateSearchAndFilters() {
        let app=launch()
        app.tabBars.buttons["发现"].tap()
        tap(app,"discover.search")
        expectPage(app,"搜索游戏")
        let query=app.textFields["search.query"]
        let filters=app.descendants(matching:.any).matching(identifier:"search.year").firstMatch
        XCTAssertTrue(query.waitForExistence(timeout:8))
        XCTAssertTrue(filters.waitForExistence(timeout:8))
        XCTAssertGreaterThanOrEqual(filters.frame.minY,query.frame.maxY)
        XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"search.empty").firstMatch.waitForExistence(timeout:5))
        XCTAssertFalse(app.descendants(matching:.any).matching(identifier:"search.result").firstMatch.exists)
        filters.tap()
        XCTAssertTrue(app.navigationBars["搜索游戏"].waitForExistence(timeout:8))
    }

    @MainActor func testAccountAndWishlistNeverShowRootTabs() {
        let app=launch()
        app.tabBars.buttons["我的"].tap()
        expectRoot(app,"我的")
        tap(app,"profile.accounts")
        expectPage(app,"游戏账号")
        back(app)
        expectRoot(app,"我的")
        tap(app,"profile.wishlist")
        expectPage(app,"收藏与发行提醒")
        back(app)
        expectRoot(app,"我的")
        app.tabBars.buttons["发现"].tap()
        expectRoot(app,"发现")
        tap(app,"discover.wishlist")
        expectPage(app,"收藏与发行提醒")
        back(app)
        expectRoot(app,"发现")
    }

    @MainActor func testNativeBackSwipeKeepsSecondLevelHidden() {
        let app=launch()
        app.tabBars.buttons["我的"].tap()
        tap(app,"profile.settings")
        expectPage(app,"设置")
        tap(app,"settings.help")
        expectPage(app,"帮助与常见问题")
        let start=app.coordinate(withNormalizedOffset:CGVector(dx:0.01,dy:0.45))
        let end=app.coordinate(withNormalizedOffset:CGVector(dx:0.83,dy:0.45))
        start.press(forDuration:0.05,thenDragTo:end)
        expectPage(app,"设置")
        back(app)
        expectRoot(app,"我的")
    }

    @MainActor func testMinimizeSettingDoesNotExposeTabsInDeepPages() throws {
        guard #available(iOS 26, *) else {throw XCTSkip("Native minimization requires iOS 26 on iPhone")}
        let app=launch()
        app.tabBars.buttons["我的"].tap()
        tap(app,"profile.appearance")
        expectPage(app,"外观与主题")
        let toggle=app.switches["appearance.tabMinimize"]
        XCTAssertTrue(toggle.waitForExistence(timeout:8))
        if !toggle.isHittable {app.swipeUp()}
        let previous=try XCTUnwrap(toggle.value as? String)
        toggle.tap()
        XCTAssertNotEqual(toggle.value as? String,previous)
        expectPage(app,"外观与主题")
        tap(app,"appearance.tabs")
        expectPage(app,"底部导航")
        back(app)
        expectPage(app,"外观与主题")
        if !toggle.isHittable {app.swipeUp()}
        toggle.tap()
        XCTAssertEqual(toggle.value as? String,previous)
        back(app)
        expectRoot(app,"我的")
    }

    // A synthetic Switch entry exercises both stores without contacting a provider.
    @MainActor func testWrittenSwitchAccountSurvivesRestart() {
        let app=launch()
        let profile=app.tabBars.buttons["我的"]
        XCTAssertTrue(profile.waitForExistence(timeout:15))
        profile.tap()
        tap(app,"profile.accounts")
        expectPage(app,"游戏账号")
        tap(app,"account.add.Switch")
        expectPage(app,"Switch1")
        tap(app,"account.manual")
        let field=app.textFields["console.title"]
        XCTAssertTrue(field.waitForExistence(timeout:10))
        field.tap()
        field.typeText("PlayLog Switch Sample")
        tap(app,"console.save")
        tap(app,"account.review")
        let save=app.alerts.buttons["保存已选变更"]
        XCTAssertTrue(save.waitForExistence(timeout:8))
        save.tap()
        XCTAssertTrue(app.staticTexts["account.synced"].waitForExistence(timeout:10))
        tap(app,"account.manage")
        expectPage(app,"管理账号")
        back(app)
        expectPage(app,"Switch1")
        app.terminate()
        app.launch()
        XCTAssertTrue(profile.waitForExistence(timeout:15))
        profile.tap()
        tap(app,"player.Switch")
        XCTAssertTrue(app.staticTexts["account.synced"].waitForExistence(timeout:12))
        expectPage(app,"Switch1")
    }
}
#endif
