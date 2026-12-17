import Foundation

/// Appends and rotates diagnostic files on the recorder's serial queue.
final class DiagnosticLogFile {
    enum Failure: Error {
        case capacity, unavailable
    }

    private static let fileLimit = 5 * 1024 * 1024
    private static let storageLimit = 20 * 1024 * 1024
    private static let retention: TimeInterval = 7 * 24 * 60 * 60

    private struct Archive {
        let url: URL
        let bytes: Int
        let modified: Date
    }

    private let directory: URL
    private let files = FileManager.default
    private var handle: FileHandle?
    private var captureID: UUID?
    private var file: URL?
    private var bytesWritten = 0
    private var part = 0
    private var filenamePrefix = ""

    init(directory: URL) { self.directory = directory }

    func append(_ bytes: Data, capture: UUID) throws -> URL {
        guard bytes.count <= Self.fileLimit else { throw Failure.capacity }
        try files.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return try withDirectoryLock {
            if captureID != capture {
                close()
                captureID = capture
                part = 0
                let formatter = ISO8601DateFormatter()
                formatter.formatOptions = [.withInternetDateTime, .withDashSeparatorInDate]
                let timestamp = formatter.string(from: Date()).replacingOccurrences(of: ":", with: "")
                filenamePrefix = "session-\(timestamp)-\(capture.uuidString)"
            }
            if bytesWritten + bytes.count > Self.fileLimit { closeFile() }
            _ = try pruneLocked(reserving: bytes.count)
            if handle == nil { try openNextFile() }
            guard let handle, let file else { throw Failure.unavailable }
            try handle.write(contentsOf: bytes)
            bytesWritten += bytes.count
            return file
        }
    }

    func synchronize() throws { try handle?.synchronize() }

    /// Removes expired files and returns the newest retained log, if present.
    func prune() throws -> URL? {
        guard files.fileExists(atPath: directory.path) else { return nil }
        return try withDirectoryLock { try pruneLocked(reserving: 0) }
    }

    func close() {
        closeFile()
        captureID = nil
    }

    private func closeFile() {
        try? handle?.close()
        handle = nil
        file = nil
        bytesWritten = 0
    }

    private func openNextFile() throws {
        part += 1
        let url = directory.appending(path: "\(filenamePrefix)-\(part).jsonl")
        let descriptor = open(url.path, O_WRONLY | O_APPEND | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw Failure.unavailable }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            try? handle.close()
            throw Failure.unavailable
        }
        self.handle = handle
        file = url
    }

    private func withDirectoryLock<T>(_ action: () throws -> T) throws -> T {
        let lockURL = directory.appending(path: ".retention.lock")
        let descriptor = open(lockURL.path, O_WRONLY | O_CREAT | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw Failure.unavailable }
        let lock = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? lock.close() }
        for _ in 0..<16 {
            if flock(descriptor, LOCK_EX | LOCK_NB) == 0 { return try action() }
            guard errno == EWOULDBLOCK || errno == EINTR else { break }
            Thread.sleep(forTimeInterval: 0.01)
        }
        throw Failure.unavailable
    }

    private func pruneLocked(reserving bytes: Int) throws -> URL? {
        let cutoff = Date().addingTimeInterval(-Self.retention)
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey]
        let urls = try files.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
        let archives = try urls.compactMap { url -> Archive? in
            guard url.lastPathComponent.hasPrefix("session-"), url.pathExtension == "jsonl" else { return nil }
            let values = try url.resourceValues(forKeys: keys)
            guard values.isRegularFile == true, values.isSymbolicLink != true,
                  let size = values.fileSize, let modified = values.contentModificationDate else { return nil }
            return Archive(url: url, bytes: size, modified: modified)
        }.sorted { $0.modified < $1.modified }
        var total = archives.reduce(0) { $0 + $1.bytes }
        var newest: URL?
        for archive in archives {
            if archive.modified < cutoff || total + bytes > Self.storageLimit {
                if try removeIfClosed(archive.url) {
                    total -= archive.bytes
                    continue
                }
            }
            newest = archive.url
        }
        guard total + bytes <= Self.storageLimit else { throw Failure.capacity }
        return newest
    }

    private func removeIfClosed(_ url: URL) throws -> Bool {
        guard file != url else { return false }
        let descriptor = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { return false }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else { return false }
        try files.removeItem(at: url)
        return true
    }
}
