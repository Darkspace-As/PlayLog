import Foundation

public struct MonthlyReview: Sendable {
    public let month: String
    public let source: PeriodStatistics
    public let manualSeconds: Int?
    public let manualDays: Int
    public let manualWorks: Int
    public let completedRounds: Int
    public let completedRereads: Int
}

extension ReedenStore {
    /// Use each record's original calendar day. An explicit manual round is
    /// counted only once and its time is never added to source daily totals.
    public func monthlyReview(account: String, year: Int, month: Int) throws -> MonthlyReview {
        guard (1900...9999).contains(year), (1...12).contains(month) else { throw ReedenError.invalidMetadata }
        try requireSourceAvailable(account: account)
        let key = String(format: "%04d-%02d", year, month)
        let leap = year.isMultiple(of: 400) || (year.isMultiple(of: 4) && !year.isMultiple(of: 100))
        let last = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][month - 1]
        let from = key + "-01", to = key + "-\(last)"
        let stats = try statistics(account: account, from: from, to: to)
        let manual = try rows("""
            SELECT SUM(e.seconds),COUNT(DISTINCT e.day),COUNT(DISTINCT b.work_id)
            FROM manual_entries_v5 e JOIN runs_v5 r ON e.account=r.account AND e.run_id=r.id
            JOIN editions_v5 b ON b.account=r.account AND b.id=r.edition_id
            WHERE e.account=? AND e.day BETWEEN ? AND ?
            """, [account, from, to]) { row in (int(row,0), int(row,1), int(row,2)) }.first
        let completed = try rows("""
            SELECT COUNT(*),COUNT(CASE WHEN number>1 THEN 1 END)
            FROM runs_v5 WHERE account=? AND state='finished' AND ended BETWEEN ? AND ?
            """, [account, from, to]) { row in (int(row,0), int(row,1)) }.first
        return MonthlyReview(month: key, source: stats, manualSeconds: manual?.0,
                             manualDays: manual?.1 ?? 0, manualWorks: manual?.2 ?? 0,
                             completedRounds: completed?.0 ?? 0, completedRereads: completed?.1 ?? 0)
    }
}
