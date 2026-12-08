import SwiftUI

struct WorkspaceEntry: Decodable, Identifiable {
    let name: String
    let path: String
    let type: String
    let fileKind: String?
    var id: String { path }
    var isDirectory: Bool { type == "directory" }
}

struct WorkspaceSidebar: View {
    @ObservedObject var reader: ReaderBridge
    @AppStorage("workspaceDirectories") private var stored = Data()
    @AppStorage("selectedWorkspace") private var selected = ""
    @State private var choosing = false

    private var roots: [String] { (try? JSONDecoder().decode([String].self, from: stored)) ?? [] }
    private var root: String { roots.contains(selected) ? selected : roots.first ?? "" }

    var body: some View {
        VStack(spacing: 0) {
            List {
                if root.isEmpty {
                    Group {
                        if reader.canAllowFolder { Button("允许访问所在目录") { reader.send("allowFolder") } }
                        ForEach(reader.rows) { row in
                            Button { reader.send("sidebarRow", value: row.id) } label: {
                                Label(row.title, systemImage: row.selected ? "doc.text.fill" : "doc.text")
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                if row.path != nil {
                                    Button("在 Finder 中显示") { reader.send("sidebarReveal", value: row.id) }
                                }
                            }
                        }
                    }
                } else {
                    Section("文件夹") {
                        WorkspaceFolder(reader: reader, directory: root, root: root).id(root)
                    }
                }
            }
            .listStyle(.sidebar)
            .environment(\.defaultMinListRowHeight, 22)
            .controlSize(.small)
            Divider()
            Menu {
                Picker("工作区", selection: Binding(get: { root }, set: { selected = $0 })) {
                    ForEach(roots, id: \.self) { path in Text(path).tag(path) }
                }
                .pickerStyle(.inline)
                if !roots.isEmpty { Divider() }
                Button("添加文件夹…", action: addWorkspace)
            } label: {
                Label(root.isEmpty ? "选择工作区" : URL(fileURLWithPath: root).lastPathComponent, systemImage: "folder")
                    .lineLimit(1)
            }
            .menuStyle(.borderlessButton)
            .disabled(choosing)
            .help(root.isEmpty ? "选择工作区" : root)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
        }
    }

    private func addWorkspace() {
        choosing = true
        Task {
            defer { choosing = false }
            do {
                guard let path = try await reader.chooseWorkspace(), !path.isEmpty else { return }
                if !roots.contains(path) { stored = try JSONEncoder().encode(roots + [path]) }
                selected = path
            } catch {
                reader.error = error.localizedDescription
            }
        }
    }
}

private struct WorkspaceFolder: View {
    @ObservedObject var reader: ReaderBridge
    let directory: String
    let root: String
    @State private var entries: [WorkspaceEntry]?
    @State private var error: String?
    @State private var retry = 0

    var body: some View {
        Group {
            if let error {
                Text(error).foregroundStyle(.secondary)
                Button("重试") { retry += 1 }
            } else if let entries {
                ForEach(entries) { entry in
                    let path = URL(fileURLWithPath: directory).appendingPathComponent(entry.path).path
                    if entry.isDirectory {
                        WorkspaceDirectoryRow(reader: reader, title: entry.name, directory: path, root: root)
                    } else {
                        Button {
                            reader.send("workspaceFile", value: ["path": path, "root": root])
                        } label: {
                            Label(entry.name, systemImage: reader.documentPath == path ? "doc.text.fill" : "doc.text")
                                .lineLimit(1)
                        }
                        .buttonStyle(.plain)
                        .disabled(entry.fileKind == "other")
                        .foregroundStyle(entry.fileKind == "other" ? .tertiary : .primary)
                        .accessibilityAddTraits(reader.documentPath == path ? .isSelected : [])
                    }
                }
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .task(id: retry) {
            error = nil
            do {
                let result = try await reader.workspaceEntries(directory)
                if !Task.isCancelled { entries = result }
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }
}

private struct WorkspaceDirectoryRow: View {
    @ObservedObject var reader: ReaderBridge
    let title: String
    let directory: String
    let root: String
    @State private var expanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            if expanded { WorkspaceFolder(reader: reader, directory: directory, root: root) }
        } label: {
            Button {
                expanded.toggle()
            } label: {
                Label(title, systemImage: expanded ? "folder.fill" : "folder")
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(expanded ? "已展开" : "已折叠")
        }
    }
}
