import SwiftUI

struct ReadingPreview: Sendable {
    let text: String
    let modified: Date?
}

private struct ReadingPreviewLine {
    let content: AttributedString
    let heading: Bool
}

struct ReadingDocumentCard: View {
    @ObservedObject var reader: ReaderBridge
    let document: ReadingDocument
    var opening = false
    let open: () -> Void
    @State private var preview: ReadingPreview?
    @State private var lines: [ReadingPreviewLine] = []

    private var title: String {
        URL(fileURLWithPath: document.path).deletingPathExtension().lastPathComponent
    }

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 6) {
                    Text(verbatim: title).font(.system(size: 15, weight: .semibold)).kerning(-0.3).lineLimit(3)
                    Spacer(minLength: 0)
                    if opening { ProgressView().controlSize(.mini) }
                }
                VStack(alignment: .leading, spacing: 5) {
                    if lines.isEmpty {
                        Image(systemName: document.kind == "image" ? "photo" : document.kind == "pdf" ? "doc.richtext" : "doc.text")
                            .font(.system(size: 28, weight: .ultraLight))
                            .foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity, minHeight: 140)
                    } else {
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                            Text(line.content)
                                .font(.system(size: line.heading ? 14 : 11.5, weight: line.heading ? .semibold : .regular))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .frame(maxHeight: 300, alignment: .top)
                .clipped()
                .mask {
                    VStack(spacing: 0) {
                        Rectangle()
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 28)
                    }
                }
                Rectangle().fill(.primary.opacity(0.08)).frame(height: 1)
                HStack {
                    if let date = preview?.modified {
                        Text(date.formatted(.dateTime.month(.abbreviated).day().year()).uppercased())
                    } else {
                        Text(document.kind.uppercased())
                    }
                    Spacer(minLength: 0)
                    if reader.sidebarFavorites.contains(where: { $0.path == document.path }) {
                        Image(systemName: "star.fill")
                    }
                }
                .font(.system(size: 9, weight: .medium))
                .tracking(1)
                .foregroundStyle(.secondary)
            }
            .padding(18)
        }
        .buttonStyle(ReadingCardStyle())
        .help(document.path)
        .accessibilityLabel(document.title)
        .contextMenu { WorkspaceFileMenu(reader: reader, path: document.path, root: document.root) }
        .task(id: document.path) {
            guard ["markdown", "json", "html"].contains(document.kind) else { return }
            let result = try? await reader.readingPreview(document.path)
            guard !Task.isCancelled else { return }
            lines = (result?.text.components(separatedBy: .newlines) ?? [])
                .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                .prefix(24)
                .map { source in
                    let heading = source.hasPrefix("#")
                    let text = heading ? source.drop(while: { $0 == "#" || $0 == " " }).description : source
                    let content = (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
                    return ReadingPreviewLine(content: content, heading: heading)
                }
            preview = result
        }
    }
}

private struct ReadingCardStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        CardSurface(content: configuration.label)
    }
}

private struct CardSurface<Content: View>: View {
    let content: Content
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        content
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                GeometryReader { geometry in
                    RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .controlBackgroundColor))
                        .overlay(alignment: .topTrailing) {
                            ReadingCornerInk(opacity: 0.14)
                                .frame(width: min(geometry.size.width * 0.3, 90), height: min(geometry.size.height * 0.22, 54))
                        }
                        .overlay(alignment: .bottomTrailing) {
                            ReadingCornerInk(opacity: 0.4, bottom: true)
                                .frame(width: geometry.size.width * 0.55, height: min(geometry.size.height * 0.5, 150))
                                .scaleEffect(hovered || reduceMotion ? 1 : 0.6, anchor: .bottomTrailing)
                                .opacity(hovered ? 1 : 0)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(hovered ? Color.accentColor.opacity(0.85) : Color.primary.opacity(0.1), lineWidth: 1)
            }
            .shadow(color: Color.accentColor.opacity(hovered ? 0.16 : 0), radius: 16, y: 6)
            .animation(reduceMotion ? nil : .easeOut(duration: hovered ? 0.45 : 0.25), value: hovered)
            .offset(y: hovered && !reduceMotion ? -2 : 0)
            .contentShape(RoundedRectangle(cornerRadius: 6))
            .onHover { hovered = $0 }
            .animation(reduceMotion ? nil : .spring(duration: 0.30, bounce: 0.18), value: hovered)
    }
}
