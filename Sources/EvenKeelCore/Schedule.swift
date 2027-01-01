import Foundation

enum Schedule {
    static let maxLateness: TimeInterval = 30 * 60

    static func due(_ entries: [ScheduleEntry], after last: Date, upTo now: Date, calendar: Calendar = .current) -> [ScheduleEntry] {
        guard now > last else { return [] }
        let windowStart = max(last, now.addingTimeInterval(-maxLateness))
        return entries.filter { entry in
            entry.enabled && entry.weekdays.contains { weekday in
                var components = DateComponents()
                components.weekday = weekday
                components.hour = entry.hour
                components.minute = entry.minute
                components.second = 0
                guard let fire = calendar.nextDate(after: windowStart, matching: components, matchingPolicy: .nextTime) else {
                    return false
                }
                return fire <= now
            }
        }
    }
}
