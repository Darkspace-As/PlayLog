import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(CryptoKit)
import CryptoKit
#endif

extension SimklOAuth {
    public static let callbackScheme = "app.darkspace.filmlog"
    public static let redirect = callbackScheme + "://auth/simkl"

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    #if canImport(CryptoKit)
    public static func web(clientID: String, present: @MainActor (URL) async throws -> URL) async throws -> SimklGrant {
        var rng = SystemRandomNumberGenerator()
        func random() -> Data { Data((0..<32).map { _ in UInt8.random(in: 0...255, using: &rng) }) }
        return try await browser(clientID: clientID, nonce: random, digest: { Data(SHA256.hash(data: $0)) },
                                 now: Date.init, present: present, submit: send, discard: { grant in
            let cleanup = Task { try? await revoke(grant) }
            await cleanup.value
        })
    }
    #endif

    // Each invocation owns the verifier and processes at most one callback.
    // Neither value is persisted or returned to the view.
    static func browser(clientID: String, nonce: () -> Data, digest: (Data) -> Data, now: () -> Date,
                        present: @MainActor (URL) async throws -> URL,
                        submit: (URLRequest) async throws -> (Data, Int),
                        discard: (SimklGrant) async -> Void) async throws -> SimklGrant {
        guard validClient(clientID) else { throw SimklFailure.client }
        let verifier = base64URL(nonce()), state = base64URL(nonce())
        let challenge = base64URL(digest(Data(verifier.utf8)))
        guard verifier.count == 43, state.count == 43, verifier != state, challenge.count == 43,
              challenge != verifier else { throw SimklFailure.invalid }
        let expires = now().addingTimeInterval(600)
        var url = URLComponents()
        url.scheme = "https"
        url.host = "simkl.com"
        url.path = "/oauth2/authorize"
        url.queryItems = [.init(name: "client_id", value: clientID), .init(name: "redirect_uri", value: redirect),
                          .init(name: "response_type", value: "code"), .init(name: "scope", value: "media:read"),
                          .init(name: "state", value: state), .init(name: "code_challenge", value: challenge),
                          .init(name: "code_challenge_method", value: "S256")]
        guard let consent = url.url else { throw SimklFailure.invalid }
        try Task.checkCancellation()
        let callback = try await present(consent)
        try Task.checkCancellation()
        guard now() < expires else { throw SimklFailure.expired }
        let code = try received(callback, state: state)
        let request = try post("token", clientID: clientID, ["code":code, "grant_type":"authorization_code",
            "code_verifier":verifier, "redirect_uri":redirect])
        let reply = try await submit(request)
        do { try check(reply) }
        catch SimklFailure.disconnected { throw SimklFailure.expired }
        let (grant, scope) = try decodedGrant(reply.0, clientID: clientID, now: now())
        guard scope == "media:read", !Task.isCancelled, now() < expires else {
            await discard(grant)
            try Task.checkCancellation()
            if scope != "media:read" { throw SimklFailure.scope }
            throw SimklFailure.expired
        }
        return grant
    }

    static func received(_ callback: URL, state: String) throws -> String {
        guard callback.absoluteString.utf8.count <= 8_192,
              callback.absoluteString.hasPrefix(redirect + "?"),
              let parts = URLComponents(url: callback, resolvingAgainstBaseURL: false),
              parts.fragment == nil, let fields = parts.queryItems, (3...4).contains(fields.count) else {
            throw SimklFailure.invalid
        }
        var values = [String:String]()
        for item in fields {
            guard let value = item.value, !value.isEmpty, values.updateValue(value, forKey: item.name) == nil else {
                throw SimklFailure.invalid
            }
        }
        guard values["state"] == state, values["iss"] == "https://simkl.com" else { throw SimklFailure.invalid }
        if values["error"] != nil {
            guard values["code"] == nil, fields.count == 3 || values["error_description"] != nil else {
                throw SimklFailure.invalid
            }
            // Server-provided descriptions never reach logs or the UI.
            throw SimklFailure.denied
        }
        guard fields.count == 3, let code = values["code"], validSecret(code) else { throw SimklFailure.invalid }
        return code
    }
}
