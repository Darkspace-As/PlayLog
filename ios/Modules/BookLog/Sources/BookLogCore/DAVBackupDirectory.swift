import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(FoundationXML)
import FoundationXML
#endif

public enum DAVDirectoryError:Error,Equatable {case invalidXML,limit,duplicate}
public struct DAVBackupFile: Identifiable, Equatable, Sendable {
    public let name:String
    public let bytes:Int?
    public var id:String {name}
}
/// Backup discovery only, not the proprietary Reeden cloud protocol.
public struct DAVBackupDirectory:Sendable {
    public static let maxBytes=2*1024*1024
    public static let maxEntries=5000
    private let transport:any DAVTransport
    public init(transport:any DAVTransport=BoundedDAVTransport(maxBytes:maxBytes)){self.transport=transport}
    public func files(dav:WebDAVReadOnly,credentials:DAVCredentials?=nil) async throws->[DAVBackupFile] {
        var request=dav.list();credentials?.authorize(&request)
        let response=try await transport.send(request);try Task.checkCancellation()
        guard response.status==207 else{throw BackupSyncError.httpStatus(response.status)}
        return try Self.parse(response.data,dav:dav)
    }
    public static func parse(_ data:Data,dav:WebDAVReadOnly)throws->[DAVBackupFile] {
        guard data.count<=maxBytes else{throw DAVDirectoryError.limit}
        guard let xml=String(data:data,encoding:.utf8),!xml.contains("\0"),!xml.uppercased().contains("<!DOCTYPE"),!xml.uppercased().contains("<!ENTITY") else{throw DAVDirectoryError.invalidXML}
        let delegate=ListingParser();let parser=XMLParser(data:data);parser.shouldProcessNamespaces=true;parser.shouldResolveExternalEntities=false;parser.delegate=delegate
        guard parser.parse(),delegate.valid,delegate.rootSeen,delegate.stack.isEmpty else{throw delegate.failure ?? DAVDirectoryError.invalidXML}
        var files:[String:DAVBackupFile]=[:]
        for response in delegate.responses {
            guard let href=response.href,let name=childName(href,dav:dav),name.lowercased().hasSuffix(".red"),!response.collection,response.successfulType else{continue}
            let entry=DAVBackupFile(name:name,bytes:response.bytes)
            if let old=files[name],old != entry {throw DAVDirectoryError.duplicate}
            files[name]=entry
        }
        return files.values.sorted{$0.name<$1.name}
    }
    private static func childName(_ href:String,dav:WebDAVReadOnly)->String? {
        guard href.utf8.count<=4096,let root=URLComponents(url:dav.root,resolvingAgainstBaseURL:false),let base=WebDAVReadOnly.pathSegments(root.percentEncodedPath),let target=URLComponents(string:href),target.user==nil,target.password==nil,target.query==nil,target.fragment==nil else{return nil}
        if target.scheme != nil || target.host != nil {
            guard target.scheme?.lowercased()=="https",target.host?.lowercased()==root.host?.lowercased(),(target.port ?? 443)==(root.port ?? 443) else{return nil}
        }
        guard !target.percentEncodedPath.hasSuffix("/"),let parts=WebDAVReadOnly.pathSegments(target.percentEncodedPath),parts.count==base.count+1,Array(parts.dropLast())==base,let name=parts.last,(try? dav.download(segments:[name])) != nil else{return nil}
        return name
    }
}
private struct ListingResponse {
    var href:String?,collection=false,successfulType=false,bytes:Int?
}
private final class ListingParser:NSObject,XMLParserDelegate {
    var stack:[String]=[],responses:[ListingResponse]=[],rootSeen=false,valid=true,failure:DAVDirectoryError?
    private var current=ListingResponse(),propCollection=false,propType=false,propBytes:Int?,statusOK=false,text=""
    private func reject(_ parser:XMLParser,_ reason:DAVDirectoryError){valid=false;failure=reason;parser.abortParsing()}
    func parser(_ parser:XMLParser,didStartElement elementName:String,namespaceURI:String?,qualifiedName:String?,attributes:[String:String]) {
        if [["multistatus","response","href"],["multistatus","response","propstat","status"],["multistatus","response","propstat","prop","getcontentlength"]].contains(stack) {reject(parser,.invalidXML);return}
        let name=namespaceURI=="DAV:" ? elementName:"?";stack.append(name);text=""
        guard stack.count<=32 else{reject(parser,.limit);return}
        if stack.count==1 {guard name=="multistatus",!rootSeen else{reject(parser,.invalidXML);return};rootSeen=true}
        if stack==["multistatus","response"] {current=ListingResponse()}
        if stack==["multistatus","response","propstat"] {propCollection=false;propType=false;propBytes=nil;statusOK=false}
        if stack==["multistatus","response","propstat","prop","resourcetype"] {propType=true}
        if stack==["multistatus","response","propstat","prop","resourcetype","collection"] {propCollection=true}
    }
    func parser(_ parser:XMLParser,foundCharacters string:String){guard text.utf8.count+string.utf8.count<=8192 else{reject(parser,.limit);return};text+=string}
    func parser(_ parser:XMLParser,didEndElement elementName:String,namespaceURI:String?,qualifiedName:String?) {
        guard valid else{return};let value=text.trimmingCharacters(in:.whitespacesAndNewlines)
        switch stack {
        case ["multistatus","response","href"]:
            guard current.href==nil else{reject(parser,.invalidXML);return};current.href=value
        case ["multistatus","response","propstat","status"]:
            let tokens=value.split(whereSeparator:{$0.isWhitespace});statusOK=tokens.count>=2 && tokens[0].hasPrefix("HTTP/") && tokens[1]=="200"
        case ["multistatus","response","propstat","prop","getcontentlength"]:
            propBytes=Int(value).flatMap{$0>=0 ? $0:nil}
        case ["multistatus","response","propstat"]:
            if statusOK {if propType{current.successfulType=true;current.collection=current.collection || propCollection};if let propBytes{current.bytes=propBytes}}
        case ["multistatus","response"]:
            guard responses.count<DAVBackupDirectory.maxEntries else{reject(parser,.limit);return};responses.append(current)
        default:break
        }
        if !stack.isEmpty {stack.removeLast()};text=""
    }
}
