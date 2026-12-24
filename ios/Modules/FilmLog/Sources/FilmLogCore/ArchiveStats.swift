import Foundation

public enum ArchivePeriod: String, CaseIterable, Codable { case month, year, all }
public struct ArchiveDay: Identifiable, Equatable {
    public var id: Date { date }
    public let date: Date
    public let events: [WatchEvent]
}
public struct ArchiveStats {
    public let events: [WatchEvent]
    public let days: [ArchiveDay]
    public let movieEvents: Int
    public let episodeEvents: Int
    public let knownDurationEvents: Int
    public let observedSeconds: Int?
    public let repeatedTargets: Int
    public let undatedEvents: Int
    public init(events source: [WatchEvent], profile: UUID, period: ArchivePeriod, anchor: Date, calendar: Calendar = .current) {
        let scoped = source.filter { $0.source.profile == profile }
        let range = period == .all ? nil : calendar.dateInterval(of: period == .month ? .month : .year, for: anchor)
        events = scoped.filter { event in
            if period == .all { return true }
            guard let date = event.watchedAt, let range else { return false }
            return date >= range.start && date < range.end
        }.sorted { ($0.watchedAt ?? .distantPast) > ($1.watchedAt ?? .distantPast) }
        let groups = Dictionary(grouping: events.compactMap { event in event.watchedAt.map { (calendar.startOfDay(for:$0),event) } }, by: { $0.0 })
        days = groups.map { ArchiveDay(date:$0.key,events:$0.value.map { $0.1 }) }.sorted { $0.date < $1.date }
        movieEvents = events.filter { $0.target.episode == nil }.count
        episodeEvents = events.filter { $0.target.episode != nil }.count
        knownDurationEvents = events.filter { $0.observedSeconds != nil }.count
        repeatedTargets = events.count - Set(events.map(\.target)).count
        var sum = 0, overflow = false
        for seconds in events.compactMap(\.observedSeconds) {
            let add = sum.addingReportingOverflow(seconds)
            if add.overflow { overflow = true; break }
            sum = add.partialValue
        }
        observedSeconds = knownDurationEvents > 0 && !overflow ? sum : nil
        undatedEvents = scoped.filter { $0.watchedAt == nil }.count
    }
}
