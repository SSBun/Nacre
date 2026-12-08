import SwiftUI

struct ReaderTabs: View {
    @ObservedObject var reader: ReaderBridge

    var body: some View {
        HStack(spacing: 8) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(reader.tabs) { tab in
                            HStack(spacing: 4) {
                                Button { reader.send("selectTab", value: tab.id) } label: {
                                    Text(tab.title)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                        .frame(minWidth: 72, maxWidth: 200, alignment: .leading)
                                        .padding(.vertical, 7)
                                        .padding(.leading, 10)
                                }
                                .accessibilityAddTraits(tab.selected ? .isSelected : [])
                                Button {
                                    reader.send("closeTab", value: tab.id)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 10, weight: .semibold))
                                        .frame(width: 24, height: 28)
                                        .contentShape(Rectangle())
                                }
                                .accessibilityLabel("关闭标签页：\(tab.title)")
                                .disabled(tab.file != true && reader.tabs.count < 2)
                            }
                            .buttonStyle(.plain)
                            .padding(.trailing, 4)
                            .background(tab.selected ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.04),
                                        in: RoundedRectangle(cornerRadius: 8))
                            .overlay {
                                RoundedRectangle(cornerRadius: 8)
                                    .strokeBorder(tab.selected ? Color.accentColor.opacity(0.4) : Color.clear)
                            }
                            .help(tab.title)
                            .contextMenu { tabActions(tab) }
                            .id(tab.id)
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .onChange(of: reader.tabs.first(where: \.selected)?.id) { _, id in
                    if let id { proxy.scrollTo(id) }
                }
            }
            Button("新建标签页", systemImage: "plus") { reader.send("newTab") }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .frame(width: 28, height: 30)
                .help("新建标签页（⌘T）")
        }
        .font(.system(size: 12))
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .frame(height: 42)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("页面标签栏")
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
        Button("关闭标签页") { reader.send("closeTab", value: tab.id) }
            .disabled(tab.file != true && reader.tabs.count < 2)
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
