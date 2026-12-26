import XCTest
@testable import PlayLog

final class LibraryIndexTests: XCTestCase {
    private func row(_ id:String, platform:String = "Steam", account:String = "one", app:String = "1") -> Session {
        Session(id:id,title:"Hades",platform:platform,device:"iPhone",start:0,end:0,rev:3,
                account:account,cover:"https://images.gog-statics.com/game.jpg",kind:"library",appId:app,minutes:120)
    }

    func testRecordingKeepsAccountAndDraftIdentity() throws {
        var hidden = row("old",account:"retired")
        hidden.deleted = true
        var played = row("recent",account:"two")
        played.kind = nil
        played.end = 1600
        let games = RecordingChoice.catalog([
            hidden, row("a"), row("b",account:"two"), row("c",platform:"GOG"), row("d",app:"2"), played
        ])
        XCTAssertEqual(games.count,4)
        let choice = try XCTUnwrap(games.first)
        XCTAssertEqual(choice.game.id,"b")
        XCTAssertTrue(choice.keywords.contains("two"))
        var draft = Session(id:"draft",title:"",platform:"本地",device:"iPhone",start:80,end:150,rev:0,note:"boss")
        choice.apply(to:&draft)
        XCTAssertEqual(draft.id,"draft")
        XCTAssertEqual(draft.title,"Hades")
        XCTAssertEqual(draft.platform,"Steam")
        XCTAssertEqual(draft.appId,"1")
        XCTAssertEqual(draft.account,"two")
        XCTAssertEqual(draft.cover,choice.game.cover)
        XCTAssertEqual(draft.note,"boss")
        XCTAssertEqual(draft.start,80)
        XCTAssertEqual(draft.end,150)
        XCTAssertEqual(draft.rev,0)
        XCTAssertNil(draft.kind)
        XCTAssertNil(draft.minutes)
        draft.editGame(title:"Hades",platform:"Steam")
        XCTAssertEqual(draft.appId,"1")
        draft.editGame(title:"Hades",platform:"GOG")
        XCTAssertNil(draft.appId)
        XCTAssertNil(draft.account)
        XCTAssertNil(draft.cover)
    }

    func testPublicChoiceDoesNotClaimOwnershipOrCopyAnotherAccount() throws {
        let choice=try XCTUnwrap(RecordingChoice.publicSteam(id:620,title:"Portal 2",cover:"https://cdn.cloudflare.steamstatic.com/steam/apps/620/header.jpg"))
        var draft=Session(id:"session",title:"old",platform:"Epic",device:"phone",start:10,end:20,rev:7,
                          note:"keep",account:"other",appId:"epic-id")
        choice.apply(to:&draft)
        XCTAssertEqual(draft.platform,"Steam")
        XCTAssertEqual(draft.appId,"620")
        XCTAssertNil(draft.account)
        XCTAssertNil(draft.kind)
        XCTAssertNil(draft.minutes)
        XCTAssertEqual(draft.note,"keep")
        XCTAssertEqual(draft.id,"session")
        XCTAssertEqual(draft.rev,7)
        XCTAssertEqual(draft.end,20)
        XCTAssertNil(RecordingChoice.publicSteam(id:0,title:"Bad",cover:nil))
        XCTAssertNil(RecordingChoice.publicSteam(id:620,title:" ",cover:nil))
    }

    func testVersionSearchAndMergePreserveHiddenMembers() throws {
        let group = GameGroup(id:"old",title:"合并名称",members:[
            GroupMember(platform:"steam",appId:"1"), GroupMember(platform:"epic",appId:"missing")
        ])
        var noID = row("x",platform:"Switch")
        noID.appId = nil
        let input = VersionIndex.Input(entries:[row("a"),row("b",account:"two"),row("c",platform:"GOG"),noID],
                                       snapshot:GroupSnapshot(revision:6,groups:[group]))
        let index = VersionIndex(input)
        XCTAssertEqual(index.choices.count,2)
        XCTAssertEqual(index.matching("合并名称").first?.id,"group:old")
        let other = try XCTUnwrap(index.matching("gog").first)
        XCTAssertNil(index.merging([other.id,other.id]))
        XCTAssertNil(index.merging([other.id,"gone"]))
        let merged = try XCTUnwrap(index.merging(["group:old",other.id]))
        XCTAssertEqual(merged.count,1)
        XCTAssertEqual(merged[0].title,"合并名称")
        XCTAssertEqual(merged[0].members.count,3)
        XCTAssertTrue(merged[0].members.contains(group.members[1]))
    }

    func testLargeVersionListCanBeOpenedAndFilteredRepeatedly() throws {
        let entries = (1...10_000).map { n -> Session in
            var game = row(String(n),app:String(n))
            game.title = "Title \(n)"
            return game
        }
        let start = Date()
        let index = VersionIndex(.init(entries:entries,snapshot:GroupSnapshot()))
        XCTAssertEqual(index.choices.count,10_000)
        XCTAssertEqual(index.matching("Title 10000").first?.steam,10000)
        XCTAssertEqual(index.matching("Title 999").count,11)
        XCTAssertEqual(index.matching("").count,10_000)
        print("VERSION_INDEX_10000 seconds",Date().timeIntervalSince(start))
    }
    func testGameShelfDensityKeepsPortraitAndWideLayoutsReadable() {
        XCTAssertEqual(GameShelfDensity.columns(grid:true,portrait:true,regular:false,accessibility:false),3)
        XCTAssertEqual(GameShelfDensity.columns(grid:true,portrait:false,regular:false,accessibility:false),2)
        XCTAssertEqual(GameShelfDensity.columns(grid:true,portrait:true,regular:true,accessibility:false),4)
        XCTAssertEqual(GameShelfDensity.columns(grid:true,portrait:false,regular:true,accessibility:false),3)
        XCTAssertEqual(GameShelfDensity.columns(grid:false,portrait:true,regular:true,accessibility:false),1)
        XCTAssertEqual(GameShelfDensity.columns(grid:true,portrait:true,regular:true,accessibility:true),1)
    }

}

extension LibraryIndexTests {
    func testVersionCacheRejectsStaleOrCorruptSnapshotsWithoutReplacingThem() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let cache = GroupSnapshotCache(defaults: defaults, key: "synthetic")
        let group = GameGroup(id: "fixture", title: "Game", members: [
            GroupMember(platform: "steam", appId: "1"),
            GroupMember(platform: "gog", appId: "1")
        ])
        let original = GroupSnapshot(revision: 1, groups: [group])
        try cache.save(original, replacing: GroupSnapshot())
        XCTAssertThrowsError(try cache.save(GroupSnapshot(revision: 2), replacing: GroupSnapshot()))
        XCTAssertThrowsError(try cache.save(GroupSnapshot(revision: 1), replacing: original))
        XCTAssertEqual(try cache.read(), original)
        let corrupt = Data("invalid".utf8)
        defaults.set(corrupt, forKey: cache.key)
        XCTAssertThrowsError(try cache.save(GroupSnapshot(revision: 2), replacing: original))
        XCTAssertEqual(defaults.data(forKey: cache.key), corrupt)
    }
}
