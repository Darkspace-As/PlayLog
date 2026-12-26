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

    @MainActor func testAccessibleTabReorderAndHelpSearch() throws {
        XCTAssertNil(NavigationGlyph.moved(.today,in:"",by:-1))
        XCTAssertNil(NavigationGlyph.moved(.profile,in:"",by:1))
        let order=try XCTUnwrap(NavigationGlyph.moved(.library,in:"bad",by:-1))
        XCTAssertEqual(NavigationGlyph.ordered(order),[.today,.library,.discover,.footprint,.profile])
        let restored=try XCTUnwrap(NavigationGlyph.moved(.library,in:order,by:1))
        XCTAssertEqual(NavigationGlyph.ordered(restored),NavigationGlyph.standard)
        let topics=GameHelpTopic.all
        XCTAssertEqual(Set(topics.map(\.id)).count,topics.count)
        let backup=try XCTUnwrap(topics.first{$0.id=="backup"})
        let matches=backup.matches("  前序 pc   增量包")
        XCTAssertEqual(matches.count,1)
        let index=try XCTUnwrap(matches.first)
        XCTAssertTrue(backup.questions[index].0.contains("前序"))
        XCTAssertTrue(backup.matches("未收录问题合成样例").isEmpty)
        XCTAssertEqual(topics.flatMap{$0.matches("订单 epic 资料")}.count,1)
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
        path.append(GameHelpRoute.article("backup",question:0))
        XCTAssertTrue(PlayLogTabPolicy.hidesTabBar(rootDepth:path.count))
        path.removeLast()
        XCTAssertEqual(path.count,2)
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
