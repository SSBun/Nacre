import SwiftUI

struct ReadingTabItem: View {
    let title: String
    let selected: Bool
    let namespace: Namespace.ID
    var canClose = true
    let select: () -> Void
    let close: () -> Void
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var width: CGFloat {
        let font = NSFont.systemFont(ofSize: 12, weight: selected ? .medium : .regular)
        let measured = (title as NSString).size(withAttributes: [.font: font]).width
        return max(80, min(180, ceil(measured)) + 40 + (selected ? 13 : 0))
    }

    var body: some View {
        Button(action: select) {
            HStack(spacing: 6) {
                if selected {
                    Circle()
                        .fill(Color.accentColor.gradient)
                        .frame(width: 7, height: 7)
                        .shadow(color: .accentColor.opacity(0.25), radius: 3)
                }
                Text(verbatim: title)
                    .font(.system(size: 12, weight: selected ? .medium : .regular))
                    .foregroundStyle(selected ? .primary : .secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 22)
            }
            .padding(.leading, 12)
            .frame(width: width, height: 30)
            .contentShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(TabPressStyle())
        .background {
            if selected {
                RoundedRectangle(cornerRadius: 6)
                    .fill(.background)
                    .overlay {
                        RoundedRectangle(cornerRadius: 6).strokeBorder(.primary.opacity(0.08))
                    }
                    .shadow(color: .black.opacity(0.1), radius: 5, y: 2)
                    .matchedGeometryEffect(id: "selectedTab", in: namespace)
            } else {
                RoundedRectangle(cornerRadius: 6).fill(.primary.opacity(hovered ? 0.05 : 0))
            }
        }
        .overlay(alignment: .trailing) {
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .frame(width: 16, height: 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canClose)
            .padding(.trailing, 6)
            .opacity(selected || hovered ? 1 : 0)
            .allowsHitTesting(selected || hovered)
            .accessibilityLabel("Close Tab: \(title)")
            .help(title)
        }
        .help(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .onHover { hovered = $0 }
        .animation(ReadingStyle.animation(reduced: reduceMotion), value: hovered)
        .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .leading)))
    }
}

private struct TabPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.65 : 1)
    }
}

struct ReadingWindowNavigation: View {
    @ObservedObject var reader: ReaderBridge
    @ObservedObject var library: ReadingLibraryModel
    let toggleSidebar: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button("Toggle Sidebar", systemImage: "sidebar.left", action: toggleSidebar)
            Button("Back", systemImage: "chevron.left") { reader.send("back") }
                .disabled(!reader.canBack && library.destination == nil)
            Button("Forward", systemImage: "chevron.right") { reader.send("forward") }
                .disabled(library.destination != nil || (!reader.canForward && library.forwardDestination == nil))
        }
        .labelStyle(.iconOnly)
        .buttonStyle(WindowControlStyle())
        .font(.system(size: 14))
    }
}

private struct WindowControlStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: 30, height: 30)
            .background(.primary.opacity(configuration.isPressed ? 0.12 : 0.04), in: RoundedRectangle(cornerRadius: 4))
    }
}

struct ReadingWindowChrome: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Resolver() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class Resolver: NSView {
        private var observer: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let observer { NotificationCenter.default.removeObserver(observer) }
            guard let window else { return }
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.styleMask.insert(.fullSizeContentView)
            window.isMovableByWindowBackground = true
            placeWindowButtons()
            observer = NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: window, queue: .main) { [weak self] _ in
                self?.placeWindowButtons()
            }
        }

        override func layout() {
            super.layout()
            placeWindowButtons()
        }

        private func placeWindowButtons() {
            guard let window else { return }
            let kinds: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
            if let container = window.standardWindowButton(.closeButton)?.superview?.superview {
                var frame = container.frame
                frame.size.height = 52
                frame.origin.y = window.frame.height - 52
                if frame != container.frame { container.frame = frame }
            }
            for (index, kind) in kinds.enumerated() {
                guard let button = window.standardWindowButton(kind), let parent = button.superview else { continue }
                button.isHidden = false
                let target = NSPoint(x: 20 + CGFloat(index) * 20, y: window.frame.height - 26 - button.frame.height / 2)
                let local = parent.convert(target, from: nil)
                if button.frame.origin != local { button.setFrameOrigin(local) }
            }
        }

        deinit {
            if let observer { NotificationCenter.default.removeObserver(observer) }
        }
    }
}
