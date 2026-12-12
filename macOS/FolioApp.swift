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
            ReaderWindow(reader: delegate.reader, library: delegate.reader.readingLibrary)
                .onAppear { delegate.reopenReader = { openWindow(id: "reader") } }
        }
        .defaultSize(width: 1120, height: 780)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open File…") { delegate.reader.send("open") }.keyboardShortcut("o")
                Button("Open Folder…") { delegate.reader.send("openFolder") }.keyboardShortcut("o", modifiers: [.command, .shift])
                Divider()
                Button("Create New Tab") { delegate.reader.send("newTab") }.keyboardShortcut("t")
                Button("Close Tab") {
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
    @ObservedObject var library: ReadingLibraryModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visibility = NavigationSplitViewVisibility.all
    @State private var findQuery = ""
    @SceneStorage("readerInspectorVisible") private var inspectorVisible = false
    @AppStorage("readingSidebarWidth") private var sidebarWidth = 280.0
    @AppStorage("readingInspectorWidth") private var inspectorWidth = 280.0
    @State private var inspectorDragStart: Double?
    @State private var sidebarDragStart: Double?
    @FocusState private var findFocused: Bool

    private func toggleSidebar() {
        visibility = visibility == .detailOnly ? .all : .detailOnly
    }

    var body: some View {
        HStack(spacing: 0) {
            if visibility != .detailOnly {
                WorkspaceSidebar(reader: reader, toggleSidebar: toggleSidebar, library: library)
                    .frame(width: sidebarWidth)
                Rectangle()
                    .fill(.primary.opacity(0.04))
                    .frame(width: 6)
                    .contentShape(Rectangle())
                    .gesture(DragGesture().onChanged { value in
                        if sidebarDragStart == nil { sidebarDragStart = sidebarWidth }
                        sidebarWidth = min(420, max(230, (sidebarDragStart ?? 280) + value.translation.width))
                    }.onEnded { _ in sidebarDragStart = nil })
                    .help("Resize Sidebar")
            }
            VStack(spacing: 0) {
                ReaderTabs(reader: reader, library: library)
                    .padding(.leading, visibility == .detailOnly ? 190 : 0)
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
                        .accessibilityHidden(!reader.documentOpen || library.destination != nil)
                        .allowsHitTesting(reader.documentOpen && library.destination == nil)
                    if library.destination != nil {
                        ReadingLibraryView(reader: reader, library: library)
                            .transition(.opacity)
                    } else if !reader.documentOpen {
                        ReaderNewTab(reader: reader)
                            .id(reader.tabs.first(where: \.selected)?.id)
                    }
                }
                .animation(ReadingStyle.animation(reduced: reduceMotion), value: library.destination)
            }
            .clipShape(RoundedRectangle(cornerRadius: ReadingStyle.pageRadius, style: .continuous))
            .background(.background, in: RoundedRectangle(cornerRadius: ReadingStyle.pageRadius, style: .continuous))
            .padding(.leading, visibility == .detailOnly ? 8 : 0)
            .padding(.trailing, inspectorVisible ? 0 : 8)
            .padding(.bottom, 8)
            }
            if inspectorVisible {
                Rectangle()
                    .fill(.primary.opacity(0.04))
                    .frame(width: 6)
                    .contentShape(Rectangle())
                    .gesture(DragGesture().onChanged { value in
                        if inspectorDragStart == nil { inspectorDragStart = inspectorWidth }
                        inspectorWidth = min(420, max(180, (inspectorDragStart ?? 280) - value.translation.width))
                    }.onEnded { _ in inspectorDragStart = nil })
                    .help("Resize Inspector")
                VStack(spacing: 0) {
                    Color.clear.frame(height: 46)
                    if library.destination != nil || !reader.documentOpen {
                        ReadingEmptyInspector()
                    } else {
                        ReaderInspector(reader: reader)
                    }
                }
                .frame(width: inspectorWidth)
            }
        }
        .frame(minWidth: 640, minHeight: 440)
        .animation(ReadingStyle.animation(reduced: reduceMotion), value: visibility)
        .animation(ReadingStyle.animation(reduced: reduceMotion), value: inspectorVisible)
        .overlay(alignment: .topLeading) {
            ReadingWindowNavigation(reader: reader, library: library, toggleSidebar: toggleSidebar)
                .offset(x: 84, y: 11)
        }
        .overlay(alignment: .topTrailing) {
            Button("Toggle Inspector", systemImage: "sidebar.trailing") { inspectorVisible.toggle() }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .font(.system(size: 14))
                .frame(width: 30, height: 30)
                .offset(x: -14, y: 11)
        }
        .ignoresSafeArea(.container, edges: .top)
        .background(ReadingWindowChrome().frame(width: 0, height: 0))
        .onChange(of: reader.folderOpen) { _, open in
            if open { visibility = .all }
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
            Button("OK") { reader.error = nil }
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
