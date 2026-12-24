import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum DAVError: Error { case invalidEndpoint, invalidPath, invalidETag }
/// Read-only request construction. Transport and explicit authorization live in BackupSync.
public struct WebDAVReadOnly: Sendable {
    public let root: URL
    public init(root: URL) throws {
        guard let c = URLComponents(url:root,resolvingAgainstBaseURL:false), c.scheme?.lowercased() == "https", let host = c.host, !host.isEmpty, c.user == nil, c.password == nil, c.query == nil, c.fragment == nil, c.percentEncodedPath.hasSuffix("/"), Self.pathSegments(c.percentEncodedPath) != nil else { throw DAVError.invalidEndpoint }
        self.root = root
    }
    static func pathSegments(_ path:String)->[String]? {
        guard path.hasPrefix("/"),path.utf8.count<=4096 else{return nil}
        if path=="/" {return []}
        var parts=path.dropFirst().split(separator:"/",omittingEmptySubsequences:false).map(String.init)
        if parts.last=="" {parts.removeLast()}
        var result:[String]=[]
        for part in parts {guard let decoded=part.removingPercentEncoding,validSegment(decoded) else{return nil};result.append(decoded)}
        return result
    }
    static func validSegment(_ value:String)->Bool {
        !value.isEmpty && value != "." && value != ".." && value.utf8.count<=1024 && !value.contains("/") && !value.contains("\\") && !value.contains("%") && !value.unicodeScalars.contains(where:{CharacterSet.controlCharacters.contains($0)})
    }
    public func list() -> URLRequest {
        var r = URLRequest(url:root); r.httpMethod = "PROPFIND"; r.timeoutInterval = 30
        r.setValue("1",forHTTPHeaderField:"Depth"); r.setValue("application/xml; charset=utf-8",forHTTPHeaderField:"Content-Type")
        r.httpBody = Data("<D:propfind xmlns:D=\"DAV:\"><D:prop><D:getetag/><D:getlastmodified/><D:getcontentlength/><D:resourcetype/></D:prop></D:propfind>".utf8)
        return r
    }
    static func validETag(_ value:String)->Bool {
        guard value.utf8.count<=1024 else{return false};let tag=value.hasPrefix("W/") ? String(value.dropFirst(2)):value
        guard tag.first=="\"",tag.last=="\"",tag.count>=2 else{return false}
        return tag.dropFirst().dropLast().utf8.allSatisfy{ $0==33 || (35...126).contains($0) || $0>=128 }
    }
    public func download(segments: [String], etag: String? = nil) throws -> URLRequest {
        guard !segments.isEmpty,segments.count<=64,segments.allSatisfy(Self.validSegment),segments.map({$0.utf8.count}).reduce(0,+)<=4096 else{throw DAVError.invalidPath}
        var url = root
        for segment in segments { url.appendPathComponent(segment) }
        var r = URLRequest(url:url); r.httpMethod = "GET"; r.timeoutInterval = 30
        if let etag { guard Self.validETag(etag) else { throw DAVError.invalidETag }; r.setValue(etag,forHTTPHeaderField:"If-None-Match") }
        return r
    }
}
