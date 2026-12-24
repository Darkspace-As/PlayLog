import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum BackupSyncError:Error,Equatable {case unsupportedResource,invalidResponse,httpStatus(Int),unexpectedNotModified,limit,redirect,invalidCredentials,busy,unrelatedLibrary}
public struct DAVResponse:Sendable {public let status:Int,etag:String?,data:Data;public init(status:Int,etag:String?,data:Data){self.status=status;self.etag=etag;self.data=data}}
public protocol DAVTransport:Sendable {func send(_ request:URLRequest) async throws -> DAVResponse}
/// Per-request ephemeral HTTPS transport. Reject all redirects and bound received bytes.
public struct BoundedDAVTransport:DAVTransport {
    public let maxBytes:Int
    public init(maxBytes:Int=100*1024*1024){self.maxBytes=max(1,min(maxBytes,100*1024*1024))}
    public func send(_ request:URLRequest) async throws -> DAVResponse {
        try await send(request, progress: nil)
    }
    func send(_ request: URLRequest, progress: (@Sendable (Int, Int?) -> Void)?) async throws -> DAVResponse {
        guard let url=request.url,let c=URLComponents(url:url,resolvingAgainstBaseURL:false),c.scheme?.lowercased()=="https",c.host?.isEmpty==false,c.user==nil,c.password==nil,c.query==nil,c.fragment==nil,WebDAVReadOnly.pathSegments(c.percentEncodedPath) != nil,let method=request.httpMethod,method=="GET" || (method=="PROPFIND" && request.value(forHTTPHeaderField:"Depth")=="1") else{throw BackupSyncError.unsupportedResource}
        let delegate=Transfer(limit:method=="PROPFIND" ? min(maxBytes,DAVBackupDirectory.maxBytes):maxBytes,statuses:method=="PROPFIND" ? [207]:[200,304],progress:progress)
        return try await delegate.start(request)
    }
    // Internal streaming primitive also used by the fixed-endpoint public catalog.
    // Authorization and URL policy remain in each caller.
    final class Transfer:NSObject,URLSessionDataDelegate,@unchecked Sendable {
        let limit:Int;let statuses:Set<Int>;var data=Data(),response:HTTPURLResponse?,failure:Error?,continuation:CheckedContinuation<DAVResponse,Error>?
        let lock=NSLock();var task:URLSessionDataTask?,cancelled=false
        private let resourceTimeout: TimeInterval
        private let progress: (@Sendable (Int, Int?) -> Void)?
        private var reported = 0
        init(limit: Int, statuses: Set<Int>, resourceTimeout: TimeInterval = 120,
             progress: (@Sendable (Int, Int?) -> Void)? = nil) {
            self.limit = limit
            self.statuses = statuses
            self.resourceTimeout = resourceTimeout
            self.progress = progress
        }
        func start(_ request:URLRequest) async throws -> DAVResponse {
            try await withTaskCancellationHandler(operation:{try await withCheckedThrowingContinuation{c in
                continuation=c;let config=URLSessionConfiguration.ephemeral;config.urlCache=nil;config.httpCookieStorage=nil;config.httpShouldSetCookies=false;config.urlCredentialStorage=nil;config.requestCachePolicy = .reloadIgnoringLocalCacheData;config.timeoutIntervalForResource=resourceTimeout
                let queue=OperationQueue();queue.maxConcurrentOperationCount=1
                let session=URLSession(configuration:config,delegate:self,delegateQueue:queue);let t=session.dataTask(with:request)
                lock.lock();task=t;let wasCancelled=cancelled;lock.unlock();if wasCancelled{t.cancel()}else{t.resume()}
            }},onCancel:{self.lock.lock();self.cancelled=true;let t=self.task;self.lock.unlock();t?.cancel()})
        }
        func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping (URLRequest?)->Void){failure=BackupSyncError.redirect;completionHandler(nil)}
        func urlSession(_ session:URLSession,dataTask:URLSessionDataTask,didReceive response:URLResponse,completionHandler:@escaping (URLSession.ResponseDisposition)->Void){guard let r=response as? HTTPURLResponse else{failure=BackupSyncError.invalidResponse;completionHandler(.cancel);return};self.response=r;guard statuses.contains(r.statusCode) else{failure=(300...399).contains(r.statusCode) && r.statusCode != 304 ? BackupSyncError.redirect:BackupSyncError.httpStatus(r.statusCode);completionHandler(.cancel);return};guard r.expectedContentLength<=Int64(limit) else{failure=BackupSyncError.limit;completionHandler(.cancel);return};completionHandler(.allow)}
        func urlSession(_ session:URLSession,dataTask:URLSessionDataTask,didReceive data:Data){guard failure==nil else{return};guard data.count<=limit-self.data.count else{failure=BackupSyncError.limit;dataTask.cancel();return};self.data.append(data)
            let expected = response.flatMap { $0.expectedContentLength > 0 ? Int($0.expectedContentLength) : nil }
            if self.data.count - reported >= 256 * 1024 || self.data.count == expected {
                reported = self.data.count
                progress?(reported, expected)
            }
        }
        func urlSession(_ session:URLSession,task:URLSessionTask,didCompleteWithError error:Error?){defer{continuation=nil;session.finishTasksAndInvalidate()};if let error=failure ?? error {continuation?.resume(throwing:error)}else if let response{continuation?.resume(returning:DAVResponse(status:response.statusCode,etag:response.value(forHTTPHeaderField:"ETag"),data:data))}else{continuation?.resume(throwing:BackupSyncError.invalidResponse)}}
    }
}
public struct DAVCredentials:Sendable {
    private let header:String
    public init(username:String,password:String)throws {
        guard !username.isEmpty,!username.contains(":"),username.utf8.count+password.utf8.count<=4096,!username.unicodeScalars.contains(where:{CharacterSet.controlCharacters.contains($0)}),!password.unicodeScalars.contains(where:{CharacterSet.controlCharacters.contains($0)}) else{throw BackupSyncError.invalidCredentials}
        header="Basic "+Data((username+":"+password).utf8).base64EncodedString()
    }
    func authorize(_ request:inout URLRequest){request.setValue(header,forHTTPHeaderField:"Authorization")}
}
public enum BackupSyncResult:Sendable {case notModified,imported(ReedenImportResult)}
/// Only a user-selected .red backup object, not an assumed Reeden proprietary sync tree.
public actor BackupSynchronizer {
    private let store:ReedenStore,transport:any DAVTransport
    private var active=false
    public init(store:ReedenStore,transport:any DAVTransport=BoundedDAVTransport()){self.store=store;self.transport=transport}
    public func synchronize(dav:WebDAVReadOnly,segments:[String],account:String,credentials:DAVCredentials?=nil,receiptScope:UUID?=nil,
                            forceDownload: Bool = false,
                            progress: (@Sendable (BackupSyncProgress) -> Void)? = nil) async throws -> BackupSyncResult {
        try await synchronizeChecked(dav: dav, segments: segments, account: account, credentials: credentials,
                                     receiptScope: receiptScope, forceDownload: forceDownload, progress: progress,
                                     backgroundCheck: nil, commitCheck: nil)
    }

    /// Automatic foreground reads keep the normal foreground limits and one
    /// transient retry. Re-check live consent for every attempt and commit.
    public func synchronizeForeground(_ settings: DAVConnectionSettings, location: BookArchiveLocation,
                                      account: String, load: @escaping @Sendable (String) throws -> DAVConnectionSettings?,
                                      progress: (@Sendable (BackupSyncProgress) -> Void)? = nil) async throws -> BackupSyncResult {
        try await synchronizeSaved(settings, location: location, account: account, automatic: true,
                                   forceDownload: false, load: load, progress: progress)
    }

    /// A manual refresh of a saved resource must also stop if its credential
    /// is removed. One-off user-selected reads use synchronize as before.
    public func synchronizeSaved(_ settings: DAVConnectionSettings, location: BookArchiveLocation,
                                 account: String, automatic: Bool, forceDownload: Bool,
                                 load: @escaping @Sendable (String) throws -> DAVConnectionSettings?,
                                 progress: (@Sendable (BackupSyncProgress) -> Void)? = nil) async throws -> BackupSyncResult {
        guard let url = URL(string: settings.root) else { throw DAVError.invalidEndpoint }
        let grant: BookBackgroundGrant
        if automatic {
            guard !forceDownload, let existing = settings.foregroundGrant,
                  try settings.allowsForegroundRefresh(at: location) else { throw CancellationError() }
            grant = existing
        } else {
            grant = try BookBackgroundGrant(location: location, scope: settings.receiptScope)
        }
        try await store.confirmReadTarget(grant, location: location)
        let check: @Sendable () throws -> Void = {
            try Task.checkCancellation()
            let current = try load(grant.archive)
            if automatic {
                try settings.confirmAuthorization(current: current, at: location, background: false)
            } else {
                guard let current, current.receiptScope == settings.receiptScope,
                      current.sameResourceAndAuthorization(as: settings), try grant.matchesFile(location: location)
                else { throw CancellationError() }
            }
        }
        try check()
        let dav = try WebDAVReadOnly(root: url)
        let credentials = settings.user.isEmpty && settings.password.isEmpty ? nil :
            try DAVCredentials(username: settings.user, password: settings.password)
        return try await synchronizeChecked(dav: dav, segments: settings.path.components(separatedBy: "/"),
            account: account, credentials: credentials, receiptScope: settings.receiptScope, forceDownload: forceDownload,
            progress: progress, backgroundCheck: nil, commitCheck: check,
            avoidCellular: automatic && !settings.allowsCellularForAutomatic,
            pauseKey: settings.automaticPauseKey, automatic: automatic)
    }

    func synchronizeChecked(dav: WebDAVReadOnly, segments: [String], account: String,
                            credentials: DAVCredentials?, receiptScope: UUID?, forceDownload: Bool,
                            progress: (@Sendable (BackupSyncProgress) -> Void)?,
                            backgroundCheck: (@Sendable () async throws -> Void)?,
                            commitCheck: (@Sendable () throws -> Void)?, avoidCellular: Bool = false,
                            pauseKey: String? = nil, automatic: Bool = false) async throws -> BackupSyncResult {
        guard !active else{throw BackupSyncError.busy};active=true;defer{active=false}
        let background = backgroundCheck != nil
        do {
            try Task.checkCancellation()
            progress?(.checking)
            let checkpoint = try await store.importCheckpoint(account: account)
            guard segments.last?.lowercased().hasSuffix(".red")==true else{throw BackupSyncError.unsupportedResource}
            guard let resource = try dav.download(segments: segments).url?.absoluteString else {
                throw BackupSyncError.unsupportedResource
            }
            let key=Self.receiptKey(resource:resource,scope:receiptScope)
            if let pauseKey, automatic, try await store.receipt(account: account, resource: pauseKey) != nil {
                throw CancellationError()
            }
            let previous=receiptScope == nil || forceDownload ? nil : try await store.receipt(account:account,resource:key)
            var request=try dav.download(segments:segments,etag:previous);credentials?.authorize(&request)
            if avoidCellular { request.allowsCellularAccess = false }
            let response: DAVResponse
            do {
                response = try await fetch(request, account: account, progress: progress,
                                           backgroundCheck: backgroundCheck, foregroundCheck: background ? nil : commitCheck)
            } catch BackupSyncError.httpStatus(let status) where status == 401 || status == 403 {
                if let pauseKey, let commitCheck {
                    try Task.checkCancellation()
                    try await backgroundCheck?()
                    try await store.pauseDeniedConnection(account: account, key: pauseKey, expected: checkpoint, check: commitCheck)
                }
                throw BackupSyncError.httpStatus(status)
            }
            try Task.checkCancellation()
            try await backgroundCheck?()
            if !background { try commitCheck?() }
            if response.status == 304 {
                guard let previous, response.data.isEmpty, response.etag.map({ $0 == previous }) ?? true
                else { throw BackupSyncError.unexpectedNotModified }
                try await store.acceptNotModified(account: account, key: key, etag: previous, expected: checkpoint, background: background, commitCheck: commitCheck, clearPause: automatic ? nil : pauseKey)
                return .notModified
            }
            guard response.status==200 else{throw BackupSyncError.httpStatus(response.status)}
            guard response.data.count <= (background ? BookBackgroundWorker.maxBytes : BackupZIP.maxArchive) else{throw BackupSyncError.limit}
            progress?(.decoding)
            try Task.checkCancellation()
            let preview = try ReedenBackup.read(response.data, background: background)
            try Task.checkCancellation()
            try await backgroundCheck?()
            let tag=response.etag.flatMap{v -> String? in (try? dav.download(segments:segments,etag:v))==nil ? nil:v}
            let receipt=SyncReceipt(resource:key,etag:receiptScope == nil ? "" : (tag ?? ""), clearPause: automatic ? nil : pauseKey)
            let result = try await store.applyChecked(preview, account: account, receipt: receipt,
                                                      expected: checkpoint, background: background, commitCheck: commitCheck, progress: progress)
            return .imported(result)
        } catch {
            let tooLarge = (error as? BackupSyncError) == .limit || (error as? ReedenError) == .sizeLimit
            let code = background && tooLarge ? "SYNC_BACKGROUND_LIMIT" : Self.diagnosticCode(error)
            try? await store.recordFailure(account: account, code: code)
            throw error
        }
    }
    // One restart of the same read-only object, before any decoding or writes.
    // Do not retry offline, 429, auth, validation, certificate or redirect failures.
    private func fetch(_ request: URLRequest, account: String,
                       progress: (@Sendable (BackupSyncProgress) -> Void)?,
                       backgroundCheck: (@Sendable () async throws -> Void)?,
                       foregroundCheck: (@Sendable () throws -> Void)?) async throws -> DAVResponse {
        for attempt in 0...1 {
            try Task.checkCancellation()
            try await store.requireSourceAvailable(account: account)
            try await backgroundCheck?()
            try foregroundCheck?()
            try Task.checkCancellation()
            do {
                progress?(.downloading(attempt: attempt + 1, bytes: 0, expected: nil))
                try Task.checkCancellation()
                let response: DAVResponse
                if let bounded = transport as? BoundedDAVTransport {
                    response = try await bounded.send(request) { bytes, expected in
                        progress?(.downloading(attempt: attempt + 1, bytes: bytes, expected: expected))
                    }
                } else {
                    response = try await transport.send(request)
                }
                try Task.checkCancellation()
                guard response.status == 200 || response.status == 304 else {
                    throw BackupSyncError.httpStatus(response.status)
                }
                return response
            } catch {
                try Task.checkCancellation()
                guard backgroundCheck == nil, attempt == 0, Self.canRetry(error) else { throw error }
                progress?(.retrying)
                try await Task.sleep(for: .seconds(1))
            }
        }
        throw BackupSyncError.invalidResponse
    }

    static func canRetry(_ error: Error) -> Bool {
        if let network = error as? URLError {
            return network.code == .timedOut || network.code == .networkConnectionLost
        }
        if let failure = error as? BackupSyncError, case .httpStatus(let code) = failure {
            return [502, 503, 504].contains(code)
        }
        return false
    }

    static func receiptKey(resource: String, scope: UUID?) -> String {
        guard let scope else { return "uncached" }
        #if canImport(CryptoKit)
        let scoped = resource + "\n" + scope.uuidString
        // On Apple devices keep the server path out of SQLite. The scope is
        // rotated on every authorization change. Older keys simply miss once.
        return "v2:" + Data(SHA256.hash(data: Data(scoped.utf8))).base64EncodedString()
        #else
        // Portable test builds have no persisted Keychain connection. Process-
        // local cache misses after restart simply require a full revalidation.
        return "transient:" + scope.uuidString + ":" + String(resource.hashValue, radix: 16)
        #endif
    }
    public static func diagnosticCode(_ error:Error)->String {
        if error is CancellationError || (error as? URLError)?.code == .cancelled{return "SYNC_CANCELLED"}
        if let network = error as? URLError {
            switch network.code {
            case .notConnectedToInternet, .dataNotAllowed: return "SYNC_OFFLINE"
            case .timedOut, .networkConnectionLost: return "SYNC_INTERRUPTED"
            default: return "SYNC_FAILED"
            }
        }
        if (error as? ReedenError) == .stalePlan { return "SYNC_STALE_PLAN" }
        if (error as? BackupSyncError) == .unrelatedLibrary { return "SYNC_LIBRARY_MISMATCH" }
        if let e=error as? ReedenError{return e == .unsupportedPrivacyState ? "SYNC_PRIVACY_UNSUPPORTED":e == .sourceHeld ? "SYNC_SOURCE_HELD":"SYNC_FORMAT_INVALID"};if error is DAVError{return "SYNC_CONFIG_INVALID"};if error is DAVDirectoryError{return "SYNC_DIRECTORY_INVALID"}
        guard let error=error as? BackupSyncError else{return "SYNC_FAILED"}
        switch error{case .httpStatus(401),.httpStatus(403):return "SYNC_AUTH_REQUIRED";case .httpStatus(404):return "SYNC_RESOURCE_MISSING";case .httpStatus(429):return "SYNC_RATE_LIMIT";case .httpStatus(let status) where (500...599).contains(status):return "SYNC_SERVER_ERROR";case .redirect:return "SYNC_REDIRECT_DENIED";case .limit:return "SYNC_DOWNLOAD_LIMIT";case .unsupportedResource,.invalidCredentials:return "SYNC_CONFIG_INVALID";default:return "SYNC_FAILED"}
    }
}

extension ReedenStore {
    func confirmReadTarget(_ grant: BookBackgroundGrant, location: BookArchiveLocation) throws {
        guard let exchangeIdentity, exchangeIdentity == (grant.device, grant.inode, grant.created),
              try location.activeURL().standardizedFileURL == URL(fileURLWithPath: archivePath).standardizedFileURL,
              try grant.matchesFile(location: location) else { throw CancellationError() }
    }
}
