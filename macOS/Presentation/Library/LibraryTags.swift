import AppKit
import NacreApplication
import NacreDomain
import struct NacreDomain.LibraryItem

extension LibrarySidebar {
    func saveTags(_ tags: [LibraryTag]) {
        organization.tags = tags
        onSave?(organization)
        refreshTree()
        onTagsChanged?()
    }

    func assign(_ paths: Set<String>, to id: UUID, remove: Bool = false) {
        var tags = organization.tags
        guard let index = tags.firstIndex(where: { $0.id == id }) else { return }
        if remove { tags[index].paths.subtract(paths) }
        else { tags[index].paths.formUnion(paths) }
        saveTags(tags)
    }

    func tagMenu(for path: String) -> NSMenu {
        let menu = NSMenu(title: String(localized: "Tags"))
        for tag in organization.tags {
            let assigned = tag.paths.contains(path)
            let entry = menu.command(tag.name) { [weak self] in
                self?.assign([path], to: tag.id, remove: assigned)
            }
            entry.image = LibraryPalette.dot(tag.color)
            entry.state = assigned ? .on : .off
        }
        if !menu.items.isEmpty { menu.addItem(.separator()) }
        menu.command(String(localized: "New Tag…")) { [weak self] in self?.editTag(path: path) }
        return menu
    }

    func editTag(_ existing: LibraryTag? = nil, path: String? = nil, suggestedName: String = "") {
        let panel = NSAlert()
        panel.messageText = existing == nil ? String(localized: "New Tag…") : String(localized: "Edit Tag…")
        let field = NSTextField(string: existing?.name ?? suggestedName)
        field.placeholderString = String(localized: "Name")
        field.setAccessibilityLabel(String(localized: "Name"))
        let color = NSPopUpButton()
        color.addItems(withTitles: LibraryPalette.names)
        for i in color.itemArray.indices { color.item(at: i)?.image = LibraryPalette.dot(i) }
        color.selectItem(at: existing?.color ?? 4)
        color.setAccessibilityLabel(String(localized: "Color"))
        let form = NSStackView(views: [field, color])
        form.frame = NSRect(x: 0, y: 0, width: 300, height: 30)
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        panel.accessoryView = form
        panel.window.initialFirstResponder = field
        panel.addButton(withTitle: String(localized: "Save"))
        panel.addButton(withTitle: String(localized: "Cancel"))
        while panel.runModal() == .alertFirstButtonReturn {
            let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            var tags = organization.tags
            guard !name.isEmpty, !tags.contains(where: { $0.id != existing?.id && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) else {
                panel.informativeText = String(localized: "Enter a unique tag name.")
                continue
            }
            if let existing, let index = tags.firstIndex(where: { $0.id == existing.id }) {
                tags[index].name = name
                tags[index].color = color.indexOfSelectedItem
            } else {
                tags.append(LibraryTag(name: name, color: color.indexOfSelectedItem, paths: path.map { [$0] } ?? []))
                organization.collapsed.remove("tags")
            }
            saveTags(tags)
            break
        }
    }

    func manageTag(_ id: UUID) -> NSMenu? {
        guard let tag = organization.tags.first(where: { $0.id == id }) else { return nil }
        let menu = NSMenu()
        menu.command(String(localized: "Edit Tag…")) { [weak self] in self?.editTag(tag) }
        for remove in [false, true] {
            menu.command(remove ? String(localized: "Remove Tag from Files…") : String(localized: "Add Tag to Files…")) { [weak self] in
                let panel = NSOpenPanel()
                panel.allowsMultipleSelection = true
                panel.canChooseDirectories = false
                panel.prompt = remove ? String(localized: "Remove Tag") : String(localized: "Add Tag")
                guard panel.runModal() == .OK else { return }
                self?.assign(Set(panel.urls.compactMap { $0.libraryCanonicalURL?.path }), to: id, remove: remove)
            }
        }
        menu.addItem(.separator())
        menu.command(String(localized: "Delete Tag…")) { [weak self] in
            guard let self else { return }
            let alert = NSAlert()
            alert.messageText = String(localized: "Delete Tag…")
            alert.informativeText = tag.name + "\n" + String(localized: "Only the tag will be removed. Files will be kept.")
            alert.addButton(withTitle: String(localized: "Delete Tag")).hasDestructiveAction = true
            alert.addButton(withTitle: String(localized: "Cancel")).keyEquivalent = "\u{1b}"
            if alert.runModal() == .alertFirstButtonReturn { saveTags(organization.tags.filter { $0.id != id }) }
        }
        return menu
    }
}
