"""Exercise iOS PC reception rules against the repository's two A8 markers.

Run python3 -m tests.integration.game_pc_receipts. The test parses completion
markers and checks ordering, replay and conflict handling, without opening a
real account, provider folder, PC archive or ZIP extraction service.
"""
import subprocess

from tests.integration.game_recovery import ROOT, declaration


def main():
    swift = (ROOT / "Agent/AgentZIP.swift").read_text(encoding="utf-8")
    limit = next(line for line in swift.splitlines() if "static let limit=" in line)
    parts = [
        "import Foundation",
        declaration("Agent/AgentZIP.swift", "enum AgentImportError:"),
        declaration("Agent/AgentZIP.swift", "func agentRequire("),
        swift[swift.index("func agentUUID("):swift.index("func agentEntryName(")],
        swift[swift.index("struct AgentFileListEntry:"):swift.index("// Accept only the Agent ZIP")],
        "enum AgentZIP {\n" + limit + "\n}",
        *(declaration("Agent/AgentVault.swift", key) for key in (
            "struct AgentReceipt:", "struct AgentFolderItem:", "struct AgentFolderListing ",
            "enum AgentFolderReceiptState:", "private extension AgentReady ",
        )),
        r"""
func reject(_ action:() throws -> Void) {
    do {try action();fatalError("invalid input accepted")} catch {}
}
func fixture(_ name:String,changes:[String:Any]=[:]) throws -> AgentReady {
    let data=try Data(contentsOf:URL(fileURLWithPath:"ios-tests/agent-"+name+".ready.json"))
    var payload=try JSONSerialization.jsonObject(with:data) as! [String:Any]
    for (key,value) in changes {payload[key]=value}
    return try AgentReady.parse(JSONSerialization.data(withJSONObject:payload))
}
let full=try fixture("full"),delta=try fixture("delta")
let first=AgentFolderItem(relative:"root",ready:full)
let again=AgentFolderItem(relative:"device/copy",ready:full)
let next=AgentFolderItem(relative:"delta",ready:delta)
let list=AgentFolderListing([next,first,again],pending:2)
precondition(list.items.map(\.packageKey)==[first.packageKey,next.packageKey])
precondition(list.duplicates==1 && list.conflicts==0 && list.pending==2)
let grouped=list.items[0]
precondition(grouped.relative=="device/copy" && grouped.alternatives==["root"])
let fallback=try grouped.verifiedSource(read:{ (URL(fileURLWithPath:"/"+$0),full) },exists:{$0.path=="/root"})
precondition(fallback.0.path=="/root")
reject {
    _=try grouped.verifiedSource(read:{ (URL(fileURLWithPath:"/"+$0),$0=="root" ? delta:full) },exists:{_ in true})
}
print("PASS: an identical alternate ZIP remains reachable and a changed alternate invalidates the preview")
let badHash=String(repeating:"1",count:64)
for fields:[String:Any] in [["scope_sha256":badHash],["sha256":badHash],["bytes":1],["through_cursor":90],["from_cursor":0]] {
    let conflict=AgentFolderItem(relative:"other",ready:try fixture("full",changes:fields))
    let blocked=AgentFolderListing([conflict,first,next,again],pending:0)
    precondition(blocked.conflicts==1 && blocked.items.map(\.packageKey)==[next.packageKey])
}
reject { _=try fixture("full",changes:["filename":"../wrong.zip"]) }
print("PASS: A8 markers, deterministic order, duplicate and conflicting package isolation")
precondition(AgentFolderReceiptState.resolve(nil,marker:delta) == .needsHistory)
precondition(AgentFolderReceiptState.resolve(nil,marker:delta,cursor:6) == .needsHistory)
precondition(AgentFolderReceiptState.resolve(nil,marker:delta,cursor:7) == .new)
precondition(AgentFolderReceiptState.resolve(nil,marker:full) == .new)
let meta=AgentReceipt(sha256:nil,json_sha256:badHash,cursor:full.through_cursor,scope:full.scope_sha256)
let invalid=AgentReceipt(sha256:nil,json_sha256:"",cursor:full.through_cursor,scope:full.scope_sha256)
precondition(AgentFolderReceiptState.resolve(meta,marker:full) == .metadataOnly)
precondition(AgentFolderReceiptState.resolve(invalid,marker:full) == .conflict)
print("PASS: cursor gap, JSON-to-ZIP pending state and corrupt receipt")
let manifest=AgentManifest(format:"playlog.agent.v1",schema_version:1,package_id:full.package_id,
    device_id:full.device_id,kind:"full",scope_sha256:full.scope_sha256,snapshot_at_unix:0,
    from_cursor:nil,through_cursor:full.through_cursor,files:[])
func archive(_ cursor:Int,_ scope:String) throws -> Data {
    let receipt:[String:Any]=["cursor":cursor,"scope":scope,"json_sha256":badHash]
    return try JSONSerialization.data(withJSONObject:["receipts":[first.packageKey:receipt]])
}
try AgentReceipt.checkReplay(archive(full.through_cursor,full.scope_sha256),manifest:manifest)
reject {try AgentReceipt.checkReplay(archive(8,full.scope_sha256),manifest:manifest)}
reject {try AgentReceipt.checkReplay(archive(7,badHash),manifest:manifest)}
print("PASS: same package ID with different scope or cursor is rejected before replay")

func snapshot(_ cursors:[String:Int],damaged:Bool=false,orphan:Bool=false) throws -> Data {
    let receipts:[String:[String:Any]]=[
        first.packageKey:["scope":full.scope_sha256,"cursor":full.through_cursor,"json_sha256":badHash],
        next.packageKey:["scope":delta.scope_sha256,"cursor":delta.through_cursor,"sha256":damaged ? "bad":delta.sha256]]
    let devices:[String:[String:Int]]=orphan ? [:]:[full.device_id:[:]]
    return try JSONSerialization.data(withJSONObject:["version":1,"devices":devices,"receipts":receipts,"cursors":cursors])
}
let cursors=[first.cursorKey:delta.through_cursor]
try AgentReceipt.validateHistory(snapshot(cursors))
reject {try AgentReceipt.validateHistory(snapshot([:]))}
reject {try AgentReceipt.validateHistory(snapshot([first.cursorKey:delta.through_cursor+1]))}
reject {try AgentReceipt.validateHistory(snapshot([first.cursorKey:full.through_cursor]))}
reject {try AgentReceipt.validateHistory(snapshot([first.cursorKey:delta.through_cursor,full.device_id+":"+badHash:7]))}
reject {try AgentReceipt.validateHistory(snapshot(cursors,damaged:true))}
reject {try AgentReceipt.validateHistory(snapshot(cursors,orphan:true))}
print("PASS: cursor maxima, forged gaps, missing markers, orphaned devices and corrupt cross-transport receipts")
""",
    ]
    subprocess.run(["swift", "-"], input="\n".join(parts), text=True,
                   encoding="utf-8", cwd=ROOT.parent, check=True, timeout=120)


if __name__ == "__main__":
    main()
