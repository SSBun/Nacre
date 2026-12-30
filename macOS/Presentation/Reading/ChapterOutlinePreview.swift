import AppKit
import NacreDomain

private final class ChapterRow: NSTableRowView {
    var highlighted = false { didSet { needsDisplay = true } }
    override func drawBackground(in dirtyRect: NSRect) {
        guard highlighted else { return }
        NSColor.labelColor.withAlphaComponent(0.07).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
    }
}

private final class ChapterTable: NSTableView {
    var jump: ((Int) -> Void)?
    override var acceptsFirstResponder: Bool { false }
    override func mouseDown(with event: NSEvent) {
        let index = row(at: convert(event.locationInWindow, from: nil))
        if index >= 0 { jump?(index) }
    }
}

@MainActor
final class ChapterOutlinePreview: NSView, NSTableViewDataSource, NSTableViewDelegate {
    static let rowHeight: CGFloat = 28
    var onHover: ((Bool) -> Void)?
    var onJump: ((String) -> Void)?
    private let scroll = NSScrollView()
    private let table = ChapterTable()
    private let column = NSTableColumn(identifier: .init("heading"))
    private var headings: [DocumentHeading] = []
    private var baseLevel = 1
    private var current = -1
    private var highlight = -1
    private var lastTarget: Int?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.borderWidth = 0.5
        layer?.masksToBounds = false
        layer?.shadowOpacity = 0.16
        layer?.shadowRadius = 14
        layer?.shadowOffset = CGSize(width: 0, height: -4)
        updateColors()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.automaticallyAdjustsContentInsets = false
        table.headerView = nil
        table.style = .plain
        table.backgroundColor = .clear
        table.intercellSpacing = .zero
        table.rowHeight = Self.rowHeight
        table.selectionHighlightStyle = .none
        table.focusRingType = .none
        table.addTableColumn(column)
        table.delegate = self
        table.dataSource = self
        table.jump = { [weak self] row in
            guard let self, headings.indices.contains(row) else { return }
            onJump?(headings[row].id)
        }
        table.setAccessibilityLabel(String(localized: "Table of Contents"))
        scroll.documentView = table
        addSubview(scroll)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.inVisibleRect, .mouseEnteredAndExited, .mouseMoved, .activeInActiveApp], owner: self, userInfo: nil))
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    private func updateColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
            layer?.borderColor = NSColor.separatorColor.cgColor
        }
    }

    func setOutline(_ headings: [DocumentHeading]) {
        self.headings = headings
        baseLevel = headings.map(\.level).min() ?? 1
        current = -1
        highlight = -1
        lastTarget = nil
        table.reloadData()
    }

    func show(current: Int, target: Int?) {
        let opening = isHidden
        isHidden = false
        let frame = bounds.insetBy(dx: 6, dy: 8)
        if scroll.frame != frame {
            scroll.frame = frame
            column.width = scroll.contentSize.width
            table.sizeToFit()
        }
        if current != self.current {
            let old = self.current
            self.current = current
            for row in [old, current] where headings.indices.contains(row) {
                table.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integer: 0))
            }
        }
        if let target, opening || target != lastTarget {
            setHighlight(target)
            if opening {
                let y = floor((table.rect(ofRow: target).midY - scroll.contentSize.height / 2) / Self.rowHeight) * Self.rowHeight
                table.scroll(NSPoint(x: 0, y: max(0, min(y, table.bounds.height - scroll.contentSize.height))))
            } else { table.scrollRowToVisible(target) }
        }
        lastTarget = target
    }

    private func setHighlight(_ row: Int) {
        guard row != highlight else { return }
        let old = highlight
        highlight = row
        for index in [old, row] where headings.indices.contains(index) {
            (table.rowView(atRow: index, makeIfNecessary: false) as? ChapterRow)?.highlighted = index == row
        }
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let view = ChapterRow()
        view.highlighted = row == highlight
        return view
    }

    override func mouseEntered(with event: NSEvent) {
        onHover?(true)
        mouseMoved(with: event)
    }
    override func mouseMoved(with event: NSEvent) {
        setHighlight(table.row(at: table.convert(event.locationInWindow, from: nil)))
    }
    override func mouseExited(with event: NSEvent) {
        setHighlight(-1)
        onHover?(false)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { headings.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let heading = headings[row]
        let depth = min(5, max(0, heading.level - baseLevel))
        let cell = NSTableCellView()
        let label = NSTextField(labelWithString: heading.title)
        label.font = .systemFont(ofSize: 13, weight: row == current ? .semibold : .regular)
        label.textColor = row == current || depth == 0 ? .labelColor : .secondaryLabelColor
        label.lineBreakMode = .byTruncatingTail
        label.toolTip = heading.title
        label.translatesAutoresizingMaskIntoConstraints = false
        cell.textField = label
        cell.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 8 + CGFloat(depth) * 12),
            label.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -8),
            label.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
        ])
        return cell
    }
}
