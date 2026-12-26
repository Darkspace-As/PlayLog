// Foundation-only source contract. Run verify_source.py --swift-contract.
// No Xcode build, application signing, device or keychain access.
var sent = Session(id:"fixture-1",title:"Fixture",platform:"Steam",device:"Fixture PC",start:100,end:200,rev:3,note:"fixture")
var accepted = sent
accepted.rev = 7
precondition(accepted.validHistoryEvent && accepted.acknowledges(sent))
precondition(!sent.acknowledges(sent))
var changed = accepted
changed.note = "different"
precondition(!changed.acknowledges(sent))
changed = accepted
changed.id = "other"
precondition(!changed.acknowledges(sent))
changed = accepted
changed.deleted = true
precondition(!changed.acknowledges(sent))
changed = accepted
changed.deleted = false
changed.achievement = ""
precondition(changed.acknowledges(sent))
changed = accepted
changed.kind = "library"
precondition(!changed.acknowledges(sent))
changed = accepted
changed.rev = -1
precondition(!changed.validHistoryEvent)
changed = accepted
changed.start = -1
precondition(!changed.validHistoryEvent)
changed = accepted
changed.end = changed.start - 1
precondition(!changed.validHistoryEvent)
changed = accepted
changed.id = "bad/id"
precondition(!changed.validHistoryEvent)
changed = accepted
changed.id = String(repeating:"a",count:81)
precondition(!changed.validHistoryEvent)
let decoded = try JSONDecoder().decode(Session.self,from:JSONEncoder().encode(accepted))
precondition(decoded == accepted)
print("PASS: Swift Session receipt and portable event contract (not an iOS build)")


// Calendar sweep: clip cross-midnight sessions, union overlaps, ignore library
// and tombstones, and respect DST days rather than assuming 86,400 seconds.
var sweepCalendar=Calendar(identifier:.gregorian)
sweepCalendar.timeZone=TimeZone(identifier:"America/New_York")!
let spring=sweepCalendar.date(from:DateComponents(year:2024,month:3,day:10))!
let before=sweepCalendar.date(byAdding:.day,value:-1,to:spring)!
let after=sweepCalendar.date(byAdding:.day,value:1,to:spring)!
let midnight=Int(spring.timeIntervalSince1970),endDST=Int(after.timeIntervalSince1970)
func samplePlay(_ id:String,_ start:Int,_ end:Int)->Session {
    Session(id:id,title:"Test",platform:"Steam",device:"PC",start:start,end:end,rev:1)
}
var tombstone=samplePlay("deleted",midnight-500,midnight+500);tombstone.deleted=true
var library=samplePlay("library",midnight-1000,endDST+1000);library.kind="library"
let sweepRows=[samplePlay("b",midnight+50,endDST+60),samplePlay("a",midnight-60,midnight+100),tombstone,library]
let sweep=daily(sweepRows,count:3,ending:after,calendar:sweepCalendar)
precondition(sweep.map(\.seconds)==[60,23*3600,60])
precondition(sweep.first?.id==before)
let fall=sweepCalendar.date(from:DateComponents(year:2024,month:11,day:3))!
let nextFall=sweepCalendar.date(byAdding:.day,value:1,to:fall)!
precondition(daily([samplePlay("fall",Int(fall.timeIntervalSince1970),Int(nextFall.timeIntervalSince1970))],count:1,ending:fall,calendar:sweepCalendar).first?.seconds==25*3600)
print("PASS: daily interval sweep, overlap and DST bounds")

do {
    var original = Session(id: "id-1", title: "Synthetic", platform: "Steam", device: "test",
                           start: 1, end: 1, rev: 4, account: "A", kind: "library", appId: "12")
    var duplicate = original
    duplicate.id = "id-2"
    var other = original
    other.id = "id-3"; other.account = "B"
    var play = original
    play.id = "id-4"; play.kind = nil; play.end = 2
    let backup = [original, duplicate, other, play]
    let plan = JournalRestorePlan(backup: backup, current: [original])!
    precondition(plan.additions.map(\.id) == ["id-3", "id-4"])
    precondition(plan.additions.allSatisfy { $0.rev == 0 })
    precondition(plan.unchanged == 1 && plan.conflicts == 1)
    let fresh = JournalRestorePlan(backup: backup.reversed(), current: [])!
    precondition(fresh.conflicts == 2 && fresh.additions.count == 2)
    original.title = "Edited"
    precondition(JournalRestorePlan(backup: backup, current: [original])?.conflicts == 2)
    precondition(JournalRestorePlan(backup: backup + [play], current: []) == nil)
    play.deleted = true
    precondition(JournalRestorePlan(backup: [play], current: []) == nil)
    print("PASS: game backup conflict, account separation, replay and malformed-row checks")
}
