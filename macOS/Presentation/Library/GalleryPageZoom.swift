import AppKit
import QuartzCore

struct GalleryPage {
    let frame: CGRect
    let contents: Any
    let background: CGColor?
}

/// Animate one cached bitmap in screen space. The live reader lays out only at its final size.
@MainActor
final class GalleryPageZoom {
    private let overlay: NSWindow
    private let paper = CALayer()
    private let origin: CGRect
    private let destination: CGRect
    private let returning: Bool
    private var active = true
    private var startedAt: CFTimeInterval = 0
    private var handoff: Task<Void, Never>?
    static let openingDuration: TimeInterval = 0.40
    private let duration: TimeInterval

    var visibleFrame: CGRect? {
        guard active, let layer = paper.presentation() else { return nil }
        return overlay.convertToScreen(layer.frame)
    }

    init(page: GalleryPage, destination: CGRect, returning: Bool = false) {
        duration = returning ? 0.24 : Self.openingDuration
        self.returning = returning
        origin = returning ? destination : page.frame
        self.destination = returning ? page.frame : destination
        let area = page.frame.union(destination).integral
        overlay = NSWindow(contentRect: area, styleMask: .borderless, backing: .buffered, defer: false)
        overlay.isReleasedWhenClosed = false
        overlay.animationBehavior = .none
        overlay.isOpaque = false
        overlay.backgroundColor = .clear
        overlay.hasShadow = false
        overlay.ignoresMouseEvents = true
        overlay.isExcludedFromWindowsMenu = true
        let canvas = NSView(frame: CGRect(origin: .zero, size: area.size))
        canvas.layer = CALayer()
        canvas.wantsLayer = true
        overlay.contentView = canvas
        paper.frame = overlay.convertFromScreen(origin)
        paper.backgroundColor = page.background
        paper.contents = page.contents
        paper.contentsGravity = .resizeAspect
        paper.masksToBounds = true
        paper.cornerRadius = 5
        canvas.layer?.addSublayer(paper)
    }

    func start(above panel: NSPanel, completion: @escaping @MainActor () -> Void) {
        panel.addChildWindow(overlay, ordered: .above)
        overlay.orderFront(nil)
        let target = overlay.convertFromScreen(destination)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        paper.frame = overlay.convertFromScreen(origin)
        CATransaction.commit()
        overlay.displayIfNeeded()
        CATransaction.flush()
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            Task { @MainActor in
                guard self?.active == true else { return }
                completion()
            }
        }
        let animation = CABasicAnimation(keyPath: "bounds")
        animation.fromValue = paper.bounds
        let movement = CABasicAnimation(keyPath: "position")
        movement.fromValue = paper.position
        CATransaction.setDisableActions(true)
        paper.frame = target
        animation.toValue = paper.bounds
        movement.toValue = paper.position
        let group = CAAnimationGroup()
        group.animations = [animation, movement]
        animation.duration = duration
        movement.duration = duration
        group.duration = duration
        group.timingFunction = returning
            ? CAMediaTimingFunction(controlPoints: 0.4, 0, 0.2, 1)
            : CAMediaTimingFunction(controlPoints: 0.22, 0.75, 0.22, 1)
        startedAt = CACurrentMediaTime()
        paper.add(group, forKey: "pageZoom")
        CATransaction.commit()
        CATransaction.flush()
    }

    func reveal(_ panel: NSPanel) {
        guard active, !returning else { return }
        // The ease-out curve puts the moving page near its destination by halfway.
        let start = max(startedAt + duration * 0.5, CACurrentMediaTime())
        let end = max(start + 0.09, startedAt + duration - 0.024)
        handoff = Task { [weak self, weak panel] in
            try? await Task.sleep(for: .seconds(max(0, start - CACurrentMediaTime())))
            while !Task.isCancelled, let self, active, let panel {
                let now = CACurrentMediaTime()
                if now >= start {
                    let t = min(1, (now - start) / max(0.001, end - start))
                    // Establish an opaque backing before fading the moving paper.
                    // Complementary window alphas expose up to 25% of the backdrop.
                    let backing = min(1, t * 4)
                    let fade = max(0, (t - 0.25) / 0.75)
                    panel.alphaValue = backing * backing * (3 - 2 * backing)
                    overlay.alphaValue = 1 - fade * fade * (3 - 2 * fade)
                    if t >= 1 {
                        self.handoff = nil
                        return
                    }
                }
                try? await Task.sleep(for: .milliseconds(8))
            }
        }
    }

    func finishOpening() async {
        await handoff?.value
    }

    func dismiss() {
        guard active else { return }
        active = false
        handoff?.cancel()
        paper.removeAllAnimations()
        paper.contents = nil
        overlay.parent?.removeChildWindow(overlay)
        overlay.orderOut(nil)
    }
}
