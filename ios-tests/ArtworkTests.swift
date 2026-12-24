import XCTest
import SwiftUI
@testable import PlayLog

final class ArtworkTests:XCTestCase {
    func testDLCAndDeckPublicMetadata() throws {
        let raw:[String:Any]=["steam_appid":123,"name":"Expansion","type":"dlc","fullgame":["appid":"456"]]
        XCTAssertNil(SteamStore.item(raw))
        let item=try XCTUnwrap(SteamStore.item(raw,includeDLC:true))
        XCTAssertEqual(item.productType,"dlc")
        XCTAssertEqual(item.parentAppID,456)
        let valid:[String:Any]=["success":1,"results":["appid":123,"resolved_category":3]]
        XCTAssertEqual(try SteamStore.deckReport(valid,id:123).category,3)
        XCTAssertThrowsError(try SteamStore.deckReport(valid,id:124))
        XCTAssertThrowsError(try SteamStore.deckReport(["success":1,"results":["appid":123,"resolved_category":9]],id:123))
    }
    func testArtworkResolutionKeepsCacheIdentitiesSeparate() throws {
        let url=try XCTUnwrap(URL(string:"https://images.gog-statics.com/asset.jpg"))
        let thumb=ArtworkKey(url:url,resolution:.thumbnail)
        let hero=ArtworkKey(url:url,resolution:.hero)
        XCTAssertNotEqual(thumb,hero)
        XCTAssertNotEqual(thumb.cacheKey,hero.cacheKey)
        XCTAssertLessThan(ArtworkResolution.thumbnail.rawValue,ArtworkResolution.hero.rawValue)
    }
    func testOfflineArtworkOnlyReusesPermittedPublicImages() throws {
        let cache=URLCache(memoryCapacity:1024*1024,diskCapacity:0,diskPath:nil)
        let url=try XCTUnwrap(URL(string:"https://images.gog-statics.com/first.jpg"))
        let request=URLRequest(url:url)
        for policy in ["public, max-age=100", "private","no-store","public, must-revalidate","no-cache"] {
            let response=try XCTUnwrap(HTTPURLResponse(url:url,statusCode:200,httpVersion:"HTTP/1.1",
                headerFields:["Content-Type":"image/jpeg","Cache-Control":policy]))
            cache.storeCachedResponse(CachedURLResponse(response:response,data:Data([1,2,3])),for:request)
            XCTAssertEqual(PublicArtworkSession.offlineCopy(request,cache:cache) != nil,policy.hasPrefix("public, max-age"))
        }
        XCTAssertNil(PublicArtworkSession.offlineCopy(URLRequest(url:url.appending(queryItems:[URLQueryItem(name:"id",value:"1")])),cache:cache))
    }
    func testBundledTools() throws {
        for name in ["week","backlog","dashboard"] {
            let url=try XCTUnwrap(Bundle.main.url(forResource:name,withExtension:"json"))
            _ = try ToolManifest.parse(Data(contentsOf:url))
        }
    }
    func testExactCoverBatch() throws {
        let hit=StoreItem(id:620,name:"Portal 2")
        XCTAssertEqual(CoverSuggestion.single("portal 2",among:[hit])?.id,620)
        XCTAssertNil(CoverSuggestion.single("Portal",among:[hit]))
        XCTAssertNil(CoverSuggestion.single("Portal 2",among:[hit,StoreItem(id:1,name:"portal 2")]))
        let old=Candidate(title:"Portal 2",appId:"epic-123",cover:"",minutes:41)
        let filled=CoverSuggestion.applying([old.id:hit.header],to:[old])
        XCTAssertEqual(filled[0].appId,old.appId)
        XCTAssertEqual(filled[0].minutes,41)
        XCTAssertEqual(filled[0].cover,hit.header)
        XCTAssertEqual(CoverSuggestion.applying([old.id:StoreItem(id:5,name:"test").header],to:filled),filled)
        XCTAssertEqual(CoverSuggestion.applying([old.id:"https://example.org/apps/55/header.jpg"],to:[old]),[old])
    }
    func testImageSelectionAndPreservation() throws {
        let known="https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/730/abc/header.jpg"
        XCTAssertEqual(GameImages.sources(known,steam:730,shape:.wide).first?.absoluteString,known)
        let posters=GameImages.sources(known,steam:nil,shape:.poster)
        XCTAssertTrue(posters.first?.path.hasSuffix("600x900.jpg")==true)
        XCTAssertEqual(posters.first?.absoluteString,"https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/730/abc/library_600x900.jpg")
        let wrong=GameImages.sources(known,steam:620,shape:.wide)
        XCTAssertFalse(wrong.contains{ $0.absoluteString==known })
        XCTAssertTrue(wrong.allSatisfy{ !$0.path.contains("/apps/730/") })
        let gog="https://images.gog-statics.com/asset"
        XCTAssertEqual(GameImages.sources(gog,steam:nil,shape:.wide).first?.absoluteString,gog)
        XCTAssertTrue(GameImages.sources(gog,steam:nil,shape:.wide).contains{ $0.absoluteString==gog+".jpg" })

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
        let urls=games.flatMap{item in [ArtShape.wide,.poster,.hero].compactMap{GameImages.sources("",steam:item.1,shape:$0).first}}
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
        let catalog=games.map {StoreItem(id:$0.1,name:$0.0)}
        let market=VStack(alignment:.leading,spacing:15) {
            HStack {
                Text("推荐").font(.title2.bold())
                Text("榜单").foregroundStyle(.secondary)
                Spacer()
                Image(systemName:"magnifyingglass")
            }
            DiscoverBanner(item:catalog[0]).frame(height:198)
            Text("商店精选").font(.headline)
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:14) {
                ForEach(catalog) {item in
                    DiscoverTile(item:item,row:false,isOwned:item.id==620)
                }
            }
        }.padding().frame(width:390).background(.white).environment(\.colorScheme,.light)
        let discovery=ImageRenderer(content:market)
        discovery.scale=2
        try XCTUnwrap(discovery.uiImage?.pngData()).write(to:folder.appendingPathComponent("discover.png"))
        let rows=player.additions(existing:[])
        let rail=VStack(alignment:.leading,spacing:14) {
            Text("接着玩").font(.title2.bold())
            ResumeTile(game:rows[0])
            HStack(spacing:9) {
                ResumeTile(game:rows[1])
                ResumeTile(game:rows[2])
            }
            ImportSummary(plan:player.importPlan(existing:Array(rows.prefix(3))),selected:6,site:.steam,review:{})
        }.padding().frame(width:390).background(Color.black).environment(\.colorScheme,.dark)
        let dark=ImageRenderer(content:rail)
        dark.scale=2
        try XCTUnwrap(dark.uiImage?.pngData()).write(to:folder.appendingPathComponent("resume.png"))
        for grid in [true,false] {
            let surface=VStack(alignment:.leading,spacing:16) {
                Text("游戏账号").font(.title2.bold())
                PlayerBanner(player)
                ImportSummary(plan:player.importPlan(existing:Array(player.additions(existing:[]).prefix(4))),
                              selected:player.checked.count,site:.steam,review:{})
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

    func testStoreGalleryDeduplicatesAndValidatesArtwork() {
        var game=StoreItem(id:42,name:"Synthetic")
        let good="https://cdn.akamai.steamstatic.com/steam/apps/42/ss_test.jpg"
        game.shots=[game.header,good,good,"http://cdn.akamai.steamstatic.com/steam/apps/42/unsafe.jpg","https://example.invalid/a.jpg"]
        XCTAssertEqual(game.galleryPictures,[game.header,good])
        game.shots=(0..<20).map{"https://cdn.akamai.steamstatic.com/steam/apps/42/ss_\($0).jpg"}
        XCTAssertEqual(game.galleryPictures.count,11)
        XCTAssertEqual(game.galleryPictures.first,game.header)
    }

    func testDiscountRequiresValidPriceAndRange() {
        var game=StoreItem(id:42,name:"Synthetic")
        game.discount=50
        XCTAssertNil(game.displayDiscount)
        game.price="¥20"
        XCTAssertEqual(game.displayDiscount,50)
        game.discount=101
        XCTAssertNil(game.displayDiscount)
        game.discount=0
        XCTAssertNil(game.displayDiscount)
    }

}
