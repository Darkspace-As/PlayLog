import XCTest
import UIKit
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
