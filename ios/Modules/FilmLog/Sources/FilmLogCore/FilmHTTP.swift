import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A single request, with no redirects, shared cookies, credentials or
/// disk cache. The serial delegate queue owns response state. Cancellation
/// can arrive from any executor, including before the task exists.
final class FilmHTTP: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    enum Limit: Error { case exceeded }
    typealias Reply = (data: Data, http: HTTPURLResponse)

    struct Buffer {
        let maximum: Int
        private(set) var data = Data()

        func validate(_ expected: Int64) throws {
            guard expected <= Int64(maximum) else { throw Limit.exceeded }
        }

        mutating func append(_ bytes: Data) throws {
            guard bytes.count <= maximum - data.count else { throw Limit.exceeded }
            data.append(bytes)
        }
    }

    private let lock = NSLock()
    private var cancelled = false
    private var task: URLSessionDataTask?
    private var continuation: CheckedContinuation<Reply, Error>?
    private var buffer: Buffer
    private var response: HTTPURLResponse?
    private var failure: Error?
    private let url: URL

    private init(url: URL, maximum: Int) {
        self.url = url
        buffer = Buffer(maximum: maximum)
    }

    static func send(_ request: URLRequest, maximum: Int,
                     configuration: URLSessionConfiguration = .ephemeral) async throws -> Reply {
        guard let url = request.url, url.scheme == "https", url.host?.isEmpty == false,
              url.user == nil, url.password == nil, url.fragment == nil,
              (1...8_000_000).contains(maximum) else { throw SyncReadError.invalidRequest }
        try Task.checkCancellation()
        let delegate = FilmHTTP(url: url, maximum: maximum)
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForResource = 30
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        return try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { reply in
                delegate.start(session.dataTask(with: request), reply)
            }
        }, onCancel: { delegate.cancel() })
    }

    private func start(_ request: URLSessionDataTask, _ reply: CheckedContinuation<Reply, Error>) {
        lock.lock()
        continuation = reply
        task = request
        let stopped = cancelled
        lock.unlock()
        if stopped { request.cancel() }
        else { request.resume() }
    }

    private func cancel() {
        lock.lock()
        cancelled = true
        let current = task
        lock.unlock()
        current?.cancel()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let http = response as? HTTPURLResponse, http.url == url, self.response == nil else {
            failure = SyncReadError.invalidResponse
            completionHandler(.cancel)
            return
        }
        self.response = http
        do {
            try buffer.validate(http.expectedContentLength)
            completionHandler(.allow)
        } catch {
            failure = http.statusCode == 200 ? error : SyncReadError.invalidResponse
            completionHandler(.cancel)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard failure == nil else { return }
        do { try buffer.append(data) }
        catch {
            failure = response?.statusCode == 200 ? error : SyncReadError.invalidResponse
            dataTask.cancel()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let stopped = cancelled
        let reply = continuation
        continuation = nil
        self.task = nil
        lock.unlock()
        if stopped { reply?.resume(throwing: CancellationError()) }
        else if let reason = failure ?? error { reply?.resume(throwing: reason) }
        else if let response { reply?.resume(returning: (buffer.data, response)) }
        else { reply?.resume(throwing: SyncReadError.invalidResponse) }
    }
}
