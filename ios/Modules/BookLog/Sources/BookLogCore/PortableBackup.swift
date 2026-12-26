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
        guard url.isFileURL else { throw ReedenError.invalidArchive }
        let v=try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]);guard v.isRegularFile==true,v.isSymbolicLink != true,let n=v.fileSize,n>0,n<=limit else{throw ReedenError.invalidArchive};return n
    }
    static func selectedSize(_ url: URL) throws -> UInt64 {
        UInt64(try size(url, limit: maxBytes + maxManifest + magic.count + 4))
    }
    private static func exact(_ h:FileHandle,_ n:Int)throws->Data {var data=Data();while data.count<n {guard let part=try h.read(upToCount:n-data.count),!part.isEmpty else{throw ReedenError.invalidArchive};data.append(part)};return data}
    private static func transfer(_ h:FileHandle,bytes:Int,to output:FileHandle?)throws->UInt32 {
        var left=bytes,crc=crc32(0,nil,0)
        while left>0 {try Task.checkCancellation();let data=try exact(h,min(left,chunk));crc=data.withUnsafeBytes{(p:UnsafeRawBufferPointer) in crc32(crc,p.bindMemory(to:UInt8.self).baseAddress,UInt32(data.count))};try output?.write(contentsOf:data);left-=data.count}
        guard (try h.read(upToCount:1))?.isEmpty != false else{throw ReedenError.invalidArchive};return UInt32(crc)
    }
    private static func fresh(_ url:URL)throws->FileHandle {guard FileManager.default.createFile(atPath:url.path,contents:nil,attributes:[.posixPermissions:0o600]) else{throw ReedenError.database};try BoundedLocalFile.protect(url);return try FileHandle(forWritingTo:url)}
    public static func isPackage(_ url:URL)throws->Bool {
        if url.pathExtension.lowercased()=="booklogbackup" {return true}
        _=try size(url,limit:maxBytes+maxManifest+magic.count+4);let h=try FileHandle(forReadingFrom:url);defer{try? h.close()};return try h.read(upToCount:magic.count)==magic
    }
    static func wrap(snapshot:URL,directory:URL)throws->URL {
        let n=try size(snapshot,limit:maxBytes),input=try FileHandle(forReadingFrom:snapshot);defer{try? input.close()}
        let crc=try transfer(input,bytes:n,to:nil),manifest=PortableBackupManifest(format:"booklog.portable",version:1,bytes:n,crc32:crc)
        let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys];let header=try encoder.encode(manifest);guard header.count<=maxManifest else{throw ReedenError.sizeLimit}
        let folder=try BoundedLocalFile.privateFolder(in:directory);let url=folder.appendingPathComponent("BookLog.booklogbackup")
        do {let output=try fresh(url);defer{try? output.close()};try output.write(contentsOf:magic);let count=header.count;try output.write(contentsOf:Data((0..<4).map{UInt8(truncatingIfNeeded:count >> (8*$0))}));try output.write(contentsOf:header);try input.seek(toOffset:0);guard try transfer(input,bytes:n,to:output)==crc else{throw ReedenError.invalidArchive};try output.synchronize();return url}
        catch{try? FileManager.default.removeItem(at:folder);throw error}
    }
    /// Unpack into an isolated caller-owned directory. No path is read from the manifest.
    public static func unpack(_ input:URL,directory:URL)throws->URL {
        let n=try size(input,limit:maxBytes+maxManifest+magic.count+4),h=try FileHandle(forReadingFrom:input);defer{try? h.close()}
        guard try exact(h,magic.count)==magic else{throw ReedenError.invalidArchive};let length=try exact(h,4),headerSize=length.enumerated().reduce(0){$0 | Int($1.element) << (8*$1.offset)}
        guard (1...maxManifest).contains(headerSize) else{throw ReedenError.invalidArchive};let header=try exact(h,headerSize),manifest=try JSONDecoder().decode(PortableBackupManifest.self,from:header)
        guard manifest.format=="booklog.portable",manifest.version==1 else{throw ReedenError.unsupportedVersion};guard (1...maxBytes).contains(manifest.bytes),n==magic.count+4+headerSize+manifest.bytes else{throw ReedenError.invalidArchive}
        let folder=try BoundedLocalFile.privateFolder(in:directory);let url=folder.appendingPathComponent("BookLog.sqlite")
        do{let output=try fresh(url);defer{try? output.close()};guard try transfer(h,bytes:manifest.bytes,to:output)==manifest.crc32 else{throw ReedenError.invalidArchive};try output.synchronize();return url}
        catch{try? FileManager.default.removeItem(at:folder);throw error}
    }
}
extension ReedenStore {
    public func exportPortableBackup(directory:URL)throws->URL {
        let snapshot=try exportSnapshot(directory:directory);defer{try? FileManager.default.removeItem(at:snapshot.deletingLastPathComponent())};return try PortableBackup.wrap(snapshot:snapshot,directory:directory)
    }
}

/// A share sheet may need the file after it appears. Keep one scoped reference
/// alive until the caller replaces or discards the export. External copies are
/// never managed by this object.
public final class TemporaryBookBackup: Sendable {
    public let file: URL
    public let bytes: Int
    public var isProtected: Bool { file.pathExtension == "bookloglock" }
    fileprivate let checkpoint: ImportCheckpoint

    fileprivate init(export: URL, checkpoint: ImportCheckpoint) throws {
        let info = try export.resourceValues(forKeys: [.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true, let size = info.fileSize,
              size > 0, ["BookLog.booklogbackup", "BookLog.bookloglock"].contains(export.lastPathComponent),
              UUID(uuidString: export.deletingLastPathComponent().lastPathComponent) != nil
        else { throw ReedenError.invalidArchive }
        file = export
        bytes = size
        self.checkpoint = checkpoint
    }

    /// The host produces a purpose-specific envelope in memory. Its scoped
    /// share file never contains plaintext and owns no archive credentials.
    public func protectedCopy(_ envelope: Data, directory: URL) throws -> TemporaryBookBackup {
        guard !isProtected, bytes <= BookBackupEnvelope.limit, envelope.count == bytes + BookBackupEnvelope.overhead,
              envelope.starts(with: BookBackupEnvelope.header) else { throw ReedenError.invalidArchive }
        let folder = try BoundedLocalFile.privateFolder(in: directory)
        do {
            let url = folder.appendingPathComponent("BookLog.bookloglock")
            try BookBackupEnvelope.write(envelope, to: url)
            return try TemporaryBookBackup(export: url, checkpoint: checkpoint)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    deinit {
        let folder = file.deletingLastPathComponent()
        let fs = FileManager.default
        guard (try? fs.destinationOfSymbolicLink(atPath: folder.path)) == nil else { return }
        try? fs.removeItem(at: file)
        if (try? fs.contentsOfDirectory(atPath: folder.path).isEmpty) == true {
            try? fs.removeItem(at: folder)
        }
    }
}

extension ReedenStore {
    /// A portable snapshot contains every account in this file. An unresolved
    /// privacy hold in any of them must block a new share-sheet export.
    public func temporaryBackup(directory: URL) throws -> TemporaryBookBackup {
        try temporaryBackup(directory: directory, capacity: { try BookCloudStorage.available($0) })
    }

    func temporaryBackup(directory: URL, capacity: BookCloudStorage.Capacity) throws -> TemporaryBookBackup {
        try Task.checkCancellation()
        guard try rows("SELECT 1 FROM source_holds_v8 LIMIT 1", [], { _ in true }).isEmpty else {
            throw ReedenError.sourceHeld
        }
        try checkBackupStorage(directory: directory, available: capacity)
        let checkpoint = try importCheckpoint(account: "reeden.local-import")
        let export = try exportPortableBackup(directory: directory)
        do {
            try Task.checkCancellation()
            guard try rows("SELECT 1 FROM source_holds_v8 LIMIT 1", [], { _ in true }).isEmpty else {
                throw ReedenError.sourceHeld
            }
            let result = try TemporaryBookBackup(export: export, checkpoint: checkpoint)
            try validateTemporaryBackup(result)
            return result
        } catch {
            try? FileManager.default.removeItem(at: export.deletingLastPathComponent())
            throw error
        }
    }

    public func validateTemporaryBackup(_ item: TemporaryBookBackup) throws {
        try Task.checkCancellation()
        guard try rows("SELECT 1 FROM source_holds_v8 LIMIT 1", [], { _ in true }).isEmpty else {
            throw ReedenError.sourceHeld
        }
        if archivePath != ":memory:" {
            guard let exchangeIdentity,
                  try BookBackgroundGrant.identity(of: URL(fileURLWithPath: archivePath)) == exchangeIdentity
            else { throw ReedenError.stalePlan }
        }
        guard try importCheckpoint(account: "reeden.local-import") == item.checkpoint else { throw ReedenError.stalePlan }
    }
}

public enum BookBackupEnvelope {
    public static let limit = 64_000_000
    public static let overhead = 60
    public static let header = Data("BookBakLocked/1\n".utf8)
    public static let portableHeader = Data("BOOKLOG1\n".utf8)

    /// Never read an entire legacy archive just to detect the locked prefix.
    public static func selectedEnvelope(_ url: URL) throws -> Data? {
        try Task.checkCancellation()
        guard url.isFileURL else { throw ReedenError.invalidArchive }
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true, let bytes = values.fileSize, bytes > 0
        else { throw ReedenError.invalidArchive }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard try handle.read(upToCount: header.count) == header else {
            guard url.pathExtension.lowercased() != "bookloglock" else { throw ReedenError.invalidArchive }
            return nil
        }
        guard bytes > overhead, bytes <= limit + overhead else { throw ReedenError.sizeLimit }
        let data = try BoundedLocalFile.read(url, maxBytes: limit + overhead)
        guard data.starts(with: header) else { throw ReedenError.invalidArchive }
        return data
    }

    static func write(_ data: Data, to url: URL) throws {
        try Task.checkCancellation()
        #if os(iOS)
        try data.write(to: url, options: [.completeFileProtection, .withoutOverwriting])
        #else
        try data.write(to: url, options: .withoutOverwriting)
        #endif
        try BoundedLocalFile.protect(url)
        try Task.checkCancellation()
    }
}

extension ArchiveRecoveryCoordinator {
    /// Re-enter the ordinary portable backup pipeline after authentication.
    /// The plaintext exists only in a private staging folder during validation.
    public func prepareUnlocked(_ bytes: Data, using current: ReedenStore) async throws -> RecoveryPreview {
        guard bytes.count <= BookBackupEnvelope.limit, bytes.starts(with: BookBackupEnvelope.portableHeader)
        else { throw ReedenError.invalidArchive }
        // The authenticated plaintext remains until the ordinary restore preview returns.
        try BookCloudStorage.preflight(bytes: UInt64(bytes.count), copies: 5,
                                       directory: FileManager.default.temporaryDirectory, available: capacity)
        let folder = try BoundedLocalFile.privateFolder(in: FileManager.default.temporaryDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let input = folder.appendingPathComponent("BookLog.booklogbackup")
        try BookBackupEnvelope.write(bytes, to: input)
        return try await prepare(from: input, using: current)
    }
}
