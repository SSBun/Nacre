import Foundation
import CoreServices
import NacreApplication

/// One stream per library window. FSEvents coalesces bursts before delivery.
private final class FolderEvents: @unchecked Sendable {
    private let stream: FSEventStreamRef
    private final class Sink {
        let yield: (LibraryChanges) -> Void
        init(_ yield: @escaping (LibraryChanges) -> Void) { self.yield = yield }
    }

    init?(paths: [String], changed: @escaping (LibraryChanges) -> Void) {
        let sink = Sink(changed)
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(sink).toOpaque(), retain: {
            _ = Unmanaged<Sink>.fromOpaque($0!).retain()
            return $0
        }, release: { Unmanaged<Sink>.fromOpaque($0!).release() }, copyDescription: nil)
        let created = withExtendedLifetime(sink) {
            FSEventStreamCreate(nil, { _, info, count, raw, flags, _ in
                guard let info else { return }
                let names = raw.assumingMemoryBound(to: UnsafePointer<CChar>.self)
                let recovery = UInt32(kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagRootChanged | kFSEventStreamEventFlagEventIdsWrapped)
                let structural = UInt32(kFSEventStreamEventFlagItemCreated | kFSEventStreamEventFlagItemRemoved | kFSEventStreamEventFlagItemRenamed | kFSEventStreamEventFlagItemInodeMetaMod | kFSEventStreamEventFlagItemFinderInfoMod)
                var changes = LibraryChanges()
                for i in 0..<count {
                    if flags[i] & recovery != 0 { changes.rescan = true; break }
                    let path = String(cString: names[i])
                    if flags[i] & structural != 0 {
                        changes.structuralPaths.insert(path)
                    } else if flags[i] & UInt32(kFSEventStreamEventFlagItemModified) != 0 {
                        changes.documents.insert(path)
                    }
                }
                Unmanaged<Sink>.fromOpaque(info).takeUnretainedValue().yield(changes)
            }, &context, paths as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.35,
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagWatchRoot))
        }
        guard let created else { return nil }
        stream = created
        FSEventStreamSetDispatchQueue(stream, DispatchQueue.global(qos: .utility))
        guard FSEventStreamStart(stream) else { return nil }
    }

    deinit {
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }
}

extension FileAccess {
    package func changes(in roots: [String]) -> AsyncStream<LibraryChanges> {
        let paths = roots.filter { path in
            guard let folder = try? authorize(path) else { return false }
            return folder.directory && folder.url.path == path
        }
        return AsyncStream { continuation in
            guard !paths.isEmpty, let events = FolderEvents(paths: paths, changed: { batch in
                continuation.yield(batch)
            }) else { continuation.finish(); return }
            continuation.onTermination = { [events] _ in _ = events }
        }
    }
}
