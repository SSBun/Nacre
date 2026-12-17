import AppKit
import NacreApplication
import NacreDomain

/// A transparent overlay. Only the strip beside the visible markers takes mouse input.
final class ChapterProgressRail: NSView {
    var onJump: ((String) -> Void)?
    weak var scrollTarget: NSView?
    var suppressed = false { didSet { refresh() } }
    private var headings: [DocumentHeading] = []
    private var offsets: [Double] = []
    private var state: ChapterProgress?
    private var indices: [Int] = []
    private var marks: [CALayer] = []
    private var hover: Int?
    private var tracking: NSTrackingArea?
    private let preview = NSVisualEffectView()
    private let label = NSTextField(labelWithString: "")
    private var strip = NSRect.zero
    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        isHidden = true
        preview.material = .popover
        preview.blendingMode = .withinWindow
        preview.wantsLayer = true
        preview.layer?.cornerRadius = 9
        preview.layer?.masksToBounds = true
        label.font = .systemFont(ofSize: 12, weight: .medium)
        label.lineBreakMode = .byTruncatingMiddle
        preview.addSubview(label)
        preview.isHidden = true
        addSubview(preview)
    }

    required init?(coder: NSCoder) { nil }

    func reset() {
        headings = []
        offsets = []
        state = nil
        hover = nil
        refresh()
    }

    func setOutline(_ outline: [DocumentHeading]) {
        headings = outline
        refresh()
    }

    func update(_ progress: ChapterProgress) {
        if let positions = progress.offsets { offsets = positions }
        let changed = state?.current != progress.current
        let rebuild = state?.scrollable != progress.scrollable || progress.offsets != nil
        state = progress
        if changed || rebuild { refresh(animated: changed && !rebuild) }
        else if headings.count < 2 && !isHidden { drawMarks(animated: false) }
    }

    override func layout() {
        super.layout()
        refresh()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        if !isHidden { drawMarks(animated: false) }
    }

    private func visibleIndices(current: Int) -> [Int] {
        let capacity = max(2, Int(bounds.height / 24))
        if headings.count <= min(capacity, 20) { return Array(headings.indices) }
        let depth = headings.count > 50 ? 2 : 3
        var result = headings.indices.filter { headings[$0].level <= depth }
        if result.count > capacity {
            result = (0..<capacity).map { result[$0 * (result.count - 1) / (capacity - 1)] }
        }
        // Keep the active section and nearby subheadings even in densely nested outlines.
        for index in [current, current - 1, current + 1] where headings.indices.contains(index) && !result.contains(index) {
            if result.count >= capacity {
                guard index == current, let nearest = result.indices.min(by: {
                    abs(result[$0] - current) < abs(result[$1] - current)
                }) else { break }
                result[nearest] = current
            } else { result.append(index) }
        }
        return result.sorted()
    }

    private func refresh(animated: Bool = false) {
        guard !suppressed, let state, state.scrollable, bounds.height > 80,
              offsets.count == headings.count else {
            if !isHidden { isHidden = true }
            preview.isHidden = true
            hover = nil
            if !strip.isEmpty { strip = .zero; updateTrackingAreas() }
            return
        }
        if isHidden { isHidden = false }
        let continuous = headings.count < 2
        indices = continuous ? [] : visibleIndices(current: state.current)
        let height = continuous ? min(144, bounds.height * 0.45) : CGFloat(indices.count) * 12
        let next = NSRect(x: bounds.width - 58, y: bounds.midY - height / 2, width: 48, height: height)
        if next != strip {
            strip = next
            hover = nil
            updateTrackingAreas()
        }
        let count = continuous ? 2 : indices.count
        while marks.count > count { marks.removeLast().removeFromSuperlayer() }
        while marks.count < count {
            let mark = CALayer()
            mark.anchorPoint = CGPoint(x: 1, y: 0.5)
            layer?.addSublayer(mark)
            marks.append(mark)
        }
        drawMarks(animated: animated)
        updatePreview()
    }

    private func drawMarks(animated: Bool) {
        guard let state else { return }
        let ink = NSColor(srgbRed: 0.45, green: 0.49, blue: 0.48, alpha: 0.42)
        let accent = NSColor(srgbRed: 0.10, green: 0.57, blue: 0.54, alpha: 1)
        CATransaction.begin()
        CATransaction.setDisableActions(!animated || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        CATransaction.setAnimationDuration(0.18)
        defer { CATransaction.commit() }
        for (row, mark) in marks.enumerated() {
            if indices.isEmpty {
                let height = strip.height * (row == 0 ? 1 : state.fraction)
                mark.frame = NSRect(x: bounds.width - 23, y: strip.minY, width: 3, height: height)
                mark.cornerRadius = 1.5
                mark.backgroundColor = (row == 0 ? ink : accent).cgColor
                continue
            }
            let index = indices[row]
            let active = index == state.current
            let level = headings[index].level
            let width: CGFloat = active ? 28 : hover == row ? 25 : level == 1 ? 22 : level == 2 ? 16 : level == 3 ? 10 : 6
            let height: CGFloat = active ? 4 : level <= 2 ? 3 : 2
            mark.position = CGPoint(x: bounds.width - 20, y: strip.minY + CGFloat(row) * 12 + 6)
            mark.bounds = CGRect(x: 0, y: 0, width: width, height: height)
            mark.cornerRadius = height / 2
            let passed = accent.withAlphaComponent(0.52)
            mark.backgroundColor = (active || hover == row ? accent : index < state.current ? passed : ink).cgColor
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        tracking = nil
        guard !strip.isEmpty, !indices.isEmpty else { return }
        let area = NSTrackingArea(rect: strip, options: [.mouseEnteredAndExited, .mouseMoved, .activeInActiveApp],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, !indices.isEmpty, strip.contains(convert(point, from: superview)) else { return nil }
        return self
    }

    override func scrollWheel(with event: NSEvent) { scrollTarget?.scrollWheel(with: event) }

    private func row(at event: NSEvent) -> Int? {
        let point = convert(event.locationInWindow, from: nil)
        guard strip.contains(point) else { return nil }
        let row = Int((point.y - strip.minY) / 12)
        return indices.indices.contains(row) ? row : nil
    }

    override func mouseDown(with event: NSEvent) {
        guard let row = row(at: event) else { return }
        onJump?(headings[indices[row]].id)
    }

    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseExited(with event: NSEvent) { setHover(nil) }
    override func mouseMoved(with event: NSEvent) { setHover(row(at: event)) }

    private func setHover(_ row: Int?) {
        guard hover != row else { return }
        hover = row
        drawMarks(animated: true)
        updatePreview()
    }

    private func updatePreview() {
        guard let hover, indices.indices.contains(hover) else { preview.isHidden = true; return }
        let index = indices[hover]
        let percent = offsets[index].formatted(.percent.precision(.fractionLength(0)))
        label.stringValue = "\(headings[index].title)   ·   \(percent)"
        let width = max(0, min(label.fittingSize.width + 24, 320, strip.minX - 12))
        preview.frame = NSRect(x: strip.minX - width, y: strip.minY + CGFloat(hover) * 12 - 10, width: width, height: 32)
        label.frame = preview.bounds.insetBy(dx: 12, dy: 8)
        preview.isHidden = false
    }
}
