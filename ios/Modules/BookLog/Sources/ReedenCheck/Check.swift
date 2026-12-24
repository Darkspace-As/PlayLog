import Foundation
import BookLogCore
#if os(Linux)
import Glibc
#else
import Darwin
#endif
@main struct Check {
    static func main() async {
        guard CommandLine.arguments.count==2 else {print("usage: booklog-reeden-check <authorized backup>");exit(2)}
        do {try await run()} catch {
            // Do not print file paths, raw decoder errors, or data contents.
            print("Import check failed; inspect sanitized error category in a development session.");exit(1)
        }
    }
    private static func run() async throws {
        let url=URL(fileURLWithPath:CommandLine.arguments[1]);
        let preview=try ReedenBackup.read(BoundedLocalFile.read(url,maxBytes:100*1024*1024));let store=try ReedenStore(path:":memory:")
        let a=try await store.apply(preview,account:"local-check");let summary=try await store.summary(account:"local-check")
        let b=try await store.apply(preview,account:"local-check");let summary2=try await store.summary(account:"local-check")
        guard summary==summary2,b.duplicate==preview.rows.count,b.inserted==0,b.updated==0,b.conflicts==0 else{throw ReedenError.database}
        print("Allowlisted tables: \(preview.counts.count); rows: \(preview.rows.count); inserted: \(a.inserted); repeated duplicates: \(b.duplicate)")
        print("Book count: \(summary.books); read books: \(summary.readBooks); positive days: \(summary.days); daily seconds: \(summary.seconds ?? -1); hourly seconds (not added): \(summary.hourlySeconds ?? -1); words: \(summary.words ?? -1); finished: \(summary.finished); notes: \(summary.notes)")
        let stats=try await store.statistics(account:"local-check"),shelves=try await store.shelves(account:"local-check"),integrity=try await store.integrity(account:"local-check")
        guard stats.seconds==summary.seconds,stats.days==summary.days,stats.books==summary.readBooks,integrity.healthy,stats.ranking.count<=30 else{throw ReedenError.database}
        let top=try await store.searchBooks(account:"local-check",sort:.time,limit:100)
        guard top.count==min(100,summary.books),!shelves.isEmpty else{throw ReedenError.database}
        for book in top.prefix(10) {guard try await store.profile(account:"local-check",id:book.id) != nil else{throw ReedenError.database}}
        var count=0
        while true {let page=try await store.works(account:"local-check",limit:500,offset:count);count+=page.count;if page.count<500{break}}
        guard count==summary.books,try await store.manualSeconds(account:"local-check")==nil else{throw ReedenError.database}
        let year=try await store.annualReview(account:"local-check",year:2026)
        guard year.months.count==12,year.months.compactMap(\.seconds).reduce(0,+)==(year.statistics.seconds ?? 0),year.manualSeconds==nil else{throw ReedenError.database}
        print("V5 source-work projection, annual month rollup and separate manual totals: PASS")
        if let author=try await store.statisticsOptions(account:"local-check",facet:.author,limit:1).first {
            let bookIDs=Set(preview.rows.filter{$0.table=="book" && $0.author==author.id}.map(\.id))
            let daily=preview.rows.filter{$0.table=="read_record" && $0.bookID.map{bookIDs.contains($0)}==true}.compactMap(\.seconds)
            let hourly=preview.rows.filter{$0.table=="read_record_hourly" && $0.bookID.map{bookIDs.contains($0)}==true}.compactMap(\.seconds)
            let f=try await store.statistics(account:"local-check",filter:.init(author:author.id))
            guard f.seconds==(daily.isEmpty ? nil:daily.reduce(0,+)),f.hourlySeconds==(hourly.isEmpty ? nil:hourly.reduce(0,+)),f.ranking.allSatisfy({bookIDs.contains($0.id)}) else{throw ReedenError.database}
        }
        let shelf=try await store.saveSmartShelf(account:"local-check",name:"Synthetic check rule",query:"",filter:.finished,sort:.time)
        let viaRule=try await store.smartShelfBooks(account:"local-check",id:shelf.id),viaQuery=try await store.searchBooks(account:"local-check",filter:.finished,sort:.time)
        guard viaRule==viaQuery else{throw ReedenError.database}
        print("V7 filtered daily/hourly totals and dynamic smart shelf: PASS")
        let characterRows=preview.rows.filter{$0.table=="book_character"}
        let relationRows=preview.rows.filter{$0.table=="book_character_relation"}
        let byBook=Dictionary(grouping:characterRows,by:{ $0.bookID ?? "" })
        let relationsByBook=Dictionary(grouping:relationRows,by:{ $0.bookID ?? "" })
        for bookID in Set(byBook.keys).union(relationsByBook.keys) {
            let expected=Set((byBook[bookID] ?? []).map(\.id))
            let graph=try await store.characterNetwork(account:"local-check",bookID:bookID)
            guard Set(graph.people.map(\.id))==expected else{throw ReedenError.database}
            var valid=Set<String>(),unresolved=0
            for row in relationsByBook[bookID] ?? [] {
                let raw=try JSONSerialization.jsonObject(with:Data(row.payload.utf8)) as? [String:Any]
                if let from=raw?["from_role_id"] as? String,let to=raw?["to_role_id"] as? String,expected.contains(from),expected.contains(to){valid.insert(row.id)}else{unresolved+=1}
            }
            guard Set(graph.edges.map(\.id))==valid,graph.unresolvedCount==unresolved else{throw ReedenError.database}
            for p in graph.people.prefix(2) {
                guard let n=try graph.neighborhood(focusID:p.id),n.neighbors.count<=6,n.neighbors.allSatisfy({$0.edges.allSatisfy({$0.fromID==p.id || $0.toID==p.id})}) else{throw ReedenError.database}
            }
        }
        let poster=AnnualPosterData(review:year)
        guard poster.sourceSeconds==year.statistics.seconds,poster.manualSeconds==nil,poster.monthSeconds.count==12,poster.monthSeconds.compactMap({$0}).reduce(0,+)==(year.statistics.seconds ?? 0) else{throw ReedenError.database}
        print("V8 identity-scoped character graph and aggregate poster model: PASS")
        let zone=TimeZone(identifier:"Asia/Tokyo")!
        let formatter=DateFormatter();formatter.calendar=Calendar(identifier:.gregorian);formatter.locale=Locale(identifier:"en_US_POSIX");formatter.timeZone=zone;formatter.dateFormat="yyyy-MM-dd HH:mm"
        let sourceDays=Dictionary(grouping:preview.rows.filter{$0.table=="read_record"},by:{$0.day ?? ""})
        for day in sourceDays.keys.sorted().suffix(7) {
            guard let now=formatter.date(from:day+" 12:00") else{throw ReedenError.invalidMetadata}
            let rows=sourceDays[day] ?? [],seconds=rows.compactMap(\.seconds),words=rows.compactMap(\.words)
            let digest=try await store.readingDigest(account:"local-check",now:now,zone:zone)
            let books=Set(rows.filter{($0.seconds ?? 0)>0}.compactMap(\.bookID))
            guard digest.day==day,digest.sourceSeconds==(seconds.isEmpty ? nil:seconds.reduce(0,+)),digest.sourceWords==(words.isEmpty ? nil:words.reduce(0,+)),digest.sourceBooks==books.count,digest.manualSeconds==nil,digest.isFresh(now:now,zone:zone) else{throw ReedenError.database}
        }
        print("V9 aggregate digest daily source comparison and separate manual coverage: PASS")
        // Private sample DB stays in memory. Synthetic recovery test covers on-disk snapshots.
        print("In-memory repeat import, period statistics, shelves, book profiles and integrity: PASS; no database or private payload exported")
    }
}
