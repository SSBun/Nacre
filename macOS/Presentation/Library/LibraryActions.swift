import AppKit
import NacreApplication
import NacreDomain
import struct NacreDomain.LibraryItem

extension URL {
    /// Match FileAccess's realpath spelling, including /private/var paths.
    var libraryCanonicalURL: URL? {
        guard isFileURL, let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return URL(fileURLWithPath: String(cString: resolved))
    }
}

@MainActor
private final class LibraryAction: NSMenuItem {
    private let handler: () -> Void
    init(_ title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(performAction), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func performAction() { handler() }
}

@MainActor
extension NSMenu {
    @discardableResult
    func command(_ title: String, _ handler: @escaping () -> Void) -> NSMenuItem {
        let entry = LibraryAction(title, handler: handler)
        addItem(entry)
        return entry
    }

    func submenu(_ title: String) -> NSMenu {
        let child = NSMenu(title: title)
        addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = child
        return child
    }
}

enum LibraryPalette {
    static let colors: [NSColor] = [.systemRed, .systemOrange, .systemYellow, .systemGreen, .systemBlue, .systemPurple, .systemGray]
    static var names: [String] { [String(localized: "Red"), String(localized: "Orange"), String(localized: "Yellow"),
                        String(localized: "Green"), String(localized: "Blue"), String(localized: "Purple"), String(localized: "Gray")] }
    static func dot(_ index: Int) -> NSImage {
        NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
            colors[index].setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 2, dy: 2)).fill()
            return true
        }
    }
}

extension LibrarySource {
    var item: LibraryItem? {
        switch destination {
        case .file(let path): return LibraryItem(path: path)
        case .folder(let path): return LibraryItem(path: path, directory: true)
        default: return nil
        }
    }
}
