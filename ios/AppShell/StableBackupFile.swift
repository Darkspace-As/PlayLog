import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// Read one coordinated local copy. Never follow a leaf symlink or accept a replaced path.
final class StableBackupFile {
    private let url: URL
    private let handle: FileHandle
    private let original: stat

    init(_ url: URL, maximum: Int) throws {
        guard url.isFileURL, maximum > 0 else { throw BackupSet.Invalid.size }
        let descriptor = url.withUnsafeFileSystemRepresentation { path -> Int32 in
            guard let path else { return -1 }
            return open(path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        }
        guard descriptor >= 0 else { throw CocoaError(.fileReadUnknown) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        var info = stat()
        guard fstat(descriptor, &info) == 0,
              info.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG),
              info.st_size > 0, info.st_size <= maximum else {
            try? handle.close()
            throw BackupSet.Invalid.size
        }
        self.url = url
        self.handle = handle
        original = info
    }

    private func unchanged(_ other: stat) -> Bool {
        guard original.st_dev == other.st_dev, original.st_ino == other.st_ino,
              original.st_size == other.st_size, original.st_mode == other.st_mode else { return false }
        #if canImport(Darwin)
        let a = original.st_mtimespec, b = other.st_mtimespec
        let c = original.st_ctimespec, d = other.st_ctimespec
        #else
        let a = original.st_mtim, b = other.st_mtim
        let c = original.st_ctim, d = other.st_ctim
        #endif
        return a.tv_sec == b.tv_sec && a.tv_nsec == b.tv_nsec &&
               c.tv_sec == d.tv_sec && c.tv_nsec == d.tv_nsec
    }

    func read() throws -> Data {
        try Task.checkCancellation()
        var bytes = Data()
        bytes.reserveCapacity(Int(original.st_size))
        try consume { bytes.append($0) }
        return bytes
    }

    // Success is only valid after rechecking both the handle and directory entry.
    func consume(_ body: (Data) throws -> Void) throws {
        defer { try? handle.close() }
        let size = Int(original.st_size)
        var count = 0
        while count < size {
            try Task.checkCancellation()
            guard let chunk = try handle.read(upToCount: min(size - count, 1_048_576)),
                  !chunk.isEmpty else { throw BackupSet.Invalid.changed }
            try body(chunk)
            count += chunk.count
        }
        var current = stat(), entry = stat()
        let status = url.withUnsafeFileSystemRepresentation { path -> Int32 in
            guard let path else { return -1 }
            return lstat(path, &entry)
        }
        guard try handle.read(upToCount: 1)?.isEmpty != false,
              fstat(handle.fileDescriptor, &current) == 0, unchanged(current),
              status == 0, unchanged(entry) else { throw BackupSet.Invalid.changed }
        try Task.checkCancellation()
    }

    #if os(iOS)
    /// Call off the main actor. The provider may supply a different URL for this read.
    static func coordinated(_ url: URL, maximum: Int) throws -> Data {
        try coordinatedRead(url, maximum: maximum) { try $0.read() }
    }

    static func coordinatedRead<T>(_ url: URL, maximum: Int, body: (StableBackupFile) throws -> T) throws -> T {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        try Task.checkCancellation()
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var failure: NSError?
        var result: Result<T, Error>?
        coordinator.coordinate(readingItemAt: url, options: [], error: &failure) { resolved in
            result = Result { try body(StableBackupFile(resolved, maximum: maximum)) }
        }
        try Task.checkCancellation()
        if let failure { throw failure }
        guard let result else { throw CocoaError(.fileReadUnknown) }
        return try result.get()
    }
    #endif
}
