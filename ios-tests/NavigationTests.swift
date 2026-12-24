import XCTest
import UIKit
import SwiftUI
@testable import PlayLog

final class NavigationTests: XCTestCase {
    @MainActor func testTabSymbolsAndPreferences() {
        XCTAssertEqual(NavigationGlyph.ordered(""),[.today,.discover,.library,.footprint,.profile])
        let tabs = NavigationGlyph.ordered("profile,footprint,library,discover,today")
        XCTAssertEqual(tabs,[.profile,.footprint,.library,.discover,.today])
        XCTAssertEqual(Set(tabs.map(\.symbol)).count,5)
        for tab in tabs { XCTAssertNotNil(UIImage(systemName:tab.symbol)) }
        XCTAssertEqual(NavigationGlyph.ordered("profile,profile"),NavigationGlyph.standard)
        XCTAssertEqual(PlayLogLayout.allCases.count,6)
        XCTAssertEqual(PlayLogPalette.allCases.count,8)
        XCTAssertTrue(PlayLogChromeSurface.usesMaterial(true,reduceTransparency:false))
        XCTAssertFalse(PlayLogChromeSurface.usesMaterial(true,reduceTransparency:true))
        XCTAssertFalse(PlayLogChromeSurface.usesMaterial(false,reduceTransparency:false))
    }

    @MainActor func testV4RootPathControlsVisibilityAndRouteIdentity() {
        let id = UUID()
        let first = PlayLogRootRoute(id:id) { Text("合成详情") }
        let same = PlayLogRootRoute(id:id) { Text("同一路由") }
        let separate = PlayLogRootRoute { Text("合成管理") }
        XCTAssertEqual(first, same)
        XCTAssertNotEqual(first, separate)
        var path = NavigationPath()
        XCTAssertFalse(PlayLogTabPolicy.hidesTabBar(rootDepth:path.count))
        path.append(first)
        XCTAssertTrue(PlayLogTabPolicy.hidesTabBar(rootDepth:path.count))
        path.append(GameSettingsRoute.help)
        XCTAssertTrue(PlayLogTabPolicy.hidesTabBar(rootDepth:path.count))
        path.removeLast()
        XCTAssertTrue(PlayLogTabPolicy.hidesTabBar(rootDepth:path.count))
        path.removeLast()
        XCTAssertFalse(PlayLogTabPolicy.hidesTabBar(rootDepth:path.count))
        XCTAssertFalse(PlayLogTabPolicy.hidesTabBar(rootDepth:0))
    }

    func testDiagnosticsRetainOnlyRecentStatusAndClear() throws {
        var log = GameDiagnosticLog()
        for index in 0...GameDiagnosticLog.limit {
            log.record(.folderSynced, at: Date(timeIntervalSince1970: Double(index)))
        }
        XCTAssertEqual(log.entries.count, 50)
        XCTAssertEqual(log.entries.last?.date.timeIntervalSince1970, 1)
        log.record(.historyChanged)
        XCTAssertEqual(log.entries.first?.event, .historyChanged)
        XCTAssertEqual(Set(log.entries.map(\.id)).count, 50)
        log.clear()
        XCTAssertTrue(log.entries.isEmpty)
    }

    func testAllBundledToolsCanBeInstalledOpenedAndRevoked() throws {
        let manifests = BundledTools.manifests
        XCTAssertEqual(manifests.map(\.id),["demo.week","demo.backlog","mygames.dashboard","mygames.weekend"])
        XCTAssertEqual(manifests.first?.name,"我的七天")
        for app in manifests {
            var install = ToolInstall(app:app)
            XCTAssertFalse(install.ready)
            install.enabled = true
            XCTAssertFalse(install.ready)
            install.grant = app.permissions
            install.pinned = true
            let bytes = try JSONEncoder().encode(ToolRegistry(entries:[install]))
            var recovered = try XCTUnwrap(ToolRegistry.read(bytes).entries.first)
            XCTAssertTrue(recovered.ready && recovered.pinned)
            recovered.grant = []
            XCTAssertFalse(recovered.ready)
        }
    }
}
