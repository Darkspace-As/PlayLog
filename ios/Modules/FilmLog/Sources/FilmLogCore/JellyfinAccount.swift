import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Only a personal token can identify a Jellyfin user. Never query the
/// directory of other users or fall back to a server administrator.
public enum JellyfinAccount {
    private struct User: Decodable { let Id: String }

    private static func compactID(_ input: String) throws -> String {
        let hex = input.replacingOccurrences(of: "-", with: "").lowercased()
        guard input.utf8.count == 32 || (input.utf8.count == 36 && UUID(uuidString: input) != nil),
              hex.utf8.count == 32, hex.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
              hex.contains(where: { $0 != "0" }) else { throw FilmError.invalid }
        return hex
    }

    static func resolve(_ data: Data, expected: String) throws -> String {
        guard data.count <= 512_000 else { throw SyncReadError.invalidResponse }
        let serverID = try JSONDecoder().decode(User.self, from: data).Id
        let identifier = try compactID(serverID)
        if expected.isEmpty { return identifier }
        guard try compactID(expected) == identifier else { throw SyncReadError.unauthorized }
        // Retain the spelling used to build the legacy local source key.
        return expected
    }

    /// Classify only spellings of the verified, exact same GUID. Never
    /// associate an account using a display name or a matching movie.
    public static func preservingLegacySpelling(_ verifiedID: String,
                                                known: (String) throws -> Bool) throws -> String {
        let compact = try compactID(verifiedID)
        let boundaries = [8, 12, 16, 20]
        var dashed = ""
        for (index, char) in compact.enumerated() {
            if boundaries.contains(index) { dashed.append("-") }
            dashed.append(char)
        }
        let variants = [compact, compact.uppercased(), dashed, dashed.uppercased()]
        let matches = try Set(variants).filter(known)
        guard matches.count <= 1 else { throw FilmError.conflict }
        return matches.first ?? verifiedID
    }

    static func request(base: URL, token: String, userID: String? = nil, start: Int = 0) throws -> URLRequest {
        guard token.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0)
            || (97...122).contains($0) || [45, 46, 95, 126].contains($0) }) else { throw FilmError.invalid }
        var request = try ServerSnapshotReader.request(provider: .jellyfin, base: base, userID: userID ?? "Me",
                                                       token: token, start: start)
        guard var parts = URLComponents(url: base, resolvingAgainstBaseURL: false), let host = parts.host,
              !host.isEmpty else { throw FilmError.invalid }
        let prefix = parts.path.hasSuffix("/") ? String(parts.path.dropLast()) : parts.path
        if let userID {
            let id = try compactID(userID)
            guard let url = request.url, var params = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
            else { throw FilmError.invalid }
            parts.path = prefix + "/Items"
            params.append(.init(name: "UserId", value: id))
            parts.queryItems = params
        } else {
            parts.path = prefix + "/Users/Me"
        }
        guard let url = parts.url else { throw FilmError.invalid }
        request.url = url
        request.setValue(nil, forHTTPHeaderField: "X-Emby-Token")
        request.setValue("MediaBrowser Token=\"\(token)\"", forHTTPHeaderField: "Authorization")
        return request
    }

    public static func identify(base: URL, token: String, expected: String) async throws -> String {
        let response = try await SyncTransport.read(request(base: base, token: token))
        return try resolve(response, expected: expected)
    }
}
