import Foundation

/// Read an explicitly selected local regular file. Never follow a known symlink;
/// the caller must acquire any required security-scoped authorization first.
public enum BoundedLocalFile {
    /// A new UUID folder is always created below a caller-owned local directory.
    /// Reject dangling links before creating a file rather than following them.
    static func privateFolder(in directory: URL) throws -> URL {
        try Task.checkCancellation()
        guard directory.isFileURL,
              (try? FileManager.default.destinationOfSymbolicLink(atPath: directory.path)) == nil,
              try directory.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true
        else { throw ReedenError.invalidArchive }
        let folder = directory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        return folder
    }

    static func protect(_ url: URL) throws {
        var attributes: [FileAttributeKey: Any] = [.posixPermissions: 0o600]
        #if os(iOS)
        attributes[.protectionKey] = FileProtectionType.complete
        #endif
        try FileManager.default.setAttributes(attributes, ofItemAtPath: url.path)
    }

    public static func read(_ url:URL,maxBytes:Int)throws->Data {
        guard url.isFileURL,maxBytes>0,maxBytes<=512*1024*1024 else{throw ReedenError.invalidArchive}
        let values=try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard values.isRegularFile==true,values.isSymbolicLink != true,let size=values.fileSize,size>=0 else{throw ReedenError.invalidArchive}
        guard size<=maxBytes else{throw ReedenError.sizeLimit}
        let handle=try FileHandle(forReadingFrom:url);defer{try? handle.close()}
        var data=Data();data.reserveCapacity(min(size,1024*1024))
        while true {
            try Task.checkCancellation()
            let count=min(64*1024,maxBytes-data.count+1)
            guard let part=try handle.read(upToCount:count),!part.isEmpty else{break}
            guard part.count<=maxBytes-data.count else{throw ReedenError.sizeLimit};data.append(part)
        }
        // Reject a truncated read or a change in file length.
        guard data.count==size else{throw ReedenError.invalidArchive}
        return data
    }
}
