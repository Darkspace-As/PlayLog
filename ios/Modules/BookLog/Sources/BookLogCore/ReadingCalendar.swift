import Foundation

/// These are calendar cells, not synthetic sessions. A missing value stays nil.
/// Only source daily rows count here. Hourly rows are an independent breakdown.
public struct ReadingCalendarDay: Identifiable, Sendable, Equatable {
    public let id: String
    public let number: Int
    public let sourceSeconds: Int?
    public let manualSeconds: Int?
    public let completedRounds: Int
    public let completedRereads: Int
    public var hasRecords: Bool { sourceSeconds != nil || manualSeconds != nil || completedRounds > 0 }
}

public struct ReadingCalendarMonth: Sendable, Equatable {
    public let key: String
    public let leadingDays: Int
    public let days: [ReadingCalendarDay]

    private func longest(_ value: KeyPath<ReadingCalendarDay, Int?>) -> Int {
        var longest = 0, run = 0
        for cell in days {
            run = (cell[keyPath: value] ?? 0) > 0 ? run + 1 : 0
            longest = max(longest, run)
        }
        return longest
    }
    public var sourceStreak: Int { longest(\.sourceSeconds) }
    public var manualStreak: Int { longest(\.manualSeconds) }
}

public enum ClosedRoundFilter: String, CaseIterable, Sendable { case all, finished, reread, abandoned }

public struct ClosedReading: Sendable, Equatable, Identifiable {
    public let id: String
    public let editionID: String
    public let title: String
    public let edition: String
    public let number: Int
    public let state: ReadingRoundState
    public let started: String
    public let ended: String
    public let seconds: Int?
}

extension ReedenStore {
    public func readingCalendar(account: String, year: Int, month: Int, firstWeekday: Int = 2) throws -> ReadingCalendarMonth {
        try requireSourceAvailable(account: account)
        guard (1900...9999).contains(year), (1...12).contains(month), (1...7).contains(firstWeekday)
        else { throw ReedenError.invalidMetadata }
        // Calendar arithmetic is independent of daylight saving and device zone.
        var calendar = Calendar(identifier: .gregorian)
        guard let utc = TimeZone(secondsFromGMT: 0) else { throw ReedenError.invalidMetadata }
        calendar.timeZone = utc
        guard let start = calendar.date(from: DateComponents(year: year, month: month, day: 1)),
              let range = calendar.range(of: .day, in: .month, for: start)
        else { throw ReedenError.invalidMetadata }
        let key = String(format: "%04d-%02d", year, month)
        let from = key + "-01", to = key + "-\(range.count)"
        let leading = (calendar.component(.weekday, from: start) - firstWeekday + 7) % 7
        let bounds = [account, from, to]
        let totals = try rows("""
            WITH activity(day,source,manual,finished,reread) AS (
                SELECT day,seconds,NULL,0,0 FROM source_rows
                WHERE account=? AND kind='read_record' AND day BETWEEN ? AND ?
                UNION ALL
                SELECT day,NULL,seconds,0,0 FROM manual_entries_v5
                WHERE account=? AND day BETWEEN ? AND ?
                UNION ALL
                SELECT ended,NULL,NULL,1,CASE WHEN number>1 THEN 1 ELSE 0 END FROM runs_v5
                WHERE account=? AND state='finished' AND ended BETWEEN ? AND ?
            )
            SELECT day,SUM(source),SUM(manual),SUM(finished),SUM(reread) FROM activity GROUP BY day
            """, bounds + bounds + bounds) { row in
            (str(row,0) ?? "", (int(row,1), int(row,2), int(row,3) ?? 0, int(row,4) ?? 0))
        }
        var dates: [String: (Int?, Int?, Int, Int)] = [:]
        for (day, totals) in totals {
            guard dates.updateValue(totals, forKey: day) == nil else { throw ReedenError.invalidMetadata }
        }
        let days = range.map { number in
            let day = key + String(format: "-%02d", number)
            let row = dates[day]
            return ReadingCalendarDay(id: day, number: number, sourceSeconds: row?.0,
                                      manualSeconds: row?.1, completedRounds: row?.2 ?? 0,
                                      completedRereads: row?.3 ?? 0)
        }
        return ReadingCalendarMonth(key: key, leadingDays: leading, days: days)
    }

    public func closedReadings(account: String, filter: ClosedRoundFilter = .all, day: String? = nil,
                               query: String = "", limit: Int = 100, offset: Int = 0) throws -> [ClosedReading] {
        try requireSourceAvailable(account: account)
        guard day.map({ ReedenBackup.dateValid($0, day: true) }) ?? true,
              query.utf8.count <= 2048, !query.contains("\0"), (1...500).contains(limit), offset >= 0
        else { throw PersonalLibraryError.invalid }
        let condition: String
        switch filter {
        case .all: condition = "r.state<>'active'"
        case .finished: condition = "r.state='finished'"
        case .reread: condition = "r.state='finished' AND r.number>1"
        case .abandoned: condition = "r.state='abandoned'"
        }
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return try rows("""
            SELECT r.id,r.edition_id,w.title,e.label,r.number,r.state,r.started,r.ended,
                   (SELECT SUM(m.seconds) FROM manual_entries_v5 m WHERE m.account=r.account AND m.run_id=r.id)
            FROM runs_v5 r JOIN editions_v5 e ON e.account=r.account AND e.id=r.edition_id
            JOIN works_v5 w ON w.account=e.account AND w.id=e.work_id
            WHERE r.account=? AND \(condition) AND (? IS NULL OR r.ended=?)
            AND (?='' OR instr(lower(w.title),lower(?))>0 OR instr(lower(e.label),lower(?))>0)
            ORDER BY r.ended DESC,r.started DESC,r.number DESC,r.id LIMIT ? OFFSET ?
            """, [account,day,day,search,search,search,String(limit),String(offset)]) { row in
            guard let id = str(row,0), let editionID = str(row,1), let title = str(row,2),
                  let edition = str(row,3), let number = int(row,4),
                  let state = ReadingRoundState(rawValue: str(row,5) ?? ""),
                  let started = str(row,6), let ended = str(row,7)
            else { throw PersonalLibraryError.invalid }
            return ClosedReading(id: id, editionID: editionID, title: title, edition: edition,
                                 number: number, state: state, started: started, ended: ended, seconds: int(row,8))
        }
    }

    /// Only the newest closed round may be reopened, and only after checking
    /// its current state in the same transaction as the update.
    public func reopenRound(account: String, expected: PersonalRound) throws {
        try exec("BEGIN IMMEDIATE")
        do {
            try requireSourceAvailable(account: account)
            guard expected.state != .active,
                  try rounds(account: account, editionID: expected.editionID).first == expected
            else { throw RecordEditError.stale }
            try exec("UPDATE runs_v5 SET state='active',ended=NULL WHERE account=? AND id=?", [account, expected.id])
            try Task.checkCancellation()
            try exec("COMMIT")
        } catch {
            try? exec("ROLLBACK")
            throw error
        }
    }
}
