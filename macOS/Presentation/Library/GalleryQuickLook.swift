import AppKit
import QuartzCore
import WebKit
import NacreApplication
import NacreDomain

// A separate surface keeps previews out of the reading history and draft session.
@MainActor
final class GalleryQuickLook: NSPanel, NSWindowDelegate {
    var preferences = ReaderPreferences() {
        didSet { (renderer as? any ReaderPreferenceApplying)?.changePreferences(preferences) }
    }
    var move: ((Int) -> Void)?
    var openDocument: (() -> Void)?
    var returnPage: (() -> GalleryPage?)?
    private var backdrop: NSView?
    private var closing = false
    private var openAfterClose = false

    private func dim(_ owner: NSWindow) {
        guard let content = owner.contentView, let host = content.superview else { return }
        let shade = NSView(frame: content.frame)
        shade.autoresizingMask = [.width, .height]
        shade.wantsLayer = true
        shade.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.38).cgColor
        shade.alphaValue = 0
        shade.setAccessibilityElement(false)
        host.addSubview(shade, positioned: .above, relativeTo: content)
        backdrop = shade
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : GalleryPageZoom.openingDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            shade.animator().alphaValue = 1
        }
    }
    private var pending: Task<Void, Never>?
    private var renderer: (any DocumentRenderer<NSView>)?
    private var webReader: (any DocumentRenderer<NSView>)?
    private var serial = 0
    private weak var source: NSView?
    private var transition: GalleryPageZoom?
    private var placeholder: NSView?

    private func cancelTransition() {
        transition?.dismiss()
        transition = nil
        alphaValue = 1
        placeholder?.removeFromSuperview()
        placeholder = nil
    }

    override var canBecomeKey: Bool { true }

    init() {
        super.init(contentRect: NSRect(origin: .zero, size: GalleryThumbnails.pageSize),
                   styleMask: [.borderless, .resizable], backing: .buffered, defer: true)
        hasShadow = true
        animationBehavior = .none
        isReleasedWhenClosed = false
        delegate = self
        minSize = NSSize(width: 340, height: 280)
    }

    func show(_ document: LibraryDocument, from source: NSView, using thumbnails: GalleryThumbnails,
              page: GalleryPage? = nil) {
        guard !closing, let owner = source.window else { return }
        self.source = source
        let opening = !isVisible
        cancelTransition()
        if opening {
            let area = owner.screen?.visibleFrame ?? owner.frame
            let pageSize = GalleryThumbnails.pageSize
            let chrome = frameRect(forContentRect: NSRect(origin: .zero, size: pageSize)).height - pageSize.height
            let scale = min(1.25, area.width * 0.92 / pageSize.width, (area.height * 0.92 - chrome) / pageSize.height)
            let width = floor(pageSize.width * scale)
            let content = NSRect(x: 0, y: 0, width: width, height: round(pageSize.height * width / pageSize.width))
            let size = frameRect(forContentRect: content).size
            setFrame(constrainFrameRect(NSRect(x: owner.frame.midX - size.width / 2, y: owner.frame.midY - size.height / 2,
                                              width: size.width, height: size.height), to: owner.screen), display: false)
            if page != nil && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { alphaValue = 0 }
            dim(owner)
            owner.addChildWindow(self, ordered: .above)
        }
        title = document.item.title
        pending?.cancel()
        renderer?.reset()
        renderer = nil
        serial += 1
        let ticket = serial
        let holder = NSView(frame: NSRect(origin: .zero, size: contentLayoutRect.size))
        contentView = holder
        let status = NSTextField(labelWithString: String(localized: "Loading…"))
        status.alignment = .center
        status.frame = holder.bounds.insetBy(dx: 12, dy: max(0, holder.bounds.height / 2 - 12))
        status.autoresizingMask = [.width, .minYMargin, .maxYMargin]
        holder.addSubview(status)
        makeKeyAndOrderFront(nil)
        if opening, alphaValue == 0, let page {
            // Keep the enlarged page in the panel if I/O takes longer than the flight.
            let cover = NSView(frame: holder.bounds)
            cover.autoresizingMask = [.width, .height]
            cover.wantsLayer = true
            cover.layerContentsRedrawPolicy = .never
            cover.layer?.contents = page.contents
            cover.layer?.contentsGravity = .resizeAspect
            cover.layer?.backgroundColor = page.background
            cover.layer?.masksToBounds = true
            holder.addSubview(cover)
            placeholder = cover
            transition = GalleryPageZoom(page: page, destination: convertToScreen(contentLayoutRect))
        }
        pending = Task { [weak self] in
            defer {
                if let self, serial == ticket, !Task.isCancelled, let cover = placeholder {
                    placeholder = nil
                    if let transition {
                        cover.removeFromSuperview()
                        transition.reveal(self)
                    } else {
                        NSAnimationContext.runAnimationGroup { context in
                            context.duration = GalleryThumbnails.handoffDuration
                            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                            cover.animator().alphaValue = 0
                        } completionHandler: {
                            Task { @MainActor in cover.removeFromSuperview() }
                        }
                    }
                }
            }
            do {
                if !opening { try await Task.sleep(for: .milliseconds(40)) }
                guard let data = try await thumbnails.files.read(document.item.path, revision: nil),
                      !Task.isCancelled, let self, ticket == serial else { return }
                if data.kind == "excalidraw" {
                    let dark = holder.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                    let image = try await thumbnails.image(for: document.item.path, dark: dark)
                    guard !Task.isCancelled, ticket == serial else { return }
                    let canvas = NSImageView(frame: holder.bounds)
                    canvas.autoresizingMask = [.width, .height]
                    canvas.imageScaling = .scaleProportionallyUpOrDown
                    if let image {
                        canvas.image = NSImage(cgImage: image, size: GalleryThumbnails.pageSize)
                    } else if let scene = try JSONSerialization.jsonObject(with: data.contents) as? [String: Any],
                              scene["type"] as? String == "excalidraw", (scene["elements"] as? [Any])?.isEmpty == true {
                        canvas.wantsLayer = true
                        canvas.layer?.backgroundColor = (dark ? NSColor.black : .white).cgColor
                    } else { throw CocoaError(.fileReadCorruptFile) }
                    holder.addSubview(canvas, positioned: .below, relativeTo: status)
                    status.removeFromSuperview()
                    return
                }
                let reader: any DocumentRenderer<NSView>
                if data.kind == "pdf" { reader = thumbnails.factory(data.kind) }
                else {
                    reader = webReader ?? thumbnails.factory(data.kind)
                    webReader = reader
                }
                renderer = reader
                reader.view.isHidden = true
                let surface = reader.view
                surface.translatesAutoresizingMaskIntoConstraints = false
                holder.addSubview(surface, positioned: .below, relativeTo: status)
                NSLayoutConstraint.activate([
                    surface.leadingAnchor.constraint(equalTo: holder.leadingAnchor),
                    surface.trailingAnchor.constraint(equalTo: holder.trailingAnchor),
                    surface.topAnchor.constraint(equalTo: holder.topAnchor),
                    surface.bottomAnchor.constraint(equalTo: holder.bottomAnchor)
                ])
                holder.layoutSubtreeIfNeeded()
                _ = try await reader.render(.gallery(data, ticket: ticket, preferences: preferences))
                guard !Task.isCancelled, ticket == serial else { return }
                if let web = reader.view as? WKWebView {
                    try await GalleryThumbnails.preparePage(web)
                    guard !Task.isCancelled, ticket == serial else { return }
                }
                reader.view.isHidden = false
                status.removeFromSuperview()
            } catch {
                if !Task.isCancelled { status.stringValue = error.localizedDescription }
            }
        }
        transition?.start(above: self) { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, serial == ticket, let zoom = transition else { return }
                await zoom.finishOpening()
                guard serial == ticket, transition === zoom else { return }
                alphaValue = 1
                zoom.dismiss()
                transition = nil
            }
        }
    }

    // Keep the close transition consistent for keyboard and window commands.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command, event.charactersIgnoringModifiers == "w" {
            close()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
    override func performClose(_ sender: Any?) {
        close()
    }

    override func close() {
        guard !closing else { return }
        guard isVisible, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            finishClose()
            return
        }
        closing = true
        pending?.cancel()
        serial += 1
        let ticket = serial
        let start = transition?.visibleFrame ?? convertToScreen(contentLayoutRect)
        transition?.dismiss()
        transition = nil
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.24
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            backdrop?.animator().alphaValue = 0
        }
        let finish: @MainActor () -> Void = { [weak self] in
            guard let self, serial == ticket, closing else { return }
            finishClose()
        }
        if let page = returnPage?() {
            let zoom = GalleryPageZoom(page: page, destination: start, returning: true)
            transition = zoom
            zoom.start(above: self, completion: finish)
            alphaValue = 0
        } else {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.24
                animator().alphaValue = 0
            } completionHandler: { Task { @MainActor in finish() } }
        }
    }

    func closeImmediately() {
        openAfterClose = false
        finishClose()
    }

    private func finishClose() {
        let shouldOpen = openAfterClose
        openAfterClose = false
        super.close()
        if shouldOpen { openDocument?() }
    }

    override func sendEvent(_ event: NSEvent) {
        if closing && event.type == .keyDown { return }
        if event.type == .keyDown, event.modifierFlags.intersection([.command, .option, .control]).isEmpty {
            switch event.keyCode {
            case 49: if !event.isARepeat { close() }; return
            case 53: close(); return
            case 123, 126: move?(-1); return
            case 124, 125: move?(1); return
            case 36, 76: openAfterClose = true; close(); return
            default: break
            }
        }
        super.sendEvent(event)
    }

    func windowWillClose(_ notification: Notification) {
        closing = false
        returnPage = nil
        backdrop?.removeFromSuperview()
        backdrop = nil
        pending?.cancel()
        pending = nil
        serial += 1
        cancelTransition()
        renderer?.reset()
        renderer = nil
        webReader = nil
        contentView = nil
        parent?.removeChildWindow(self)
        source?.window?.makeKey()
        if let source { source.window?.makeFirstResponder(source) }
    }
}
