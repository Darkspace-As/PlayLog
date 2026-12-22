import XCTest
import SwiftUI
@testable import PlayLog

final class ArtworkTests:XCTestCase {
    func testBundledTools() throws {
        for name in ["week","backlog","dashboard"] {
            let url=try XCTUnwrap(Bundle.main.url(forResource:name,withExtension:"json"))
            _ = try ToolManifest.parse(Data(contentsOf:url))
        }
    }
    func testImageSelectionAndPreservation() throws {
        let known="https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/730/abc/header.jpg"
        XCTAssertEqual(GameImages.sources(known,steam:730,shape:.wide).first?.absoluteString,known)
        let posters=GameImages.sources(known,steam:nil,shape:.poster)
        XCTAssertTrue(posters.first?.path.hasSuffix("600x900.jpg")==true)
        XCTAssertEqual(Set(posters).count,posters.count)
        XCTAssertNil(GameImages.steamID("https://example.net/apps/730/header.jpg"))
        XCTAssertTrue(GameImages.sources("",steam:nil,shape:.hero).isEmpty)
        XCTAssertFalse(PublicArtworkSession.allows(URL(string:"https://images.gog-statics.com.example.net/a")!))
        var profile=BrowserProfile(site:.epic,alias:"Epic1",id:UUID())
        let game=Candidate(title:"Test",appId:"42",cover:known,minutes:91,earned:2,total:2)
        try profile.receive([game])
        try profile.receive([Candidate(title:"Test",appId:"42",cover:"")])
        XCTAssertEqual(profile.library.first,game)
        let stats=PlayerStats(profile.library)
        XCTAssertEqual(stats.minutes,91)
        XCTAssertEqual(stats.perfect,1)
        XCTAssertNil(PlayerStats([]).earned)
    }
    // Only synthetic local accounts and public product IDs. Never open account pages.
    @MainActor func testCatalogPreview() async throws {
        var player=BrowserProfile(site:.steam,alias:"Steam1",id:UUID())
        player.nickname="远山"
        let games=[("星露谷物语",413150),("Hades",1145360),("空洞骑士",367520),("Portal 2",620),("Dead Cells",588650),("Terraria",105600)]
        var library=[Candidate]()
        for (i,item) in games.enumerated() {
            library.append(Candidate(title:item.0,appId:String(item.1),cover:"",minutes:3240-i*501,earned:28-i*4,total:40))
        }
        try player.receive(library)
        let urls=games.flatMap{item in [ArtShape.wide,.poster].compactMap{GameImages.sources("",steam:item.1,shape:$0).first}}
        let loaded=await withTaskGroup(of:Int.self,returning:Int.self) { group in
            for url in urls {group.addTask { (try? await ArtworkPool.shared.fetch(url)) == nil ? 0:1 }}
            var count=0
            for await result in group {count+=result}
            return count
        }
        print("PUBLIC_ARTWORK_PROBE \(loaded)/\(urls.count) first-choice covers decoded")
        let folder=URL.documentsDirectory.appendingPathComponent("PlayLogPreview",isDirectory:true)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let start=VStack(spacing:14) {
            NewPlayerHero()
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:10) {
                ForEach(LibrarySite.allCases,id:\.self) {site in PlatformTile(site:site)}
            }
        }.padding().frame(width:390).background(Color(uiColor:.systemGroupedBackground)).environment(\.colorScheme,.light)
        let starter=ImageRenderer(content:start)
        starter.scale=2
        try XCTUnwrap(starter.uiImage?.pngData()).write(to:folder.appendingPathComponent("start.png"))
        for grid in [true,false] {
            let surface=VStack(alignment:.leading,spacing:16) {
                Text("游戏账号").font(.title2.bold())
                PlayerBanner(player)
                Text("我的游戏   /   6").font(.headline)
                LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:grid ? 3:1),spacing:12) {
                    ForEach(library) { game in
                        AccountGameTile(game:game,site:.steam,grid:grid,maxMinutes:3240)
                    }
                }
            }.padding().frame(width:390).background(Color.white).environment(\.colorScheme,.light)
            let renderer=ImageRenderer(content:surface)
            renderer.scale=2
            let image=try XCTUnwrap(renderer.uiImage)
            XCTAssertGreaterThan(image.size.height,500)
            try XCTUnwrap(image.pngData()).write(to:folder.appendingPathComponent(grid ? "grid.png":"list.png"))
        }
    }
}
