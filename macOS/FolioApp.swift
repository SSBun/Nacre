import AppKit
import SwiftUI
import WebKit

@main
struct NacreApp: App {
    @NSApplicationDelegateAdaptor(FolioDelegate.self) private var delegate
    @Environment(\.openWindow) private var openWindow

    private static let statusIcon: NSImage = {
        let image = Bundle.main.image(forResource: "StatusIconTemplate")
            ?? NSImage(systemSymbolName: "circle.dotted", accessibilityDescription: "Nacre")
            ?? NSImage()
        image.size = NSSize(width: 18, height: 18)
        image.isTemplate = true
        return image
    }()

    var body: some Scene {
        Window("Nacre", id: "reader") {
            ReaderWindow(reader: delegate.reader)
                .onAppear { delegate.reopenReader = { openWindow(id: "reader") } }
        }
        .defaultSize(width: 1120, height: 780)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("打开…") { delegate.reader.send("open") }.keyboardShortcut("o")
                Button("打开文件夹…") { delegate.reader.send("openFolder") }.keyboardShortcut("o", modifiers: [.command, .shift])
                Divider()
                Button("新建标签页") { delegate.reader.send("newTab") }.keyboardShortcut("t")
                Button("关闭标签页") {
                    if delegate.reader.window?.isKeyWindow == true {
                        delegate.reader.send("closeTab")
                    } else {
                        NSApp.keyWindow?.performClose(nil)
                    }
                }.keyboardShortcut("w")
            }
            CommandMenu("阅读") {
                SplitCommands(reader: delegate.reader)
                Divider()
                Button("后退") { delegate.reader.send("back") }.keyboardShortcut("[")
                Button("前进") { delegate.reader.send("forward") }.keyboardShortcut("]")
                Button("重新载入") { delegate.reader.send("reload") }.keyboardShortcut("r")
                Divider()
                Button("在文档中查找") { delegate.reader.findVisible = true }.keyboardShortcut("f")
                Button("搜索当前文件夹") { delegate.reader.panel = .folderSearch }.disabled(!delegate.reader.canSearchFolder)
                Button("快捷打开") { delegate.reader.panel = .library }.keyboardShortcut("p")
                Button("切换阅读宽度") { delegate.reader.send("width") }
                Button("切换收藏") { delegate.reader.send("favorite") }
                Button("添加阅读书签") { delegate.reader.send("bookmark") }
            }
        }
        Settings {
            ReaderSettingsView(reader: delegate.reader)
        }
        MenuBarExtra {
            Button("显示 Nacre") {
                openWindow(id: "reader")
                NSApp.activate(ignoringOtherApps: true)
            }
            Divider()
            Button("退出 Nacre") { NSApp.terminate(nil) }
        } label: {
            Image(nsImage: Self.statusIcon)
                .renderingMode(.template)
                .accessibilityLabel("Nacre")
        }
    }
}

@MainActor
final class FolioDelegate: NSObject, NSApplicationDelegate {
    let reader = ReaderBridge()
    var reopenReader: (() -> Void)?

    func application(_ application: NSApplication, open urls: [URL]) {
        reader.receive(urls)
        if let window = reader.window {
            window.makeKeyAndOrderFront(nil)
        } else {
            reopenReader?()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { reopenReader?() }
        return true
    }
}

private struct ReaderWindow: View {
    @ObservedObject var reader: ReaderBridge
    @State private var visibility = NavigationSplitViewVisibility.all
    @State private var findQuery = ""
    @SceneStorage("readerInspectorVisible") private var inspectorVisible = false
    @FocusState private var findFocused: Bool

    var body: some View {
        NavigationSplitView(columnVisibility: $visibility) {
            WorkspaceSidebar(reader: reader)
                .navigationSplitViewColumnWidth(min: 180, ideal: 235, max: 440)
        } detail: {
            VStack(spacing: 0) {
                if let pdf = reader.pdf, pdf.count > 0 {
                    HStack {
                        Button("上一页", systemImage: "chevron.left") { reader.send("pdfPage", value: pdf.page - 1) }
                            .labelStyle(.iconOnly).disabled(pdf.page <= 1)
                        TextField("页码", value: Binding<Int>(get: { pdf.page }, set: { reader.send("pdfPage", value: $0) }), format: .number)
                            .frame(width: 52)
                        Text("/ \(pdf.count)").foregroundStyle(.secondary)
                        Button("下一页", systemImage: "chevron.right") { reader.send("pdfPage", value: pdf.page + 1) }
                            .labelStyle(.iconOnly).disabled(pdf.page >= pdf.count)
                        Spacer()
                        Picker("模式", selection: Binding(get: { pdf.mode }, set: { reader.send("pdfMode", value: $0) })) {
                            Text("纵向连续滚动").tag("vertical")
                            Text("横向单页翻页").tag("horizontal")
                        }
                        .fixedSize()
                        Picker("缩放", selection: Binding(get: { pdf.zoom }, set: { reader.send("pdfZoom", value: $0) })) {
                            Text("适合宽度").tag("0")
                            Text("75%").tag("0.75")
                            Text("100%").tag("1")
                            Text("150%").tag("1.5")
                            Text("200%").tag("2")
                        }
                        .fixedSize()
                    }
                    .padding(8)
                    Divider()
                }
                if reader.findVisible {
                    HStack {
                        TextField("搜索当前文档", text: $findQuery)
                            .focused($findFocused)
                            .onSubmit { if reader.findHasMatches { reader.send("findNext") } }
                            .onChange(of: findQuery) { _, query in reader.send("documentFind", value: query) }
                        Text(reader.findSummary).foregroundStyle(.secondary)
                            .accessibilityLabel("查找结果：\(reader.findSummary)")
                        Button("上一个", systemImage: "chevron.up") { reader.send("findPrevious") }
                            .labelStyle(.iconOnly).disabled(!reader.findHasMatches)
                        Button("下一个", systemImage: "chevron.down") { reader.send("findNext") }
                            .labelStyle(.iconOnly).disabled(!reader.findHasMatches)
                        Button("关闭搜索", systemImage: "xmark") { reader.findVisible = false }.labelStyle(.iconOnly)
                    }
                    .padding(8)
                    .onAppear { findFocused = true }
                    .onExitCommand { reader.findVisible = false }
                    Divider()
                }
                ZStack {
                    ReaderWebView(reader: reader)
                    if !reader.documentOpen {
                        ContentUnavailableView {
                            Label(reader.folderOpen ? "选择文件" : "开始阅读", systemImage: "doc.text")
                        } actions: {
                            Button("打开文件…") { reader.send("open") }
                            Button("打开文件夹…") { reader.send("openFolder") }
                            Button("快捷打开") { reader.panel = .library }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.background)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding([.horizontal, .bottom], 8)
            .safeAreaInset(edge: .top, spacing: 0) {
                ReaderTabs(reader: reader)
                    .padding(.bottom, 6)
            }
            .inspector(isPresented: $inspectorVisible) {
                ReaderInspector(reader: reader)
                    .inspectorColumnWidth(min: 180, ideal: 240, max: 360)
            }
        }
        .frame(minWidth: 640, minHeight: 440)
        .toolbar {
            ToolbarItemGroup {
                Button("后退", systemImage: "chevron.left") { reader.send("back") }.disabled(!reader.canBack)
                Button("前进", systemImage: "chevron.right") { reader.send("forward") }.disabled(!reader.canForward)
            }
            ToolbarItemGroup {
                Button("快捷打开", systemImage: "magnifyingglass") { reader.panel = .library }
                Button(inspectorVisible ? "隐藏检查器" : "显示检查器", systemImage: "sidebar.trailing") {
                    inspectorVisible.toggle()
                }
            }
        }
        .onChange(of: reader.findVisible) { _, visible in
            if !visible {
                reader.send("closeFind")
                findQuery = ""
            }
        }
        .sheet(item: $reader.panel, onDismiss: { reader.send("cancelFolderSearch") }) { panel in
            ReaderPanelView(panel: panel, reader: reader)
        }
        .preferredColorScheme(reader.preferences["appearance"] as? String == "dark" ? .dark :
                              reader.preferences["appearance"] as? String == "light" ? .light : nil)
        .alert("Nacre", isPresented: Binding(get: { reader.error != nil }, set: { if !$0 { reader.error = nil } })) {
            Button("好") { reader.error = nil }
        } message: {
            Text(reader.error ?? "")
        }
    }
}

private struct SplitCommands: View {
    @ObservedObject var reader: ReaderBridge

    var body: some View {
        let candidates = reader.tabs.filter { $0.file == true && !$0.selected }
        Menu("并排阅读") {
            ForEach(candidates) { tab in
                Button(tab.title) { reader.send("splitTab", value: tab.id) }
            }
        }
        .disabled(!reader.documentOpen || candidates.isEmpty)
        if reader.splitTabID != nil {
            Button("结束并排阅读") { reader.send("closeSplit") }
        }
    }
}

private struct ReaderWebView: NSViewRepresentable {
    let reader: ReaderBridge
    func makeNSView(context: Context) -> WKWebView { reader.view }
    func updateNSView(_ view: WKWebView, context: Context) {}
}
