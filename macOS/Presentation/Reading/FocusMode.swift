import AppKit
import NacreDomain
import NacreApplication

@MainActor
final class FocusMode {
    let list = ReadingList()
    private let panel = NSVisualEffectView()
    private let footer = NSVisualEffectView()
    private let status = NSTextField(labelWithString: "")
    private var monitor: Any?
    private var savedToolbar = true
    private var savedMoves = false
    private weak var window: NSWindow?
    var active: Bool { monitor != nil }
    var exit: (() -> Void)?

    func install(in parent: NSViewController, window: NSWindow) {
        self.window = window
        parent.addChild(list)
        let host = parent.view
        for view in [panel, footer] {
            view.material = .popover
            view.blendingMode = .withinWindow
            view.wantsLayer = true
            view.layer?.cornerRadius = 12
            view.layer?.masksToBounds = true
            view.isHidden = true
            view.translatesAutoresizingMaskIntoConstraints = false
            host.addSubview(view)
        }
        panel.addSubview(list.view)
        list.view.translatesAutoresizingMaskIntoConstraints = false
        status.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        status.translatesAutoresizingMaskIntoConstraints = false
        footer.addSubview(status)
        NSLayoutConstraint.activate([
            panel.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: 6),
            panel.topAnchor.constraint(equalTo: host.topAnchor, constant: 10),
            panel.bottomAnchor.constraint(equalTo: host.bottomAnchor, constant: -10),
            panel.widthAnchor.constraint(equalToConstant: 290),
            list.view.leadingAnchor.constraint(equalTo: panel.leadingAnchor),
            list.view.trailingAnchor.constraint(equalTo: panel.trailingAnchor),
            list.view.topAnchor.constraint(equalTo: panel.topAnchor),
            list.view.bottomAnchor.constraint(equalTo: panel.bottomAnchor),
            footer.centerXAnchor.constraint(equalTo: host.centerXAnchor),
            footer.bottomAnchor.constraint(equalTo: host.bottomAnchor, constant: -12),
            status.leadingAnchor.constraint(equalTo: footer.leadingAnchor, constant: 14),
            status.trailingAnchor.constraint(equalTo: footer.trailingAnchor, constant: -14),
            status.topAnchor.constraint(equalTo: footer.topAnchor, constant: 6),
            status.bottomAnchor.constraint(equalTo: footer.bottomAnchor, constant: -6)
        ])
    }

    func update(_ state: ChapterProgress?) {
        footer.isHidden = !active || state == nil
        guard active, let state else { return }
        let fraction = state.scrollable ? state.fraction : 1
        status.stringValue = "\(Int(fraction * 100))%"
        if let minutes = state.minutes, minutes.isFinite, minutes > 0 {
            let remaining = Int(ceil(min(1_000_000, minutes) * (1 - fraction)))
            status.stringValue += "  ·  " + String(localized: "\(remaining) min left")
        }
    }

    func enter() {
        guard let window, !active else { return }
        savedToolbar = window.toolbar?.isVisible == true
        savedMoves = window.acceptsMouseMovedEvents
        window.acceptsMouseMovedEvents = true
        window.toolbar?.isVisible = false
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .keyDown]) { [weak self] event in
            guard let self, let window = self.window, event.window === window, window.attachedSheet == nil else { return event }
            if event.type == .keyDown {
                guard event.keyCode == 53, !(window.firstResponder is NSTextView) else { return event }
                self.exit?()
                return nil
            }
            let point = event.locationInWindow
            let distance = window.frame.height - point.y
            if distance < 36 { window.toolbar?.isVisible = true }
            else if distance > 90 && !(window.firstResponder is NSTextView) { window.toolbar?.isVisible = false }
            if point.x < 16 && distance > 60 && self.list.hasDocuments { self.panel.isHidden = false }
            else if point.x > 310 { self.panel.isHidden = true }
            return event
        }
    }

    func leave() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        panel.isHidden = true
        footer.isHidden = true
        window?.acceptsMouseMovedEvents = savedMoves
        window?.toolbar?.isVisible = savedToolbar
    }
}
