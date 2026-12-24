import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum BackupSyncError:Error,Equatable {case unsupportedResource,invalidResponse,httpStatus(Int),unexpectedNotModified,limit,redirect,invalidCredentials,busy}
public struct DAVResponse:Sendable {public let status:Int,etag:String?,data:Data;public init(status:Int,etag:String?,data:Data){self.status=status;self.etag=etag;self.data=data}}
public protocol DAVTransport:Sendable {func send(_ request:URLRequest) async throws -> DAVResponse}
/// Per-request ephemeral HTTPS transport. Reject all redirects and bound received bytes.
public struct BoundedDAVTransport:DAVTransport {
    public let maxBytes:Int
    public init(maxBytes:Int=100*1024*1024){self.maxBytes=max(1,min(maxBytes,100*1024*1024))}
    public func send(_ request:URLRequest) async throws -> DAVResponse {
        guard let url=request.url,let c=URLComponents(url:url,resolvingAgainstBaseURL:false),c.scheme?.lowercased()=="https",c.host?.isEmpty==false,c.user==nil,c.password==nil,c.query==nil,c.fragment==nil,WebDAVReadOnly.pathSegments(c.percentEncodedPath) != nil,let method=request.httpMethod,method=="GET" || (method=="PROPFIND" && request.value(forHTTPHeaderField:"Depth")=="1") else{throw BackupSyncError.unsupportedResource}
        let delegate=Transfer(limit:method=="PROPFIND" ? min(maxBytes,DAVBackupDirectory.maxBytes):maxBytes,statuses:method=="PROPFIND" ? [207]:[200,304])
        return try await delegate.start(request)
    }
    // Internal streaming primitive also used by the fixed-endpoint public catalog.
    // Authorization and URL policy remain in each caller.
    final class Transfer:NSObject,URLSessionDataDelegate,@unchecked Sendable {
        let limit:Int;let statuses:Set<Int>;var data=Data(),response:HTTPURLResponse?,failure:Error?,continuation:CheckedContinuation<DAVResponse,Error>?
        let lock=NSLock();var task:URLSessionDataTask?,cancelled=false
        private let resourceTimeout: TimeInterval
        init(limit:Int,statuses:Set<Int>,resourceTimeout:TimeInterval=120){self.limit=limit;self.statuses=statuses;self.resourceTimeout=resourceTimeout}
        func start(_ request:URLRequest) async throws -> DAVResponse {
            try await withTaskCancellationHandler(operation:{try await withCheckedThrowingContinuation{c in
                continuation=c;let config=URLSessionConfiguration.ephemeral;config.urlCache=nil;config.httpCookieStorage=nil;config.httpShouldSetCookies=false;config.urlCredentialStorage=nil;config.requestCachePolicy = .reloadIgnoringLocalCacheData;config.timeoutIntervalForResource=resourceTimeout
                let queue=OperationQueue();queue.maxConcurrentOperationCount=1
                let session=URLSession(configuration:config,delegate:self,delegateQueue:queue);let t=session.dataTask(with:request)
                lock.lock();task=t;let wasCancelled=cancelled;lock.unlock();t.resume();if wasCancelled{t.cancel()}
            }},onCancel:{self.lock.lock();self.cancelled=true;let t=self.task;self.lock.unlock();t?.cancel()})
        }
        func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping (URLRequest?)->Void){failure=BackupSyncError.redirect;completionHandler(nil)}
        func urlSession(_ session:URLSession,dataTask:URLSessionDataTask,didReceive response:URLResponse,completionHandler:@escaping (URLSession.ResponseDisposition)->Void){guard let r=response as? HTTPURLResponse else{failure=BackupSyncError.invalidResponse;completionHandler(.cancel);return};self.response=r;guard statuses.contains(r.statusCode) else{failure=(300...399).contains(r.statusCode) && r.statusCode != 304 ? BackupSyncError.redirect:BackupSyncError.httpStatus(r.statusCode);completionHandler(.cancel);return};guard r.expectedContentLength<=Int64(limit) else{failure=BackupSyncError.limit;completionHandler(.cancel);return};completionHandler(.allow)}
        func urlSession(_ session:URLSession,dataTask:URLSessionDataTask,didReceive data:Data){guard failure==nil else{return};guard data.count<=limit-self.data.count else{failure=BackupSyncError.limit;dataTask.cancel();return};self.data.append(data)}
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
    public func synchronize(dav:WebDAVReadOnly,segments:[String],account:String,credentials:DAVCredentials?=nil,receiptScope:UUID?=nil) async throws -> BackupSyncResult {
        guard !active else{throw BackupSyncError.busy};active=true;defer{active=false}
        do {
            try await store.requireSourceAvailable(account:account)
            guard segments.last?.lowercased().hasSuffix(".red")==true else{throw BackupSyncError.unsupportedResource}
            let resource=try dav.download(segments:segments).url!.absoluteString
            let key=Self.receiptKey(resource:resource,scope:receiptScope)
            let previous=receiptScope == nil ? nil : try await store.receipt(account:account,resource:key)
            var request=try dav.download(segments:segments,etag:previous);credentials?.authorize(&request)
            let response=try await fetch(request, account:account);try Task.checkCancellation()
            if response.status==304 {try await store.requireSourceAvailable(account:account);guard let previous,response.data.isEmpty,response.etag.map({$0==previous}) ?? true else{throw BackupSyncError.unexpectedNotModified};try await store.recordFailure(account:account,code:"SYNC_NOT_MODIFIED");return .notModified}
            guard response.status==200 else{throw BackupSyncError.httpStatus(response.status)}
            guard response.data.count<=BackupZIP.maxArchive else{throw BackupSyncError.limit}
            let preview=try ReedenBackup.read(response.data);try Task.checkCancellation()
            let tag=response.etag.flatMap{v -> String? in (try? dav.download(segments:segments,etag:v))==nil ? nil:v}
            let receipt=SyncReceipt(resource:key,etag:receiptScope == nil ? "" : (tag ?? ""))
            let result=try await store.apply(preview,account:account,receipt:receipt)
            return .imported(result)
        }catch{try? await store.recordFailure(account:account,code:Self.diagnosticCode(error));throw error}
    }
    // One restart of the same read-only object, before any decoding or writes.
    // Do not retry offline, 429, auth, validation, certificate or redirect failures.
    private func fetch(_ request: URLRequest, account: String) async throws -> DAVResponse {
        for attempt in 0...1 {
            try Task.checkCancellation()
            try await store.requireSourceAvailable(account: account)
            try Task.checkCancellation()
            do {
                let response = try await transport.send(request)
                guard response.status == 200 || response.status == 304 else {
                    throw BackupSyncError.httpStatus(response.status)
                }
                return response
            } catch {
                try Task.checkCancellation()
                guard attempt == 0, Self.canRetry(error) else { throw error }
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

    static func receiptKey(resource:String,scope:UUID?)->String {resource+"\n"+(scope?.uuidString ?? "uncached")}
    public static func diagnosticCode(_ error:Error)->String {
        if error is CancellationError || (error as? URLError)?.code == .cancelled{return "SYNC_CANCELLED"}
        if let network = error as? URLError {
            switch network.code {
            case .notConnectedToInternet, .dataNotAllowed: return "SYNC_OFFLINE"
            case .timedOut, .networkConnectionLost: return "SYNC_INTERRUPTED"
            default: return "SYNC_FAILED"
            }
        }
        if let e=error as? ReedenError{return e == .unsupportedPrivacyState ? "SYNC_PRIVACY_UNSUPPORTED":e == .sourceHeld ? "SYNC_SOURCE_HELD":"SYNC_FORMAT_INVALID"};if error is DAVError{return "SYNC_CONFIG_INVALID"};if error is DAVDirectoryError{return "SYNC_DIRECTORY_INVALID"}
        guard let error=error as? BackupSyncError else{return "SYNC_FAILED"}
        switch error{case .httpStatus(401),.httpStatus(403):return "SYNC_AUTH_REQUIRED";case .httpStatus(404):return "SYNC_RESOURCE_MISSING";case .httpStatus(429):return "SYNC_RATE_LIMIT";case .httpStatus(let status) where (500...599).contains(status):return "SYNC_SERVER_ERROR";case .redirect:return "SYNC_REDIRECT_DENIED";case .limit:return "SYNC_DOWNLOAD_LIMIT";case .unsupportedResource,.invalidCredentials:return "SYNC_CONFIG_INVALID";default:return "SYNC_FAILED"}
    }
}
