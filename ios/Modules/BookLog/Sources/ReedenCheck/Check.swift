import Foundation
import BookLogCore
#if os(Linux)
import Glibc
#else
import Darwin
#endif
// The error contains only a hard-coded check name. Never emit names, raw identifiers or SQL.
private enum CheckFailure: String, Error {
    case firstImport, repeatedImport, totals, categoryProjection, workProjection, annualReview, annualPoster
}

@main struct Check {
    static func main() async {
        guard CommandLine.arguments.count==2 else {print("usage: booklog-reeden-check <authorized backup>");exit(2)}
        do {try await run()} catch let failure as CheckFailure {
            print("Import check failed: \(failure.rawValue)")
            exit(1)
        } catch {
            // Do not print file paths, raw decoder errors, or data contents.
            print("Import check failed; inspect sanitized error category in a development session.");exit(1)
        }
    }
    private static func validateShelves(_ shelves: [ShelfCategory], source: [SourceRow]) throws {
        // Categories are optional in .red. Compare every declared ID, including
        // zero-book categories, with an independent tally of source membership.
        var expected: [String: Int] = [:]
        for row in source where row.table == "category" {
            guard expected.updateValue(0, forKey: row.id) == nil else { throw CheckFailure.categoryProjection }
        }
        for row in source where row.table == "book" {
            guard let fields = try JSONSerialization.jsonObject(with: Data(row.payload.utf8)) as? [String: Any]
            else { throw CheckFailure.categoryProjection }
            let id = fields["category_id"] as? String ?? (fields["category_id"] as? NSNumber)?.stringValue
            if let id, let prior = expected[id] { expected[id] = prior + 1 }
        }
        for shelf in shelves {
            guard expected.removeValue(forKey: shelf.id) == shelf.count else { throw CheckFailure.categoryProjection }
        }
        guard expected.isEmpty else { throw CheckFailure.categoryProjection }
    }

    private static func validateYears(_ source: [SourceRow], store: ReedenStore) async throws {
        let timed = source.filter { $0.table == "read_record" || $0.table == "read_record_hourly" }
        let groups = Dictionary(grouping: timed) { Int(($0.day ?? "").prefix(4)) ?? 0 }
        var years = Set(groups.keys)
        // Keep exercising an empty rollup even for a new library with no dates.
        if years.isEmpty { years.insert(Calendar(identifier: .gregorian).component(.year, from: Date())) }
        for number in years.sorted() {
            let annual = try await store.annualReview(account: "local-check", year: number)
            let rows = groups[number] ?? []
            let daily = rows.filter { $0.table == "read_record" }
            let hourly = rows.filter { $0.table == "read_record_hourly" }.compactMap(\.seconds)
            let grouped = Dictionary(grouping: daily) { Int(($0.day ?? "").dropFirst(5).prefix(2)) ?? 0 }
            guard annual.year == number, annual.months.map(\.month) == Array(1...12),
                  annual.months.compactMap(\.seconds).reduce(0,+) == (annual.statistics.seconds ?? 0),
                  annual.statistics.seconds == (daily.isEmpty ? nil : daily.compactMap(\.seconds).reduce(0,+)),
                  annual.statistics.hourlySeconds == (hourly.isEmpty ? nil : hourly.reduce(0,+)),
                  annual.manualSeconds == nil, annual.manualDays == 0, annual.completedRounds == 0
            else { throw CheckFailure.annualReview }
            let poster = AnnualPosterData(review: annual)
            guard poster.year == number, poster.sourceSeconds == annual.statistics.seconds, poster.manualSeconds == nil,
                  poster.monthSeconds.count == 12,
                  poster.monthSeconds.compactMap({$0}).reduce(0,+) == (annual.statistics.seconds ?? 0)
            else { throw CheckFailure.annualPoster }
            for month in annual.months {
                let records = grouped[month.month] ?? []
                let words = records.compactMap(\.words)
                let days = Set(records.filter { ($0.seconds ?? 0) > 0 }.compactMap(\.day))
                guard month.seconds == (records.isEmpty ? nil : records.compactMap(\.seconds).reduce(0,+)),
                      month.words == (words.isEmpty ? nil : words.reduce(0,+)),
                      month.days == days.count, month.manualSeconds == nil,
                      poster.monthSeconds[month.month-1] == month.seconds
                else { throw CheckFailure.annualReview }
            }
        }
        print("Annual rollups verified: \(years.count)")
    }

    private static func run() async throws {
        let url=URL(fileURLWithPath:CommandLine.arguments[1]);
        let preview=try ReedenBackup.read(BoundedLocalFile.read(url,maxBytes:100*1024*1024));let store=try ReedenStore(path:":memory:")
        let a=try await store.apply(preview,account:"local-check");let summary=try await store.summary(account:"local-check")
        let b=try await store.apply(preview,account:"local-check");let summary2=try await store.summary(account:"local-check")
        guard a.inserted == preview.rows.count, a.duplicate == 0, a.updated == 0,
              a.conflicts == 0, a.stale == 0, a.previouslyResolved == 0 else { throw CheckFailure.firstImport }
        guard summary == summary2, b.duplicate == preview.rows.count, b.inserted == 0,
              b.updated == 0, b.conflicts == 0, b.stale == 0, b.previouslyResolved == 0
        else { throw CheckFailure.repeatedImport }
        print("Allowlisted tables: \(preview.counts.count); rows: \(preview.rows.count); inserted: \(a.inserted); repeated duplicates: \(b.duplicate)")
        print("Book count: \(summary.books); read books: \(summary.readBooks); positive days: \(summary.days); daily seconds: \(summary.seconds.map(String.init) ?? "unknown"); hourly seconds (not added): \(summary.hourlySeconds.map(String.init) ?? "unknown"); words: \(summary.words.map(String.init) ?? "unknown"); finished: \(summary.finished); notes: \(summary.notes)")
        let stats=try await store.statistics(account:"local-check"),shelves=try await store.shelves(account:"local-check"),integrity=try await store.integrity(account:"local-check")
        let books = Set(preview.rows.filter { $0.table == "book" }.map(\.id))
        let daily = preview.rows.filter { $0.table == "read_record" && ($0.seconds ?? 0) > 0 }
        guard summary.books == books.count,
              summary.notes == preview.rows.filter({ $0.table == "book_notes" }).count,
              summary.days == Set(daily.compactMap(\.day)).count,
              summary.readBooks == Set(daily.compactMap(\.bookID)).count,
              stats.seconds == summary.seconds, stats.days == summary.days, stats.books == summary.readBooks,
              stats.finished == summary.finished, stats.hourlySeconds == summary.hourlySeconds,
              stats.words == summary.words, integrity.healthy, integrity.conflictCount == 0,
              stats.ranking.count == min(30, summary.readBooks)
        else { throw CheckFailure.totals }
        try validateShelves(shelves, source: preview.rows)
        print("Category IDs and membership counts verified: \(shelves.count)")
        let top=try await store.searchBooks(account:"local-check",sort:.time,limit:100)
        guard top.count==min(100,summary.books) else{throw CheckFailure.workProjection}
        for book in top.prefix(10) {guard try await store.profile(account:"local-check",id:book.id) != nil else{throw ReedenError.database}}
        var remaining = books, count = 0
        while true {
            let page = try await store.works(account: "local-check", limit: 500, offset: count)
            for work in page {
                guard let id = work.sourceBookID, remaining.remove(id) != nil else { throw CheckFailure.workProjection }
            }
            count += page.count
            if page.count < 500 { break }
        }
        guard count == summary.books, remaining.isEmpty,
              try await store.manualSeconds(account:"local-check") == nil else { throw CheckFailure.workProjection }
        try await validateYears(preview.rows, store: store)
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
