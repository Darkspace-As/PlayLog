// Run in the same Foundation-only interpreter as the Session receipt fixtures.
func checkToolContract() throws {
    let base = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("miniapps")
    let data = try Data(contentsOf: base.appendingPathComponent("contract.json"))
    let fixture = try JSONSerialization.jsonObject(with: data) as! [String:Any]
    for link in fixture["links"] as! [[Any]] {
        let actual = try? ToolManifest.githubURL(link[0] as! String)
        precondition(actual?.absoluteString == (link[1] as? String))
    }
    for (name,valid) in fixture["samples"] as! [String:Bool] {
        let bytes = try Data(contentsOf: base.appendingPathComponent("examples/"+name))
        precondition(((try? ToolManifest.parse(bytes)) != nil) == valid)
    }
    for malformed in fixture["invalid"] as! [[String:Any]] {
        let bytes = try JSONSerialization.data(withJSONObject: malformed)
        precondition((try? ToolManifest.parse(bytes)) == nil)
    }
    let bytes = try Data(contentsOf: base.appendingPathComponent("examples/footprint.json"))
    let manifest = try ToolManifest.parse(bytes)
    let tooLarge = bytes + Data(repeating: 32, count: 8193)
    precondition((try? ToolManifest.parse(tooLarge)) == nil)
    let first = ToolManifest(api:1,version:1,id:manifest.id,name:manifest.name,cards:[manifest.cards[0]])
    var row = ToolInstall(app:first)
    precondition(!row.ready)
    row.enabled = true
    row.grant = first.permissions
    row.pinned = true
    precondition(row.ready)
    try row.update(ToolManifest(api:1,version:2,id:manifest.id,name:manifest.name,cards:manifest.cards))
    precondition(!row.ready && row.grant.isEmpty && row.pinned)
    precondition((try? row.update(first)) == nil)
    let saved = try JSONEncoder().encode(ToolRegistry(entries:[row]))
    let restored = try ToolRegistry.read(saved)
    precondition(restored.entries == [row])
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier:"America/New_York")!
    let iso = ISO8601DateFormatter()
    for week in fixture["weeks"] as! [[String:Any]] {
        let anchor = iso.date(from:week["anchor"] as! String)!
        let sessions = (week["spans"] as! [[String]]).enumerated().map { index, pair in
            Session(id:String(index),title:"Fixture",platform:"PC",device:"Fixture",
                    start:Int(iso.date(from:pair[0])!.timeIntervalSince1970),
                    end:Int(iso.date(from:pair[1])!.timeIntervalSince1970),rev:1)
        }
        let days = daily(sessions,count:7,ending:anchor,calendar:calendar)
        precondition(days.reduce(0) { $0 + $1.seconds } / 60 == (week["minutes"] as! Int))
        precondition(days.filter { $0.seconds > 0 }.count == (week["days"] as! Int))
    }
    print("PASS: Swift manifest, links, consent and seven-day contracts (not an app build)")
}
try checkToolContract()
