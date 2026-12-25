import XCTest

final class BookLogNavigationTests:XCTestCase {
    private func launch(seeded:Bool=false,automation:Bool=false)->XCUIApplication {
        continueAfterFailure=false
        let app=XCUIApplication();app.launchArguments=["--booklog-ui-test"]+(seeded ? ["--booklog-ui-seeded"]:[])+(automation ? ["--booklog-ui-automation"]:[]);app.launch();return app
    }
    private func enter(_ name:String,in app:XCUIApplication){
        let element=app.staticTexts[name].firstMatch
        XCTAssertTrue(element.waitForExistence(timeout:8),"Missing destination: \(name)")
        element.tap()
    }
    private func enterButton(_ title: String, in app: XCUIApplication) {
        let button = app.buttons[title]
        XCTAssertTrue(button.waitForExistence(timeout: 8), "Missing destination button: \(title)")
        button.tap()
    }
    private func back(from title:String,in app:XCUIApplication) {
        let bar=app.navigationBars[title];XCTAssertTrue(bar.waitForExistence(timeout:8));bar.buttons.firstMatch.tap()
    }
    func testFourRootsAndNestedHelpNavigation() {
        let app=launch();let tabs=app.tabBars.firstMatch
        XCTAssertTrue(tabs.waitForExistence(timeout:10))
        for title in ["书架","档案","阅读","我的"] {
            let tab=tabs.buttons[title];XCTAssertTrue(tab.exists);tab.tap();XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout:8))
        }
        enter("帮助与诊断",in:app);XCTAssertTrue(app.navigationBars["帮助与诊断"].waitForExistence(timeout:8));XCTAssertFalse(tabs.isHittable)
        enter("常见问题",in:app);XCTAssertTrue(app.navigationBars["常见问题"].waitForExistence(timeout:8));XCTAssertFalse(tabs.isHittable)
        back(from:"常见问题",in:app);back(from:"帮助与诊断",in:app)
        XCTAssertTrue(tabs.buttons["我的"].waitForExistence(timeout:8));XCTAssertTrue(tabs.isHittable)
    }
    func testEmptyReadingRoundsAndHistoryHaveNativeBackNavigation() {
        let app = launch()
        let tabs = app.tabBars.firstMatch
        XCTAssertTrue(tabs.buttons["书架"].waitForExistence(timeout: 10))
        tabs.buttons["书架"].tap()
        enterButton("在读轮次", in: app)
        XCTAssertTrue(app.staticTexts["暂无在读轮次"].waitForExistence(timeout: 8))
        XCTAssertFalse(tabs.isHittable)
        back(from: "在读轮次", in: app)
        tabs.buttons["档案"].tap()
        let history = app.staticTexts["手工阅读历史"].firstMatch
        for _ in 0..<4 { if history.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(history.waitForExistence(timeout: 8))
        history.tap()
        XCTAssertTrue(app.staticTexts["暂无手工记录"].waitForExistence(timeout: 8))
        XCTAssertFalse(tabs.isHittable)
        back(from: "手工阅读历史", in: app)
        XCTAssertTrue(tabs.isHittable)
    }

    private func readingFixture() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--booklog-ui-test", "--booklog-ui-seeded", "--booklog-ui-reading"]
        app.launch()
        return app
    }

    private func scrollTo(_ item: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<5 {
            if item.isHittable { return }
            app.swipeUp()
        }
        XCTAssertTrue(item.isHittable)
    }

    func testCalendarShowsManualRecordsAndRestoresNativeBackPath() {
        let app = readingFixture()
        let tab = app.tabBars.buttons["档案"]
        XCTAssertTrue(tab.waitForExistence(timeout: 12))
        tab.tap()
        enter("阅读日历", in: app)
        let bar = app.navigationBars["阅读日历"]
        XCTAssertTrue(bar.waitForExistence(timeout: 8))
        app.buttons["上个月"].firstMatch.tap()
        bar.buttons["今天"].tap()
        let entries = app.buttons["book.calendar.manual"].firstMatch
        XCTAssertTrue(entries.waitForExistence(timeout: 8))
        scrollTo(entries, in: app)
        entries.tap()
        enter("Synthetic Reread", in: app)
        XCTAssertTrue(app.navigationBars["记录详情"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["时长, 15 分钟"].firstMatch.waitForExistence(timeout: 8))
        back(from: "记录详情", in: app)
        XCTAssertFalse(app.tabBars.firstMatch.isHittable)
    }

    func testReopenMostRecentReadingRoundPreservesItsEntry() {
        let app = readingFixture()
        let tab = app.tabBars.buttons["书架"]
        XCTAssertTrue(tab.waitForExistence(timeout: 12))
        tab.tap()
        scrollTo(app.buttons["已结束轮次"].firstMatch, in: app)
        enterButton("已结束轮次", in: app)
        enter("Synthetic Reread", in: app)
        XCTAssertTrue(app.navigationBars["第 2 次阅读"].waitForExistence(timeout: 8))
        let undo = app.buttons["撤销本次结束"].firstMatch
        scrollTo(undo, in: app)
        undo.tap()
        app.buttons["恢复为在读"].firstMatch.tap()
        XCTAssertTrue(app.buttons["补录阅读"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["手工时长, 15 分钟"].firstMatch.waitForExistence(timeout: 8))
    }

    func testPausedHostAllowsLocalImportAndDiagnosticsWithoutCredentials() {
        let app = XCUIApplication()
        app.launchArguments = ["--booklog-ui-test", "--booklog-ui-seeded", "--booklog-ui-paused"]
        app.launch()
        let tab = app.tabBars.buttons["我的"]
        XCTAssertTrue(tab.waitForExistence(timeout: 12))
        tab.tap()
        enter("连接与导入", in: app)
        let local = app.buttons["导入备份"]
        XCTAssertTrue(local.waitForExistence(timeout: 8))
        XCTAssertTrue(local.isEnabled)
        enter("WebDAV 备份同步", in: app)
        XCTAssertTrue(app.descendants(matching: .any)["book.sync.paused"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["当前环境未启用外部连接"].exists)
        XCTAssertFalse(app.secureTextFields.firstMatch.exists)
        XCTAssertFalse(app.buttons["立即同步"].exists)
        XCTAssertFalse(app.switches["book.sync.background"].exists)
        enter("同步日志", in: app)
        back(from: "运行日志", in: app)
        back(from: "WebDAV 同步", in: app)
        XCTAssertTrue(local.waitForExistence(timeout: 8))
        XCTAssertTrue(local.isEnabled)
    }

    func testBackgroundConsentHelpAndNoAutomaticAccessWithoutHost() {
        let app = launch()
        let tab = app.tabBars.buttons["我的"]
        XCTAssertTrue(tab.waitForExistence(timeout: 12))
        tab.tap()
        enter("帮助与诊断", in: app)
        enter("常见问题", in: app)
        let help = app.staticTexts["book.help.background"].firstMatch
        for _ in 0..<4 where !help.isHittable { app.swipeUp() }
        XCTAssertTrue(help.waitForExistence(timeout: 8))
        XCTAssertTrue(help.label.contains("单独授权"))
        back(from: "常见问题", in: app)
        back(from: "帮助与诊断", in: app)
        enter("连接与导入", in: app)
        enter("WebDAV 备份同步", in: app)
        XCTAssertTrue(app.staticTexts["当前环境未启用外部连接"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.switches["book.sync.background"].exists)
        XCTAssertFalse(app.secureTextFields.firstMatch.exists)
    }

    func testStandaloneExchangeShowsNoCloudConfigurationOrReadBack() {
        let app = readingFixture()
        let tab = app.tabBars.buttons["我的"]
        XCTAssertTrue(tab.waitForExistence(timeout: 12))
        tab.tap()
        enter("连接与导入", in: app)
        enter("设备间同步", in: app)
        XCTAssertTrue(app.buttons["book.exchange.prepare"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.descendants(matching: .any)["book.exchange.cloud"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["book.exchange.cloud.state"].exists)
        XCTAssertFalse(app.staticTexts["加密云同步"].exists)
    }

    func testSentTurnHasSeparateReceiptCheckAndResendWithoutPreparingAnotherTurn() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--booklog-ui-test", "--booklog-ui-seeded", "--booklog-ui-reading", "--booklog-ui-sent"]
        app.launch()
        let tab = app.tabBars.buttons["我的"]
        XCTAssertTrue(tab.waitForExistence(timeout: 12))
        tab.tap()
        enter("连接与导入", in: app)
        enter("设备间同步", in: app)
        XCTAssertTrue(app.buttons["book.exchange.inspect"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["book.exchange.receive"].exists)
        XCTAssertTrue(app.buttons["补存本轮文件"].exists)
        XCTAssertFalse(app.buttons["book.exchange.prepare"].exists)
        XCTAssertFalse(app.buttons["book.exchange.verifySaved"].exists)
    }

    func testInterruptedSaveOnlyAllowsVerifiedReceiptOrExplicitAbandonment() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--booklog-ui-test", "--booklog-ui-seeded", "--booklog-ui-reading",
                               "--booklog-ui-interrupted-save"]
        app.launch()
        let tab = app.tabBars.buttons["我的"]
        XCTAssertTrue(tab.waitForExistence(timeout: 12))
        tab.tap()
        enter("连接与导入", in: app)
        enter("设备间同步", in: app)
        let verify = app.buttons["book.exchange.verifySaved"]
        XCTAssertTrue(verify.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["book.exchange.prepare"].exists)
        XCTAssertFalse(app.buttons["book.exchange.receive"].exists)
        app.buttons["book.exchange.abandon"].tap()
        app.buttons["放弃保存"].tap()
        XCTAssertTrue(app.buttons["book.exchange.prepare"].waitForExistence(timeout: 8))
        XCTAssertFalse(verify.exists)
        XCTAssertFalse(app.buttons["断开本机配对"].exists)
    }

    func testExchangeDraftRequiresSaveAndCancellationKeepsLocalLibraryUnpaired() {
        let app = readingFixture()
        let tab = app.tabBars.buttons["我的"]
        XCTAssertTrue(tab.waitForExistence(timeout: 12))
        tab.tap()
        enter("连接与导入", in: app)
        enter("设备间同步", in: app)
        let prepare = app.buttons["book.exchange.prepare"]
        XCTAssertTrue(prepare.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["book.exchange.receive"].exists)
        prepare.tap()
        XCTAssertTrue(app.buttons["选择保存位置"].waitForExistence(timeout: 8))
        let cancel = app.buttons["取消"]
        if cancel.exists { cancel.tap() }
        else { app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.1)).tap() }
        XCTAssertTrue(prepare.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["断开本机配对"].exists)
        back(from: "设备间同步", in: app)
        enter("设备间同步", in: app)
        XCTAssertTrue(prepare.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["断开本机配对"].exists)
    }

    func testArchiveInventoryIdentifiesActiveArchiveAndCancelsNewArchive() {
        let app = readingFixture()
        let tab = app.tabBars.buttons["我的"]
        XCTAssertTrue(tab.waitForExistence(timeout: 12))
        tab.tap()
        enter("连接与导入", in: app)
        enter("备份与恢复", in: app)
        enter("本机档案与切换", in: app)
        let current = app.buttons["book.archive.current"]
        XCTAssertTrue(current.waitForExistence(timeout: 8))
        XCTAssertFalse(current.isEnabled)
        XCTAssertTrue(current.label.contains("主文件"))
        app.buttons["新建独立档案"].tap()
        let dialog = app.alerts["新建空白档案？"]
        XCTAssertTrue(dialog.waitForExistence(timeout: 8))
        XCTAssertTrue(dialog.buttons["新建"].exists)
        dialog.buttons["取消"].tap()
        XCTAssertTrue(current.exists)
        XCTAssertFalse(app.buttons["book.archive.other"].exists)
    }

    func testLocalExportIsExplicitAndCanBeDiscardedWithoutSharing() {
        let app = readingFixture()
        let tab = app.tabBars.buttons["我的"]
        XCTAssertTrue(tab.waitForExistence(timeout: 12))
        tab.tap()
        enter("连接与导入", in: app)
        enter("备份与恢复", in: app)
        XCTAssertFalse(app.buttons["移除临时文件"].exists)
        XCTAssertFalse(app.switches["book.backup.encrypt"].exists)
        app.buttons["book.backup.create"].tap()
        let confirm = app.buttons["创建备份"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 8))
        confirm.tap()
        let discard = app.buttons["移除临时文件"]
        XCTAssertTrue(discard.waitForExistence(timeout: 12))
        discard.tap()
        XCTAssertTrue(app.buttons["book.backup.create"].waitForExistence(timeout: 8))
        XCTAssertFalse(discard.exists)
    }

    func testCreateAndEditLocalWork() {
        let app=launch();let tab=app.tabBars.buttons["书架"];XCTAssertTrue(tab.waitForExistence(timeout:10));tab.tap();enterButton("自建书籍与版本",in:app)
        let add=app.buttons["新建书籍"];XCTAssertTrue(add.waitForExistence(timeout:8));add.tap()
        let title=app.textFields["书名"];XCTAssertTrue(title.waitForExistence(timeout:8));title.tap();title.typeText("Synthetic UI work")
        app.buttons["保存"].tap();enter("Synthetic UI work",in:app);enterButton("编辑作品",in:app)
        let editor=app.textFields["书名"];XCTAssertTrue(editor.waitForExistence(timeout:8));editor.tap();editor.typeText(String(repeating:XCUIKeyboardKey.delete.rawValue,count:"Synthetic UI work".count)+"Edited UI work");app.buttons["保存"].tap()
        XCTAssertTrue(app.staticTexts["作品, Edited UI work"].waitForExistence(timeout:8))
        XCTAssertFalse(app.staticTexts["作品, Synthetic UI work"].exists)
    }
    func testCreateSmartShelfAndNestedStatisticsFilters() {
        let app=launch(),tabs=app.tabBars.firstMatch
        XCTAssertTrue(tabs.buttons["书架"].waitForExistence(timeout:10));tabs.buttons["书架"].tap();enter("自定义智能书架",in:app)
        let add=app.buttons["新建智能书架"];XCTAssertTrue(add.waitForExistence(timeout:8));add.tap()
        let name=app.textFields["书架名称"];XCTAssertTrue(name.waitForExistence(timeout:8));name.tap();name.typeText("Synthetic shelf");app.buttons["保存"].tap()
        enter("Synthetic shelf",in:app);XCTAssertTrue(app.navigationBars["Synthetic shelf"].waitForExistence(timeout:8));back(from:"Synthetic shelf",in:app);back(from:"自定义智能书架",in:app)
        XCTAssertTrue(tabs.buttons["档案"].waitForExistence(timeout:8));tabs.buttons["档案"].tap();enter("完整统计",in:app);enter("筛选",in:app);enter("作者",in:app);XCTAssertTrue(app.navigationBars["作者"].waitForExistence(timeout:8));XCTAssertFalse(tabs.isHittable)
    }

    func testSeededCharacterGraphAndFocusSelection() {
        let app=launch(seeded:true),tabs=app.tabBars.firstMatch
        XCTAssertTrue(tabs.buttons["书架"].waitForExistence(timeout:12));tabs.buttons["书架"].tap()
        enter("全部书籍",in:app);enter("Synthetic Novel",in:app);enter("人物档案",in:app);enter("人物关系图",in:app)
        XCTAssertTrue(app.navigationBars["人物关系图"].waitForExistence(timeout:8));XCTAssertFalse(tabs.isHittable)
        enter("中心人物",in:app);enterButton("Synthetic Ally",in:app)
        XCTAssertTrue(app.navigationBars["人物关系图"].waitForExistence(timeout:8))
        XCTAssertTrue(app.staticTexts["Synthetic Lead"].firstMatch.waitForExistence(timeout:8))
    }
    func testAnnualPosterAndAppearanceLayout() {
        let app=launch(seeded:true),tabs=app.tabBars.firstMatch
        XCTAssertTrue(tabs.buttons["档案"].waitForExistence(timeout:12));tabs.buttons["档案"].tap();enter("年度回顾",in:app)
        // On a small phone the report export section may be below the fold.
        let poster=app.staticTexts["年度海报"].firstMatch
        for _ in 0..<5 { if poster.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(poster.waitForExistence(timeout:8));poster.tap()
        XCTAssertTrue(app.navigationBars["年度海报"].waitForExistence(timeout:8))
        let share=app.buttons["分享年度海报"].firstMatch
        for _ in 0..<3 { if share.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(share.waitForExistence(timeout:8))
        back(from:"年度海报",in:app);back(from:"年度回顾",in:app)
        XCTAssertTrue(tabs.buttons["我的"].waitForExistence(timeout:8));tabs.buttons["我的"].tap()
        enter("主题与显示",in:app);enter("首页布局",in:app);enter("阅读优先",in:app)
        back(from:"首页布局",in:app);back(from:"主题与显示",in:app)
        tabs.buttons["阅读"].tap();XCTAssertTrue(app.navigationBars["阅读"].waitForExistence(timeout:8))
        XCTAssertTrue(app.staticTexts["继续阅读"].firstMatch.waitForExistence(timeout:8))
    }
    func testReadingDigestConsentAndRevokeInIsolatedHost() {
        let app=launch(automation:true),tabs=app.tabBars.firstMatch
        XCTAssertTrue(tabs.buttons["我的"].waitForExistence(timeout:10));tabs.buttons["我的"].tap()
        enter("快捷指令与阅读摘要",in:app)
        XCTAssertTrue(app.navigationBars["快捷指令与摘要"].waitForExistence(timeout:8));XCTAssertFalse(tabs.isHittable)
        let enable=app.buttons["启用摘要"];XCTAssertTrue(enable.waitForExistence(timeout:8));enable.tap()
        let confirm=app.buttons["启用"];XCTAssertTrue(confirm.waitForExistence(timeout:8));confirm.tap()
        let revoke=app.buttons["关闭摘要"];XCTAssertTrue(revoke.waitForExistence(timeout:8));revoke.tap()
        XCTAssertTrue(enable.waitForExistence(timeout:8));XCTAssertFalse(revoke.exists)
    }

}


extension BookLogNavigationTests {
    func testHeldArchiveDoesNotExposeBookShelf() {
        let app=XCUIApplication();app.launchArguments=["--booklog-ui-test","--booklog-ui-seeded","--booklog-ui-held"];app.launch()
        XCTAssertTrue(app.navigationBars["档案保护"].waitForExistence(timeout:10))
        XCTAssertFalse(app.tabBars.firstMatch.exists);XCTAssertFalse(app.staticTexts["Synthetic Novel"].exists)
        app.buttons["查看保留的旧档案"].tap();app.buttons["撤销连接并查看旧档案"].tap()
        XCTAssertTrue(app.tabBars.buttons["书架"].waitForExistence(timeout:10))
    }
}

extension BookLogNavigationTests {
    func testSwitchRequestAtHomeAndSettingsPreservesTab() {
        let app = XCUIApplication()
        app.launchArguments = ["--booklog-ui-test", "--booklog-ui-switch"]
        app.launch()
        for tab in ["阅读", "我的"] {
            let button = app.tabBars.buttons[tab]
            XCTAssertTrue(button.waitForExistence(timeout: 10))
            button.tap()
            let selector = app.buttons["shell.switch.books"]
            XCTAssertTrue(selector.waitForExistence(timeout: 8))
            selector.tap()
            let dismiss = app.buttons["关闭测试切换器"]
            XCTAssertTrue(dismiss.waitForExistence(timeout: 8))
            dismiss.tap()
            XCTAssertTrue(app.navigationBars[tab].waitForExistence(timeout: 8))
            XCTAssertTrue(button.isSelected)
        }
    }

    func testMonthlyReviewAndEmptyFavoritesUseNativeBack() {
        let app = launch()
        let tabs = app.tabBars.firstMatch
        XCTAssertTrue(tabs.buttons["档案"].waitForExistence(timeout: 10))
        tabs.buttons["档案"].tap()
        enter("月度回顾", in: app)
        XCTAssertTrue(app.buttons["上个月"].waitForExistence(timeout: 8))
        app.buttons["上个月"].tap()
        XCTAssertTrue(app.buttons["下个月"].isEnabled)
        back(from: "月度回顾", in: app)
        tabs.buttons["书架"].tap()
        enter("我的收藏", in: app)
        XCTAssertTrue(app.staticTexts["暂无收藏"].waitForExistence(timeout: 8))
        back(from: "我的收藏", in: app)
        XCTAssertTrue(tabs.buttons["书架"].isHittable)
    }
}
