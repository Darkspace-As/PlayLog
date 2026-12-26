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
        // Avoid polling a compound exists/hittable predicate that can consume
        // its entire timeout refreshing the AX tree on a slow simulator.
        // Tap the real control (no fixed screen coordinates); XCTest handles
        // scrolling when it has a valid accessibility element.
        let button = app.buttons.matching(identifier:id).firstMatch
        let other = app.descendants(matching:.any).matching(identifier:id).firstMatch
        let target = button.exists ? button : other
        if !target.waitForExistence(timeout:12) {
            // Lazy list rows may not be in the tree until scrolled into view.
            for _ in 0..<3 {
                app.swipeUp()
                if target.exists { break }
            }
        }
        XCTAssertTrue(target.exists,"Missing \(id)")
        target.tap()
    }

    @MainActor private func selectRoot(_ app:XCUIApplication,_ title:String) {
        let tab=app.tabBars.buttons[title]
        XCTAssertTrue(tab.waitForExistence(timeout:15),"Missing tab \(title)")
        if !tab.isSelected { tab.tap() }
        expectRoot(app,title)
    }

    @MainActor private func expectPage(_ app:XCUIApplication,_ title:String) {
        XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout:25),"Missing \(title)")
        // The system can keep a tab bar container in the accessibility tree
        // even when its tab controls are hidden by a pushed page.
        // Resolve one matching collection rather than five full-tree exists
        // queries per poll; still require every exposed root button to be hidden.
        let tabs = app.tabBars.buttons.matching(
            NSPredicate(format:"label IN %@ OR identifier IN %@",rootTabs,rootTabs))
        let hidden = NSPredicate { _,_ in !tabs.allElementsBoundByIndex.contains { $0.isHittable } }
        let check = XCTNSPredicateExpectation(predicate:hidden,object:nil)
        XCTAssertEqual(XCTWaiter.wait(for:[check],timeout:15),.completed,"Unexpected bottom bar on \(title)")
    }

    @MainActor private func expectRoot(_ app:XCUIApplication,_ title:String) {
        XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout:25),"Missing root page \(title); app state \(app.state.rawValue)")
        let tab = app.tabBars.buttons[title]
        XCTAssertTrue(tab.waitForExistence(timeout:15),"Missing root tab \(title)")
        XCTAssertTrue(tab.isHittable,"Root tab is obscured: \(title)")
        XCTAssertTrue(tab.isSelected,"Wrong selected root tab: \(title)")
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
            selectRoot(app,title)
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

    /// This lane has its own disposable simulator. No seed data, test database
    /// redirection, platform credentials or process-local DevHost defaults.
    @MainActor func testThreeLibrariesSurviveRelaunch() {
        let app = launch()
        let suffix = UUID().uuidString.prefix(6)
        let game = "Game \(suffix)", book = "Book \(suffix)", film = "Film \(suffix)"
        func wait(_ element: XCUIElement) {
            XCTAssertTrue(element.waitForExistence(timeout: 20), "Missing \(element)")
        }
        func close(_ element: XCUIElement) {
            let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
            XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 20), .completed)
        }
        func write(_ field: XCUIElement, _ value: String) {
            wait(field)
            field.tap()
            field.typeText(value)
        }
        func openBooks() {
            let shelf = app.tabBars.buttons["书架"]
            wait(shelf)
            shelf.tap()
            let local = app.buttons["自建书籍与版本"]
            wait(local)
            local.tap()
            wait(app.navigationBars["自建书籍"])
        }
        func leaveBooks() {
            back(app)
            wait(app.navigationBars["书架"])
            let home = app.tabBars.buttons["阅读"]
            wait(home)
            home.tap()
            wait(app.navigationBars["阅读"])
            tap(app, "shell.switch.books")
        }
        func startGame() {
            expectRoot(app, "今天")
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"),
                                                   object: app.buttons["today.record"].firstMatch)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 20), .completed)
            tap(app, "today.record")
            wait(app.navigationBars["记录游玩"])
        }

        expectRoot(app, "今天")
        evidence(app, "delivery-launch")
        startGame()
        if !app.textFields["record.title"].exists { tap(app, "record.manual") }
        write(app.textFields["record.title"], game)
        tap(app, "record.save")
        close(app.navigationBars["记录游玩"])
        expectRoot(app, "今天")
        evidence(app, "delivery-games-added")
        tap(app, "shell.switch.games")
        tap(app, "shell.open.books")
        openBooks()
        wait(app.buttons["新建书籍"])
        app.buttons["新建书籍"].tap()
        write(app.textFields["书名"], book)
        app.buttons["保存"].tap()
        wait(app.buttons[book])
        evidence(app, "delivery-books-added")
        leaveBooks()
        tap(app, "shell.open.film")
        wait(app.tabBars.buttons["片库"])
        tap(app, "film.library.options")
        tap(app, "film.library.offline")
        write(app.textFields["film.manual.title"], film)
        tap(app, "film.manual.save")
        let movie = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", film)).firstMatch
        wait(movie)
        movie.tap()
        tap(app, "film.work.record")
        wait(app.navigationBars["新增观影记录"])
        tap(app, "film.watch.save")
        close(app.navigationBars["新增观影记录"])
        wait(app.navigationBars["作品详情"])
        evidence(app, "delivery-film-added")
        app.terminate()
        app.launch()

        wait(app.tabBars.buttons["片库"])
        app.tabBars.buttons["片库"].tap()
        wait(movie)
        evidence(app, "delivery-film-reopened")
        app.tabBars.buttons["档案"].tap()
        tap(app, "film.archive.report")
        let count = app.staticTexts["film.report.count"]
        wait(count)
        XCTAssertEqual(count.label, "1")
        evidence(app, "delivery-film-history")
        back(app)
        wait(app.navigationBars["档案"])
        wait(app.tabBars.buttons["片库"])
        app.tabBars.buttons["片库"].tap()
        wait(app.navigationBars["FilmLog"])
        tap(app, "shell.switch.film")
        tap(app, "shell.open.books")
        openBooks()
        wait(app.buttons[book])
        evidence(app, "delivery-books-reopened")
        leaveBooks()
        tap(app, "shell.open.games")
        startGame()
        tap(app, "record.library")
        wait(app.navigationBars["选择游戏"])
        let recorded = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@",
                                                       "record.choice", game)).firstMatch
        wait(recorded)
        evidence(app, "delivery-game-reopened")
        recorded.tap()
        wait(app.navigationBars["记录游玩"])
        tap(app, "record.manual")
        let title = app.textFields["record.title"]
        wait(title)
        XCTAssertEqual(title.value as? String, game)
    }

    @MainActor func testModuleSwitchRestoresNavigationAndLastApplication() {
        let app = launch()
        selectRoot(app, "我的")
        tap(app, "profile.settings")
        expectPage(app, "设置")
        tap(app, "shell.switch.games")
        tap(app, "shell.open.books")
        XCTAssertTrue(app.tabBars.buttons["书架"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.tabBars.buttons["游戏库"].exists)
        evidence(app, "shell-books")
        tap(app, "shell.switch.books")
        tap(app, "shell.open.film")
        XCTAssertTrue(app.tabBars.buttons["片库"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.tabBars.buttons["书架"].exists)
        evidence(app, "shell-film")
        tap(app, "shell.switch.film")
        tap(app, "shell.open.games")
        expectPage(app, "设置")
        tap(app, "shell.switch.games")
        tap(app, "shell.open.books")
        XCTAssertTrue(app.tabBars.buttons["书架"].waitForExistence(timeout: 15))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["书架"].waitForExistence(timeout: 15))
        tap(app, "shell.switch.books")
        tap(app, "shell.open.games")
        expectRoot(app, "今天")
        tap(app, "shell.switch.games")
        tap(app, "shell.manage")
        let film = app.switches["shell.enable.film"].firstMatch
        XCTAssertTrue(film.waitForExistence(timeout: 10))
        tapNativeSwitch(film, hasReorderHandle: true)
        tap(app, "shell.apply")
        expectRoot(app, "今天")
        tap(app, "shell.switch.games")
        XCTAssertTrue(app.buttons["shell.open.books"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["shell.open.film"].exists)
        tap(app, "shell.manage")
        XCTAssertTrue(film.waitForExistence(timeout: 10))
        tapNativeSwitch(film, hasReorderHandle: true)
        tap(app, "shell.apply")
        expectRoot(app, "今天")
    }

    @MainActor func testBackupCenterAndIndependentRoots() {
        let app = launch()
        expectRoot(app, "今天")
        tap(app, "shell.switch.games")
        tap(app, "shell.backup")
        XCTAssertTrue(app.navigationBars["备份与恢复"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["shell.backup.add"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["shell.backup.split"].exists)
        XCTAssertFalse(app.buttons["shell.backup.verifyCopy"].exists)
        evidence(app, "shell-backup-empty")
        tap(app, "shell.backup.open.books")
        XCTAssertTrue(app.tabBars.buttons["书架"].waitForExistence(timeout: 15))
        app.tabBars.buttons["我的"].tap()
        tap(app, "shell.switch.books")
        tap(app, "shell.open.film")
        XCTAssertTrue(app.tabBars.buttons["片库"].waitForExistence(timeout: 15))
        tap(app, "shell.switch.film")
        tap(app, "shell.open.books")
        XCTAssertTrue(app.tabBars.buttons["书架"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.tabBars.buttons["我的"].isSelected)
        evidence(app, "shell-books-settings-restored")
        app.tabBars.buttons["阅读"].tap()
        tap(app, "shell.switch.books")
        tap(app, "shell.open.games")
        expectRoot(app, "今天")
    }

    @MainActor func testBookBackupRequiresMatchingPasswordsInHost() {
        let app = launch()
        expectRoot(app, "今天")
        tap(app, "shell.switch.games")
        tap(app, "shell.open.books")
        XCTAssertTrue(app.tabBars.buttons["书架"].waitForExistence(timeout: 15))
        app.tabBars.buttons["我的"].tap()
        tap(app, "连接与导入")
        tap(app, "备份与恢复")
        tap(app, "book.backup.create")
        let toggle = app.switches["book.backup.encrypt"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        XCTAssertEqual(toggle.value as? String, "1")
        let submit = app.buttons["book.backup.submit"].firstMatch
        XCTAssertTrue(submit.waitForExistence(timeout: 8))
        XCTAssertFalse(submit.isEnabled)
        evidence(app, "shell-book-protected-backup")
        let password = app.secureTextFields["book.backup.password"].firstMatch
        let confirmation = app.secureTextFields["book.backup.confirm"].firstMatch
        password.tap()
        password.typeText("synthetic-archive")
        confirmation.tap()
        confirmation.typeText("synthetic-archiv")
        XCTAssertFalse(submit.isEnabled)
        confirmation.typeText("e")
        XCTAssertTrue(submit.isEnabled)
        back(app)
        back(app)
        tap(app, "shell.switch.books")
        tap(app, "shell.open.games")
        expectRoot(app, "今天")
    }

    @MainActor func testFilmBackupRequiresMatchingPasswordsInHost() {
        let app = launch()
        expectRoot(app, "今天")
        tap(app, "shell.switch.games")
        tap(app, "shell.open.film")
        XCTAssertTrue(app.tabBars.buttons["档案"].waitForExistence(timeout: 15))
        app.tabBars.buttons["档案"].tap()
        tap(app, "film.archive.settings")
        tap(app, "film.settings.backup")
        XCTAssertTrue(app.buttons["film.backup.plain"].waitForExistence(timeout: 10))
        tap(app, "film.backup.export")
        let submit = app.buttons["film.backup.submitPassword"].firstMatch
        XCTAssertTrue(submit.waitForExistence(timeout: 10))
        XCTAssertFalse(submit.isEnabled)
        evidence(app, "shell-film-protected-backup")
        let password = app.secureTextFields["film.backup.password"].firstMatch
        let confirmation = app.secureTextFields["film.backup.confirmPassword"].firstMatch
        password.tap()
        password.typeText("synthetic-archive")
        confirmation.tap()
        confirmation.typeText("synthetic-archiv")
        XCTAssertFalse(submit.isEnabled)
        confirmation.typeText("e")
        XCTAssertTrue(submit.isEnabled)
        tap(app, "film.backup.cancelPassword")
        XCTAssertTrue(app.buttons["film.backup.export"].waitForExistence(timeout: 10))
        back(app)
        back(app)
        app.tabBars.buttons["片库"].tap()
        tap(app, "shell.switch.film")
        tap(app, "shell.open.games")
        expectRoot(app, "今天")
    }

    @MainActor func testCloudSetupRequiresExplicitPairedAuthorization() {
        let app = launch()
        expectRoot(app, "今天")
        tap(app, "shell.switch.games")
        tap(app, "shell.cloud")
        XCTAssertTrue(app.navigationBars["加密云同步"].waitForExistence(timeout: 10))
        for (id, name) in [("games", "PlayLog"), ("books", "BookLog"), ("film", "FilmLog")] {
            tap(app, "shell.cloud." + id)
            XCTAssertTrue(app.navigationBars[name + " 云同步"].waitForExistence(timeout: 10))
            let network = app.switches["shell.cloud.cellular"].firstMatch
            XCTAssertTrue(network.waitForExistence(timeout: 8))
            XCTAssertEqual(network.value as? String, "1")
            tapNativeSwitch(network)
            XCTAssertEqual(network.value as? String, "0")
            let authorize = app.buttons["shell.cloud.authorize"].firstMatch
            if !authorize.waitForExistence(timeout: 3) { app.swipeUp() }
            XCTAssertTrue(authorize.waitForExistence(timeout: 8))
            XCTAssertFalse(authorize.isEnabled)
            XCTAssertFalse(app.buttons["立即同步"].exists)
            evidence(app, "shell-cloud-" + id)
            back(app)
        }
        back(app)
        tap(app, "shell.done")
        expectRoot(app, "今天")
    }

    @MainActor func testPauseChecksAndPreserveIndividualChoices() {
        let app = launch()
        expectRoot(app, "今天")
        tap(app, "shell.switch.games")
        tap(app, "shell.checks")
        let books = app.switches["shell.checks.books"].firstMatch
        let games = app.switches["shell.checks.games"].firstMatch
        XCTAssertTrue(books.waitForExistence(timeout: 10))
        XCTAssertTrue(games.waitForExistence(timeout: 10))
        let original = books.value as? String
        let gameOriginal = games.value as? String
        XCTAssertEqual(original, "1")
        tapNativeSwitch(books)
        XCTAssertEqual(books.value as? String, "0")
        tap(app, "shell.checks.all")
        XCTAssertFalse(books.isEnabled)
        XCTAssertFalse(games.isEnabled)
        evidence(app, "shell-pause-automatic")
        tap(app, "shell.checks.all")
        tap(app, "恢复")
        XCTAssertTrue(books.isEnabled)
        XCTAssertEqual(books.value as? String, "0")
        XCTAssertEqual(games.value as? String, gameOriginal)
        tapNativeSwitch(books)
        tap(app, "取消")
        XCTAssertEqual(books.value as? String, "0")
        tapNativeSwitch(books)
        tap(app, "恢复")
        XCTAssertEqual(books.value as? String, original)
        back(app)
        tap(app, "shell.done")
        expectRoot(app, "今天")
    }

    @MainActor func testBackgroundStatusDoesNotGrantPermission() {
        let app = launch()
        expectRoot(app, "今天")
        tap(app, "shell.switch.games")
        tap(app, "shell.checks")
        let status = app.descendants(matching: .any).matching(identifier: "shell.background.books").firstMatch
        if !status.waitForExistence(timeout: 3) { app.swipeUp() }
        XCTAssertTrue(status.waitForExistence(timeout: 8))
        XCTAssertFalse(app.switches["shell.background.books"].exists)
        let interval = app.descendants(matching: .any).matching(identifier: "shell.background.interval").firstMatch
        if !interval.waitForExistence(timeout: 3) { app.swipeUp() }
        XCTAssertTrue(interval.waitForExistence(timeout: 8))
        XCTAssertFalse(app.switches["shell.background.interval"].exists)
        evidence(app, "shell-background-status")
        back(app)
        tap(app, "shell.done")
        expectRoot(app, "今天")
    }

    @MainActor func testDiscardModuleManagementDraft() {
        let app = launch()
        expectRoot(app, "今天")
        tap(app, "shell.switch.games")
        tap(app, "shell.manage")
        let startup = app.descendants(matching: .any)["shell.startup"].firstMatch
        XCTAssertTrue(startup.waitForExistence(timeout: 10))
        let film = app.switches["shell.enable.film"].firstMatch
        XCTAssertTrue(film.waitForExistence(timeout: 10))
        XCTAssertEqual(film.value as? String, "1")
        tapNativeSwitch(film, hasReorderHandle: true)
        XCTAssertEqual(film.value as? String, "0")
        evidence(app, "shell-management-unsaved")
        app.navigationBars["管理应用"].buttons.element(boundBy: 0).tap()
        tap(app, "shell.cancel")
        let discard = app.buttons["放弃更改"].firstMatch
        if discard.waitForExistence(timeout: 3) { discard.tap() }
        else { tap(app, "shell.discard") }
        expectRoot(app, "今天")
        tap(app, "shell.switch.games")
        XCTAssertTrue(app.buttons["shell.open.film"].waitForExistence(timeout: 10))
        tap(app, "shell.cancel")
        expectRoot(app, "今天")
    }

    @MainActor func testRootTabsAndHelpHierarchy() {
        let app=launch()
        for title in rootTabs {
            selectRoot(app,title)
        }
        tap(app,"profile.settings")
        expectPage(app,"设置")
        tap(app,"settings.help")
        expectPage(app,"帮助与常见问题")
        tap(app,"help.account")
        expectPage(app,"账号与授权")
        evidence(app,"games-help-account")
        back(app)
        expectPage(app,"帮助与常见问题")
        back(app)
        expectPage(app,"设置")
        tap(app,"settings.diagnostics")
        expectPage(app,"诊断日志")
        back(app)
        expectPage(app,"设置")
        back(app)
        expectRoot(app,"我的")
    }

    @MainActor func testLibraryToolbarAndReturn() {
        let app = launch()
        selectRoot(app,"游戏库")
        for (id,title) in [("library.versions","版本管理"),("library.shelves","收藏夹"),("library.versions","版本管理")] {
            tap(app,id)
            expectPage(app,title)
            back(app)
            expectRoot(app,"游戏库")
        }
    }

    @MainActor func testTodaySettingsAndRecordingAcrossLaunch() {
        let app=launch()
        expectRoot(app,"今天")
        tap(app,"today.edit")
        expectPage(app,"首页组件")
        XCTAssertTrue(app.switches["today.resume"].waitForExistence(timeout:6))
        back(app)
        tap(app,"today.record")
        XCTAssertTrue(app.navigationBars["记录游玩"].waitForExistence(timeout:20))
        let title=app.textFields["record.title"]
        if !title.exists {tap(app,"record.manual")}
        XCTAssertTrue(title.waitForExistence(timeout:10),"Manual title must be editable")
        title.tap()
        title.typeText("PlayLog Sample")
        XCTAssertTrue(app.buttons["record.save"].isEnabled)
        tap(app,"record.save")
        expectRoot(app,"今天")
        XCTAssertFalse(app.navigationBars["记录游玩"].exists)
        app.terminate()
        app.launch()
        expectRoot(app,"今天")
        tap(app,"today.record")
        XCTAssertTrue(app.navigationBars["记录游玩"].waitForExistence(timeout:20))
        tap(app,"record.library")
        XCTAssertTrue(app.navigationBars["选择游戏"].waitForExistence(timeout:8))
        tap(app,"record.choice")
        XCTAssertTrue(app.navigationBars["记录游玩"].waitForExistence(timeout:8))
        XCTAssertTrue(app.buttons["record.save"].isEnabled)
    }

    @MainActor func testWeeklyInstallAndPermissionControls() {
        let app=launch()
        selectRoot(app,"我的")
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
        selectRoot(app,"我的")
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
            expectRoot(app,"我的")
        }
    }
    @MainActor func testAppearanceThirdLevelAndLibraryFilters() {
        let app=launch()
        selectRoot(app,"我的")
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
        selectRoot(app,"游戏库")
        tap(app,"library.filters")
        XCTAssertFalse(app.navigationBars["筛选游戏"].exists)
        // Selecting an action leaves the root navigation intact.
        tap(app,"清除筛选")
        expectRoot(app,"游戏库")
        let layout = app.buttons["library.presentation"]
        XCTAssertTrue(layout.waitForExistence(timeout:15))
        layout.tap()
        // Native menu buttons are direct actions, not another Picker hierarchy.
        // Resolve by stable ID or native localized label; require a real action.
        let tree = app.buttons.matching(NSPredicate(format:"identifier == %@ OR label == %@",
            "library.presentation.tree","平台树")).firstMatch
        XCTAssertTrue(tree.waitForExistence(timeout:15),"Missing platform tree action")
        tree.tap()
        expectRoot(app,"游戏库")
        XCTAssertTrue(layout.waitForExistence(timeout:15))
        XCTAssertEqual(layout.value as? String,"平台树","Platform tree selection must be applied")
    }

    @MainActor func testDayStatisticsAndWishlistHierarchy() {
        let app=launch()
        selectRoot(app,"足迹")
        tap(app,"footprint.previousMonth")
        XCTAssertTrue(app.buttons["footprint.nextMonth"].isEnabled)
        tap(app,"footprint.nextMonth")
        XCTAssertFalse(app.buttons["footprint.nextMonth"].isEnabled)
        tap(app,"footprint.chooseDate")
        XCTAssertTrue(app.navigationBars["选择日期"].waitForExistence(timeout:20))
        app.navigationBars["选择日期"].buttons["取消"].tap()
        expectRoot(app,"足迹")
        tap(app,"footprint.day")
        expectPage(app,"当天活动")
        back(app)
        expectRoot(app,"足迹")
        selectRoot(app,"我的")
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
        selectRoot(app,"今天")
        tap(app,"today.record")
        XCTAssertTrue(app.navigationBars["记录游玩"].waitForExistence(timeout:20))
        tap(app,"record.start")
        XCTAssertTrue(app.navigationBars["开始时间"].waitForExistence(timeout:8))
        app.navigationBars["开始时间"].buttons["取消"].tap()
        XCTAssertTrue(app.navigationBars["记录游玩"].waitForExistence(timeout:8))
    }

    @MainActor func testDiscoverHasSeparateSearchAndFilters() {
        let app=launch()
        selectRoot(app,"发现")
        tap(app,"discover.search")
        expectPage(app,"搜索游戏")
        let query=app.textFields["search.query"]
        let filters=app.descendants(matching:.any).matching(identifier:"search.year").firstMatch
        XCTAssertTrue(query.waitForExistence(timeout:8))
        XCTAssertTrue(filters.waitForExistence(timeout:8))
        let scope = app.segmentedControls["search.scope"]
        XCTAssertTrue(scope.waitForExistence(timeout: 8))
        scope.buttons["Steam 已入库"].tap()
        XCTAssertTrue(app.textFields["search.query"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "search.empty").firstMatch.waitForExistence(timeout: 8))
        XCTAssertFalse(filters.exists)
        scope.buttons["Steam 商店"].tap()
        XCTAssertTrue(filters.waitForExistence(timeout: 8))
        XCTAssertGreaterThanOrEqual(filters.frame.minY,query.frame.maxY)
        XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"search.empty").firstMatch.waitForExistence(timeout:5))
        XCTAssertFalse(app.descendants(matching:.any).matching(identifier:"search.result").firstMatch.exists)
        filters.tap()
        XCTAssertTrue(app.navigationBars["搜索游戏"].waitForExistence(timeout:8))
    }

    @MainActor func testAccountAndWishlistNeverShowRootTabs() {
        let app=launch()
        selectRoot(app,"我的")
        tap(app,"profile.accounts")
        expectPage(app,"游戏账号")
        back(app)
        expectRoot(app,"我的")
        tap(app,"profile.wishlist")
        expectPage(app,"收藏与发行提醒")
        back(app)
        expectRoot(app,"我的")
        selectRoot(app,"发现")
        tap(app,"discover.wishlist")
        expectPage(app,"收藏与发行提醒")
        back(app)
        expectRoot(app,"发现")
    }

    @MainActor func testNativeBackSwipeKeepsSecondLevelHidden() {
        let app=launch()
        selectRoot(app,"我的")
        tap(app,"profile.settings")
        expectPage(app,"设置")
        tap(app,"settings.help")
        expectPage(app,"帮助与常见问题")
        let start=app.coordinate(withNormalizedOffset:CGVector(dx:0.01,dy:0.45))
        let end=app.coordinate(withNormalizedOffset:CGVector(dx:0.83,dy:0.45))
        evidence(app,"native-back-swipe-before")
        start.press(forDuration:0.05,thenDragTo:end)
        evidence(app,"native-back-swipe-after")
        // Keep the original assertion: a screenshot is diagnostic evidence,
        // not a substitute for the native back gesture or hidden-tab check.
        expectPage(app,"设置")
        XCTAssertFalse(app.navigationBars["帮助与常见问题"].exists)
        evidence(app,"native-back-swipe-settled")
        back(app)
        expectRoot(app,"我的")
        evidence(app,"native-back-profile")
    }

    @MainActor private func tapNativeSwitch(_ toggle:XCUIElement, hasReorderHandle: Bool = false) {
        XCTAssertTrue(toggle.isHittable,"Native switch is obscured")
        // SwiftUI may expose the whole labeled row as the switch. Hit its
        // actual trailing control (relative to its own frame, not the screen).
        // Edit-mode lists reserve the far edge for the drag handle.
        let x: CGFloat = toggle.frame.width < 100 ? 0.5 : (hasReorderHandle ? 0.82 : 0.92)
        toggle.coordinate(withNormalizedOffset:CGVector(dx:x,dy:0.5)).tap()
    }

    @MainActor func testMinimizeSettingDoesNotExposeTabsInDeepPages() throws {
        guard #available(iOS 26, *) else {throw XCTSkip("Native minimization requires iOS 26 on iPhone")}
        let app=launch()
        selectRoot(app,"我的")
        tap(app,"profile.appearance")
        expectPage(app,"外观与主题")
        let toggle=app.switches["appearance.tabMinimize"]
        XCTAssertTrue(toggle.waitForExistence(timeout:8))
        let previous=try XCTUnwrap(toggle.value as? String)
        XCTAssertTrue(["0","1"].contains(previous))
        let expected=previous == "0" ? "1":"0"
        tapNativeSwitch(toggle)
        let changed = XCTNSPredicateExpectation(predicate:NSPredicate(format:"value == %@",expected),object:toggle)
        XCTAssertEqual(XCTWaiter.wait(for:[changed],timeout:15),.completed,"Native switch did not change")
        expectPage(app,"外观与主题")
        tap(app,"appearance.tabs")
        expectPage(app,"底部导航")
        back(app)
        expectPage(app,"外观与主题")
        back(app)
        expectRoot(app,"我的")
        // Verify the actual setting survives a cold launch; no launch-argument
        // override of this preference is passed in this test.
        app.terminate()
        app.launch()
        selectRoot(app,"我的")
        tap(app,"profile.appearance")
        expectPage(app,"外观与主题")
        XCTAssertTrue(toggle.waitForExistence(timeout:8))
        XCTAssertEqual(toggle.value as? String,expected,"Native preference did not persist")
        tapNativeSwitch(toggle)
        let restored = XCTNSPredicateExpectation(predicate:NSPredicate(format:"value == %@",previous),object:toggle)
        XCTAssertEqual(XCTWaiter.wait(for:[restored],timeout:15),.completed,"Native switch did not restore")
        back(app)
        expectRoot(app,"我的")
    }

    // A synthetic Switch entry exercises both stores without contacting a provider.
    @MainActor func testWrittenSwitchAccountSurvivesRestart() {
        let app=launch()
        selectRoot(app,"我的")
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
        tap(app,"account.games.expand")
        expectPage(app,"全部游戏")
        XCTAssertTrue(app.textFields["account.library.search"].waitForExistence(timeout:10))
        evidence(app,"account-full-library")
        back(app)
        expectPage(app,"Switch1")
        tap(app,"account.manage")
        expectPage(app,"管理账号")
        back(app)
        expectPage(app,"Switch1")
        app.terminate()
        app.launch()
        selectRoot(app,"我的")
        tap(app,"player.Switch")
        XCTAssertTrue(app.staticTexts["account.synced"].waitForExistence(timeout:12))
        expectPage(app,"Switch1")
    }
}
#endif
