import Foundation
import CZlib

/// Single-file portable archive. CRC32 detects accidental corruption; it is not
/// an authentication code or encryption. The payload may contain private reading data.
public struct PortableBackupManifest: Codable,Sendable,Equatable {
    public let format:String,version:Int,bytes:Int,crc32:UInt32
}
public enum PortableBackup {
    private static let magic=Data("BOOKLOG1\n".utf8)
    private static let maxBytes=512*1024*1024,chunk=1024*1024,maxManifest=4096
    private static func size(_ url:URL,limit:Int)throws->Int {
        let v=try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]);guard v.isRegularFile==true,v.isSymbolicLink != true,let n=v.fileSize,n>0,n<=limit else{throw ReedenError.invalidArchive};return n
    }
    private static func exact(_ h:FileHandle,_ n:Int)throws->Data {var data=Data();while data.count<n {guard let part=try h.read(upToCount:n-data.count),!part.isEmpty else{throw ReedenError.invalidArchive};data.append(part)};return data}
    private static func transfer(_ h:FileHandle,bytes:Int,to output:FileHandle?)throws->UInt32 {
        var left=bytes,crc=crc32(0,nil,0)
        while left>0 {try Task.checkCancellation();let data=try exact(h,min(left,chunk));crc=data.withUnsafeBytes{(p:UnsafeRawBufferPointer) in crc32(crc,p.bindMemory(to:UInt8.self).baseAddress,UInt32(data.count))};try output?.write(contentsOf:data);left-=data.count}
        guard (try h.read(upToCount:1))?.isEmpty != false else{throw ReedenError.invalidArchive};return UInt32(crc)
    }
    private static func fresh(_ url:URL)throws->FileHandle {guard FileManager.default.createFile(atPath:url.path,contents:nil,attributes:[.posixPermissions:0o600]) else{throw ReedenError.database};return try FileHandle(forWritingTo:url)}
    public static func isPackage(_ url:URL)throws->Bool {
        if url.pathExtension.lowercased()=="booklogbackup" {return true}
        _=try size(url,limit:maxBytes+maxManifest+magic.count+4);let h=try FileHandle(forReadingFrom:url);defer{try? h.close()};return try h.read(upToCount:magic.count)==magic
    }
    static func wrap(snapshot:URL,directory:URL)throws->URL {
        let n=try size(snapshot,limit:maxBytes),input=try FileHandle(forReadingFrom:snapshot);defer{try? input.close()}
        let crc=try transfer(input,bytes:n,to:nil),manifest=PortableBackupManifest(format:"booklog.portable",version:1,bytes:n,crc32:crc)
        let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys];let header=try encoder.encode(manifest);guard header.count<=maxManifest else{throw ReedenError.sizeLimit}
        let folder=directory.appendingPathComponent(UUID().uuidString,isDirectory:true);try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false);let url=folder.appendingPathComponent("BookLog.booklogbackup")
        do {let output=try fresh(url);defer{try? output.close()};try output.write(contentsOf:magic);let count=header.count;try output.write(contentsOf:Data((0..<4).map{UInt8(truncatingIfNeeded:count >> (8*$0))}));try output.write(contentsOf:header);try input.seek(toOffset:0);guard try transfer(input,bytes:n,to:output)==crc else{throw ReedenError.invalidArchive};try output.synchronize();return url}
        catch{try? FileManager.default.removeItem(at:folder);throw error}
    }
    /// Unpack into an isolated caller-owned directory. No path is read from the manifest.
    public static func unpack(_ input:URL,directory:URL)throws->URL {
        let n=try size(input,limit:maxBytes+maxManifest+magic.count+4),h=try FileHandle(forReadingFrom:input);defer{try? h.close()}
        guard try exact(h,magic.count)==magic else{throw ReedenError.invalidArchive};let length=try exact(h,4),headerSize=length.enumerated().reduce(0){$0 | Int($1.element) << (8*$1.offset)}
        guard (1...maxManifest).contains(headerSize) else{throw ReedenError.invalidArchive};let header=try exact(h,headerSize),manifest=try JSONDecoder().decode(PortableBackupManifest.self,from:header)
        guard manifest.format=="booklog.portable",manifest.version==1 else{throw ReedenError.unsupportedVersion};guard (1...maxBytes).contains(manifest.bytes),n==magic.count+4+headerSize+manifest.bytes else{throw ReedenError.invalidArchive}
        let folder=directory.appendingPathComponent(UUID().uuidString,isDirectory:true);try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false);let url=folder.appendingPathComponent("BookLog.sqlite")
        do{let output=try fresh(url);defer{try? output.close()};guard try transfer(h,bytes:manifest.bytes,to:output)==manifest.crc32 else{throw ReedenError.invalidArchive};try output.synchronize();return url}
        catch{try? FileManager.default.removeItem(at:folder);throw error}
    }
}
extension ReedenStore {
    public func exportPortableBackup(directory:URL)throws->URL {
        let snapshot=try exportSnapshot(directory:directory);defer{try? FileManager.default.removeItem(at:snapshot.deletingLastPathComponent())};return try PortableBackup.wrap(snapshot:snapshot,directory:directory)
    }
}
