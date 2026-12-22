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
