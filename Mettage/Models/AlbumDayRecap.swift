import Foundation

struct AlbumDayRecap: Equatable {
    let dayCount: Int
    let firstDay: Date
    let lastDay: Date

    static func make(
        dates: [Date],
        isOwner: Bool,
        calendar: Calendar
    ) -> AlbumDayRecap? {
        guard isOwner else { return nil }

        var uniqueDays = Set<Date>()
        var firstDay: Date?
        var lastDay: Date?

        for date in dates {
            let day = calendar.startOfDay(for: date)
            guard uniqueDays.insert(day).inserted else { continue }
            firstDay = min(firstDay ?? day, day)
            lastDay = max(lastDay ?? day, day)
        }

        guard let firstDay, let lastDay else { return nil }
        return AlbumDayRecap(
            dayCount: uniqueDays.count,
            firstDay: firstDay,
            lastDay: lastDay
        )
    }
}
