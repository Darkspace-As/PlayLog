import Foundation

public struct ReviewMonth: Identifiable, Sendable, Equatable {
    public var id:Int {month};public let month:Int,seconds:Int?,words:Int?,days:Int
    public let manualSeconds: Int?, manualDays: Int, completedRounds: Int, completedRereads: Int
}
public struct ReviewGroup: Identifiable,Sendable,Equatable {public let id:String,name:String,seconds:Int}
public struct AnnualReview:Sendable {
    public let year:Int,statistics:PeriodStatistics,months:[ReviewMonth],authors:[ReviewGroup],tags:[ReviewGroup]
    public let pairedSeconds:Int?,pairedWords:Int?,manualSeconds:Int?
    public var manualDays: Int { months.reduce(0) { $0 + $1.manualDays } }
    public var completedRounds: Int { months.reduce(0) { $0 + $1.completedRounds } }
    public var completedRereads: Int { months.reduce(0) { $0 + $1.completedRereads } }
    public var wordsPerMinute:Double? {guard let s=pairedSeconds,s>0,let w=pairedWords else{return nil};return Double(w)*60/Double(s)}
}
extension ReedenStore {
    public func annualReview(account:String,year:Int,limit:Int=20)throws->AnnualReview {
        try requireSourceAvailable(account: account)
        guard (1900...9999).contains(year),(1...100).contains(limit) else{throw ReedenError.invalidMetadata}
        let prefix=String(year),from=prefix+"-01-01",to=prefix+"-12-31"
        let stats=try statistics(account:account,from:from,to:to,limit:limit)
        let groups=Dictionary(grouping:stats.daily){Int($0.day.dropFirst(5).prefix(2)) ?? 0}
        let personal = try rows("""
            WITH activity(month,day,seconds,finished,reread) AS (
                SELECT substr(day,6,2),day,seconds,0,0 FROM manual_entries_v5
                WHERE account=? AND day BETWEEN ? AND ?
                UNION ALL
                SELECT substr(ended,6,2),NULL,NULL,1,CASE WHEN number>1 THEN 1 ELSE 0 END FROM runs_v5
                WHERE account=? AND state='finished' AND ended BETWEEN ? AND ?
            )
            SELECT month,SUM(seconds),COUNT(DISTINCT day),SUM(finished),SUM(reread)
            FROM activity GROUP BY month
            """, [account,from,to,account,from,to]) { statement in
            (int(statement,0), int(statement,1), int(statement,2), int(statement,3), int(statement,4))
        }
        let months=(1...12).map{m -> ReviewMonth in
            let days=groups[m] ?? [],knownWords=days.compactMap(\.words)
            let progress = personal.first { $0.0 == m }
            return ReviewMonth(month:m,seconds:days.isEmpty ? nil:days.reduce(0){$0+$1.seconds},words:knownWords.isEmpty ? nil:knownWords.reduce(0,+),days:days.filter{$0.seconds>0}.count,
                               manualSeconds: progress?.1, manualDays: progress?.2 ?? 0,
                               completedRounds: progress?.3 ?? 0, completedRereads: progress?.4 ?? 0)
        }
        let authors=try rows("""
            SELECT b.author,b.author,SUM(d.seconds) FROM source_rows d JOIN source_rows b ON b.account=d.account AND b.kind='book' AND b.id=d.book_id
            WHERE d.account=? AND d.kind='read_record' AND d.day BETWEEN ? AND ? AND b.author IS NOT NULL AND trim(b.author)<>'' GROUP BY b.author HAVING SUM(d.seconds)>0 ORDER BY SUM(d.seconds) DESC,b.author LIMIT ?
            """,[account,from,to,String(limit)]){s in ReviewGroup(id:str(s,0) ?? "",name:str(s,1) ?? "",seconds:int(s,2) ?? 0)}
        // Deduplicate book/tag associations before aggregating. Tag buckets overlap by design.
        let tags=try rows("""
            SELECT t.id,json_extract(t.payload,'$.name'),SUM(d.seconds) FROM source_rows d
            JOIN (SELECT DISTINCT account,book_id,json_extract(payload,'$.tag_id') tag_id FROM source_rows WHERE kind='book_tag_relation' AND account=?) r ON r.account=d.account AND r.book_id=d.book_id
            JOIN source_rows t ON t.account=r.account AND t.kind='book_tag' AND t.id=r.tag_id
            WHERE d.account=? AND d.kind='read_record' AND d.day BETWEEN ? AND ? GROUP BY t.id HAVING SUM(d.seconds)>0 ORDER BY SUM(d.seconds) DESC,t.id LIMIT ?
            """,[account,account,from,to,String(limit)]){s in ReviewGroup(id:str(s,0) ?? "",name:str(s,1) ?? "未命名",seconds:int(s,2) ?? 0)}
        let paired=try rows("SELECT SUM(seconds),SUM(words) FROM source_rows WHERE account=? AND kind='read_record' AND day BETWEEN ? AND ? AND seconds>0 AND words IS NOT NULL",[account,from,to]){s in (int(s,0),int(s,1))}.first
        let manual=try rows("SELECT SUM(seconds) FROM manual_entries_v5 WHERE account=? AND day BETWEEN ? AND ?",[account,from,to]){int($0,0)}.first ?? nil
        return AnnualReview(year:year,statistics:stats,months:months,authors:authors,tags:tags,pairedSeconds:paired?.0,pairedWords:paired?.1,manualSeconds:manual)
    }
}
