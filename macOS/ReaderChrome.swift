import SwiftUI

struct ReaderTabs: View {
    @ObservedObject var reader: ReaderBridge
    @ObservedObject var library: ReadingLibraryModel
    @Namespace private var tabSelection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            Button("Home", systemImage: "house") { library.destination = .allDocuments }
                .labelStyle(.iconOnly)
                .font(.system(size: 14))
                .frame(width: 30, height: 30)
                .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(reader.tabs) { tab in
                            Group {
                                if let destination = library.destination, tab.selected {
                                    ReadingTabItem(
                                        title: destination == .allDocuments ? String(localized: "All Documents") : String(localized: "Recent Reading"),
                                        selected: true, namespace: tabSelection,
                                        canClose: reader.tabs.count > 1,
                                        select: {}, close: { reader.send("closeTab") }
                                    )
                                } else {
                                    ReadingTabItem(
                                        title: tab.title.isEmpty ? String(localized: "New Tab") : tab.title,
                                        selected: tab.selected && library.destination == nil,
                                        namespace: tabSelection,
                                        canClose: tab.file == true || tab.path != nil || reader.tabs.count > 1,
                                        select: { reader.send("selectTab", value: tab.id) },
                                        close: { reader.send("closeTab", value: tab.id) }
                                    )
                                    .contextMenu { tabActions(tab) }
                                }
                            }
                            .id(tab.id)
                        }
                    }
                    .padding(.vertical, 5)
                }
                .scrollClipDisabled()
                .onChange(of: reader.tabs.first(where: \.selected)?.id) { _, id in
                    if let id {
                        withAnimation(ReadingStyle.animation(reduced: reduceMotion)) { proxy.scrollTo(id) }
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .font(.system(size: 13))
        .frame(height: 40)
        .padding(.top, 6)
        .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.9), value: reader.tabs.first(where: \.selected)?.id)
        .animation(ReadingStyle.animation(reduced: reduceMotion), value: reader.tabs.map(\.id))
        .animation(ReadingStyle.animation(reduced: reduceMotion), value: library.destination)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Document Tabs")
    }

    @ViewBuilder
    private func tabActions(_ tab: ReaderRow) -> some View {
        if tab.file == true && !tab.selected && reader.documentOpen {
            Button("并排阅读") { reader.send("splitTab", value: tab.id) }
        } else if tab.selected && reader.documentOpen {
            Menu("并排阅读") {
                ForEach(reader.tabs.filter { $0.file == true && !$0.selected }) { other in
                    Button(other.title) { reader.send("splitTab", value: other.id) }
                }
            }
            .disabled(!reader.tabs.contains { $0.file == true && !$0.selected })
        }
        if reader.splitTabID != nil {
            Button("结束并排阅读") { reader.send("closeSplit") }
        }
        Button("复制绝对路径") { reader.send("copyTabPath", value: tab.id) }
            .disabled(tab.file != true)
        Button("在 Finder 中显示") { reader.send("revealTab", value: tab.id) }
            .disabled(tab.file != true)
    }
}

struct ReaderInspector: View {
    @ObservedObject var reader: ReaderBridge
    @State private var backlinks: SearchResponse?
    @State private var backlinkSource = ""
    @State private var backlinkRequestPath = ""

    private var canRequestBacklinks: Bool {
        reader.documentOpen && ["md", "markdown"].contains(URL(fileURLWithPath: reader.documentPath).pathExtension.lowercased())
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                inspectorSection("文章目录", icon: "list.bullet.indent") {
                    if reader.outline.isEmpty {
                        Text("没有可用的目录")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .padding(12)
                    }
                    ForEach(reader.outline) { row in
                        InspectorNavigationRow(title: row.title, selected: row.selected) {
                            reader.send("outlineRow", value: row.id)
                        }
                    }
                }
                inspectorSection("反向链接", icon: "link") {
                    if !canRequestBacklinks {
                        Text("打开 Markdown 文档后可查看反向链接")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(12)
                    } else if backlinkRequestPath != reader.documentPath {
                        Button { backlinkRequestPath = reader.documentPath } label: {
                            Label(reader.canShowBacklinks ? "查看反向链接" : "授权并查看反向链接", systemImage: "arrow.up.left")
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12)
                        }
                        .buttonStyle(.plain)
                    } else if backlinkSource == reader.documentPath, let backlinks {
                        Text(backlinks.summary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(12)
                        ForEach(backlinks.rows) { row in
                            InspectorNavigationRow(title: row.title) {
                                reader.send("openInspectorBacklink", value: ["id": row.id, "source": backlinkSource])
                            }
                        }
                        Button("重新查找") { backlinkRequestPath = "" }
                            .buttonStyle(.borderless)
                            .padding(12)
                    } else {
                        ProgressView().controlSize(.small).padding(12)
                    }
                }
                if reader.documentOpen && !reader.wordCount.isEmpty {
                    inspectorSection("统计", icon: "chart.bar.xaxis") {
                        Text(reader.wordCount)
                            .font(.system(.title3, design: .rounded, weight: .medium))
                            .monospacedDigit()
                            .padding(12)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task(id: backlinkRequestPath) {
            backlinks = nil
            let path = backlinkRequestPath
            backlinkSource = path
            guard canRequestBacklinks, !path.isEmpty, reader.documentPath == path else { return }
            do {
                let result = try await reader.search(action: "inspectorBacklinks", query: path)
                if !Task.isCancelled, reader.documentPath == path { backlinks = result }
            } catch {
                if !Task.isCancelled, reader.documentPath == path {
                    backlinks = SearchResponse(summary: "无法读取反向链接", rows: [])
                }
            }
        }
        .onChange(of: reader.documentPath) { _, _ in
            backlinkRequestPath = ""
        }
    }

    private func inspectorSection<Content: View>(_ title: String, icon: String,
                                                 @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
            VStack(alignment: .leading, spacing: 2, content: content)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(4)
                .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12))
                .overlay {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(.primary.opacity(0.06))
                }
        }
    }
}

private struct InspectorNavigationRow: View {
    let title: String
    var selected = false
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 8) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(selected ? Color.accentColor : Color.secondary.opacity(0.3))
                    .frame(width: 3, height: 14)
                    .padding(.top, 2)
                Text(title)
                    .font(.system(size: 12, weight: selected ? .semibold : .regular))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .background(selected ? Color.accentColor.opacity(0.12) :
                    hovered ? Color.primary.opacity(0.06) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 8))
        .onHover { hovered = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
