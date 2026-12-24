import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum SimklFailure: Error, Equatable {
    case client, expired, denied, scope, invalid, disconnected, rateLimited, unavailable
}

public struct SimklDevice {
    public let userCode: String
    public let approval: URL
    public let expires: Date
    fileprivate let deviceCode: String
    fileprivate let interval: Int
    fileprivate let clientID: String
}

/// Store only in FilmLog's device-only Keychain slot. Never include this in
/// a database backup, diagnostics, defaults or navigation state.
public struct SimklGrant: Codable {
    public let clientID: String
    public let expires: Date
    let access: String
    fileprivate let refresh: String

    public func validate() throws {
        guard SimklOAuth.validClient(clientID), SimklOAuth.validSecret(access), SimklOAuth.validSecret(refresh),
              access != refresh, expires.timeIntervalSince1970.isFinite else { throw SimklFailure.invalid }
    }
}

public enum SimklOAuth {
    public static func validClient(_ value: String) -> Bool {
        (1...256).contains(value.utf8.count) && value.utf8.allSatisfy {
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95
        }
    }
    static func validSecret(_ value: String) -> Bool {
        (1...8192).contains(value.utf8.count) && value.utf8.allSatisfy { (33...126).contains($0) }
    }

    private static func encoded(_ value: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }

    private static func post(_ endpoint: String, clientID: String, _ fields: [String:String]) throws -> URLRequest {
        guard validClient(clientID), let url = URL(string: "https://api.simkl.com/oauth2/" + endpoint) else {
            throw SimklFailure.client
        }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("FilmLog/1.0", forHTTPHeaderField: "User-Agent")
        var values = fields
        values["client_id"] = clientID
        let body = values.keys.sorted().map { $0 + "=" + encoded(values[$0] ?? "") }.joined(separator: "&")
        request.httpBody = Data(body.utf8)
        return request
    }

    static func startRequest(clientID: String) throws -> URLRequest {
        try post("device", clientID: clientID, ["scope": "media:read"])
    }
    static func pollRequest(_ device: SimklDevice) throws -> URLRequest {
        try post("token", clientID: device.clientID, ["device_code": device.deviceCode,
            "grant_type": "urn:ietf:params:oauth:grant-type:device_code"])
    }
    static func refreshRequest(_ grant: SimklGrant) throws -> URLRequest {
        try grant.validate()
        return try post("token", clientID: grant.clientID, ["grant_type":"refresh_token", "refresh_token":grant.refresh])
    }
    static func revokeRequest(_ grant: SimklGrant) throws -> URLRequest {
        try grant.validate()
        return try post("revoke", clientID: grant.clientID, ["token":grant.refresh])
    }

    private struct DeviceReply: Decodable {
        let device_code: String
        let user_code: String
        let verification_uri: String
        let verification_uri_complete: String?
        let expires_in: Int
        let interval: Int
    }
    private struct TokenReply: Decodable {
        let token_type: String
        let expires_in: Int
        let scope: String
        let access_token: String
        let refresh_token: String
    }
    private struct ErrorReply: Decodable { let error: String }

    static func device(_ bytes: Data, clientID: String, now: Date) throws -> SimklDevice {
        guard validClient(clientID), bytes.count <= 65_536 else { throw SimklFailure.invalid }
        let reply = try JSONDecoder().decode(DeviceReply.self, from: bytes)
        let expected = "https://simkl.com/pin"
        let complete = expected + "?user_code=" + reply.user_code
        guard reply.verification_uri == expected,
              reply.verification_uri_complete.map({ $0 == complete }) ?? true,
              reply.user_code.utf8.count == 9,
              reply.user_code.range(of: "^[A-Za-z0-9]{4}-[A-Za-z0-9]{4}$", options: .regularExpression) != nil,
              validSecret(reply.device_code), reply.device_code != reply.user_code,
              let url = URL(string: complete), (1...900).contains(reply.expires_in),
              (1...reply.expires_in).contains(reply.interval) else { throw SimklFailure.invalid }
        return SimklDevice(userCode: reply.user_code, approval: url,
                            expires: now.addingTimeInterval(TimeInterval(reply.expires_in)),
                            deviceCode: reply.device_code, interval: reply.interval, clientID: clientID)
    }

    static func token(_ data: Data, clientID: String, now: Date) throws -> SimklGrant {
        guard data.count <= 65_536 else { throw SimklFailure.invalid }
        let result = try JSONDecoder().decode(TokenReply.self, from: data)
        guard result.scope == "media:read" else { throw SimklFailure.scope }
        guard result.token_type.lowercased() == "bearer", (1...31_536_000).contains(result.expires_in) else {
            throw SimklFailure.invalid
        }
        let value = SimklGrant(clientID: clientID, expires: now.addingTimeInterval(TimeInterval(result.expires_in)),
                               access: result.access_token, refresh: result.refresh_token)
        try value.validate()
        return value
    }

    private static func check(_ response: (Data,Int)) throws {
        if response.1 == 200 { return }
        if response.1 == 429 { throw SimklFailure.rateLimited }
        if let error = try? JSONDecoder().decode(ErrorReply.self, from: response.0) {
            switch error.error {
            case "invalid_client": throw SimklFailure.client
            case "invalid_grant": throw SimklFailure.disconnected
            case "expired_token": throw SimklFailure.expired
            case "access_denied": throw SimklFailure.denied
            default: break
            }
        }
        throw SimklFailure.unavailable
    }

    static func poll(_ device: SimklDevice, now: () -> Date, wait: (Int) async throws -> Void,
                     canPoll: () async -> Bool = { true },
                     discardLate: (SimklGrant) async -> Void = { _ in },
                     send: (URLRequest) async throws -> (Data, Int)) async throws -> SimklGrant {
        var interval = device.interval
        while now() < device.expires {
            try Task.checkCancellation()
            let remaining = Int(ceil(device.expires.timeIntervalSince(now())))
            guard remaining > 0 else { break }
            try await wait(min(interval, remaining))
            try Task.checkCancellation()
            guard now() < device.expires else { break }
            guard await canPoll() else { continue }
            try Task.checkCancellation()
            let reply = try await send(pollRequest(device))
            if reply.1 == 400, let error = try? JSONDecoder().decode(ErrorReply.self, from: reply.0) {
                if error.error == "authorization_pending" { continue }
                if error.error == "slow_down" { interval = min(900, interval + 5); continue }
            }
            try check(reply)
            let grant = try token(reply.0, clientID: device.clientID, now: now())
            if Task.isCancelled || now() >= device.expires {
                await discardLate(grant)
                try Task.checkCancellation()
                throw SimklFailure.expired
            }
            return grant
        }
        throw SimklFailure.expired
    }

    public static func begin(clientID: String) async throws -> SimklDevice {
        let start = Date()
        let result = try await send(startRequest(clientID: clientID))
        try check(result)
        return try device(result.0, clientID: clientID, now: start)
    }

    public static func authorize(_ device: SimklDevice, canPoll: () async -> Bool) async throws -> SimklGrant {
        try await poll(device, now: Date.init,
                       wait: { try await Task.sleep(nanoseconds: UInt64($0) * 1_000_000_000) },
                       canPoll: canPoll, discardLate: { grant in
            // Best effort only. A cancelled parent must not cancel cleanup.
            let cleanup = Task { try? await revoke(grant) }
            await cleanup.value
        }, send: send)
    }

    public static func refresh(_ grant: SimklGrant) async throws -> SimklGrant {
        let result = try await send(refreshRequest(grant))
        try check(result)
        return try token(result.0, clientID: grant.clientID, now: Date())
    }

    /// A 200 acknowledges the request, not the previous validity of the token.
    public static func revoke(_ grant: SimklGrant) async throws {
        try check(await send(revokeRequest(grant)))
    }

    private static func send(_ request: URLRequest) async throws -> (Data,Int) {
        guard let url = request.url, url.host == "api.simkl.com", url.scheme == "https",
              request.httpMethod == "POST", url.query == nil,
              ["/oauth2/device", "/oauth2/token", "/oauth2/revoke"].contains(url.path) else { throw SimklFailure.invalid }
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 25
        let session = URLSession(configuration: config, delegate: SyncTransport.NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        try Task.checkCancellation()
        #if canImport(Darwin)
        let (stream, response) = try await session.bytes(for: request)
        guard response.expectedContentLength <= 65_536 else { throw SimklFailure.invalid }
        var data = Data()
        for try await byte in stream {
            guard data.count < 65_536 else { throw SimklFailure.invalid }
            data.append(byte)
        }
        #else
        // FoundationNetworking has no URLSession.AsyncBytes on Swift 6.1.
        let (data, response) = try await session.data(for: request)
        #endif
        guard let http = response as? HTTPURLResponse, http.url == url, data.count <= 65_536 else {
            throw SimklFailure.invalid
        }
        return (data, http.statusCode)
    }
}
