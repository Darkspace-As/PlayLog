import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum CloudLane: String, CaseIterable, Codable, Sendable {
    case games, books, film
    var filename: String {
        switch self {
        case .games: "PlayLog.gamerelay"
        case .books: "BookLog.booklogsync"
        case .film: "FilmLog.filmlogsync"
        }
    }
    var service: String { "app.darkspace.playlog.\(rawValue).mailbox.v1" }
}

enum CloudFailure: String, Error, Codable, Sendable {
    case configuration, authentication, incompatible, altered, conflict, disappeared, stale, temporary, storage, localChange
}

/// Only the device-local secret store holds this record. The app-specific
/// binding is opaque to the transport. It is never sent to the server.
struct CloudAccount: Codable, Sendable {
    let lane: CloudLane
    let grant: UUID
    let binding: Data
    let directory: String
    let username: String
    let access: String
    let passphrase: String

    func endpoint() throws -> URL {
        guard (1...4096).contains(binding.count) else { throw CloudFailure.configuration }
        return try Self.endpoint(lane: lane, directory: directory, username: username,
                                 access: access, passphrase: passphrase)
    }

    static func endpoint(lane: CloudLane, directory: String, username: String,
                         access: String, passphrase: String) throws -> URL {
        let clean = CharacterSet.controlCharacters.union(.whitespacesAndNewlines)
        guard (1...1024).contains(directory.utf8.count),
              !directory.contains("\\"), directory.rangeOfCharacter(from: clean) == nil,
              let parts = URLComponents(string: directory), parts.scheme?.lowercased() == "https",
              let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil,
              parts.query == nil, parts.fragment == nil, (1...65535).contains(parts.port ?? 443),
              parts.path.hasPrefix("/"), parts.path.hasSuffix("/"),
              !parts.path.contains("\\"), !parts.path.contains("%"), !parts.path.contains("//"),
              !parts.path.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }),
              !parts.percentEncodedPath.lowercased().contains("%2f"),
              parts.path.rangeOfCharacter(from: .controlCharacters) == nil,
              let base = parts.url, !username.contains(":"), username.utf8.count <= 256,
              access.utf8.count <= 1024,
              [username, access].allSatisfy({
                  !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                  $0.rangeOfCharacter(from: .controlCharacters) == nil
              }),
              access.precomposedStringWithCanonicalMapping != passphrase.precomposedStringWithCanonicalMapping
        else { throw CloudFailure.configuration }
        return base.appendingPathComponent(lane.filename, isDirectory: false)
    }
}

struct CloudResponse: Sendable {
    let status: Int
    let tag: String?
    let bytes: Data
    var allowsRevalidation = false
    var retryAfter: Date?
}

/// Only a bounded retry date crosses the transport boundary. A server
/// cannot provide a replacement endpoint or change the user's interval.
struct CloudRetry: Error, Sendable {
    let until: Date

    static func parse(_ header: String?, now: Date) -> Date? {
        guard let header, header.utf8.count <= 64 else { return nil }
        let value = header.trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty else { return nil }
        let seconds: TimeInterval
        if value.utf8.allSatisfy({ (48...57).contains($0) }) {
            // Saturate while reading digits so even a huge integer cannot wrap.
            seconds = Double(value.utf8.reduce(0) { min(86_400, $0 * 10 + Int($1 - 48)) })
        } else {
            let parser = DateFormatter()
            parser.locale = Locale(identifier: "en_US_POSIX")
            parser.timeZone = TimeZone(secondsFromGMT: 0)
            parser.calendar = Calendar(identifier: .gregorian)
            parser.isLenient = false
            // HTTP-date recipients also accept RFC 850 and asctime dates.
            // Restrict two-digit years to the rolling 100-year window.
            parser.twoDigitStartDate = parser.calendar.date(byAdding: .year, value: -50, to: now)
            var candidate = value
            if value.contains(",") {
                parser.dateFormat = value.prefix(4).last == ","
                    ? "EEE, dd MMM yyyy HH:mm:ss 'GMT'" : "EEEE, dd-MMM-yy HH:mm:ss 'GMT'"
            } else {
                parser.dateFormat = "EEE MMM d HH:mm:ss yyyy"
                if value.utf8.count == 24, value.dropFirst(7).hasPrefix("  ") {
                    candidate = String(value.prefix(8)) + value.dropFirst(9)
                }
            }
            guard let date = parser.date(from: candidate), parser.string(from: date) == candidate else { return nil }
            seconds = date.timeIntervalSince(now)
        }
        guard seconds > 0 else { return nil }
        return now.addingTimeInterval(min(seconds, 86_400))
    }
}

protocol CloudTransport: Sendable {
    func send(_ request: URLRequest, limit: Int) async throws -> CloudResponse
}

/// A single rolling encrypted object per module. A weak or missing validator
/// cannot authorize replacement. There is no unconditional PUT or DELETE.
struct CloudMailbox: Sendable {
    struct Object: Sendable {
        let tag: String
        let bytes: Data
        let lane: CloudLane
        let grant: UUID
        let reusable: Bool

        func belongs(to account: CloudAccount) -> Bool {
            lane == account.lane && grant == account.grant
        }
    }
    // No disk or plaintext cache. At most one authenticated ciphertext per
    // app survives an idle cycle, and only for this grant.
    static let memoryLimit = 4_000_000
    let account: CloudAccount
    let limit: Int
    let transport: any CloudTransport

    private func request() throws -> URLRequest {
        var request = URLRequest(url: try account.endpoint(), cachePolicy: .reloadIgnoringLocalCacheData,
                                 timeoutInterval: 10)
        let credential = Data((account.username + ":" + account.access).utf8).base64EncodedString()
        request.httpShouldHandleCookies = false
        request.setValue("Basic " + credential, forHTTPHeaderField: "Authorization")
        request.setValue("no-store, no-cache", forHTTPHeaderField: "Cache-Control")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        return request
    }

    private func failure(_ response: CloudResponse) -> any Error {
        if [429, 503].contains(response.status), let until = response.retryAfter {
            return CloudRetry(until: until)
        }
        return failure(response.status)
    }

    private func failure(_ status: Int) -> CloudFailure {
        switch status {
        case 401, 403: return .authentication
        case 408, 423, 429, 500...599: return .temporary
        case 409, 412: return .stale
        default: return .incompatible
        }
    }

    private func valid(_ tag: String) -> Bool {
        let bytes = tag.utf8
        return (3...512).contains(bytes.count) && bytes.first == 34 && bytes.last == 34 &&
            bytes.dropFirst().dropLast().allSatisfy { $0 == 33 || (35...126).contains($0) }
    }

    func fetch(revalidating previous: Object? = nil, allowReuse: Bool = false) async throws -> Object? {
        try Task.checkCancellation()
        var download = try request()
        var candidate: Object?
        if allowReuse {
            download.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
            if let previous, previous.reusable, previous.belongs(to: account),
               !previous.bytes.isEmpty, previous.bytes.count <= min(limit, Self.memoryLimit), valid(previous.tag) {
                download.setValue(previous.tag, forHTTPHeaderField: "If-None-Match")
                candidate = previous
            }
        }
        let response = try await transport.send(download, limit: limit)
        try Task.checkCancellation()
        if response.status == 404 { return nil }
        if response.status == 304 {
            // If-None-Match can compare weakly. Only an exact strong returned
            // validator may later serve as the If-Match precondition.
            guard let candidate, candidate.tag == response.tag, response.bytes.isEmpty else {
                throw CloudFailure.incompatible
            }
            return Object(tag: candidate.tag, bytes: candidate.bytes, lane: account.lane,
                          grant: account.grant, reusable: response.allowsRevalidation)
        }
        guard response.status == 200 else { throw failure(response) }
        guard let tag = response.tag, valid(tag), !response.bytes.isEmpty, response.bytes.count <= limit,
              candidate?.tag != tag || candidate?.bytes == response.bytes else {
            throw CloudFailure.incompatible
        }
        return Object(tag: tag, bytes: response.bytes, lane: account.lane, grant: account.grant,
                      reusable: allowReuse && response.allowsRevalidation && response.bytes.count <= Self.memoryLimit)
    }

    func put(_ bytes: Data, replacing prior: Object?) async throws {
        guard try await putIfCurrent(bytes, replacing: prior) else { throw CloudFailure.stale }
    }

    /// Only a failed HTTP precondition warrants re-reading a new version.
    /// Other write failures, including 409 and lost replies, propagate.
    func putIfCurrent(_ bytes: Data, replacing prior: Object?) async throws -> Bool {
        guard !bytes.isEmpty, bytes.count <= limit else { throw CloudFailure.incompatible }
        var upload = try request()
        upload.httpMethod = "PUT"
        upload.httpBody = bytes
        upload.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        if let prior {
            guard prior.belongs(to: account), valid(prior.tag) else { throw CloudFailure.incompatible }
            upload.setValue(prior.tag, forHTTPHeaderField: "If-Match")
        } else {
            upload.setValue("*", forHTTPHeaderField: "If-None-Match")
        }
        try Task.checkCancellation()
        let response = try await transport.send(upload, limit: 64 * 1024)
        try Task.checkCancellation()
        if response.status == 412 { return false }
        guard [200, 201, 204].contains(response.status) else { throw failure(response) }
        return true
    }
}

struct CloudHTTPS: CloudTransport {
    var allowsCellularAccess = true
    func send(_ request: URLRequest, limit: Int) async throws -> CloudResponse {
        guard let url = request.url, url.scheme?.lowercased() == "https", limit > 0 else {
            throw CloudFailure.configuration
        }
        let config = URLSessionConfiguration.ephemeral
        config.allowsCellularAccess = allowsCellularAccess
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 15
        let delegate = Receiver(url: url, limit: limit)
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let task = session.dataTask(with: request)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                delegate.begin(task, continuation)
            }
        } onCancel: { delegate.stop() }
    }

    // One serial delegate queue owns the buffer. Only begin, stop and
    // completion share the task and continuation across executors.
    private final class Receiver: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        let url: URL
        let limit: Int
        private var http: HTTPURLResponse?
        private var body = Data()
        private var invalid = false
        private let lock = NSLock()
        private var running: URLSessionDataTask?
        private var stopped = false
        private var reply: CheckedContinuation<CloudResponse, Error>?

        init(url: URL, limit: Int) { self.url = url; self.limit = limit }

        func begin(_ task: URLSessionDataTask, _ reply: CheckedContinuation<CloudResponse, Error>) {
            lock.lock()
            guard !stopped else {
                lock.unlock()
                task.cancel()
                reply.resume(throwing: CancellationError())
                return
            }
            running = task
            self.reply = reply
            task.resume()
            lock.unlock()
        }

        func stop() {
            lock.lock()
            stopped = true
            let task = running
            lock.unlock()
            task?.cancel()
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            invalid = true
            completionHandler(nil)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
            guard let value = response as? HTTPURLResponse, value.url == url, http == nil,
                  value.expectedContentLength <= Int64(limit),
                  value.value(forHTTPHeaderField: "Content-Range") == nil,
                  (value.value(forHTTPHeaderField: "Content-Encoding") ?? "identity").lowercased() == "identity"
            else { invalid = true; completionHandler(.cancel); return }
            http = value
            completionHandler(.allow)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            guard !invalid, data.count <= limit - body.count else { invalid = true; dataTask.cancel(); return }
            body.append(data)
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            lock.lock()
            let result = reply, cancelled = stopped
            reply = nil
            running = nil
            lock.unlock()
            if cancelled { result?.resume(throwing: CancellationError()) }
            else if invalid { result?.resume(throwing: CloudFailure.incompatible) }
            else if let error { result?.resume(throwing: error) }
            else if let http {
                let control = http.value(forHTTPHeaderField: "Cache-Control")?.lowercased() ?? ""
                let vary = http.value(forHTTPHeaderField: "Vary") ?? ""
                result?.resume(returning: CloudResponse(status: http.statusCode,
                    tag: http.value(forHTTPHeaderField: "ETag"), bytes: body,
                    allowsRevalidation: !control.contains("no-store") && !vary.contains("*"),
                    retryAfter: [429, 503].contains(http.statusCode)
                        ? CloudRetry.parse(http.value(forHTTPHeaderField: "Retry-After"), now: Date()) : nil))
            } else { result?.resume(throwing: CloudFailure.temporary) }
        }
    }
}
