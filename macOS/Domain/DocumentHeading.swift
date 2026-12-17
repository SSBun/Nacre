package struct DocumentHeading: Decodable {
    package let id: String
    package let title: String
    package let level: Int

    package init(id: String, title: String, level: Int) {
        self.id = id
        self.title = title
        self.level = level
    }
}
