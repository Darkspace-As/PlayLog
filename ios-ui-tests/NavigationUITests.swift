import XCTest

#if targetEnvironment(simulator)
/// Navigation only. This suite does not change the library or grant permissions.
final class NavigationUITests: XCTestCase {
    @MainActor private func launch() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        return app
    }

    @MainActor private func tap(_ app:XCUIApplication,_ id:String) {
        let target = app.descendants(matching:.any).matching(identifier:id).firstMatch
        XCTAssertTrue(target.waitForExistence(timeout:10),"Missing \(id)")
        if !target.isHittable { app.swipeUp() }
        target.tap()
    }

    @MainActor private func expectPage(_ app:XCUIApplication,_ title:String) {
        XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout:10),"Missing \(title)")
        let hidden = NSPredicate(format:"exists == false OR hittable == false")
        let check = XCTNSPredicateExpectation(predicate:hidden,object:app.tabBars.firstMatch)
        XCTAssertEqual(XCTWaiter.wait(for:[check],timeout:5),.completed,"Unexpected bottom bar on \(title)")
    }

    @MainActor private func back(_ app: XCUIApplication) {
        let button = app.navigationBars.buttons.element(boundBy:0)
        XCTAssertTrue(button.waitForExistence(timeout:5))
        button.tap()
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
            XCTAssertTrue(library.waitForExistence(timeout:5))
        }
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
}
#endif
