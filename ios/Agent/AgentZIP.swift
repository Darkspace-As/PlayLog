import Foundation
import CryptoKit
import Compression

enum AgentImportError: LocalizedError {
    case invalid(String), unavailable, tooLarge, stale
    var errorDescription: String? {
        switch self {
        case .invalid(let reason): return "Agent 导入失败：" + reason
        case .unavailable: return "文件未完整下载或没有访问权限。请在“文件”中下载后重试。"
        case .tooLarge: return "Agent 包超过 2 GiB 或记录/条目限制，请在电脑端缩小导出范围。"
        case .stale: return "预览后本机档案已发生变化，请重新预览。"
        }
    }
}
func agentRequire(_ valid: Bool, _ reason: String) throws {
    if !valid { throw AgentImportError.invalid(reason) }
}
func agentHex(_ digest: SHA256.Digest) -> String {
    digest.map { String(format:"%02x", $0) }.joined()
}
func agentHash(_ data: Data) -> String { agentHex(SHA256.hash(data:data)) }
func agentUUID(_ s: String) -> Bool { UUID(uuidString:s)?.uuidString.lowercased() == s }
func agentSHA(_ s: String) -> Bool {
    s.utf8.count == 64 && s.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
}
func agentEntryName(_ name: String) -> Bool {
    if name == "manifest.json" || name == "records.json" { return true }
    let p=name.components(separatedBy:"/")
    guard p.count==3,agentUUID(p[1]) else {return false}
    return (p[0]=="objects" && agentSHA(p[2])) ||
        (p[0]=="thumbnails" && p[2].hasSuffix(".jpg") && agentSHA(String(p[2].dropLast(4))))
}
private extension Data {
    func le16(_ i:Int) -> Int {Int(self[i]) | (Int(self[i+1]) << 8)}
    func le32(_ i:Int) -> Int {le16(i) | (le16(i+2) << 16)}
}

struct AgentFileListEntry: Codable, Equatable {
    let path:String, sha256:String, size:Int
}
struct AgentManifest: Decodable {
    let format:String, schema_version:Int, package_id:String, device_id:String, kind:String, scope_sha256:String
    let snapshot_at_unix:Int, from_cursor:Int?, through_cursor:Int, files:[AgentFileListEntry]
}
struct AgentReady: Decodable {
    let format:String,device_id:String,package_id:String,filename:String,sha256:String,bytes:Int,scope_sha256:String
    let from_cursor:Int?,through_cursor:Int
    static func parse(_ data:Data) throws -> Self {
        let fields:Set<String>=["format","device_id","package_id","filename","sha256","bytes","scope_sha256","from_cursor","through_cursor"]
        guard data.count<=65536,let raw=try JSONSerialization.jsonObject(with:data) as? [String:Any],Set(raw.keys)==fields else {
            throw AgentImportError.invalid("完成标记字段不合法")
        }
        let r=try JSONDecoder().decode(Self.self,from:data)
        try agentRequire(r.format=="playlog.agent.ready.v1" && agentUUID(r.device_id) && agentUUID(r.package_id) &&
            agentSHA(r.sha256) && agentSHA(r.scope_sha256) && r.bytes>0 && r.bytes<=AgentZIP.limit &&
            r.through_cursor>=0 && (r.from_cursor.map{$0>=0 && $0<=r.through_cursor} ?? true) &&
            (r.filename==r.package_id+".zip" || r.filename==r.device_id+"-"+r.package_id+".zip"),"完成标记身份或路径无效")
        return r
    }
    func verify(_ m:AgentManifest, sha:String, bytes:Int) throws {
        try agentRequire(device_id==m.device_id && package_id==m.package_id && sha256==sha &&
            self.bytes==bytes && scope_sha256==m.scope_sha256 && from_cursor==m.from_cursor &&
            through_cursor==m.through_cursor,"完成标记与 ZIP 不匹配或下载未完成")
    }
}

// Accept only the Agent ZIP subset: stored objects, stored/raw-DEFLATE JSON,
// no ZIP64, encryption, symlinks, extra paths, overlapping or trailing data.
// Offsets are checked before reading. Objects stream in bounded chunks.
final class AgentZIP {
    static let limit=2*1024*1024*1024, jsonLimit=32*1024*1024, chunk=256*1024
    struct Entry {
        let name:String,method:Int,flags:Int,crc:Int,compressed:Int,size:Int,offset:Int
        var dataOffset=0,end=0
    }
    let size:Int
    private let handle:FileHandle
    private(set) var entries:[String:Entry]=[:]
    private static let crcTable:[UInt32]=(0..<256).map { v in
        var n=UInt32(v)
        for _ in 0..<8 {n = n&1==1 ? (n>>1)^0xedb88320 : n>>1}
        return n
    }
    private func crc(_ data:Data, _ prior:UInt32) -> UInt32 {
        data.reduce(prior){Self.crcTable[Int(($0 ^ UInt32($1)) & 255)] ^ ($0>>8)}
    }
    init(_ url:URL) throws {
        let values=try url.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey,.isSymbolicLinkKey])
        guard let n=values.fileSize,values.isRegularFile==true,values.isSymbolicLink != true,n>=22,n<=Self.limit else {throw AgentImportError.tooLarge}
        size=n;handle=try FileHandle(forReadingFrom:url)
        try parse()
    }
    deinit {try? handle.close()}
    private func read(_ offset:Int,_ count:Int) throws -> Data {
        try agentRequire(offset>=0 && count>=0 && offset<=size && count<=size-offset,"ZIP 越界")
        try handle.seek(toOffset:UInt64(offset))
        var bytes=Data()
        while bytes.count<count {
            let b=try handle.read(upToCount:count-bytes.count) ?? Data()
            try agentRequire(!b.isEmpty,"ZIP 截断")
            bytes.append(b)
        }
        return bytes
    }
    private func extras(_ data:Data) throws {
        var p=0
        while p<data.count {
            try agentRequire(data.count-p>=4,"ZIP 扩展字段截断")
            let id=data.le16(p),n=data.le16(p+2)
            try agentRequire(id != 1 && n<=data.count-p-4,"不支持 ZIP64 或异常扩展字段")
            p+=4+n
        }
    }
    private func parse() throws {
        // Agent emits no archive comment; no trailing bytes accepted.
        let e=try read(size-22,22)
        try agentRequire(e.le32(0)==0x06054b50 && e.le16(4)==0 && e.le16(6)==0 &&
            e.le16(8)==e.le16(10) && e.le16(20)==0,"不是 Agent 单卷 ZIP")
        let count=e.le16(10),centralSize=e.le32(12),centralOffset=e.le32(16)
        try agentRequire((2...20000).contains(count) && centralSize<=16*1024*1024 &&
            centralOffset<=size-22 && centralSize==size-22-centralOffset,"ZIP 中央目录越界")
        let central=try read(centralOffset,centralSize)
        var p=0,total=0,found=[Entry](),names=Set<String>()
        for _ in 0..<count {
            try agentRequire(central.count-p>=46 && central.le32(p)==0x02014b50,"ZIP 中央目录损坏")
            let flags=central.le16(p+8),method=central.le16(p+10),checksum=central.le32(p+16)
            let compressed=central.le32(p+20),n=central.le32(p+24),nameLen=central.le16(p+28),extraLen=central.le16(p+30),commentLen=central.le16(p+32)
            let attributes=central.le32(p+38),offset=central.le32(p+42)
            let end=p+46+nameLen+extraLen+commentLen
            try agentRequire(end<=central.count && nameLen>0 && nameLen<=160 &&
                flags & ~0x080e == 0 && (method==0 || method==8) &&
                central.le16(p+34)==0 && attributes & 0x10==0 &&
                (attributes>>16)&0xf000 != 0xa000 && (attributes>>16)&0xf000 != 0x4000 &&
                n>0 && n<=1024*1024*1024 && compressed>0 && compressed<=Self.limit,"不支持 ZIP 条目")
            let nameData=central.subdata(in:p+46..<p+46+nameLen)
            guard let name=String(data:nameData,encoding:.utf8),agentEntryName(name),names.insert(name).inserted else {throw AgentImportError.invalid("重复或非法 ZIP 路径")}
            let json=name=="manifest.json" || name=="records.json"
            try agentRequire(method==0 ? compressed==n : json,"Agent 原件应为未压缩文件")
            if json {try agentRequire(n<=Self.jsonLimit && compressed<=Self.jsonLimit+1024*1024,"JSON 过大")}
            try extras(central.subdata(in:p+46+nameLen..<p+46+nameLen+extraLen))
            total+=n;try agentRequire(total<=Self.limit,"ZIP 解压总量过大")
            found.append(Entry(name:name,method:method,flags:flags,crc:checksum,compressed:compressed,size:n,offset:offset))
            p=end
        }
        try agentRequire(p==central.count,"中央目录存在额外数据")
        var boundary=0
        for var item in found.sorted(by:{$0.offset<$1.offset}) {
            try agentRequire(item.offset==boundary && item.offset<=centralOffset-30,"ZIP 本地头重叠或缺失")
            let local=try read(item.offset,30)
            try agentRequire(local.le32(0)==0x04034b50 && local.le16(6)==item.flags && local.le16(8)==item.method,"ZIP 本地头不一致")
            let nameLen=local.le16(26),extraLen=local.le16(28),offset=item.offset+30+nameLen+extraLen
            try agentRequire(offset<=centralOffset && item.compressed<=centralOffset-offset && nameLen==item.name.utf8.count,"ZIP 本地长度不符")
            try agentRequire(try read(item.offset+30,nameLen)==Data(item.name.utf8),"ZIP 本地名称不一致")
            try extras(read(item.offset+30+nameLen,extraLen))
            var last=offset+item.compressed
            if item.flags&8==0 {
                try agentRequire(local.le32(14)==item.crc && local.le32(18)==item.compressed && local.le32(22)==item.size,"ZIP 本地大小不符")
            } else {
                try agentRequire(last<=centralOffset-12,"ZIP 数据描述符缺失")
                let sig=try read(last,4).le32(0)
                if sig==0x08074b50 {last+=4}
                try agentRequire(last<=centralOffset-12,"ZIP 数据描述符截断")
                let descriptor=try read(last,12)
                try agentRequire(descriptor.le32(0)==item.crc && descriptor.le32(4)==item.compressed && descriptor.le32(8)==item.size,"ZIP 数据描述符不一致")
                last+=12
            }
            item.dataOffset=offset;item.end=last;boundary=last;entries[item.name]=item
        }
        try agentRequire(boundary==centralOffset,"ZIP 数据末尾不一致")
    }
    func json(_ name:String) throws -> Data {
        guard let e=entries[name],e.size<=Self.jsonLimit else {throw AgentImportError.invalid("缺少 JSON")}
        let raw=try read(e.dataOffset,e.compressed)
        var result=raw
        if e.method==8 {
            // Apple COMPRESSION_ZLIB decodes raw RFC1951 DEFLATE. Extra byte
            // distinguishes output beyond declared size from an exact result.
            var out=Data(count:e.size+1)
            let count=out.withUnsafeMutableBytes { dst in
                raw.withUnsafeBytes { src in
                    compression_decode_buffer(dst.bindMemory(to:UInt8.self).baseAddress!,e.size+1,
                        src.bindMemory(to:UInt8.self).baseAddress!,raw.count,nil,COMPRESSION_ZLIB)
                }
            }
            try agentRequire(count==e.size,"JSON 解压大小不符")
            result=Data(out.prefix(count))
        }
        try agentRequire(result.count==e.size && Int(crc(result,0xffffffff)^0xffffffff)==e.crc,"JSON CRC 校验失败")
        return result
    }
    func stage(_ info:AgentFileListEntry,at directory:URL) throws {
        guard let e=entries[info.path],e.method==0,e.size==info.size,agentSHA(info.sha256) else {throw AgentImportError.invalid("原件大小不符")}
        let destination=directory.appendingPathComponent(info.sha256)
        let fm=FileManager.default, already=fm.fileExists(atPath:destination.path)
        var output:FileHandle?
        if !already {
            try agentRequire(fm.createFile(atPath:destination.path,contents:nil,attributes:[.protectionKey:FileProtectionType.complete]),"不能创建暂存文件")
            output=try FileHandle(forWritingTo:destination)
        }
        defer {try? output?.close()}
        var sha=SHA256(),checksum:UInt32=0xffffffff,offset=e.dataOffset,remaining=e.size
        while remaining>0 {
            let b=try read(offset,min(Self.chunk,remaining))
            sha.update(data:b);checksum=crc(b,checksum)
            try output?.write(contentsOf:b)
            offset+=b.count;remaining-=b.count
        }
        try agentRequire(agentHex(sha.finalize())==info.sha256 && Int(checksum^0xffffffff)==e.crc,"原件 SHA-256 或 CRC 不匹配")
        try output?.synchronize()
    }
    static func hashFile(_ url:URL,limit:Int=AgentZIP.limit) throws -> (String,Int) {
        let v=try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard let size=v.fileSize,size>0,size<=limit,v.isRegularFile==true,v.isSymbolicLink != true else {throw AgentImportError.invalid("非法本地文件")}
        let h=try FileHandle(forReadingFrom:url);defer{try? h.close()}
        var sha=SHA256(),n=0
        while let b=try h.read(upToCount:chunk),!b.isEmpty {
            n+=b.count;try agentRequire(n<=size,"文件变动");sha.update(data:b)
        }
        try agentRequire(n==size,"文件截断")
        return (agentHex(sha.finalize()),n)
    }
}
