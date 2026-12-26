import Foundation
import CZlib

public enum ReedenError: Error, Equatable, Sendable { case invalidArchive, unsupportedArchive, sizeLimit, missingTable, invalidMetadata, unsupportedVersion, duplicateIdentity, orphan, database, stalePlan, unsupportedPrivacyState, sourceHeld }
/// Bounded, in-memory ZIP32 reader. Never extracts to a path; only exact allowlisted entries are read.
/// No ZIP64, multi-disk, encrypted entries, or compression methods other than store/deflate.
struct BackupZIP {
    struct Entry { let flags, method, crc, compressed, size, offset: Int }
    let data: Data
    let entries: [String:Entry]
    let centralStart: Int
    static let maxArchive = 100 * 1024 * 1024
    static let maxEntry = 64 * 1024 * 1024
    static func u16(_ d:Data,_ p:Int) throws -> Int { guard p>=0,p<=d.count-2 else {throw ReedenError.invalidArchive}; return Int(d[p]) | Int(d[p+1])<<8 }
    static func u32(_ d:Data,_ p:Int) throws -> Int { try u16(d,p) | u16(d,p+2)<<16 }
    init(_ input:Data) throws {
        guard input.count >= 22 else {throw ReedenError.invalidArchive}; guard input.count <= Self.maxArchive else {throw ReedenError.sizeLimit}
        let d = Data(input); data=d
        var end:Int?; for p in stride(from:d.count-22,through:max(0,d.count-65557),by:-1) { if try Self.u32(d,p)==0x06054b50, try Self.u16(d,p+20)==d.count-p-22 { end=p; break } }
        guard let end else {throw ReedenError.invalidArchive}
        let count=try Self.u16(d,end+10), size=try Self.u32(d,end+12), start=try Self.u32(d,end+16)
        guard try Self.u16(d,end+4)==0, try Self.u16(d,end+6)==0, try Self.u16(d,end+8)==count, count<4096, start<=end, size==end-start else {throw ReedenError.unsupportedArchive}
        centralStart=start; var p=start; var found:[String:Entry]=[:]
        for _ in 0..<count {
            guard p<=end-46,try Self.u32(d,p)==0x02014b50 else {throw ReedenError.invalidArchive}
            let flags=try Self.u16(d,p+8), method=try Self.u16(d,p+10), crc=try Self.u32(d,p+16), compressed=try Self.u32(d,p+20), bytes=try Self.u32(d,p+24), n=try Self.u16(d,p+28), x=try Self.u16(d,p+30), c=try Self.u16(d,p+32), offset=try Self.u32(d,p+42)
            guard n>0,p+46+n+x+c<=end,try Self.u16(d,p+34)==0, let name=String(data:d[(p+46)..<(p+46+n)],encoding:.utf8), found[name]==nil else {throw ReedenError.invalidArchive}
            found[name]=Entry(flags:flags,method:method,crc:crc,compressed:compressed,size:bytes,offset:offset); p+=46+n+x+c
        }
        guard p==end else {throw ReedenError.invalidArchive}; entries=found
    }
    func read(_ name:String) throws -> Data? {
        guard let e=entries[name] else {return nil}
        guard e.flags & 0x2041 == 0, e.method==0 || e.method==8 else {throw ReedenError.unsupportedArchive}
        guard e.size <= Self.maxEntry,e.compressed <= Self.maxEntry else {throw ReedenError.sizeLimit}
        let p=e.offset; guard p<=centralStart-30,try Self.u32(data,p)==0x04034b50,try Self.u16(data,p+6)==e.flags,try Self.u16(data,p+8)==e.method else {throw ReedenError.invalidArchive}
        let n=try Self.u16(data,p+26),x=try Self.u16(data,p+28),start=p+30+n+x
        guard start<=centralStart,e.compressed<=centralStart-start,Data(data[(p+30)..<(p+30+n)])==Data(name.utf8) else {throw ReedenError.invalidArchive}
        let compressed=Data(data[start..<(start+e.compressed)]); let output:Data
        if e.method==0 {guard e.compressed==e.size else {throw ReedenError.invalidArchive};output=compressed}
        else {
            var out=Data(count:max(e.size,1)); var stream=z_stream()
            guard inflateInit2_(&stream,-15,ZLIB_VERSION,Int32(MemoryLayout<z_stream>.size))==Z_OK else {throw ReedenError.invalidArchive};defer{inflateEnd(&stream)}
            let status=compressed.withUnsafeBytes { (src:UnsafeRawBufferPointer) in out.withUnsafeMutableBytes { (dst:UnsafeMutableRawBufferPointer) in
                stream.next_in=UnsafeMutablePointer(mutating:src.bindMemory(to:UInt8.self).baseAddress);stream.avail_in=UInt32(e.compressed);stream.next_out=dst.bindMemory(to:UInt8.self).baseAddress;stream.avail_out=UInt32(max(e.size,1));return inflate(&stream,Z_FINISH)
            }}
            guard status==Z_STREAM_END,stream.total_out==e.size,stream.total_in==e.compressed else {throw ReedenError.invalidArchive}; output=Data(out.prefix(e.size))
        }
        let crc=output.withUnsafeBytes { (p:UnsafeRawBufferPointer) in crc32(0,p.bindMemory(to:UInt8.self).baseAddress,UInt32(output.count)) }
        guard crc==e.crc else {throw ReedenError.invalidArchive};return output
    }
}
