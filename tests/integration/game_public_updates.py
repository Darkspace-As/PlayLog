"""Exercise the Games foreground account updater with in-memory services.

Run python3 -m tests.integration.game_public_updates. The Swift runner, account
models and library plans are the actual iOS declarations. Any new import or
filesystem access is forbidden in this updates-only path.
"""
import subprocess

from tests.integration.game_recovery import ROOT, declaration


def main():
    ledger = (ROOT / "AccountLedger.swift").read_text(encoding="utf-8")
    parts = [
        (ROOT / "Session.swift").read_text(encoding="utf-8"),
        """
#if os(Linux)
extension URL {static var applicationSupportDirectory:URL {fatalError("no production files")}}
#endif
enum SHA256 {static func hash(data:Data)->[UInt8] {fatalError("unexpected new game or ledger file")}}
""",
        ledger[ledger.index("enum LibrarySite:"):],
        "import CoreFoundation",
        declaration("Accounts/GOGPublic.swift", "enum GOGPublic ").split("    private final class NoRedirect")[0] + "\n}",
        declaration("Accounts/Accounts.swift", "struct GamePublicStore "),
        declaration("Accounts/Accounts.swift", "@MainActor final class GamePublicRunner "),
        r"""
@MainActor func exercise() async throws {
    let now=Date(timeIntervalSince1970:1000)
    let game=Candidate(title:"Test",appId:"42",cover:"",minutes:90)
    let later=Candidate(title:"Test",appId:"42",cover:"",minutes:100)
    let extra=Candidate(title:"Only in public list",appId:"100",cover:"",minutes:4)
    let owner="profiles/76561198000000000"
    var authorized=BrowserProfile(site:.steam,alias:"Steam1",id:UUID(),externalID:owner,automatic:true)
    try authorized.receive([game],owner:owner,now:now)
    var disabled=BrowserProfile(site:.steam,alias:"Steam2",id:UUID(),externalID:owner,automatic:false)
    try disabled.receive([game],owner:owner,now:now)
    var gog=BrowserProfile(site:.gog,alias:"GOG1",id:UUID(),externalID:"fixture",publicPlayerID:"17",automatic:true)
    try gog.receive([game],owner:"fixture",now:now)
    let known=Session(id:"lib-fixture",title:"Test",platform:"Steam",device:"local",start:7,end:7,
                      rev:3,account:"Steam1",kind:"library",appId:"42",minutes:90)
    var other=known
    other.id="lib-other";other.account="Steam2"
    let history=Session(id:"play",title:"Test",platform:"Steam",device:"local",start:7,end:20,
                        rev:1,account:"Steam1",appId:"42")
    var book=AccountLedger.Book(version:1,revision:1,accounts:[authorized,disabled,gog])
    var rows=[known,other,history],requested=[String](),writes=0,saves=0
    var failJournal=false,active=true,failCommit=false,revokeAfterPreview=false
    let store=GamePublicStore(load:{book},commit:{ profiles,expected in
        guard book.revision==expected,!failCommit else {throw LedgerError.stale}
        book.accounts=profiles;book.revision+=1
        try book.validate()
        if revokeAfterPreview {book.accounts[0].automatic=false;book.revision+=1}
        writes+=1
        return book.revision
    },read:{rows},save:{ changes in
        if failJournal {throw LedgerError.invalid}
        precondition(changes.count==1 && changes[0].kind=="library" && changes[0].id==known.id)
        precondition(changes[0].start==known.start && changes[0].end==known.end)
        rows[0]=changes[0];saves+=1
    })
    let runner=GamePublicRunner()
    func check(_ fetch:@escaping @MainActor (BrowserProfile,String) async throws->AccountReading) async throws -> GamePublicRunner.Summary? {
        try await runner.run(viewer:nil,manual:false,store:store,active:{active},progress:{_,_,_ in},fetch:fetch)
    }
    let result=try await check { profile,owner in
        requested.append(profile.alias)
        if profile.site == .gog {throw ProfileReadIssue.privateProfile}
        return try AccountReading(profile,rows:[later,extra],owner:owner,name:nil)
    }
    precondition(requested==["Steam1","GOG1"] && result?.updated==1 && result?.paused==1)
    precondition(rows.count==3 && rows[0].minutes==100 && rows[1]==other && rows[2]==history && saves==1)
    precondition(book.accounts[0].library.count==2 && book.accounts[0].lastImport != nil)
    precondition(!book.accounts[2].publicRefreshEnabled && book.accounts[2].lastRead==now)
    let idle=try await check {_,_ in fatalError("not due")}
    precondition(idle?.checked==0)
    print("PASS: opt-in only, two accounts, observed existing products, preserved history and paused private access")

    for reason:ProfileAccess in [.privateProfile,.signIn,.differentPlayer] {
        var profile=authorized
        profile.failed(reason,message:"blocked",now:now)
        precondition(profile.automatic==false && profile.library==[game] && profile.lastRead==now)
        profile.automatic=true
        precondition(!profile.publicRefreshDue(now:Date(),manual:true))
        profile.automatic=false
        try profile.receive([game],owner:owner)
        precondition(!profile.publicRefreshEnabled)
    }
    var failed=authorized
    failed.failed(.unavailable,message:"retry",now:now)
    precondition(!failed.publicRefreshDue(now:now.addingTimeInterval(299),manual:false))
    precondition(failed.publicRefreshDue(now:now.addingTimeInterval(300),manual:false))
    precondition(failed.publicStatus(allowed:false,now:now) == .paused)
    precondition(failed.publicStatus(allowed:true,now:now) == .waiting(now.addingTimeInterval(300)))
    precondition(authorized.publicStatus(allowed:true,now:now) == .waiting(now.addingTimeInterval(1800)))
    precondition(authorized.publicStatus(allowed:true,now:Date()) == .ready)
    precondition(disabled.publicStatus(allowed:true,now:Date()) == .off)
    precondition(book.accounts[2].publicStatus(allowed:true,now:Date()) == .needsConfirmation)
    print("PASS: login required, privacy and identity failures require opt-in again; transient failures back off")

    let before=writes
    book.accounts=[authorized]
    do {
        _=try await check { profile,owner in
            book.accounts[0].automatic=false
            return try AccountReading(profile,rows:[later],owner:owner,name:nil)
        }
        fatalError("revoked while waiting")
    } catch LedgerError.stale {}
    book.accounts=[authorized]
    do {
        _=try await check {profile,owner in
            book.revision+=1
            return try AccountReading(profile,rows:[later],owner:owner,name:nil)
        }
        fatalError("stale revision")
    } catch LedgerError.stale {}
    do {
        _=try await check {profile,owner in
            active=false
            return try AccountReading(profile,rows:[later],owner:owner,name:nil)
        }
        fatalError("inactive view")
    } catch is CancellationError {}
    active=true
    do {
        _=try await check {profile,owner in
            runner.stop(nil)
            return try AccountReading(profile,rows:[later],owner:owner,name:nil)
        }
        fatalError("late completion")
    } catch is CancellationError {}
    precondition(writes==before && saves==1)
    print("PASS: revoked opt-in, stale ledger, inactive UI and stopped same-account response never write")

    rows[0]=known
    failCommit=true
    do {
        _=try await check {try AccountReading($0,rows:[later],owner:$1,name:nil)}
        fatalError("preview write failure")
    } catch LedgerError.stale {}
    precondition(rows[0].minutes==90 && saves==1)
    failCommit=false;failJournal=true
    let pending=try await check {try AccountReading($0,rows:[later],owner:$1,name:nil)}
    precondition(pending?.failed==1 && book.accounts[0].issue != nil && book.accounts[0].lastImport==nil)
    precondition(rows[0].minutes==90 && book.accounts[0].library[0].minutes==100)
    failJournal=false;book.accounts[0].lastAttempt=now
    let retry=try await check {try AccountReading($0,rows:[later],owner:$1,name:nil)}
    precondition(retry?.updated==1 && rows[0].minutes==100 && saves==2)
    let date=book.accounts[0].lastImport
    for snapshot in [later,game,Candidate(title:"Test",appId:"42",cover:"")] {
        book.accounts[0].lastAttempt=now
        _=try await check {try AccountReading($0,rows:[snapshot],owner:$1,name:nil)}
        precondition(rows[0].minutes==100 && book.accounts[0].library[0].minutes==100)
        precondition(book.accounts[0].lastImport==date && saves==2)
    }
    print("PASS: failed preview, pending journal, retry, duplicate and older or unknown totals without false sessions")

    book.accounts=[gog]
    let mismatch=try await check { profile,owner in
        var changed=profile;changed.publicPlayerID="18"
        return try AccountReading(changed,rows:[later],owner:owner,name:nil)
    }
    precondition(mismatch?.paused==1 && book.accounts[0].publicPlayerID=="17" && !book.accounts[0].publicRefreshEnabled)
    var unpinned=gog
    unpinned.publicPlayerID=nil
    book.accounts=[unpinned]
    precondition(unpinned.hasPublicOptIn && unpinned.publicStatus(allowed:true) == .needsConfirmation)
    let skipped=try await check {_,_ in fatalError("no stable GOG id")}
    precondition(skipped?.checked==0)
    for absent in [true,false] {
        book.accounts=[authorized]
        let wrong=try await check { profile,owner in
            var copy=profile
            if !absent {copy.transferID="different"}
            return try AccountReading(copy,rows:[later],owner:absent ? nil:owner,name:nil)
        }
        precondition(wrong?.paused==1 && book.accounts[0].accessIssue == .differentPlayer && saves==2)
    }
    rows[0]=known
    book.accounts=[authorized];revokeAfterPreview=true
    do {
        _=try await check {try AccountReading($0,rows:[later],owner:$1,name:nil)}
        fatalError("revoked after preview")
    } catch LedgerError.stale {}
    revokeAfterPreview=false
    precondition(rows[0]==known && saves==2 && book.accounts[0].automatic==false)
    rows[0].minutes=100
    print("PASS: missing owner, changed transfer ID, unpinned profile and revocation between preview and save")

    func page(_ number:Int,_ id:String?) throws -> Data {
        let stats=id.map{[$0:["playtime":90]]} ?? [:]
        let item:[String:Any]=["game":["id":number,"title":"Synthetic"],"stats":stats]
        return try JSONSerialization.data(withJSONObject:["page":number,"pages":2,"total":2,"_embedded":["items":[item]]])
    }
    for pair:[String?] in [["18","17"],[nil,"18"],[nil,nil],["17","18"]] {
        var calls=0
        do {
            _=try await GOGPublic.collect(owner:"sample",pinned:"17"){_ in
                calls+=1
                return try page(calls,pair[calls-1])
            }
            fatalError("GOG unconfirmed")
        } catch LedgerError.identity {}
        precondition(calls==(pair[0]=="18" ? 1:2))
    }
    var fetched=0
    let matched=try await GOGPublic.collect(owner:"sample",pinned:"17"){_ in
        fetched+=1
        return try page(fetched,fetched==2 ? "17":nil)
    }
    precondition(matched.rows.count==2 && matched.player=="17" && matched.rows.first?.minutes==nil)
    fetched=0
    let manual=try await GOGPublic.collect(owner:"sample"){_ in
        fetched+=1
        return try page(fetched,nil)
    }
    precondition(manual.rows.count==2 && manual.player==nil)
    print("PASS: actual GOG decoder stops on identity drift, accepts delayed identity and preserves unknown manual results")
    let viewer=GamePublicRunner.Viewer()
    runner.register(viewer)
    let hidden=try await check {_,_ in fatalError("home poller must yield to account page")}
    precondition(hidden==nil)
    book.accounts=[authorized]
    let visible=try await runner.run(viewer:viewer,manual:true,store:store,active:{true},progress:{_,_,_ in}) {profile,owner in
        let duplicate=try await check {_,_ in fatalError("overlap")}
        precondition(duplicate==nil)
        return try AccountReading(profile,rows:[later],owner:owner,name:nil)
    }
    precondition(visible?.checked==1 && rows.count==3 && rows[2]==history)
    print("PASS: pinned GOG identity, interactive page priority, overlapping task exclusion and explicit refresh")

    let editor=GamePublicRunner.Viewer()
    runner.register(editor,editing:true)
    book.accounts=[authorized]
    let draft=GamePublicRequest(authorized,revision:book.revision,manual:false,now:Date())!
    let blocked=try await runner.run(viewer:viewer,manual:false,store:store,active:{true},progress:{_,_,_ in}) {_,_ in
        fatalError("editor is active")
    }
    precondition(blocked==nil)
    runner.unregister(editor)
    runner.unregister(viewer)
    let late=try await runner.run(viewer:viewer,manual:false,store:store,active:{true},progress:{_,_,_ in}) {_,_ in
        fatalError("hidden viewer cannot refresh")
    }
    precondition(late==nil)
    let home=try await check {try AccountReading($0,rows:[later],owner:$1,name:nil)}
    precondition(home?.checked==1)
    runner.register(editor,editing:true)
    do {_=try draft.index(in:book);fatalError("stale editor") } catch LedgerError.stale {}
    let hiddenAgain=try await check {_,_ in fatalError("reactivated editor")}
    precondition(hiddenAgain==nil)
    runner.unregister(editor)
    runner.register(viewer)
    book.accounts=[authorized]
    let beforeHide=writes
    do {
        _=try await runner.run(viewer:viewer,manual:false,store:store,active:{true},progress:{_,_,_ in}) {profile,owner in
            runner.unregister(viewer)
            return try AccountReading(profile,rows:[later],owner:owner,name:nil)
        }
        fatalError("switched out during request")
    } catch is CancellationError {}
    precondition(writes==beforeHide)
    print("PASS: two windows, hidden retained editors, foreground Home handoff, reactivation and late fetch cancellation")

    var published=0
    rows[0]=known
    book.accounts=[authorized,gog]
    do {
        _=try await runner.run(viewer:nil,manual:false,store:store,active:{true},progress:{_,_,_ in},
                               published:{published+=1}) {profile,owner in
            if profile.site == .gog {runner.stop(nil)}
            return try AccountReading(profile,rows:[later],owner:owner,name:nil)
        }
        fatalError("second account was cancelled")
    } catch is CancellationError {}
    precondition(published==1 && rows[0].minutes==100 && book.accounts[1].lastAttempt==now)
    book.accounts=[authorized]
    _=try await runner.run(viewer:nil,manual:false,store:store,active:{true},progress:{_,_,_ in},
                           published:{published+=1}) {try AccountReading($0,rows:[later],owner:$1,name:nil)}
    precondition(published==1)
    print("PASS: a cancelled second account publishes the first commit once; a replay sends no change event")

    book.accounts=[authorized,gog,disabled]
    let target=GamePublicRunner.Target(gog)
    var requests=[String]()
    let selective=try await runner.run(viewer:nil,manual:true,target:target,store:store,active:{true},
                                       progress:{_,index,total in precondition(index==1 && total==1)}) {profile,owner in
        requests.append(profile.alias)
        return try AccountReading(profile,rows:[later],owner:owner,name:nil)
    }
    precondition(selective?.checked==1 && requests==["GOG1"] && book.accounts[0].lastAttempt==now)
    let skippedDisabled=try await runner.run(viewer:nil,manual:true,target:GamePublicRunner.Target(disabled),
                                 store:store,active:{true},progress:{_,_,_ in}) {_,_ in fatalError("opt-in bypass")}
    precondition(skippedDisabled?.checked==0)
    book.accounts[1].publicPlayerID="999"
    do {
        _=try await runner.run(viewer:nil,manual:true,target:target,store:store,active:{true},
                               progress:{_,_,_ in}) {_,_ in fatalError("stale target")}
        fatalError("selected account identity changed")
    } catch LedgerError.stale {}
    print("PASS: a chosen account does not refresh others, bypass consent or follow an identity change")

    let activeWindow=GamePublicRunner.Viewer(),otherWindow=GamePublicRunner.Viewer()
    runner.register(activeWindow);runner.register(otherWindow)
    book.accounts=[authorized,gog,disabled]
    let beforeRevoke=saves
    do {
        _=try await runner.run(viewer:activeWindow,manual:true,store:store,active:{true},
                               progress:{_,_,_ in}) {account,owner in
            book.accounts[1].nickname="edited in another window"
            book.revision+=1
            let disabled=try runner.revokeAll(store:store)
            precondition(Task.isCancelled && disabled.revision==book.revision)
            return try AccountReading(account,rows:[later],owner:owner,name:nil)
        }
        fatalError("another window revoked the active request")
    } catch is CancellationError {}
    precondition(!book.accounts.contains(where:\.hasPublicOptIn) && saves==beforeRevoke)
    precondition(book.accounts[1].nickname=="edited in another window" && book.accounts[0].library==[game])
    let afterRevoke=writes
    _=try runner.revokeAll(store:store)
    precondition(writes==afterRevoke)
    book.accounts=[authorized];failCommit=true
    do {
        _=try runner.revokeAll(store:store)
        fatalError("failed revocation acknowledged")
    } catch LedgerError.stale {}
    precondition(book.accounts[0].publicRefreshEnabled && writes==afterRevoke)
    print("PASS: revocation cancels another viewer, preserves newer edits, skips repeats and fails visibly on stale commit")
    failCommit=false
    precondition(runner.revocationPending && runner.held(authorized.id))
    let frozen=try await runner.run(viewer:activeWindow,manual:false,store:store,active:{true},progress:{_,_,_ in}) {_,_ in
        fatalError("failed all-account revocation fell back to older settings")
    }
    precondition(frozen?.checked==0)
    _=try runner.revokeAll(store:store)
    precondition(!runner.revocationPending && !book.accounts[0].hasPublicOptIn)
    print("PASS: failed all-account write stops later requests until the user retries successfully")

    let grantSuite="games-revoke-fixture-"+UUID().uuidString
    let settings=UserDefaults(suiteName:grantSuite)!
    defer {settings.removePersistentDomain(forName:grantSuite)}
    let guardRunner=GamePublicRunner(defaults:settings)
    book.accounts=[authorized,gog]
    let selected=GamePublicRunner.Target(gog)
    book.accounts[1].publicPlayerID="88"
    do {
        _=try guardRunner.revoke(selected,store:store)
        fatalError("closed unrelated replacement with stale target")
    } catch LedgerError.stale {}
    precondition(!guardRunner.revocationPending && book.accounts[1].hasPublicOptIn)
    book.accounts=[authorized,gog]
    failCommit=true
    do {
        _=try guardRunner.revoke(selected,store:store)
        fatalError("closure swallowed an unavailable disk")
    } catch LedgerError.stale {}
    let localFlag=settings.persistentDomain(forName:grantSuite)!
    precondition(localFlag.count==1 && localFlag.values.first as? [String]==[gog.id.uuidString])
    failCommit=false
    let recoveredRunner=GamePublicRunner(defaults:UserDefaults(suiteName:grantSuite)!)
    precondition(recoveredRunner.held(gog.id) && !recoveredRunner.held(authorized.id))
    let blockedGOG=try await recoveredRunner.run(viewer:nil,manual:true,target:selected,store:store,
                             active:{true},progress:{_,_,_ in}) {_,_ in fatalError("still revoked")}
    precondition(blockedGOG?.checked==0)
    let steamOnly=try await recoveredRunner.run(viewer:nil,manual:false,store:store,
                             active:{true},progress:{_,_,_ in}) {profile,owner in
        precondition(profile.id==authorized.id)
        return try AccountReading(profile,rows:[later],owner:owner,name:nil)
    }
    precondition(steamOnly?.checked==1)
    _=try recoveredRunner.revoke(selected,store:store)
    precondition(!recoveredRunner.revocationPending && book.accounts[0].hasPublicOptIn && !book.accounts[1].hasPublicOptIn)
    precondition((settings.persistentDomain(forName:grantSuite) ?? [:]).isEmpty)
    print("PASS: scoped closure checks stable identity, retry survives preferences reopen and unrelated Steam remains usable")

    let diskKey=localFlag.keys.first!
    settings.set([gog.id.uuidString],forKey:diskKey)
    let alreadyClosed=GamePublicRunner(defaults:settings)
    precondition(alreadyClosed.revocationPending)
    alreadyClosed.acknowledgeClosures(in:book)
    precondition(!alreadyClosed.revocationPending && book.accounts[0].hasPublicOptIn)
    print("PASS: independently closed profile releases only its scoped hold without touching another opt-in")
    settings.set(["unexpected"],forKey:diskKey)
    let uncertain=GamePublicRunner(defaults:settings)
    precondition(uncertain.held(gog.id) && uncertain.held(authorized.id))
    _=try uncertain.revokeAll(store:store)
    precondition(!uncertain.revocationPending)
    print("PASS: malformed consent marker blocks all polling until confirmed closure")

    let suite="games-delay-fixture-"+UUID().uuidString
    let service=UserDefaults(suiteName:suite)!
    defer {service.removePersistentDomain(forName:suite)}
    precondition(GOGPublic.recordDelay(status:401,retryAfter:"99",defaults:service,now:now)==nil)
    let delayed=GOGPublic.recordDelay(status:429,retryAfter:"120",defaults:service,now:now)!
    precondition(delayed.until==now.addingTimeInterval(120))
    let shorter=GOGPublic.recordDelay(status:503,retryAfter:"12",defaults:service,now:now)!
    precondition(shorter.until==delayed.until && GOGPublic.cooldown(defaults:service,now:delayed.until)==nil)
    let malformed=GOGPublic.recordDelay(status:429,retryAfter:"-10",defaults:service,now:now)!
    precondition(malformed.until==now.addingTimeInterval(300))
    let httpDate=GOGPublic.recordDelay(status:503,retryAfter:"Thu, 01 Jan 1970 01:00:00 GMT",defaults:service,now:now)!
    precondition(httpDate.until==Date(timeIntervalSince1970:3600))
    let future=GOGPublic.recordDelay(status:503,retryAfter:"Tue, 01 Jan 2030 00:00:00 GMT",defaults:service,now:now)!
    precondition(future.until==now.addingTimeInterval(86_400))
    let stored=service.persistentDomain(forName:suite)!
    precondition(stored.count==1 && stored.values.first as? Date==future.until)
    service.removePersistentDomain(forName:suite)
    print("PASS: provider delay accepts seconds, HTTP dates and a conservative malformed-header fallback; stores only one date")
    let maximum=now.addingTimeInterval(86_400)
    let huge=GOGPublic.recordDelay(status:429,retryAfter:String(repeating:"9",count:120),defaults:service,now:now)
    precondition(huge?.until==maximum)
    service.set(Date.distantFuture,forKey:stored.keys.first!)
    precondition(GOGPublic.cooldown(defaults:service,now:now)?.until==maximum)
    let reopened=UserDefaults(suiteName:suite)!
    precondition(GOGPublic.cooldown(defaults:reopened,now:now.addingTimeInterval(3600))?.until==maximum)
    let retained=GOGPublic.recordDelay(status:503,retryAfter:"30",defaults:reopened,now:now.addingTimeInterval(3600))
    precondition(retained?.until==maximum && GOGPublic.cooldown(defaults:reopened,now:maximum)==nil)
    service.removePersistentDomain(forName:suite)
    print("PASS: a one-day ceiling repairs old delays once across reopened defaults, clamps overflow and preserves a longer valid delay")

    runner.unregister(activeWindow);runner.unregister(otherWindow)
    failCommit=false
    var another=BrowserProfile(site:.gog,alias:"GOG2",id:UUID(),externalID:"sample",publicPlayerID:"88",automatic:true)
    try another.receive([game],owner:"sample",now:now)
    book.accounts=[gog,another,authorized]
    var limited=store
    limited.gogAvailableAfter={GOGPublic.cooldown(defaults:service)?.until}
    requests=[]
    let delayedRun=try await runner.run(viewer:nil,manual:false,store:limited,active:{true},
                                       progress:{_,_,_ in}) {profile,owner in
        requests.append(profile.alias)
        if profile.site == .gog {
            throw GOGPublic.recordDelay(status:429,retryAfter:"3600",defaults:service)!
        }
        return try AccountReading(profile,rows:[later],owner:owner,name:nil)
    }
    precondition(requests==["GOG1","Steam1"] && delayedRun?.checked==2 && delayedRun?.failed==1)
    precondition(delayedRun?.gogAvailableAfter != nil && book.accounts[1].lastAttempt==now && book.accounts[0].lastRead==now)
    let noBypass=try await runner.run(viewer:nil,manual:true,target:GamePublicRunner.Target(another),
                      store:limited,active:{true},progress:{_,_,_ in}) {_,_ in fatalError("cooldown bypassed")}
    precondition(noBypass?.checked==0 && noBypass?.gogAvailableAfter != nil)
    service.removePersistentDomain(forName:suite)
    let recovered=try await runner.run(viewer:nil,manual:true,target:GamePublicRunner.Target(another),
                      store:limited,active:{true},progress:{_,_,_ in}) {profile,owner in
        return try AccountReading(profile,rows:[later],owner:owner,name:nil)
    }
    precondition(recovered?.checked==1 && book.accounts[1].publicRefreshEnabled)
    print("PASS: GOG rate limit holds the next GOG account and explicit refresh, keeps Steam active and allows later retry")
}
try await exercise()
""",
    ]
    subprocess.run(["swift", "-"], input="\n".join(parts), text=True,
                   encoding="utf-8", check=True, timeout=180)


if __name__ == "__main__":
    main()
