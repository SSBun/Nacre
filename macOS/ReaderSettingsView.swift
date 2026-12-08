import AppKit
import SwiftUI

enum ReaderSettingsCategory: String, CaseIterable, Identifiable {
    /// Startup and reader interaction preferences.
    case general
    /// Window appearance and document rendering style.
    case appearance
    /// Reading typography and content width.
    case reading
    /// Application identity and version information.
    case about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "通用"
        case .appearance: "外观"
        case .reading: "阅读"
        case .about: "关于"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .appearance: "paintpalette"
        case .reading: "text.book.closed"
        case .about: "info.circle"
        }
    }
}

struct ReaderSettingsView: View {
    @ObservedObject var reader: ReaderBridge
    @State private var families = [String]()

    var body: some View {
        TabView {
            ForEach(ReaderSettingsCategory.allCases) { category in
                ReaderSettingsContent(reader: reader, category: category, families: families)
                    .tabItem { Label(category.title, systemImage: category.symbol) }
            }
        }
        .frame(width: 600, height: 420)
        .task {
            families = NSFontManager.shared.availableFontFamilies.sorted {
                $0.localizedStandardCompare($1) == .orderedAscending
            }
        }
        .preferredColorScheme(reader.preferences["appearance"] as? String == "dark" ? .dark :
                              reader.preferences["appearance"] as? String == "light" ? .light : nil)
    }
}
