import Foundation

public struct ManualHistoryItem: Identifiable, Equatable, Sendable {
    public var id: String { entry.id }
    public let title: String
    public let edition: String
    public let round: Int
    public let entry: ManualReadingEntry
}

public struct ActiveReading: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let editionID: String
    public let edition: String
    public let round: Int
    public let started: String
    public let lastEntryDay: String?
    public let position: ReadingPosition?
}

extension ReedenStore {
    /// The stored day and time zone belong to an individual entry. A later
    /// bookmark never replaces the progress recorded at the time of reading.
    public func manualHistory(account: String, query: String = "", month: String? = nil, day: String? = nil,
                              limit: Int = 100, offset: Int = 0) throws -> [ManualHistoryItem] {
        try requireSourceAvailable(account: account)
        guard query.utf8.count <= 2048, !query.contains("\0"), (1...500).contains(limit), offset >= 0
        else { throw PersonalLibraryError.invalid }
        if let month {
            guard month.utf8.count == 7, ReedenBackup.dateValid(month + "-01", day: true)
            else { throw PersonalLibraryError.invalid }
        }
        if let day {
            guard ReedenBackup.dateValid(day, day: true), month.map({ day.hasPrefix($0 + "-") }) ?? true
            else { throw PersonalLibraryError.invalid }
        }
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return try rows("""
            SELECT w.title,e.label,r.number,m.id,m.run_id,m.day,m.zone,m.seconds,m.words,m.progress
            FROM manual_entries_v5 m
            JOIN runs_v5 r ON r.account=m.account AND r.id=m.run_id
            JOIN editions_v5 e ON e.account=r.account AND e.id=r.edition_id
            JOIN works_v5 w ON w.account=e.account AND w.id=e.work_id
            WHERE m.account=? AND (? IS NULL OR substr(m.day,1,7)=?)
            AND (? IS NULL OR m.day=?)
            AND (?='' OR instr(lower(w.title),lower(?))>0
                OR instr(lower(e.label),lower(?))>0 OR instr(m.day,?)>0)
            ORDER BY m.day DESC,m.id LIMIT ? OFFSET ?
            """, [account,month,month,day,day,search,search,search,search,String(limit),String(offset)]) { row in
            guard let title = str(row,0), let edition = str(row,1), let round = int(row,2),
                  let id = str(row,3), let runID = str(row,4), let day = str(row,5),
                  let zone = str(row,6), let seconds = int(row,7)
            else { throw PersonalLibraryError.invalid }
            let entry = ManualReadingEntry(id: id, runID: runID, day: day, zone: zone,
                                           seconds: seconds, words: int(row,8), progress: int(row,9))
            return ManualHistoryItem(title: title, edition: edition, round: round, entry: entry)
        }
    }

    /// Include open rounds even when the reader has only saved a bookmark.
    /// The start date is a sort fallback, never an inferred reading session.
    public func activeReadings(account: String, limit: Int = 100, offset: Int = 0) throws -> [ActiveReading] {
        try requireSourceAvailable(account: account)
        guard (1...500).contains(limit), offset >= 0 else { throw PersonalLibraryError.invalid }
        return try rows("""
            SELECT r.id,w.title,e.id,e.label,r.number,r.started,p.page,p.chapter,
                   (SELECT MAX(m.day) FROM manual_entries_v5 m
                    WHERE m.account=r.account AND m.run_id=r.id) AS last_day
            FROM runs_v5 r
            JOIN editions_v5 e ON e.account=r.account AND e.id=r.edition_id
            JOIN works_v5 w ON w.account=e.account AND w.id=e.work_id
            LEFT JOIN positions_v9 p ON p.account=r.account AND p.run_id=r.id
            WHERE r.account=? AND r.state='active'
            ORDER BY COALESCE(last_day,r.started) DESC,w.title COLLATE NOCASE,r.id LIMIT ? OFFSET ?
            """, [account,String(limit),String(offset)]) { row in
            guard let id = str(row,0), let title = str(row,1), let editionID = str(row,2),
                  let edition = str(row,3), let round = int(row,4), let started = str(row,5)
            else { throw PersonalLibraryError.invalid }
            let page = int(row,6), chapter = str(row,7)
            let position = page == nil && chapter == nil ? nil : try ReadingPosition(page: page, chapter: chapter)
            return ActiveReading(id: id, title: title, editionID: editionID, edition: edition,
                                 round: round, started: started, lastEntryDay: str(row,8), position: position)
        }
    }
}
