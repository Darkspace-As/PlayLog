import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A short-lived, page-local Jellyfin login. Never place a pairing secret
/// in a query string or disclose the returned access token to SwiftUI.
public enum JellyfinQuickConnect {
    public enum Failure: Error { case unavailable, expired, notApproved, logoutUnconfirmed }

    public struct Challenge {
        public let code: String
        public let expires: Date
        fileprivate let base: URL
        fileprivate let device: String
        fileprivate let secret: String
    }

    public struct Session {
        public let account: String
        fileprivate let base: URL
        fileprivate let device: String
        fileprivate let token: String

        public func identify(base: URL, expected: String) async throws -> String {
            guard base == self.base else { throw FilmError.conflict }
            let data = try await SyncTransport.read(JellyfinAccount.request(base: base, token: token))
            return try verified(data, expected: expected)
        }

        func verified(_ data: Data, expected: String) throws -> String {
            let canonical = try JellyfinAccount.resolve(data, expected: "")
            guard canonical == account else { throw SyncReadError.unauthorized }
            return try JellyfinAccount.resolve(data, expected: expected)
        }

        public func fetch(source: Source, base: URL, userID: String, start: Int, pageLimit: Int) async throws -> ServerSnapshotReader.Batch {
            guard source.provider == .jellyfin, self.base == base,
                  try JellyfinAccount.compactID(userID) == account else { throw FilmError.conflict }
            return try await ServerSnapshotReader.fetchBatch(source: source, base: base, userID: userID, token: token,
                                                            start: start, pageLimit: pageLimit)
        }

        func logoutRequest() throws -> URLRequest {
            var request = try endpoint(base: base, path: "/Sessions/Logout", device: device)
            let header = try JellyfinAccount.request(base: base, token: token).value(forHTTPHeaderField: "Authorization")
            request.setValue(header, forHTTPHeaderField: "Authorization")
            return request
        }

        public func logout() async throws {
            let reply = try await FilmHTTP.send(logoutRequest(), maximum: 65_536)
            guard reply.http.statusCode == 204 else { throw Failure.logoutUnconfirmed }
        }
    }

    public static func validExpectedAccount(_ expected: String) -> Bool {
        expected.isEmpty || (try? JellyfinAccount.compactID(expected)) != nil
    }

    public static func validBase(_ url: URL) -> Bool {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme == "https", let host = parts.host, !host.isEmpty, parts.user == nil,
              parts.password == nil, parts.fragment == nil, parts.query == nil,
              parts.port.map({ (1...65535).contains($0) }) ?? true,
              !parts.path.contains("\\"), !parts.path.contains("%"),
              !parts.path.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
              !parts.path.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }) else { return false }
        return true
    }

    private static func endpoint(base: URL, path: String, device: String) throws -> URLRequest {
        guard validBase(base), UUID(uuidString: device) != nil,
              var parts = URLComponents(url: base, resolvingAgainstBaseURL: false) else { throw FilmError.invalid }
        if parts.path.hasSuffix("/") { parts.path.removeLast() }
        parts.path += path
        guard let url = parts.url else { throw FilmError.invalid }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let header = "MediaBrowser Client=\"FilmLog\", Device=\"FilmLog\", DeviceId=\"\(device)\", Version=\"1.0\""
        request.setValue(header, forHTTPHeaderField: "Authorization")
        return request
    }

    static func initiate(base: URL, device: String) throws -> URLRequest {
        try endpoint(base: base, path: "/QuickConnect/Initiate", device: device)
    }

    static func challenge(_ data: Data, base: URL, device: String, started: Date) throws -> Challenge {
        struct Reply: Decodable {
            let Authenticated: Bool
            let Secret: String
            let Code: String
            let DeviceId: String
        }
        guard data.count <= 65_536, validBase(base), UUID(uuidString: device) != nil else { throw FilmError.invalid }
        let value = try JSONDecoder().decode(Reply.self, from: data)
        guard value.DeviceId == device, !value.Authenticated, value.Code.utf8.count == 6,
              value.Code.utf8.allSatisfy({ (48...57).contains($0) }),
              value.Secret.utf8.count == 64, value.Secret.utf8.allSatisfy({
                  (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
              }) else { throw SyncReadError.invalidResponse }
        return Challenge(code: value.Code, expires: started.addingTimeInterval(600), base: base,
                         device: device, secret: value.Secret)
    }

    public static func start(base: URL) async throws -> Challenge {
        let device = UUID().uuidString, now = Date()
        let reply = try await FilmHTTP.send(initiate(base: base, device: device), maximum: 65_536)
        try Task.checkCancellation()
        if [401, 403, 404].contains(reply.http.statusCode) { throw Failure.unavailable }
        try SyncTransport.validate(reply.http)
        return try challenge(reply.data, base: base, device: device, started: now)
    }

    // The user has confirmed approval on their signed-in device. No polling
    // request with a secret in the URL is needed.
    static func exchange(_ challenge: Challenge, now: Date) throws -> URLRequest {
        guard now < challenge.expires else { throw Failure.expired }
        var request = try endpoint(base: challenge.base, path: "/Users/AuthenticateWithQuickConnect", device: challenge.device)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["Secret": challenge.secret])
        return request
    }

    static func session(_ data: Data, challenge: Challenge) throws -> Session {
        struct Login: Decodable {
            struct Identity: Decodable { let Id: String }
            struct Details: Decodable { let DeviceId: String }
            let AccessToken: String
            let User: Identity
            let SessionInfo: Details
        }
        guard data.count <= 512_000 else { throw SyncReadError.invalidResponse }
        let reply = try JSONDecoder().decode(Login.self, from: data)
        guard reply.SessionInfo.DeviceId == challenge.device else { throw FilmError.conflict }
        _ = try JellyfinAccount.request(base: challenge.base, token: reply.AccessToken)
        return Session(account: try JellyfinAccount.compactID(reply.User.Id), base: challenge.base,
                       device: challenge.device, token: reply.AccessToken)
    }

    public static func signIn(_ challenge: Challenge, expected: String) async throws -> Session {
        try await complete(challenge, expected: expected, now: Date.init, send: {
            try await FilmHTTP.send($0, maximum: 512_000)
        }, cleanup: { session in
            let task = Task { try await session.logout() }
            try await task.value
        })
    }

    static func complete(_ challenge: Challenge, expected: String, now: () -> Date,
                         send: (URLRequest) async throws -> FilmHTTP.Reply,
                         cleanup: (Session) async throws -> Void) async throws -> Session {
        try Task.checkCancellation()
        guard validExpectedAccount(expected) else { throw FilmError.invalid }
        let reply = try await send(exchange(challenge, now: now()))
        if [400, 401, 403, 404].contains(reply.http.statusCode) { throw Failure.notApproved }
        try SyncTransport.validate(reply.http)
        let session = try session(reply.data, challenge: challenge)
        do {
            try Task.checkCancellation()
            guard now() < challenge.expires else { throw Failure.expired }
            if !expected.isEmpty {
                guard try JellyfinAccount.compactID(expected) == session.account else { throw SyncReadError.unauthorized }
            }
            return session
        } catch {
            do { try await cleanup(session) }
            catch { throw Failure.logoutUnconfirmed }
            throw error
        }
    }
}
