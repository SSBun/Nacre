import AppKit
import NacreDomain

@MainActor
final class ReadingAppearance: NSViewController {
    var changed: ((ReaderPreferences) -> Void)?
    private var preferences: ReaderPreferences
    private let theme = NSPopUpButton()
    private let font = NSPopUpButton()
    private let themes = ["classic", "paper", "white", "graphite", "midnight"]
    private let fonts = ["theme", "system", "serif"] + NSFontManager.shared.availableFontFamilies.sorted().map { "installed:" + $0 }
    private let fields: [(String, WritableKeyPath<ReaderPreferences, Double>, Double, Double)] = [
        (String(localized: "Font Size"), \.fontSize, ReaderPreferences.fontSizeRange.lowerBound, ReaderPreferences.fontSizeRange.upperBound),
        (String(localized: "Line Height"), \.lineHeight, 1.4, 2.4)
    ]
    private var sliders: [NSSlider] = []
    private var labels: [NSTextField] = []

    init(_ preferences: ReaderPreferences) {
        self.preferences = preferences
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 18, bottom: 16, right: 18)
        let title = NSTextField(labelWithString: String(localized: "Reading Appearance"))
        title.font = .boldSystemFont(ofSize: 15)
        stack.addArrangedSubview(title)
        let names = [String(localized: "Classic"), String(localized: "Paper"), String(localized: "White"),
                     String(localized: "Graphite"), String(localized: "Midnight")]
        for (index, hex) in [0xfaf7ef, 0xf5f2ea, 0xffffff, 0x292c30, 0x17191c].enumerated() {
            theme.addItem(withTitle: names[index])
            theme.lastItem?.image = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { rect in
                let path = NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1))
                NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                        blue: CGFloat(hex & 255) / 255, alpha: 1).setFill()
                path.fill()
                NSColor.separatorColor.setStroke()
                path.stroke()
                return true
            }
        }
        for (index, key) in fonts.enumerated() {
            let presets = [String(localized: "Theme Default"), String(localized: "System"), String(localized: "Serif")]
            font.menu?.addItem(withTitle: index < 3 ? presets[index] : String(key.dropFirst(10)), action: nil, keyEquivalent: "")
        }
        for (label, menu) in [(String(localized: "Theme"), theme), (String(localized: "Reading Font"), font)] {
            menu.target = self
            menu.action = #selector(selectMenu)
            menu.widthAnchor.constraint(equalToConstant: 194).isActive = true
            menu.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            menu.setAccessibilityLabel(label)
            stack.addArrangedSubview(row(label, menu))
        }
        let specs = fields.map { ($0.0, $0.2, $0.3) } + [(String(localized: "Reading Width"), 480, 1240), (String(localized: "Paragraph Spacing"), 0.2, 2)]
        for (name, lower, upper) in specs {
            let slider = NSSlider(value: lower, minValue: lower, maxValue: upper, target: self, action: #selector(slide))
            slider.isContinuous = true
            if fields.indices.contains(sliders.count), fields[sliders.count].1 == \.fontSize {
                slider.numberOfTickMarks = Int(upper - lower) + 1
                slider.allowsTickMarkValuesOnly = true
                slider.altIncrementValue = 1
            }
            slider.setAccessibilityLabel(name)
            slider.widthAnchor.constraint(equalToConstant: 142).isActive = true
            sliders.append(slider)
            let label = NSTextField(labelWithString: "")
            label.alignment = .right
            label.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
            label.widthAnchor.constraint(equalToConstant: 46).isActive = true
            labels.append(label)
            stack.addArrangedSubview(row(name, slider, label))
        }
        stack.addArrangedSubview(NSButton(title: String(localized: "Reset to Defaults"), target: self, action: #selector(reset)))
        view = stack
        refresh()
        preferredContentSize = stack.fittingSize
    }

    private func row(_ title: String, _ controls: NSView...) -> NSStackView {
        let label = NSTextField(labelWithString: title)
        label.widthAnchor.constraint(equalToConstant: 132).isActive = true
        return NSStackView(views: [label] + controls)
    }

    private func refresh() {
        theme.selectItem(at: themes.firstIndex(of: preferences.paper ?? "classic") ?? 0)
        font.selectItem(at: fonts.firstIndex(of: preferences.font) ?? 0)
        let values: [Double] = [preferences.fontSize, preferences.lineHeight, preferences.columnWidth ?? 940, preferences.paragraphSpacing ?? 0.72]
        for (index, value) in values.enumerated() {
            sliders[index].doubleValue = value
            labels[index].stringValue = index == 2 && preferences.readingWidth == "full" ? "↔" : value.formatted(.number.precision(.fractionLength(0...2)))
        }
    }

    @objc private func selectMenu(_ sender: NSPopUpButton) {
        guard sender.indexOfSelectedItem >= 0 else { return }
        if sender === theme { preferences.paper = themes[sender.indexOfSelectedItem] }
        else { preferences.font = fonts[sender.indexOfSelectedItem] }
        changed?(preferences)
    }

    @objc private func slide(_ sender: NSSlider) {
        guard let index = sliders.firstIndex(of: sender) else { return }
        let value = (sender.doubleValue * 100).rounded() / 100
        if index < fields.count { preferences[keyPath: fields[index].1] = value }
        else if index == 2 {
            preferences.readingWidth = "fixed"
            preferences.columnWidth = value.rounded()
        } else { preferences.paragraphSpacing = value }
        refresh()
        changed?(preferences)
    }

    @objc private func reset() {
        let defaults = ReaderPreferences()
        preferences.font = defaults.font
        preferences.fontSize = defaults.fontSize
        preferences.lineHeight = defaults.lineHeight
        preferences.readingWidth = defaults.readingWidth
        preferences.columnWidth = nil
        preferences.paragraphSpacing = nil
        preferences.paper = nil
        refresh()
        changed?(preferences)
    }
}
