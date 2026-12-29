import Foundation

struct ReadingSchemes {
    static let builtIns = ["Default", "Editorial", "Studio", "Harbor"]
    static let limit = 256 * 1024
    let folder: URL
    let resources: URL

    init(folder: URL = URL.applicationSupportDirectory.appending(path: "Nacre/Reading Styles"),
         resources: URL = (Bundle.main.resourceURL ?? Bundle.main.bundleURL).appending(path: "Reader")) {
        self.folder = folder
        self.resources = resources
    }

    func names() throws -> [String] {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey], options: .skipsHiddenFiles)
        let custom = try files.compactMap { url -> String? in
            guard url.pathExtension == "css" else { return nil }
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            let name = url.deletingPathExtension().lastPathComponent
            guard values.isRegularFile == true, values.isSymbolicLink != true, !Self.builtIns.contains(name) else { return nil }
            return name
        }
        return Self.builtIns + custom.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    func read(_ url: URL) throws -> String {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let data = try file.read(upToCount: Self.limit + 1) ?? Data()
        guard data.count <= Self.limit else { throw CocoaError(.fileReadTooLarge) }
        guard let text = String(data: data, encoding: .utf8) else { throw CocoaError(.fileReadInapplicableStringEncoding) }
        return text
    }

    func load(_ name: String) throws -> String {
        guard name != "Default" else { return "" }
        guard try names().contains(name) else { throw CocoaError(.fileNoSuchFile) }
        let base = Self.builtIns.contains(name) ? resources.appending(path: "schemes") : folder
        return try read(base.appendingPathComponent(name + ".css"))
    }

    func create(_ css: String, suggested: String) throws -> String {
        let existing = Set(try names().map { $0.lowercased() })
        let title = suggested.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !title.hasPrefix("."), !title.contains("/"), !title.contains(":"), title.utf8.count < 220 else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        var name = title
        var index = 2
        while existing.contains(name.lowercased()) { name = "\(title) \(index)"; index += 1 }
        try Data(css.utf8).write(to: folder.appendingPathComponent(name + ".css"), options: .withoutOverwriting)
        return name
    }

    func save(_ css: String, as name: String) throws {
        guard !Self.builtIns.contains(name), try names().contains(name) else { throw CocoaError(.fileWriteNoPermission) }
        try Data(css.utf8).write(to: folder.appendingPathComponent(name + ".css"), options: .atomic)
    }
}
