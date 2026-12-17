import Foundation
import OSLog
import Security
import NacreApplication

/// Structured, local diagnostics for one running Nacre process.
package final class DiagnosticLog: DiagnosticSettings, @unchecked Sendable {
    package static let shared = DiagnosticLog()
    private static let didChange = Notification.Name("NacreDiagnosticLogDidChange")
    private static let preferenceKey = "nacre-record-diagnostic-logs"

    package typealias Status = DiagnosticStatus
    package typealias ViewSnapshot = DiagnosticSnapshot
    package var changeNotification: Notification.Name { Self.didChange }

    package typealias Context = DiagnosticContext
    package typealias Event = DiagnosticEvent

    private struct Build: Encodable {
        let version: String?
        let build: String?
        let codeHash: String?
        let macOS: String
        let debug: Bool

        init() {
            let bundle = Bundle.main
            version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String
            let os = ProcessInfo.processInfo.operatingSystemVersion
            macOS = "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"
            #if DEBUG
            debug = true
            #else
            debug = false
            #endif
            var code: SecCode?
            var staticCode: SecStaticCode?
            var info: CFDictionary?
            if SecCodeCopySelf([], &code) == errSecSuccess, let code,
               SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode,
               SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
               let hash = (info as? [String: Any])?[kSecCodeInfoUnique as String] as? Data {
                codeHash = hash.map { String(format: "%02x", $0) }.joined()
            } else {
                codeHash = nil
            }
        }
    }

    private struct Entry {
        let event: Event
        let timestamp: Date
        let context: Context
    }

    private struct Line: Encodable {
        let schemaVersion = 1
        let timestamp: String
        let seq: UInt64
        let level: String
        let component: String
        let event: Event.Name
        let sessionID: UUID
        let documentID: UUID?
        let operationID: UUID?
        let details: Event.Details
        let build: Build?
    }

    private let queue = DispatchQueue(label: "Nacre.DiagnosticLog", qos: .utility)
    private let lock = NSLock()
    private let writer: DiagnosticLogFile
    private let logger: Logger

    // Admission and the settings snapshot are protected by lock. File I/O is queue-only.
    private var status = Status()
    private var capture: UUID?
    private var documents: [String: UUID] = [:]
    private var pending: [Event.Name: Entry] = [:]
    private var scheduledFlush: UUID?
    private var queuedCount = 0
    private var droppedCount = 0
    private var sequence: UInt64 = 0
    private let encoder = JSONEncoder()
    private let dateFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    private lazy var buildInfo = Build()

    private init() {
        let identifier = Bundle.main.bundleIdentifier ?? "com.ssbun.nacre"
        let directory = URL.libraryDirectory.appending(path: "Logs/Nacre", directoryHint: .isDirectory)
            .appending(path: identifier, directoryHint: .isDirectory)
        writer = DiagnosticLogFile(directory: directory)
        logger = Logger(subsystem: identifier, category: "Diagnostics")
    }

    package var currentStatus: Status { lock.withLock { status } }
    package var isRecording: Bool { lock.withLock { capture != nil } }
    package var hasPendingSession: Bool { lock.withLock { status.requested || status.state == .stopping } }

    package func restorePreference(snapshot: ViewSnapshot) {
        if UserDefaults.standard.bool(forKey: Self.preferenceKey) {
            setEnabled(true, snapshot: snapshot)
        } else {
            queue.async { [self] in
                do {
                    let latest = try writer.prune()
                    lock.withLock { if !status.requested { status.file = latest } }
                    notifySettings()
                } catch {
                    logger.error("Could not inspect local diagnostic logs.")
                }
            }
        }
    }

    package func setEnabled(_ enabled: Bool, snapshot: ViewSnapshot = ViewSnapshot()) {
        UserDefaults.standard.set(enabled, forKey: Self.preferenceKey)
        if enabled { start(snapshot) }
        else { stop() }
    }

    package func finishForTermination() async {
        stop()
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume() }
        }
    }

    package func context(for document: String?, operation: Bool = false) -> Context? {
        lock.withLock { makeContext(for: document, operation: operation) }
    }

    package func record(_ event: @autoclosure () -> Event, document: String? = nil) {
        guard let context = context(for: document) else { return }
        record(event(), context: context)
    }

    package func record(_ event: @autoclosure () -> Event, context: Context?) {
        guard let context else { return }
        lock.withLock {
            guard capture == context.capture else { return }
            let event = event()
            let entry = Entry(event: event, timestamp: Date(), context: context)
            if event.name.coalesces {
                pending[event.name] = entry
                scheduleFlush(for: context.capture)
            } else {
                flushCoalesced()
                enqueue(entry)
            }
        }
    }

    private func makeContext(for document: String?, operation: Bool) -> Context? {
        guard let capture else { return nil }
        let documentID = document.map { path in
            if let id = documents[path] { return id }
            let id = UUID()
            documents[path] = id
            return id
        }
        return Context(capture: capture, documentID: documentID, operationID: operation ? UUID() : nil)
    }

    private func start(_ snapshot: ViewSnapshot) {
        lock.withLock {
            guard !status.requested else { return }
            let id = UUID()
            capture = id
            status.requested = true
            status.state = .starting
            status.file = nil
            status.lastMarker = nil
            guard let context = makeContext(for: snapshot.document, operation: false) else { return }
            let event = Event(.started, .init(mode: snapshot.mode, draft: snapshot.draft, dirty: snapshot.dirty))
            let entry = Entry(event: event, timestamp: Date(), context: context)
            queue.async { [self] in
                write(entry)
                lock.withLock {
                    if capture == id { status.state = .recording }
                }
                notifySettings()
            }
        }
        notifySettings()
    }

    private func stop() {
        lock.withLock {
            guard status.requested else { return }
            status.requested = false
            status.state = .stopping
            let context = makeContext(for: nil, operation: false)
            capture = nil
            documents.removeAll()
            flushCoalesced()
            let dropped = takeDroppedCount()
            queue.async { [self] in
                if let context {
                    if dropped > 0 {
                        write(Entry(event: Event(.dropped, .init(count: dropped)), timestamp: Date(), context: context))
                    }
                    write(Entry(event: Event(.stopped), timestamp: Date(), context: context))
                }
                writer.close()
                lock.withLock {
                    if !status.requested { status.state = .off }
                }
                notifySettings()
            }
        }
        notifySettings()
    }

    private func scheduleFlush(for id: UUID) {
        guard scheduledFlush == nil else { return }
        let timer = UUID()
        scheduledFlush = timer
        queue.asyncAfter(deadline: .now() + .milliseconds(90)) { [self] in
            lock.withLock {
                guard capture == id, scheduledFlush == timer else { return }
                flushCoalesced()
            }
        }
    }

    private func flushCoalesced() {
        scheduledFlush = nil
        let entries = pending.values.sorted { $0.timestamp < $1.timestamp }
        pending.removeAll(keepingCapacity: true)
        for entry in entries { enqueue(entry) }
    }

    private func enqueue(_ entry: Entry) {
        let limit: Int
        switch entry.event.name {
        case .presentation, .glyphs: limit = 192
        case .marker: limit = 272
        default: limit = 256
        }
        guard queuedCount < limit else { droppedCount += 1; return }
        let dropped = takeDroppedCount()
        queuedCount += 1
        queue.async { [self] in
            if dropped > 0 {
                write(Entry(event: Event(.dropped, .init(count: dropped)), timestamp: entry.timestamp, context: entry.context))
            }
            write(entry)
            lock.withLock { queuedCount -= 1 }
        }
    }

    private func takeDroppedCount() -> Int {
        let count = droppedCount
        droppedCount = 0
        return count
    }

    // Accessed only on queue. Prevent repeated writes after a capture has failed.
    private var failedCapture: UUID?

    private func write(_ entry: Entry) {
        guard failedCapture != entry.context.capture else { return }
        let event = entry.event
        sequence += 1
        let line = Line(timestamp: dateFormatter.string(from: entry.timestamp), seq: sequence,
                        level: event.details.failed ? "error" : event.name.coalesces ? "debug" : "info",
                        component: event.name.component, event: event.name, sessionID: entry.context.capture,
                        documentID: entry.context.documentID, operationID: entry.context.operationID,
                        details: event.details, build: event.name == .started ? buildInfo : nil)
        do {
            var bytes = try encoder.encode(line)
            bytes.append(0x0a)
            let file = try writer.append(bytes, capture: entry.context.capture)
            if event.name == .marker || event.name == .stopped { try writer.synchronize() }
            let changed = lock.withLock {
                guard capture == entry.context.capture || !status.requested else { return false }
                let changed = status.file != file || event.name == .marker
                if event.name == .marker { status.lastMarker = entry.timestamp }
                status.file = file
                return changed
            }
            if changed { notifySettings() }
        } catch {
            failedCapture = entry.context.capture
            writer.close()
            lock.withLock {
                guard capture == entry.context.capture else { return }
                capture = nil
                documents.removeAll()
                scheduledFlush = nil
                pending.removeAll()
                droppedCount = 0
                status.state = error as? DiagnosticLogFile.Failure == .capacity ? .limited : .failed
            }
            logger.error("Local diagnostic recording stopped because a write failed.")
            notifySettings()
        }
    }

    private func notifySettings() {
        DispatchQueue.main.async { [self] in
            NotificationCenter.default.post(name: Self.didChange, object: self)
        }
    }
}
