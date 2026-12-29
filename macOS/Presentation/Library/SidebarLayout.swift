import AppKit
import NacreDomain

/// Stable keys keep the layout independent of the interface language.
enum SidebarSection: String, CaseIterable {
    case library, context, pins, reading, creative, tags, folders

    var title: String {
        switch self {
        case .library: String(localized: "Library")
        case .context: String(localized: "Enclosing Folder")
        case .pins: String(localized: "Pinned")
        case .reading: String(localized: "Reading")
        case .creative: String(localized: "Creative Tools")
        case .tags: String(localized: "Tags")
        case .folders: String(localized: "Folders")
        }
    }
}

struct SidebarLayout {
    static let dragType = NSPasteboard.PasteboardType("com.ssbun.nacre.sidebar-section")
    private static let key = "Nacre.sidebar.layout.v1"
    private(set) var order: [SidebarSection] = []
    private(set) var hidden: Set<SidebarSection> = []

    init() {
        let saved = UserDefaults.standard.dictionary(forKey: Self.key) as? [String: [String]]
        for section in (saved?["order"] ?? []).compactMap(SidebarSection.init(rawValue:)) + SidebarSection.allCases where !order.contains(section) {
            order.append(section)
        }
        hidden = Set((saved?["hidden"] ?? []).compactMap(SidebarSection.init(rawValue:)))
    }

    mutating func reset() {
        order = SidebarSection.allCases
        hidden.removeAll()
        save()
    }

    mutating func toggle(_ section: SidebarSection) {
        if !hidden.insert(section).inserted { hidden.remove(section) }
        save()
    }

    mutating func move(_ section: SidebarSection, before target: SidebarSection?) {
        guard section != target else { return }
        order.removeAll { $0 == section }
        order.insert(section, at: target.flatMap { order.firstIndex(of: $0) } ?? order.count)
        save()
    }

    private func save() {
        UserDefaults.standard.set(["order": order.map(\.rawValue), "hidden": hidden.map(\.rawValue)], forKey: Self.key)
    }
}

enum SidebarMetrics {
    static let row: CGFloat = 38
    static let heading: CGFloat = 42
    static let indent: CGFloat = 13
    static let radius: CGFloat = 9
    static let icon: CGFloat = 19
}

@MainActor
enum SidebarPalette {
    static var selection: NSColor {
        NSColor.labelColor.withAlphaComponent(NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast ? 0.24 : 0.14)
    }
}

enum SidebarMotion {
    static let section = 0.18
    static let hover = 0.12
    static let frame = Duration.milliseconds(26)
}

/// Headers are not selectable. Initiate reordering directly from the header surface.
final class SidebarHeader: NSStackView, NSDraggingSource {
    var section: SidebarSection?
    var showMenu: (() -> NSMenu?)?
    let actions = NSButton()
    private var origin: NSPoint?

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        return hit === actions ? hit : self
    }

    override func menu(for event: NSEvent) -> NSMenu? { showMenu?() }

    override func mouseDown(with event: NSEvent) { origin = event.locationInWindow }

    override func mouseDragged(with event: NSEvent) {
        guard let origin, let section, hypot(event.locationInWindow.x - origin.x, event.locationInWindow.y - origin.y) > 4 else { return }
        self.origin = nil
        let pasteboard = NSPasteboardItem()
        pasteboard.setString(section.rawValue, forType: SidebarLayout.dragType)
        let drag = NSDraggingItem(pasteboardWriter: pasteboard)
        let image = NSImage(size: bounds.size)
        if let rep = bitmapImageRepForCachingDisplay(in: bounds) {
            cacheDisplay(in: bounds, to: rep)
            image.addRepresentation(rep)
        }
        drag.setDraggingFrame(bounds, contents: image)
        beginDraggingSession(with: [drag], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? .move : []
    }

    func installActions() {
        actions.image = NSImage(systemSymbolName: "ellipsis", accessibilityDescription: String(localized: "Section Actions"))
        actions.isBordered = false
        actions.target = self
        actions.action = #selector(openMenu)
        actions.isHidden = true
        actions.widthAnchor.constraint(equalToConstant: 20).isActive = true
        addArrangedSubview(actions)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeInKeyWindow, .mouseEnteredAndExited], owner: self))
    }

    @objc private func openMenu() {
        showMenu?()?.popUp(positioning: nil, at: NSPoint(x: 0, y: actions.bounds.minY), in: actions)
    }

    override func mouseEntered(with event: NSEvent) { actions.isHidden = false }
    override func mouseExited(with event: NSEvent) { actions.isHidden = true }
}
