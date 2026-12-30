import AppKit
import CoreText
import NacreDomain
import NacreApplication

/// A source editor whose inactive Markdown lines use native text layout for presentation.
@MainActor
final class MarkdownEditor: NSViewController, DraftBuffer {
    var onChange: (() -> Void)?
    var source: String { liveSource ?? textView.string }
    var wantsLive = false
    private var liveSource: String?
    private(set) var liveRenderer: (any DocumentRenderer<NSView>)?
    private let scroll = NSScrollView()

    func mountLive(_ renderer: any DocumentRenderer<NSView>) {
        _ = view
        liveSource = source
        liveRenderer = renderer
        let surface = renderer.view
        surface.frame = view.bounds
        surface.autoresizingMask = [.width, .height]
        view.addSubview(surface)
        scroll.isHidden = true
    }

    func acceptLiveChange(_ text: String) {
        guard liveRenderer != nil else { return }
        liveSource = text
        onChange?()
    }

    func showSource() {
        wantsLive = false
        guard let renderer = liveRenderer, let text = liveSource else { return }
        renderer.reset()
        renderer.view.removeFromSuperview()
        liveRenderer = nil
        liveSource = nil
        if !text.utf8.elementsEqual(textView.string.utf8) {
            undoHistory.removeAllActions()
            textView.string = text
            lines = MarkdownLine.scan(text)
            updatePresentation(trigger: .load, force: true)
        }
        scroll.isHidden = false
    }

    private let layout = NSLayoutManager()
    private let storage = NSTextStorage()
    private let textView: NSTextView
    private let undoHistory = UndoManager()
    private let diagnostics: (any DiagnosticSettings)?
    private let diagnosticDocument: String?
    private var presentationRevision = 0
    private var pendingGlyphReport: (context: DiagnosticContext, revision: Int, hidden: Int, bullets: Int)?
    private var lines: [MarkdownLine] = []
    private var activeLines = Set<Int>()
    private var hiddenMarkers = IndexSet()
    private var bullets = IndexSet()
    private let bodyFont = NSFont.systemFont(ofSize: 16)
    private let sourceFont = NSFont.monospacedSystemFont(ofSize: 15, weight: .regular)

    init(source: String, diagnosticDocument: String? = nil, diagnostics: (any DiagnosticSettings)? = nil) {
        self.diagnostics = diagnostics
        self.diagnosticDocument = diagnosticDocument
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        textView = NSTextView(frame: .zero, textContainer: container)
        super.init(nibName: nil, bundle: nil)
        layout.delegate = self
        textView.string = source
        lines = MarkdownLine.scan(source)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let root = NSView()
        scroll.autoresizingMask = [.width, .height]
        scroll.frame = root.bounds
        root.addSubview(scroll)
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = textView
        textView.autoresizingMask = [.width]
        textView.isVerticallyResizable = true
        textView.textContainerInset = NSSize(width: 24, height: 22)
        textView.isRichText = false
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.setAccessibilityLabel(String(localized: "Markdown Editor"))
        textView.delegate = self
        view = root
        updatePresentation(trigger: .load, force: true)
    }

    /// Places focus in the source view without resetting its selection or undo history.
    @discardableResult
    func focus() -> Bool {
        guard let window = view.window else { return false }
        if let liveRenderer { return window.makeFirstResponder(liveRenderer.view) }
        return window.makeFirstResponder(textView) && window.firstResponder === textView
    }

    /// Routes document find commands to the native text editor.
    func find(_ action: NSTextFinder.Action) {
        let command = NSMenuItem()
        command.tag = action.rawValue
        textView.performTextFinderAction(command)
    }

    private func updatePresentation(trigger: DiagnosticEvent.Trigger, force: Bool = false) {
        let start = diagnostics?.isRecording == true ? DispatchTime.now().uptimeNanoseconds : nil
        guard !textView.hasMarkedText() else {
            reportPresentation(trigger: trigger, result: .markedText, start: start)
            return
        }
        let selections = textView.selectedRanges.map(\.rangeValue)
        let length = storage.length
        let text = storage.string as NSString
        let hasFinalBreak = length > 0 && text.rangeOfCharacter(from: .newlines, options: .backwards).location == length - 1
        let selected = Set(lines.indices.filter { index in
            let range = lines[index].range
            return selections.contains { selection in
                if selection.length > 0 { return NSIntersectionRange(range, selection).length > 0 }
                return NSLocationInRange(selection.location, range)
                    || (!hasFinalBreak && selection.location == length && range.upperBound == length)
            }
        })
        guard force || selected != activeLines else {
            reportPresentation(trigger: trigger, result: .unchanged, start: start)
            return
        }
        activeLines = selected
        presentationRevision += 1
        hiddenMarkers.removeAll()
        bullets.removeAll()
        guard length > 0 else {
            reportPresentation(trigger: trigger, result: .applied, start: start)
            return
        }

        let body = NSMutableParagraphStyle()
        body.lineSpacing = 3
        let base: [NSAttributedString.Key: Any] = [.font: bodyFont, .foregroundColor: NSColor.labelColor, .paragraphStyle: body]
        let range = NSRange(location: 0, length: length)
        storage.beginEditing()
        storage.setAttributes(base, range: range)
        for (index, line) in lines.enumerated() {
            if selected.contains(index) {
                storage.addAttribute(.font, value: sourceFont, range: line.range)
            } else {
                decorate(line)
            }
        }
        storage.endEditing()
        layout.invalidateGlyphs(forCharacterRange: range, changeInLength: 0, actualCharacterRange: nil)
        textView.typingAttributes = [.font: sourceFont, .foregroundColor: NSColor.labelColor, .paragraphStyle: body]
        reportPresentation(trigger: trigger, result: .applied, start: start)
    }

    private func reportPresentation(trigger: DiagnosticEvent.Trigger, result: DiagnosticEvent.Result, start: UInt64?) {
        guard let start else { return }
        let selection = textView.selectedRange()
        let text = storage.string as NSString
        let line: String
        if selection.location < text.length {
            let range = text.lineRange(for: NSRange(location: selection.location, length: 0))
            line = text.substring(with: NSRange(location: range.location, length: min(range.length, 4096)))
        } else {
            line = ""
        }
        let inlineCode = line.range(of: #"(?<!`)`[^`\r\n]+`(?!`)"#, options: .regularExpression) != nil
        let inlineLink = line.range(of: #"\[[^\]\r\n]*\]\([^\r\n)]*\)"#, options: .regularExpression) != nil
        let style = lines.first { NSLocationInRange(selection.location, $0.range) }?.style
        let block: DiagnosticEvent.Block
        switch style {
        case .heading: block = .heading
        case .bullet: block = .bullet
        case .orderedList: block = .orderedList
        case .quote: block = .quote
        case nil: block = .plain
        }
        let outcome = result != .markedText && (inlineCode || inlineLink) ? .unsupportedSyntax : result
        var headings = 0
        var listItems = 0
        var quotes = 0
        for line in lines {
            switch line.style {
            case .heading: headings += 1
            case .bullet, .orderedList: listItems += 1
            case .quote: quotes += 1
            }
        }
        diagnostics?.record(.init(.presentation, .init(
            result: outcome, trigger: trigger, block: block, markedText: textView.hasMarkedText(),
            inlineCodeCandidate: inlineCode, inlineLinkCandidate: inlineLink, length: text.length,
            selectionLocation: selection.location == NSNotFound ? nil : selection.location,
            selectionLength: selection.length, headings: headings, listItems: listItems, quotes: quotes,
            hiddenMarkers: hiddenMarkers.count, replacedBullets: bullets.count, presentationRevision: presentationRevision,
            durationMs: Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
        )), document: diagnosticDocument)
    }

    private func reportGlyphs(hidden: Int, bullets: Int) {
        guard hidden > 0 || bullets > 0 else { return }
        if let report = pendingGlyphReport, report.revision == presentationRevision {
            pendingGlyphReport?.hidden += hidden
            pendingGlyphReport?.bullets += bullets
            return
        }
        flushGlyphReport()
        guard let context = diagnostics?.context(for: diagnosticDocument, operation: false) else { return }
        let revision = presentationRevision
        pendingGlyphReport = (context, revision, hidden, bullets)
        DispatchQueue.main.async { [weak self] in
            guard self?.pendingGlyphReport?.revision == revision else { return }
            self?.flushGlyphReport()
        }
    }

    private func flushGlyphReport() {
        guard let report = pendingGlyphReport else { return }
        pendingGlyphReport = nil
        diagnostics?.record(.init(.glyphs, .init(hiddenMarkers: report.hidden, replacedBullets: report.bullets,
                                                        presentationRevision: report.revision)), context: report.context)
    }

    private func decorate(_ line: MarkdownLine) {
        switch line.style {
        case .heading(let level):
            let font = NSFont.systemFont(ofSize: CGFloat(max(18, 31 - level * 3)), weight: .semibold)
            storage.addAttribute(.font, value: font, range: line.range)
            hiddenMarkers.insert(integersIn: line.marker.location..<line.marker.upperBound)
            if let closing = line.closingMarker { hiddenMarkers.insert(integersIn: closing.location..<closing.upperBound) }
        case .quote, .bullet, .orderedList:
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = 3
            paragraph.firstLineHeadIndent = 14
            paragraph.headIndent = line.style == .quote ? 14 : 29
            storage.addAttribute(.paragraphStyle, value: paragraph, range: line.range)
            if line.style == .quote {
                storage.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: line.range)
                hiddenMarkers.insert(integersIn: line.marker.location..<line.marker.upperBound)
            } else if line.style == .bullet {
                bullets.insert(line.marker.location)
            }
        }
    }
}

// MARK: - NSTextViewDelegate

extension MarkdownEditor: NSTextViewDelegate {
    func undoManager(for view: NSTextView) -> UndoManager? { undoHistory }

    func textDidChange(_ notification: Notification) {
        lines = MarkdownLine.scan(source)
        updatePresentation(trigger: .textChange, force: true)
        onChange?()
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        updatePresentation(trigger: .selection)
    }
}

// MARK: - NSLayoutManagerDelegate

extension MarkdownEditor: @preconcurrency NSLayoutManagerDelegate {
    func layoutManager(_ layoutManager: NSLayoutManager, shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>,
                       properties: UnsafePointer<NSLayoutManager.GlyphProperty>, characterIndexes: UnsafePointer<Int>,
                       font: NSFont, forGlyphRange glyphRange: NSRange) -> Int {
        let count = glyphRange.length
        let indexes = UnsafeBufferPointer(start: characterIndexes, count: count)
        guard indexes.contains(where: { hiddenMarkers.contains($0) || bullets.contains($0) }) else { return 0 }
        var displayGlyphs = Array(UnsafeBufferPointer(start: glyphs, count: count))
        var displayProperties = Array(UnsafeBufferPointer(start: properties, count: count))
        var bulletCharacter: UniChar = 0x2022
        var bulletGlyph: CGGlyph = 0
        let hasBullet = CTFontGetGlyphsForCharacters(font, &bulletCharacter, &bulletGlyph, 1)
        var hidden = 0
        var replaced = 0
        for (index, character) in indexes.enumerated() {
            if hiddenMarkers.contains(character) {
                displayProperties[index].insert(.null)
                hidden += 1
            }
            if hasBullet, bullets.contains(character) {
                displayGlyphs[index] = bulletGlyph
                replaced += 1
            }
        }
        layoutManager.setGlyphs(displayGlyphs, properties: displayProperties, characterIndexes: characterIndexes,
                                font: font, forGlyphRange: glyphRange)
        reportGlyphs(hidden: hidden, bullets: replaced)
        return count
    }
}
