import Foundation
import NacreDomain

extension LibraryDocument {
    var readingBadge: String? {
        guard let record else { return nil }
        let percent = record.fraction >= 1 ? String(localized: "Read") : "\(Int(record.fraction * 100))%"
        return (modified ?? .distantPast) > record.lastRead ? String(localized: "Updated") + " · " + percent : percent
    }

    var readingDetail: String {
        guard let record, let readingBadge else {
            return item.isDirectory ? item.path : item.path + "\n" + String(localized: "Unread")
        }
        let time = Duration.seconds(record.seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], maximumUnitCount: 2))
        return item.path + "\n" + [readingBadge, record.chapter, time].compactMap { $0 }.joined(separator: " · ")
    }
}
