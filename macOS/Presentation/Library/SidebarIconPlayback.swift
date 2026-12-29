import AppKit

/// Owns one short sequence per control. The original image remains the source for every frame.
@MainActor
final class SidebarIconPlayback {
    private var playback: Task<Void, Never>?
    private var restore: (() -> Void)?

    func stop() {
        playback?.cancel()
        playback = nil
        restore?()
        restore = nil
    }

    func play<Control: NSView>(_ control: Control, image: ReferenceWritableKeyPath<Control, NSImage?>, symbol: String) {
        stop()
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              let original = control[keyPath: image], !symbol.isEmpty else { return }
        restore = { [weak control] in control?[keyPath: image] = original }
        playback = Task { [weak self, weak control] in
            for index in 1..<18 {
                guard !Task.isCancelled else { return }
                guard let control, control.window != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { break }
                control[keyPath: image] = SidebarFrame.image(original, symbol: symbol, time: CGFloat(index) / 18)
                try? await Task.sleep(for: SidebarMotion.frame)
            }
            if !Task.isCancelled { self?.stop() }
        }
    }
}

/// Draws template frames in a 20-point coordinate system with the origin at bottom left.
private enum SidebarFrame {
    static func image(_ original: NSImage, symbol: String, time: CGFloat) -> NSImage {
        let frame = NSImage(size: original.size, flipped: false) { bounds in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            c.scaleBy(x: bounds.width / 20, y: bounds.height / 20)
            let canvas = CGRect(x: 0, y: 0, width: 20, height: 20)
            let lift = pow(sin(time * .pi), 2)
            let turn = time * time * (3 - 2 * time)
            c.setLineCap(.round)
            c.setLineJoin(.round)
            c.setLineWidth(1.5)
            c.setStrokeColor(CGColor(gray: 0, alpha: 1))
            c.setFillColor(CGColor(gray: 0, alpha: 1))
            func base() { original.draw(in: canvas) }
            func line(_ a: CGFloat, _ b: CGFloat, _ x: CGFloat, _ y: CGFloat) {
                c.move(to: CGPoint(x: a, y: b))
                c.addLine(to: CGPoint(x: x, y: y))
                c.strokePath()
            }
            func rotate(_ angle: CGFloat) {
                c.translateBy(x: 10, y: 10)
                c.rotate(by: angle)
                c.translateBy(x: -10, y: -10)
            }
            switch symbol {
            case "clock":
                base()
                c.setBlendMode(.clear)
                c.fillEllipse(in: canvas.insetBy(dx: 3, dy: 3))
                c.setBlendMode(.normal)
                line(10, 10, 6, 10)
                let angle = turn * 2 * .pi
                line(10, 10, 10 + 5.5 * sin(angle), 10 + 5.5 * cos(angle))
            case "tray":
                base()
                c.setAlpha(lift)
                let y = 15 - turn * 9
                line(10, y + 4, 10, y)
                line(7.5, y + 2.5, 10, y)
                line(12.5, y + 2.5, 10, y)
            case "house":
                base()
                c.setBlendMode(.clear)
                c.fill(CGRect(x: 7.8, y: 1.5, width: 4.4 * lift, height: 7))
            case "point.3.connected.trianglepath.dotted":
                base()
                let points: [CGPoint] = [.init(x: 4, y: 16), .init(x: 16, y: 16), .init(x: 10, y: 4), .init(x: 4, y: 16)]
                let segment = Int(turn * 3)
                let a = points[segment], b = points[segment + 1]
                let progress = turn * 3 - CGFloat(segment)
                c.setAlpha(min(1, lift * 4))
                let x = a.x + (b.x - a.x) * progress, y = a.y + (b.y - a.y) * progress
                line(a.x, a.y, x, y)
                c.fillEllipse(in: CGRect(x: x - 2, y: y - 2, width: 4, height: 4))
            case "pencil.and.outline":
                base()
                c.setAlpha(min(1, lift * 3))
                line(3, 2, 3 + 14 * turn, 2)
            case "folder.open":
                base()
                c.setAlpha(lift)
                c.move(to: CGPoint(x: 2, y: 4))
                c.addLine(to: CGPoint(x: 5, y: 10))
                c.addLine(to: CGPoint(x: 18, y: 10))
                c.addLine(to: CGPoint(x: 15, y: 4))
                c.fillPath()
            case "link", "pin":
                rotate(0.3 * sin(time * 2 * .pi) * lift)
                base()
            case "star", "bookmark", "folder", "doc", "doc.text", "photo", "square.stack":
                base()
                c.clip(to: CGRect(x: 0, y: 0, width: 20, height: 20 * lift))
                let filled = symbol + ".fill"
                NSImage(systemSymbolName: filled, accessibilityDescription: nil)?.draw(in: canvas)
            case "ellipsis":
                for i in 0..<3 {
                    let phase = max(0, min(1, 2 * time - CGFloat(i) * 0.45))
                    c.fillEllipse(in: CGRect(x: 1 + CGFloat(i) * 7, y: 8 + 5 * pow(sin(phase * .pi), 2), width: 4, height: 4))
                }
            case "circle.fill":
                base()
                c.setBlendMode(.clear)
                c.strokeEllipse(in: canvas.insetBy(dx: 9 - turn * 8, dy: 9 - turn * 8))
            case "arrow.triangle.2.circlepath", "circle.dashed", "plus":
                rotate(-turn * (symbol == "plus" ? .pi / 2 : .pi))
                base()
            default:
                rotate(0.24 * sin(time * 2 * .pi) * lift)
                base()
            }
            return true
        }
        frame.isTemplate = true
        return frame
    }
}
