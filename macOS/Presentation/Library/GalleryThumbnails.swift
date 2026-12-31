import AppKit
import CryptoKit
import ImageIO
import UniformTypeIdentifiers
import WebKit
import NacreApplication
import NacreDomain

typealias GalleryRendererFactory = @MainActor (String) -> any DocumentRenderer<NSView>

extension RenderRequest {
    static func gallery(_ data: DocumentData, ticket: Int, preferences: ReaderPreferences) -> Self {
        return .init(document: data, ticket: ticket, position: .init(), bookmark: nil, preferences: preferences,
                     reportPosition: { _ in }, followLink: { _ in }, readImage: { _ in nil }, reportFailure: { _ in })
    }
}

// One WebKit surface for snapshots, separate from both the reader and the preview panel.
@MainActor
final class GalleryThumbnails {
    static let pageSize = CGSize(width: 630, height: 891)
    static let handoffDuration = 0.20
    let files: any LibraryFileAccess
    let factory: GalleryRendererFactory
    private let disk = GalleryBitmapStore()
    private lazy var renderer = factory("markdown")
    private lazy var boardPreview = WKWebView(frame: CGRect(origin: .zero, size: Self.pageSize))
    private var ticket = 0
    private var rendering = false
    private var queue: [CheckedContinuation<Void, Never>] = []

    private func acquire() async {
        if rendering { await withCheckedContinuation { queue.append($0) } }
        else { rendering = true }
    }

    private func release() {
        if queue.isEmpty { rendering = false }
        else { queue.removeFirst().resume() }
    }

    init(files: any LibraryFileAccess, factory: @escaping GalleryRendererFactory) {
        self.files = files
        self.factory = factory
    }

    func image(for path: String, dark: Bool, visibleOrigin: @MainActor () -> CGFloat? = { 0 }) async throws -> CGImage? {
        let revision = try await files.previewRevision(path)
        let version = DocumentData.kind(of: URL(fileURLWithPath: path)) == "excalidraw" ? "board1" : "v1"
        let key = "\(version):\(dark):\(revision):\(path)"
        if let image = await disk.lookup(key) { return image }
        try Task.checkCancellation()
        // Show cached images while scrolling. Defer expensive first renders until the
        // viewport settles, and drop work for cards that have already left the window.
        while true {
            guard let origin = visibleOrigin() else { return nil }
            try await Task.sleep(for: .milliseconds(70))
            if visibleOrigin() == origin { break }
        }
        await acquire()
        defer { release() }
        try Task.checkCancellation()
        guard visibleOrigin() != nil else { return nil }
        guard let data = try await files.read(path, revision: nil), data.revision == revision else { return nil }
        try Task.checkCancellation()
        let image: CGImage?
        if data.kind == "excalidraw" {
            image = try await boardImage(data, dark: dark)
        } else if data.kind == "pdf" || (data.kind == "image" && data.url.pathExtension.lowercased() != "svg") {
            image = await disk.rasterize(data)
        } else {
            // Limit automatic parsing of large text files. The panel still reads the full document.
            let page: DocumentData
            if ["markdown", "html", "text"].contains(data.kind), data.contents.count > 65_536 {
                let prefix = String(decoding: data.contents.prefix(65_536), as: UTF8.self)
                page = DocumentData(url: data.url, kind: data.kind, revision: revision, contents: Data(prefix.utf8))
            } else {
                page = data
            }
            image = try await snapshot(page, dark: dark)
        }
        try Task.checkCancellation()
        if let image { await disk.save(image, key: key) }
        return image
    }

    private func boardImage(_ data: DocumentData, dark: Bool) async throws -> CGImage? {
        guard let page = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "Reader/whiteboard"),
              let json = data.text else { return nil }
        if boardPreview.url != page {
            boardPreview.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        }
        for _ in 0..<200 {
            if !boardPreview.isLoading && boardPreview.url == page { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        let result = try await boardPreview.callAsyncJavaScript("return await window.board.thumbnail(json, dark)",
            arguments: ["json": json, "dark": dark], in: nil, contentWorld: .page)
        guard let text = result as? String, let bytes = Data(base64Encoded: text),
              let source = CGImageSourceCreateWithData(bytes as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    private func snapshot(_ data: DocumentData, dark: Bool) async throws -> CGImage? {
        guard let web = renderer.view as? WKWebView else { return nil }
        web.frame = CGRect(origin: .zero, size: Self.pageSize)
        ticket += 1
        defer { renderer.reset() }
        var preferences = ReaderPreferences()
        preferences.appearance = dark ? "dark" : "light"
        _ = try await renderer.render(.gallery(data, ticket: ticket, preferences: preferences))
        try Task.checkCancellation()
        let fitImage = data.kind == "image" && data.url.pathExtension.lowercased() != "svg"
        try await Self.preparePage(web, fitImage: fitImage)
        try Task.checkCancellation()
        let config = WKSnapshotConfiguration()
        config.snapshotWidth = NSNumber(value: Double(Self.pageSize.width / 2))
        let snapshot = try await web.takeSnapshot(configuration: config)
        return snapshot.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    // Match the first painted page, including asynchronous diagrams and image decoding.
    static func preparePage(_ web: WKWebView, fitImage: Bool = false) async throws {
        let script = """
        if (fitImage) {
          const article = document.querySelector('#write[data-kind="image"]');
          if (article) {
            article.style.cssText = 'width:100vw;max-width:none;height:100vh;padding:0;margin:0';
            const image = article.querySelector('img');
            if (image) image.style.cssText = 'width:100%;height:100vh;max-height:none;object-fit:contain';
          }
        }
        const ready = async () => {
          await document.fonts.ready;
          await Promise.allSettled(Array.from(document.images, image => image.decode()));
          const deadline = performance.now() + 2400;
          while (performance.now() < deadline && document.querySelector('.md-diagram-panel pre:not([data-render-error])')) {
            await new Promise(resolve => setTimeout(resolve, 25));
          }
        };
        await Promise.race([ready(), new Promise(resolve => setTimeout(resolve, 2500))]);
        window.scrollTo(0, 0);
        """
        _ = try await web.callAsyncJavaScript(script, arguments: ["fitImage": fitImage], in: nil, contentWorld: .page)
    }
}

actor GalleryBitmapStore {
    private let directory = URL.cachesDirectory.appending(path: Bundle.main.bundleIdentifier ?? "Nacre")
        .appending(path: "Gallery-v1", directoryHint: .isDirectory)
    private var writes = 0

    private func url(_ key: String) -> URL {
        let digest = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(digest).appendingPathExtension("png")
    }

    func lookup(_ key: String) -> CGImage? {
        guard !Task.isCancelled, let bytes = try? Data(contentsOf: url(key)),
              let source = CGImageSourceCreateWithData(bytes as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }

    func save(_ image: CGImage, key: String) {
        guard !Task.isCancelled else { return }
        let bytes = NSMutableData()
        guard let encoder = CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(encoder, image, nil)
        guard CGImageDestinationFinalize(encoder) else { return }
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try (bytes as Data).write(to: url(key), options: .atomic)
            defer { writes += 1 }
            guard writes.isMultiple(of: 32) else { return }
            let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
            let files = try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys))
            let entries = files.filter { $0.pathExtension == "png" }.map { ($0, try? $0.resourceValues(forKeys: keys)) }
            var size = 0
            for (file, info) in entries.sorted(by: { ($0.1?.contentModificationDate ?? .distantPast) > ($1.1?.contentModificationDate ?? .distantPast) }) {
                size += info?.fileSize ?? 0
                if size > 128 * 1024 * 1024 { try? fm.removeItem(at: file) }
            }
        } catch { /* Disk caching is optional. */ }
    }

    func rasterize(_ data: DocumentData) -> CGImage? {
        guard !Task.isCancelled else { return nil }
        if data.kind == "pdf" {
            guard let provider = CGDataProvider(data: data.contents as CFData), let pdf = CGPDFDocument(provider),
                  let page = pdf.page(at: 1), let context = CGContext(data: nil, width: 420, height: 594,
                    bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            let pageRect = CGRect(x: 0, y: 0, width: 420, height: 594)
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(pageRect)
            context.concatenate(page.getDrawingTransform(.cropBox, rect: pageRect, rotate: 0, preserveAspectRatio: true))
            context.drawPDFPage(page)
            return context.makeImage()
        }
        guard let source = CGImageSourceCreateWithData(data.contents as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceThumbnailMaxPixelSize: 594,
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }
}
