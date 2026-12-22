import Foundation

enum ToolFailure: String, LocalizedError {
    case badLink = "请输入公开 GitHub JSON 文件页或 Raw 链接，不含令牌。"
    case unavailable = "无法读取公开文件，请检查链接或改用文件导入。"
    case tooLarge = "清单最多 8192 字节。"
    case invalid = "请检查 API 1 清单、字段、版本和 ID。"
    case unsupported = "仅支持七天总分钟数、活跃天数与待玩数量。"
    case oldVersion = "已安装相同或更新版本。"
    case changed = "设置已更改，请重新预览。"
    var errorDescription: String? { rawValue }
}

struct ToolManifest: Codable, Identifiable, Equatable {
    struct Card: Codable, Equatable {
        let label, metric: String
    }
    let api, version: Int
    let id, name: String
    let cards: [Card]
    var permissions: [String] { cards.map(\.metric).sorted() }
    var permissionText: String {
        permissions.map { $0 == "library.backlog" ? "待玩数量" : $0 == "week.minutes" ? "七天总分钟数" : "七天活跃天数" }.joined(separator: "、")
    }
    static func parse(_ data: Data) throws -> Self {
        guard data.count <= 8192 else { throw ToolFailure.tooLarge }
        guard String(data: data, encoding: .utf8) != nil,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String:Any],
              Set(obj.keys) == ["api","id","name","version","cards"],
              let items = obj["cards"] as? [[String:Any]],
              items.allSatisfy({ Set($0.keys) == ["label","metric"] }),
              let app = try? JSONDecoder().decode(Self.self, from: data)
        else { throw ToolFailure.invalid }
        try app.validate()
        return app
    }
    func validate() throws {
        func label(_ text: String) -> Bool {
            let bad = CharacterSet(charactersIn: "<>\u{feff}")
            return (1...24).contains(text.unicodeScalars.count) &&
                text == text.trimmingCharacters(in: .whitespacesAndNewlines) &&
                text.unicodeScalars.allSatisfy {
                    !bad.contains($0) && $0.value >= 32 && $0.value != 127 &&
                    !(0x202a...0x202e).contains($0.value) && !(0x2066...0x2069).contains($0.value)
                }
        }
        guard api == 1, version > 0, version <= 9007199254740991, label(name),
              !id.hasPrefix("builtin."),
              id.range(of: #"\A[a-z][a-z0-9-]{0,23}\.[a-z][a-z0-9-]{0,23}\z"#, options: .regularExpression) != nil,
              (1...3).contains(cards.count), Set(permissions).count == cards.count,
              cards.allSatisfy({ label($0.label) }) else { throw ToolFailure.invalid }
        guard Set(permissions).isSubset(of: ["week.minutes","week.activeDays","library.backlog"]) else { throw ToolFailure.unsupported }
    }

    static func githubURL(_ input: String) throws -> URL {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.range(of: #"^https://(github\.com|raw\.githubusercontent\.com)/"#,
                         options: [.regularExpression,.caseInsensitive]) != nil,
              let url = URLComponents(string: text), url.fragment == nil,
              url.query == nil || url.query == "raw=1" || url.query == "raw=true"
        else { throw ToolFailure.badLink }
        var parts = String(url.percentEncodedPath.dropFirst()).components(separatedBy: "/")
        if url.host?.lowercased() == "github.com" {
            guard parts.count >= 5, ["blob","raw"].contains(parts[2]) else { throw ToolFailure.badLink }
            parts.remove(at: 2)
        }
        guard parts.count >= 4 else { throw ToolFailure.badLink }
        var target = URL(string: "https://raw.githubusercontent.com")!
        for (index,part) in parts.enumerated() {
            guard let value = part.removingPercentEncoding, !value.isEmpty, value != ".", value != "..",
                  value.rangeOfCharacter(from: CharacterSet(charactersIn: "/\\").union(.controlCharacters)) == nil,
                  index >= 2 || value.range(of: #"^[A-Za-z0-9_.-]+$"#, options: .regularExpression) != nil
            else { throw ToolFailure.badLink }
            target.appendPathComponent(value)
        }
        guard target.pathExtension.lowercased() == "json" else { throw ToolFailure.badLink }
        return target
    }
}

struct ToolInstall: Codable, Identifiable, Equatable {
    var app: ToolManifest
    var enabled = false
    var pinned = false
    var grant = [String]()
    var id: String { app.id }
    var ready: Bool { enabled && grant == app.permissions }
    mutating func update(_ next: ToolManifest) throws {
        try next.validate()
        guard app.id == next.id, next.version > app.version else { throw ToolFailure.oldVersion }
        grant = Set(next.permissions).isSubset(of: grant) ? next.permissions : []
        app = next
    }
}

struct ToolRegistry: Codable {
    var schema = 1
    var entries = [ToolInstall]()
    static func read(_ bytes: Data) throws -> Self {
        if bytes.isEmpty { return Self() }
        let db = try JSONDecoder().decode(Self.self, from: bytes)
        guard db.schema == 1, Set(db.entries.map(\.id)).count == db.entries.count else { throw ToolFailure.invalid }
        for row in db.entries {
            try row.app.validate()
            guard row.grant.isEmpty || row.grant == row.app.permissions else { throw ToolFailure.invalid }
        }
        return db
    }
}
