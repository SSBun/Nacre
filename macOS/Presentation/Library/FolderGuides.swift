import AppKit

/// One continuous guide per visible folder branch, including offscreen parents.
@MainActor
final class FolderGuides {
    private var lines: [ObjectIdentifier: CALayer] = [:]
    private let duration = 0.15

    func refresh(in outline: NSOutlineView, animateStructure: Bool) {
        guard let surface = outline.layer else { return }
        let visible = outline.rows(in: outline.visibleRect)
        let motion = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        var branches: [ObjectIdentifier: (folder: LibrarySource, bottom: CGFloat)] = [:]
        var selected = Set<ObjectIdentifier>()
        var hovered: ObjectIdentifier?
        var inside = false
        let pointer = outline.window.flatMap { window -> Int? in
            guard window.isKeyWindow else { return nil }
            let point = outline.convert(window.mouseLocationOutsideOfEventStream, from: nil)
            return outline.visibleRect.contains(point) ? outline.row(at: point) : nil
        }
        if let pointer, pointer >= 0, let node = outline.item(atRow: pointer) as? LibrarySource {
            let parent = outline.parent(forItem: node) as? LibrarySource
            if case .folder = parent?.destination {
                inside = true
                hovered = parent.map(ObjectIdentifier.init)
            } else {
                inside = parent?.section == "folders" || parent?.section == "context" || node.section == "folders"
            }
            if inside, case .folder = node.destination, outline.isItemExpanded(node) {
                hovered = ObjectIdentifier(node)
            }
        }
        for row in outline.selectedRowIndexes {
            if let node = outline.item(atRow: row), let parent = outline.parent(forItem: node) as? LibrarySource {
                selected.insert(ObjectIdentifier(parent))
            }
        }
        // Walk backwards so the first child encountered establishes the branch end.
        if visible.length > 0 {
            for row in (visible.location..<NSMaxRange(visible)).reversed() {
                var child = outline.item(atRow: row)
                while let item = child, let parent = outline.parent(forItem: item) as? LibrarySource,
                      case .folder = parent.destination {
                    let key = ObjectIdentifier(parent)
                    if branches[key] != nil { break }
                    branches[key] = (parent, outline.rect(ofRow: row).maxY)
                    child = parent
                }
            }
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        for (key, line) in lines where branches[key] == nil {
            lines[key] = nil
            if motion && animateStructure {
                fade(line, from: line.presentation()?.opacity ?? line.opacity, to: 0)
                line.opacity = 0
                DispatchQueue.main.asyncAfter(deadline: .now() + duration) { line.removeFromSuperlayer() }
            } else { line.removeFromSuperlayer() }
        }
        let dark = outline.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let neutral: NSColor = dark ? .white : .black
        var accent = neutral.cgColor
        outline.effectiveAppearance.performAsCurrentDrawingAppearance {
            accent = (LibraryInk.accent.blended(withFraction: 0.24, of: neutral) ?? LibraryInk.accent).cgColor
        }
        for (key, branch) in branches {
            let row = outline.row(forItem: branch.folder)
            guard row >= 0 else { continue }
            let arrow = outline.frameOfOutlineCell(atRow: row)
            let top = outline.rect(ofRow: row).maxY
            let depth = max(0, outline.level(forRow: row) - 1)
            let isSelected = selected.contains(key)
            let base: Float = inside ? 0.10 : 0.06
            let opacity: Float = isSelected ? 0.40 : hovered == key ? 0.28 : max(0.035, base / (1 + Float(depth) * 0.16))
            let line = lines[key] ?? CALayer()
            let added = line.superlayer == nil
            if added {
                lines[key] = line
                line.cornerRadius = 0.5
                line.zPosition = 1
                surface.addSublayer(line)
            }
            line.frame = CGRect(x: arrow.midX - 0.5, y: top, width: 1, height: max(0, branch.bottom - top))
            let color = isSelected ? accent : neutral.cgColor
            if !motion { line.removeAllAnimations() }
            if motion && !added && line.backgroundColor != color {
                let tint = CABasicAnimation(keyPath: "backgroundColor")
                tint.fromValue = line.presentation()?.backgroundColor ?? line.backgroundColor
                tint.toValue = color
                tint.duration = duration
                line.add(tint, forKey: "backgroundColor")
            }
            if motion && (added ? animateStructure : line.opacity != opacity) {
                fade(line, from: added ? 0 : line.presentation()?.opacity ?? line.opacity, to: opacity)
            }
            line.backgroundColor = color
            line.opacity = opacity
        }
    }

    private func fade(_ line: CALayer, from: Float, to: Float) {
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = from
        animation.toValue = to
        animation.duration = duration
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        line.add(animation, forKey: "opacity")
    }
}
