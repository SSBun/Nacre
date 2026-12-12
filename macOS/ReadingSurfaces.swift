import SwiftUI

struct ReadingRowBackground: View {
    var selected = false
    var hovered = false
    var pressed = false
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: ReadingStyle.rowRadius, style: .continuous)
        ZStack {
            if selected {
                shape.fill(ReadingStyle.selectionFill)
                if !reduceTransparency {
                    shape.fill(LinearGradient(colors: [.white.opacity(0), .white.opacity(0.24)], startPoint: .leading, endPoint: .trailing))
                    ReadingCornerInk(opacity: 0.3, bottom: true, ink: .white, step: 2, patternSeed: 41)
                        .clipShape(shape)
                }
                shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.35), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
            } else {
                shape.fill(Color.accentColor.opacity(pressed ? 0.16 : hovered ? 0.08 : 0))
            }
            if contrast == .increased {
                shape.strokeBorder(Color.primary.opacity(selected || hovered ? 0.6 : 0), lineWidth: 1)
            }
            if pressed { shape.fill(.black.opacity(0.08)) }
        }
        .shadow(color: selected ? Color.accentColor.opacity(0.3) : .clear, radius: 6, y: 2)
        .allowsHitTesting(false)
    }
}

struct ReadingCornerInk: View {
    let opacity: Double
    var bottom = false
    var ink: Color?
    var step: CGFloat?
    var patternSeed: Int?
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        Canvas { context, size in
            guard !reduceTransparency, size.width > 0, size.height > 0 else { return }
            let path = ReadingHalftone.path(
                size: size, step: step ?? (bottom ? 2.5 : 2),
                seed: patternSeed ?? (bottom ? 17 : 29), bottom: bottom
            )
            context.fill(path, with: .color((ink ?? .accentColor).opacity(opacity)))
        }
        .allowsHitTesting(false)
    }
}

struct ReadingEmptyInspector: View {
    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            Image(systemName: "doc.text")
                .font(.system(size: 64, weight: .ultraLight))
                .foregroundStyle(.secondary)
                .rotationEffect(.degrees(-7))
                .frame(width: 112, height: 96)
                .padding(.bottom, 16)
            Text("No document open").font(.system(size: 15, weight: .semibold))
            Text("Open a document to see its details here.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 200)
                .padding(.top, 4)
            Spacer(minLength: 0)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

struct ReadingFolderStyle: DisclosureGroupStyle {
    @Environment(\.readingDepth) private var depth

    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: 0) {
            ReadingFolderButton(label: configuration.label, expanded: Binding(
                get: { configuration.isExpanded }, set: { configuration.isExpanded = $0 }
            ))
            if configuration.isExpanded {
                configuration.content
                    .environment(\.readingDepth, depth + 1)
                    .transition(.opacity.combined(with: .offset(y: -6)))
            }
        }
    }
}

private struct ReadingFolderButton<Content: View>: View {
    let label: Content
    @Binding var expanded: Bool
    @State private var hovered = false
    @Environment(\.readingDepth) private var depth

    var body: some View {
        Button { expanded.toggle() } label: {
            HStack(spacing: 10) {
                label.padding(.leading, CGFloat(depth) * ReadingStyle.indent)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .rotationEffect(.degrees(expanded ? 90 : 0))
                    .foregroundStyle(.secondary.opacity(0.6))
                    .frame(width: 10, height: 14)
                    .opacity(hovered || expanded ? 1 : 0)
            }
        }
        .buttonStyle(ReadingNavigationStyle())
        .onHover { hovered = $0 }
        .onMoveCommand { direction in
            if direction == .right { expanded = true }
            if direction == .left { expanded = false }
        }
        .accessibilityValue(expanded ? "Expanded" : "Collapsed")
    }
}
