import XCTest

final class FilmLogDevUITests: XCTestCase {
    @MainActor private func launch(accessible: Bool = false, paused: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--film-ui-test", "-ApplePersistenceIgnoreState", "YES"]
        if accessible { app.launchArguments.append("--film-ui-accessible") }
        if paused { app.launchArguments.append("--film-ui-paused") }
        app.launch()
        let library = app.tabBars.buttons["片库"]
        XCTAssertTrue(library.waitForExistence(timeout: 20))
        if !library.isSelected { library.tap() }
        expect(app, page: "FilmLog")
        let empty = element(app, "film.library.emptySearch")
        XCTAssertTrue(empty.waitForExistence(timeout: 15), "Expected a new empty FilmLog archive")
        return app
    }

    @MainActor private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    @MainActor private func expect(_ app: XCUIApplication, page: String) {
        XCTAssertTrue(app.navigationBars[page].waitForExistence(timeout: 15), "Missing page \(page)")
    }

    @MainActor private func tap(_ app: XCUIApplication, _ id: String) {
        let control = element(app, id)
        if !control.waitForExistence(timeout: 5) || !control.isHittable {
            for _ in 0..<4 {
                if control.exists && control.isHittable { break }
                app.swipeUp()
            }
        }
        XCTAssertTrue(control.exists && control.isHittable, "Missing or obscured control \(id)")
        control.tap()
    }

    @MainActor private func back(_ app: XCUIApplication, from page: String, to parent: String) {
        let button = app.navigationBars[page].buttons.firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        button.tap()
        expect(app, page: parent)
    }

    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = "FilmLog-synthetic-" + name
        image.lifetime = .keepAlways
        add(image)
    }

    @MainActor private func openArchive(_ app: XCUIApplication) {
        let button = app.tabBars.buttons["档案"]
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        button.tap()
        expect(app, page: "档案")
        XCTAssertTrue(button.isSelected)
    }

    @MainActor func testCloudPairingRequiresValidPeerAndExplicitConfirmation() {
        let app = launch()
        openArchive(app)
        tap(app, "film.archive.settings")
        tap(app, "film.settings.cloud")
        expect(app, page: "设备配对与同步")
        tap(app, "film.cloud.prepare")
        XCTAssertTrue(element(app, "film.cloud.local").waitForExistence(timeout: 10))
        let field = element(app, "film.cloud.peer")
        let pair = element(app, "film.cloud.pair")
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        XCTAssertFalse(pair.isEnabled)
        field.tap()
        field.typeText("00000000-0000-4000-8000-000000000010")
        XCTAssertTrue(pair.isEnabled)
        tap(app, "film.cloud.pair")
        let confirm = app.buttons["确认配对"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        capture(app, "pair-review")
        confirm.tap()
        XCTAssertTrue(pair.waitForNonExistence(timeout: 10))
        tap(app, "film.cloud.transfer")
        expect(app, page: "传输与恢复")
        XCTAssertTrue(element(app, "film.cloud.pendingSize").waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "film.cloud.recoveryCount").waitForExistence(timeout: 10))
        capture(app, "cloud-transfer")
        back(app, from: "传输与恢复", to: "设备配对与同步")
        tap(app, "film.cloud.reset")
        let reset = app.buttons["确认重置"]
        XCTAssertTrue(reset.waitForExistence(timeout: 10))
        reset.tap()
        XCTAssertTrue(pair.waitForExistence(timeout: 10))
        XCTAssertFalse(pair.isEnabled)
        back(app, from: "设备配对与同步", to: "设置")
    }

    @MainActor func testBackupInventoryShowsCapacityWithoutWritingAFile() {
        let app = launch()
        openArchive(app)
        tap(app, "film.archive.settings")
        tap(app, "film.settings.backup")
        tap(app, "film.backup.inventory")
        expect(app, page: "备份范围与容量")
        XCTAssertTrue(element(app, "film.backup.capacity").waitForExistence(timeout: 10))
        capture(app, "backup-inventory")
        back(app, from: "备份范围与容量", to: "备份与恢复")
        XCTAssertTrue(element(app, "film.backup.inspect").isEnabled)
    }

    @MainActor func testUnencryptedBackupRequiresExplicitConsent() {
        let app = launch()
        openArchive(app)
        tap(app, "film.archive.settings")
        tap(app, "film.settings.backup")
        tap(app, "film.backup.export")
        XCTAssertTrue(app.buttons["继续导出未加密备份"].waitForExistence(timeout: 10))
        capture(app, "plain-backup-consent")
        if app.buttons["取消"].exists {
            app.buttons["取消"].tap()
        } else {
            // iPad popovers dismiss on tapping outside the dialog.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.95)).tap()
        }
        XCTAssertTrue(app.buttons["继续导出未加密备份"].waitForNonExistence(timeout: 10))
        XCTAssertTrue(element(app, "film.backup.inspect").isEnabled)
        back(app, from: "备份与恢复", to: "设置")
    }

    @MainActor func testEmptyLibrarySettingsBackupAndNativeBack() {
        let app = launch()
        capture(app, "library-empty")
        openArchive(app)
        tap(app, "film.archive.settings")
        expect(app, page: "设置")
        capture(app, "settings")
        tap(app, "film.settings.backup")
        expect(app, page: "备份与恢复")
        for id in ["film.backup.export", "film.backup.inspect"] {
            let action = element(app, id)
            XCTAssertTrue(action.waitForExistence(timeout: 10))
            XCTAssertTrue(action.isEnabled)
        }
        XCTAssertFalse(element(app, "film.backup.confirmMerge").exists)
        capture(app, "backup-before-selection")
        back(app, from: "备份与恢复", to: "设置")
        tap(app, "film.settings.conflicts")
        expect(app, page: "历史冲突")
        XCTAssertTrue(element(app, "film.conflicts.empty").waitForExistence(timeout: 10))
        back(app, from: "历史冲突", to: "设置")
        back(app, from: "设置", to: "档案")
        app.tabBars.buttons["片库"].tap()
        expect(app, page: "FilmLog")
        XCTAssertTrue(element(app, "film.library.emptySearch").waitForExistence(timeout: 10))
    }

    @MainActor func testManualFilmViewingAndReport() {
        let app = launch()
        tap(app, "film.library.options")
        tap(app, "film.library.offline")
        expect(app, page: "离线添加")
        let title = app.textFields["film.manual.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        title.tap()
        title.typeText("Synthetic Movie")
        tap(app, "film.manual.save")
        let movie = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Synthetic Movie")).firstMatch
        XCTAssertTrue(movie.waitForExistence(timeout: 15))
        capture(app, "library-with-film")
        movie.tap()
        expect(app, page: "作品详情")
        tap(app, "film.work.record")
        expect(app, page: "新增观影记录")
        tap(app, "film.watch.save")
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"),
                                              object: app.navigationBars["新增观影记录"])
        XCTAssertEqual(XCTWaiter.wait(for: [closed], timeout: 15), .completed)
        back(app, from: "作品详情", to: "FilmLog")
        openArchive(app)
        tap(app, "film.archive.report")
        expect(app, page: "观影统计")
        let count = app.staticTexts["film.report.count"]
        XCTAssertTrue(count.waitForExistence(timeout: 10))
        XCTAssertEqual(count.label, "1")
        capture(app, "report-after-one-viewing")
        back(app, from: "观影统计", to: "档案")
    }

    @MainActor func testClearTraktSessionWithoutReading() {
        let app = launch()
        openArchive(app)
        tap(app, "film.archive.settings")
        tap(app, "film.settings.platforms")
        tap(app, "film.platform.trakt")
        expect(app, page: "Trakt 历史")
        let read = element(app, "film.trakt.preview")
        XCTAssertTrue(read.waitForExistence(timeout: 10))
        XCTAssertFalse(read.isEnabled)
        XCTAssertFalse(element(app, "film.trakt.restart").exists)
        let remember = app.switches["film.trakt.remember"]
        XCTAssertTrue(remember.waitForExistence(timeout: 10))
        remember.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(element(app, "film.trakt.restart").waitForExistence(timeout: 10))
        XCTAssertFalse(read.isEnabled)
        tap(app, "film.trakt.client")
        app.textFields["film.trakt.client"].typeText("synthetic")
        XCTAssertFalse(read.isEnabled)
        tap(app, "film.trakt.clear")
        let cleared = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"),
                                                object: element(app, "film.trakt.clear"))
        XCTAssertEqual(XCTWaiter.wait(for: [cleared], timeout: 10), .completed)
        XCTAssertFalse(read.isEnabled)
        back(app, from: "Trakt 历史", to: "平台连接")
        tap(app, "film.platform.jellyfin")
        expect(app, page: "Jellyfin")
        let preview = element(app, "film.server.preview")
        XCTAssertTrue(preview.waitForExistence(timeout: 10))
        XCTAssertFalse(preview.isEnabled)
        back(app, from: "Jellyfin", to: "平台连接")
    }

    @MainActor func testEmptyBroadcastCalendarAndNativeBack() {
        let app = launch()
        app.tabBars.buttons["追踪"].tap()
        expect(app, page: "追踪")
        tap(app, "film.tracking.calendar")
        expect(app, page: "追剧与新番日历")
        XCTAssertTrue(element(app, "film.calendar.empty").waitForExistence(timeout: 10))
        tap(app, "film.calendar.anime")
        tap(app, "film.calendar.hideSeen")
        XCTAssertTrue(element(app, "film.calendar.empty").exists)
        capture(app, "broadcast-empty")
        back(app, from: "追剧与新番日历", to: "追踪")
    }

    @MainActor func testDiscoveryPausedOffersExplicitWeeklyRequest() {
        let app = launch(paused: true)
        tap(app, "film.library.emptySearch")
        expect(app, page: "影视发现")
        let weekly = element(app, "film.discovery.weekly")
        XCTAssertTrue(weekly.waitForExistence(timeout: 10))
        XCTAssertTrue(weekly.isEnabled)
        XCTAssertFalse(app.progressIndicators.firstMatch.exists)
    }

    @MainActor func testJellyfinQuickConnectRequiresTrustedURLAndActiveHost() {
        for paused in [false, true] {
            let app = launch(paused: paused)
            openArchive(app)
            tap(app, "film.archive.settings")
            tap(app, "film.settings.platforms")
            tap(app, "film.platform.jellyfin")
            expect(app, page: "Jellyfin")
            let connect = element(app, "film.server.quickConnect")
            XCTAssertTrue(connect.waitForExistence(timeout: 10))
            XCTAssertFalse(connect.isEnabled)
            if !paused { capture(app, "jellyfin-before-pairing") }
            tap(app, "film.server.base")
            let address = app.textFields["film.server.base"]
            let fixture = "https://fixture.invalid"
            address.typeText(fixture)
            // XCUITest can return from typeText before SwiftUI has applied the
            // last keystrokes. Verify the actual URL before checking policy.
            let typed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", fixture),
                                                  object: address)
            XCTAssertEqual(XCTWaiter.wait(for: [typed], timeout: 10), .completed)
            XCTAssertEqual(address.value as? String, fixture)
            if !paused {
                let active = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"),
                                                       object: connect)
                XCTAssertEqual(XCTWaiter.wait(for: [active], timeout: 10), .completed)
            }
            XCTAssertEqual(connect.isEnabled, !paused)
            XCTAssertFalse(element(app, "film.server.preview").isEnabled)
            // Do not submit the address or initiate a network request.
            back(app, from: "Jellyfin", to: "平台连接")
            app.terminate()
        }
    }

    @MainActor func testSimklRequiresPublicClientBeforeAuthorization() {
        let app = launch()
        openArchive(app)
        tap(app, "film.archive.settings")
        tap(app, "film.settings.platforms")
        tap(app, "film.platform.simkl")
        expect(app, page: "Simkl")
        let browser = element(app, "film.simkl.browser")
        XCTAssertTrue(browser.waitForExistence(timeout: 10))
        XCTAssertFalse(browser.isEnabled)
        let button = element(app, "film.simkl.authorize")
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        XCTAssertFalse(button.isEnabled)
        tap(app, "film.simkl.client")
        app.textFields["film.simkl.client"].typeText("synthetic")
        XCTAssertTrue(button.isEnabled)
        XCTAssertTrue(browser.isEnabled)
        // Never submit the synthetic client identifier.
        back(app, from: "Simkl", to: "平台连接")
    }

    @MainActor func testPausedHostProvidesOfflineAuthorizationHelpAndNativeReturn() {
        let app = launch(paused: true)
        openArchive(app)
        tap(app, "film.archive.settings")
        tap(app, "film.settings.platforms")
        tap(app, "film.platform.simkl")
        expect(app, page: "Simkl")
        XCTAssertFalse(element(app, "film.simkl.background").exists)
        tap(app, "film.simkl.help")
        expect(app, page: "Simkl 帮助")
        let redirect = element(app, "film.simkl.redirect")
        XCTAssertTrue(redirect.waitForExistence(timeout: 10))
        XCTAssertEqual(redirect.label, "app.darkspace.filmlog://auth/simkl")
        capture(app, "simkl-offline-help")
        back(app, from: "Simkl 帮助", to: "Simkl")
        XCTAssertFalse(element(app, "film.simkl.browser").isEnabled)
    }

    @MainActor func testPausedHostDisablesSimklAuthorization() {
        let app = launch(paused: true)
        openArchive(app)
        tap(app, "film.archive.settings")
        tap(app, "film.settings.platforms")
        tap(app, "film.platform.simkl")
        expect(app, page: "Simkl")
        for id in ["film.simkl.client", "film.simkl.authorize", "film.simkl.browser"] {
            let control = element(app, id)
            XCTAssertTrue(control.waitForExistence(timeout: 10))
            XCTAssertFalse(control.isEnabled)
        }
        capture(app, "simkl-paused")
        back(app, from: "Simkl", to: "平台连接")
    }

    @MainActor func testAccessibleDarkEmptyLibrary() {
        let app = launch(accessible: true)
        capture(app, "accessible-dark-empty")
    }
}
