import AppKit
import SwiftUI

struct ReaderSettingsContent: View {
    @ObservedObject var reader: ReaderBridge
    let category: ReaderSettingsCategory
    let families: [String]
    private var font: String { reader.preferences["font"] as? String ?? "theme" }
    private var fontName: String {
        switch font {
        case "system": "系统无衬线"
        case "serif": "衬线字体"
        default: font.hasPrefix("installed:") ? String(font.dropFirst(10)) : "主题默认"
        }
    }

    private static let fontSizeFormatter = numberFormatter(minimum: 14, maximum: 28, decimals: 0)
    private static let lineHeightFormatter = numberFormatter(minimum: 1.4, maximum: 2.4, decimals: 2)

    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
    }

    var body: some View {
        Form {
            switch category {
            case .general:
                Section("启动") {
                    Toggle("启动时恢复阅读会话", isOn: preference("restoreSession", default: true))
                        .help("继续上次打开的文档、目录和阅读位置。")
                }
                Section("阅读体验") {
                    Toggle("重新载入动画", isOn: preference("reloadAnimation", default: false))
                        .help("恢复阅读位置时使用平滑滚动。")
                }
            case .appearance:
                Section("界面") {
                    Picker("界面外观", selection: preference("appearance", default: "system")) {
                        Text("跟随系统").tag("system")
                        Text("浅色").tag("light")
                        Text("深色").tag("dark")
                    }
                    Toggle("减少透明度", isOn: preference("reduceTransparency", default: false))
                }
                Section("文档") {
                    Picker("渲染样式", selection: preference("renderingStyle", default: "macos")) {
                        Text("macOS 样式").tag("macos")
                        Text("原始样式").tag("original")
                    }
                }
            case .reading:
                Section("文字排版") {
                    LabeledContent("阅读字体") {
                        HStack {
                            Text(fontName)
                            Menu("选择…") {
                                Button("主题默认") { selectFont("theme") }
                                Button("系统无衬线") { selectFont("system") }
                                Button("衬线字体") { selectFont("serif") }
                                Divider()
                                ForEach(families, id: \.self) { family in
                                    Button(family) { selectFont("installed:\(family)") }
                                }
                            }
                            .fixedSize()
                            .accessibilityLabel("选择阅读字体")
                        }
                    }
                    LabeledContent("正文字号") {
                        HStack(spacing: 4) {
                            TextField("正文字号", value: preference("fontSize", default: 18),
                                      formatter: Self.fontSizeFormatter)
                                .textFieldStyle(.roundedBorder)
                                .labelsHidden()
                                .frame(width: 64)
                            Stepper("", value: preference("fontSize", default: 18), in: 14...28)
                                .fixedSize()
                                .accessibilityLabel("正文字号")
                            Text("px").foregroundStyle(.secondary)
                        }
                    }
                    LabeledContent("正文行高") {
                        HStack(spacing: 4) {
                            TextField("正文行高", value: preference("lineHeight", default: 1.78),
                                      formatter: Self.lineHeightFormatter)
                                .textFieldStyle(.roundedBorder)
                                .labelsHidden()
                                .frame(width: 64)
                            Stepper("", value: preference("lineHeight", default: 1.78),
                                    in: 1.4...2.4, step: 0.05)
                                .fixedSize()
                                .accessibilityLabel("正文行高")
                            Text("倍").foregroundStyle(.secondary)
                        }
                    }
                }
                Section("阅读布局") {
                    Picker("阅读宽度", selection: preference("readingWidth", default: "fixed")) {
                        Text("固定宽度").tag("fixed")
                        Text("铺满窗口").tag("full")
                    }
                }
            case .about:
                Section("应用信息") {
                    LabeledContent("应用名称", value: "Nacre")
                    LabeledContent("应用版本", value: version)
                    Button("关于 Nacre") { NSApplication.shared.orderFrontStandardAboutPanel(nil) }
                }
                Section("支持的文档") {
                    LabeledContent("格式", value: "Markdown · JSON · HTML · PDF · 图片")
                }
            }
        }
        .formStyle(.grouped)
        .toggleStyle(.switch)
        .pickerStyle(.menu)
    }

    private static func numberFormatter(minimum: Double, maximum: Double, decimals: Int) -> NumberFormatter {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.allowsFloats = decimals > 0
        formatter.minimumFractionDigits = decimals
        formatter.maximumFractionDigits = decimals
        formatter.minimum = NSNumber(value: minimum)
        formatter.maximum = NSNumber(value: maximum)
        return formatter
    }

    private func selectFont(_ value: String) {
        reader.send("settings", value: ["font": value])
    }

    private func preference<Value>(_ key: String, default fallback: Value) -> Binding<Value> {
        Binding(get: { reader.preferences[key] as? Value ?? fallback },
                set: { reader.send("settings", value: [key: $0]) })
    }
}
