import Foundation

/// A catalogue air day is a civil date. No broadcast instant or time zone
/// is inferred. Only the user's definition of "today" uses a time zone.
public enum BroadcastDay {
    public enum Window: String, CaseIterable { case all, week, earlier }

    private static func calendar(_ zone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }

    public static func label(for date: Date, zone: TimeZone = .current) -> String {
        let parts = calendar(zone).dateComponents([.year, .month, .day], from: date)
        guard let year = parts.year, let month = parts.month, let day = parts.day else { return "" }
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    public static func isValid(_ value: String) -> Bool {
        guard value.utf8.count == 10 else { return false }
        let bytes = Array(value.utf8)
        for (index, byte) in bytes.enumerated() {
            if index == 4 || index == 7 {
                guard byte == 45 else { return false }
            } else if !(48...57).contains(byte) { return false }
        }
        let fields = value.split(separator: "-").compactMap { Int($0) }
        guard fields.count == 3, fields[0] > 0, (1...12).contains(fields[1]) else { return false }
        let leap = fields[0] % 400 == 0 || (fields[0] % 4 == 0 && fields[0] % 100 != 0)
        let days = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        return (1...days[fields[1] - 1]).contains(fields[2])
    }

    public static func filter(_ rows: [Broadcast], window: Window, now: Date, zone: TimeZone = .current) -> [Broadcast] {
        guard window != .all else { return rows }
        let today = label(for: now, zone: zone)
        if window == .earlier { return rows.filter { $0.day < today } }
        guard let next = calendar(zone).date(byAdding: .day, value: 7, to: now) else { return [] }
        let end = label(for: next, zone: zone)
        return rows.filter { today <= $0.day && $0.day < end }
    }
}
