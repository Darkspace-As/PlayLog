import Foundation
import BookLogSQLite

public struct ReedenImportResult: Sendable, Equatable {
    public var inserted=0, updated=0, duplicate=0, stale=0, conflicts=0, previouslyResolved=0
    public init() {}
}
public struct SourceBook: Identifiable, Sendable, Equatable {
    public let id:String,title:String,author:String?,progress:Int?,seconds:Int?
}
public struct SourceSummary: Sendable, Equatable {
    public let books:Int, readBooks:Int, days:Int, seconds:Int?, words:Int?, finished:Int, notes:Int, hourlySeconds:Int?
}
public struct DiagnosticEntry: Identifiable, Sendable {
    public let id:Int, date:String, code:String, inserted:Int, updated:Int, conflicts:Int
}
/// Independent, account-scoped staging store. Normalized work/edition projection is a later migration.
public actor ReedenStore {
    private let db:OpaquePointer
    private let importSession = UUID()
    let archivePath: String
    let exchangeIdentity: (UInt64, UInt64, Date?)?
    private let transient=unsafeBitCast(-1,to:sqlite3_destructor_type.self)
    public init(path: String, existingOnly: Bool = false) throws {
        let h = try DatabaseBoundary.open(path, as: .reeden, existingOnly: existingOnly)
        do {
            let version = try DatabaseBoundary.validate(h, as: .reeden)
            if existingOnly && version != 9 { throw ReedenError.database }
            guard sqlite3_exec(h,"PRAGMA journal_mode=WAL; PRAGMA foreign_keys=ON; PRAGMA busy_timeout=3000;",nil,nil,nil)==SQLITE_OK else {throw ReedenError.database}
            try Self.migrate(h, from: version)
        } catch {
            sqlite3_close(h)
            throw error
        }
        db = h
        archivePath = path
        exchangeIdentity = path == ":memory:" ? nil : try? BookBackgroundGrant.identity(of: URL(fileURLWithPath: path))
    }

    static func migrate(_ h: OpaquePointer, from v: Int) throws {
        if v==0 {
            let sql="""
            BEGIN IMMEDIATE;
            CREATE TABLE source_rows(account TEXT NOT NULL,kind TEXT NOT NULL,id TEXT NOT NULL,revision TEXT NOT NULL,payload TEXT NOT NULL,book_id TEXT,day TEXT,hour INTEGER,seconds INTEGER,words INTEGER,title TEXT,author TEXT,progress INTEGER,finish TEXT,PRIMARY KEY(account,kind,id));
            CREATE UNIQUE INDEX daily_identity ON source_rows(account,kind,book_id,day) WHERE kind='read_record';
            CREATE UNIQUE INDEX hourly_identity ON source_rows(account,kind,book_id,day,hour) WHERE kind='read_record_hourly';
            CREATE INDEX source_book ON source_rows(account,kind,book_id);
            CREATE TABLE conflicts(account TEXT NOT NULL,kind TEXT NOT NULL,id TEXT NOT NULL,revision TEXT NOT NULL,payload TEXT NOT NULL,PRIMARY KEY(account,kind,id,revision,payload));
            CREATE TABLE diagnostics(id INTEGER PRIMARY KEY,account TEXT NOT NULL,at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,code TEXT NOT NULL,inserted INTEGER NOT NULL,updated INTEGER NOT NULL,conflicts INTEGER NOT NULL);
            PRAGMA user_version=3;
            COMMIT;
            """
            guard sqlite3_exec(h,sql,nil,nil,nil)==SQLITE_OK else {throw ReedenError.database}
        }
        if v<4 {
            guard sqlite3_exec(h,"BEGIN IMMEDIATE; CREATE TABLE sync_receipts(account TEXT NOT NULL,resource TEXT NOT NULL,etag TEXT NOT NULL,PRIMARY KEY(account,resource)); CREATE INDEX source_day ON source_rows(account,kind,day); PRAGMA user_version=4; COMMIT;",nil,nil,nil)==SQLITE_OK else {throw ReedenError.database}
        }
        if v<5 {
            guard sqlite3_exec(h, "BEGIN IMMEDIATE;" + PersonalLibrarySchema.ddl + PersonalLibrarySchema.projectAll + "PRAGMA user_version=5; COMMIT;",nil,nil,nil)==SQLITE_OK else {throw ReedenError.database}
        }
        if v<6 {
            guard sqlite3_exec(h,"BEGIN IMMEDIATE;" + ConflictResolutionSchema.ddl + "PRAGMA user_version=6; COMMIT;",nil,nil,nil)==SQLITE_OK else {throw ReedenError.database}
        }
        if v<7 {
            guard sqlite3_exec(h,"BEGIN IMMEDIATE;" + SmartShelfSchema.ddl + "PRAGMA user_version=7; COMMIT;",nil,nil,nil)==SQLITE_OK else {throw ReedenError.database}
        }
        if v<8 {
            guard sqlite3_exec(h,"BEGIN IMMEDIATE;" + SourcePrivacySchema.ddl + "PRAGMA user_version=8; COMMIT;",nil,nil,nil)==SQLITE_OK else {throw ReedenError.database}
        }
        if v < 9 {
            let sql = "BEGIN IMMEDIATE;" + ReadingPositionSchema.ddl + "PRAGMA user_version=9; COMMIT;"
            guard sqlite3_exec(h, sql, nil, nil, nil) == SQLITE_OK else { throw ReedenError.database }
        }
    }
    deinit {sqlite3_close(db)}
    func statement<T>(_ sql:String,_ args:[String?],_ f:(OpaquePointer)throws->T)throws->T {
        var s:OpaquePointer?;guard sqlite3_prepare_v2(db,sql,-1,&s,nil)==SQLITE_OK,let s else{throw ReedenError.database};defer{sqlite3_finalize(s)}
        for (i,arg) in args.enumerated(){let rc:Int32;if let arg {rc=sqlite3_bind_text(s,Int32(i+1),arg,-1,transient)}else{rc=sqlite3_bind_null(s,Int32(i+1))};guard rc==SQLITE_OK else{throw ReedenError.database}}
        return try f(s)
    }
    func exec(_ sql:String,_ args:[String?]=[])throws{try statement(sql,args){guard sqlite3_step($0)==SQLITE_DONE else{throw ReedenError.database}}}
    func str(_ s:OpaquePointer,_ i:Int32)->String?{guard let p=sqlite3_column_text(s,i) else{return nil};return String(cString:p)}
    func int(_ s:OpaquePointer,_ i:Int32)->Int?{sqlite3_column_type(s,i)==SQLITE_NULL ? nil:Int(sqlite3_column_int64(s,i))}
    func current(_ a:String,_ r:SourceRow)throws->(String,String)? {try statement("SELECT revision,payload FROM source_rows WHERE account=? AND kind=? AND id=?",[a,r.table,r.id]){s in switch sqlite3_step(s){case SQLITE_DONE:return nil;case SQLITE_ROW:guard let rev=str(s,0),let data=str(s,1) else{throw ReedenError.database};return(rev,data);default:throw ReedenError.database}}}
    func logicalCollision(_ a:String,_ r:SourceRow)throws->Bool {
        guard r.table=="read_record" || r.table=="read_record_hourly" else{return false}
        return try statement("SELECT 1 FROM source_rows WHERE account=? AND kind=? AND book_id=? AND day=? AND hour IS ? AND id<>?",[a,r.table,r.bookID,r.day,r.hour.map(String.init),r.id]){s in switch sqlite3_step(s){case SQLITE_ROW:return true;case SQLITE_DONE:return false;default:throw ReedenError.database}}
    }
    private func additiveEnrichment(_ old:String,_ new:String)->Bool {
        guard let a=try? JSONSerialization.jsonObject(with:Data(old.utf8)) as? [String:Any],let b=try? JSONSerialization.jsonObject(with:Data(new.utf8)) as? [String:Any],a.count<b.count else{return false}
        let additions=Set(b.keys).subtracting(a.keys);guard additions.isSubset(of:["reviews","description","publish_time","last_read_locator","version","size","locator","anchor_json","sex","rating"]) else{return false};let common=b.filter{a.keys.contains($0.key)}
        return (try? JSONSerialization.data(withJSONObject:a,options:[.sortedKeys])) == (try? JSONSerialization.data(withJSONObject:common,options:[.sortedKeys]))
    }
    func upsertSource(account:String,row r:SourceRow)throws {
                try exec("INSERT INTO source_rows VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?) ON CONFLICT(account,kind,id) DO UPDATE SET revision=excluded.revision,payload=excluded.payload,book_id=excluded.book_id,day=excluded.day,hour=excluded.hour,seconds=excluded.seconds,words=excluded.words,title=excluded.title,author=excluded.author,progress=excluded.progress,finish=excluded.finish",[account,r.table,r.id,r.revision,r.payload,r.bookID,r.day,r.hour.map(String.init),r.seconds.map(String.init),r.words.map(String.init),r.title,r.author,r.progress.map(String.init),r.finish])
    }
    private enum Change { case insert, update, duplicate, stale, conflict, resolved }

    private func classify(_ row: SourceRow, account: String) throws -> Change {
        let old = try current(account, row)
        if let old, old.1 == row.payload { return .duplicate }
        if let old, ReedenBackup.compareRevision(old.0, row.revision) == .orderedDescending { return .stale }
        let collision = try logicalCollision(account, row)
        let changedIdentity = try old != nil && sourceIdentityChanged(account: account, row: row)
        let enrichment = old.map { $0.0 == row.revision && additiveEnrichment($0.1, row.payload) } ?? false
        let ambiguous = old.map { ReedenBackup.compareRevision($0.0, row.revision) != .orderedAscending } ?? false
        if collision || changedIdentity || (!enrichment && ambiguous) {
            if let old, try wasResolved(account: account, row: row, currentRevision: old.0, currentPayload: old.1) {
                return .resolved
            }
            return .conflict
        }
        return old == nil ? .insert : .update
    }

    // PRAGMA data_version detects external writers on this connection.
    // sqlite3_total_changes covers commits made through this actor itself.
    func importCheckpoint(account: String) throws -> ImportCheckpoint {
        try requireSourceAvailable(account: account)
        guard let version = try rows("PRAGMA data_version", [], { int($0,0) }).first ?? nil
        else { throw ReedenError.database }
        return ImportCheckpoint(account: account, session: importSession,
                                version: version, changes: sqlite3_total_changes(db))
    }

    public func prepareImport(_ preview: ReedenPreview, account: String) throws -> ReedenImportPlan {
        try exec("BEGIN")
        defer { try? exec("ROLLBACK") }
        let checkpoint = try importCheckpoint(account: account)
        let (counts, overlap) = try process(preview, account: account, writing: false, progress: nil)
        let existing = try hasSourceBooks(account: account)
        return ReedenImportPlan(preview: preview, checkpoint: checkpoint, result: counts,
                                separateLibrary: existing && !overlap)
    }

    public func commitImport(_ plan: ReedenImportPlan, account: String,
                             confirmSeparateLibrary: Bool = false) throws -> ReedenImportResult {
        guard !plan.separateLibrary || confirmSeparateLibrary else { throw ReedenError.stalePlan }
        return try applyChecked(plan.preview, account: account, receipt: nil,
                                expected: plan.checkpoint, expectedCounts: plan.result)
    }

    private func hasSourceBooks(account: String) throws -> Bool {
        try !rows("SELECT 1 FROM source_rows WHERE account=? AND kind='book' LIMIT 1", [account]) { _ in true }.isEmpty
    }

    private func process(_ preview: ReedenPreview, account: String, writing: Bool,
                         verifyEdition: Bool = false,
                         progress: (@Sendable (BackupSyncProgress) -> Void)?) throws -> (ReedenImportResult, Bool) {
        var result = ReedenImportResult()
        var overlap = false
        var editionConflicts = Set<String>()
        for (index, row) in preview.rows.enumerated() {
            if index.isMultiple(of: 256) { try Task.checkCancellation() }
            if index.isMultiple(of: 1024) { progress?(.applying(processed: index, total: preview.rows.count)) }
            let change = try classify(row, account: account)
            if row.table == "book", change != .insert {
                // Matching numeric IDs alone cannot authorize daily rows for a
                // different edition. Roll back the entire remote batch.
                if change != .duplicate, try sourceIdentityChanged(account: account, row: row) {
                    if verifyEdition { throw BackupSyncError.unrelatedLibrary }
                    editionConflicts.insert(row.id)
                }
                overlap = true
            }
            switch change {
            case .duplicate: result.duplicate += 1
            case .stale: result.stale += 1
            case .resolved: result.previouslyResolved += 1
            case .conflict:
                if writing {
                    try exec("INSERT OR IGNORE INTO conflicts VALUES(?,?,?,?,?)",
                             [account,row.table,row.id,row.revision,row.payload])
                }
                result.conflicts += 1
            case .insert, .update:
                if writing { try upsertSource(account: account, row: row) }
                if change == .insert { result.inserted += 1 } else { result.updated += 1 }
            }
        }
        // A local book-only conflict can still be reviewed. Its dependent
        // histories cannot safely be attached to the user's current edition.
        if !editionConflicts.isEmpty, preview.rows.contains(where: { row in
            row.table != "book" && row.bookID.map(editionConflicts.contains) == true
        }) { throw BackupSyncError.unrelatedLibrary }
        try Task.checkCancellation()
        return (result, overlap)
    }

    public func apply(_ preview:ReedenPreview,account:String,receipt:SyncReceipt?=nil)throws->ReedenImportResult {
        try applyChecked(preview, account: account, receipt: receipt, expected: nil)
    }

    func applyChecked(_ preview: ReedenPreview, account: String, receipt: SyncReceipt?,
                      expected: ImportCheckpoint?, expectedCounts: ReedenImportResult? = nil,
                      background: Bool = false, commitCheck: (@Sendable () throws -> Void)? = nil,
                      progress: (@Sendable (BackupSyncProgress) -> Void)? = nil) throws -> ReedenImportResult {
        guard !account.isEmpty,account.utf8.count<=512,!account.contains("\0") else{throw ReedenError.invalidMetadata}
        try Task.checkCancellation()
        try exec("BEGIN IMMEDIATE")
        do {
            try requireSourceAvailable(account: account)
            if let expected, try importCheckpoint(account: account) != expected { throw ReedenError.stalePlan }
            let requireOverlap = try receipt != nil && hasSourceBooks(account: account)
            let (result, overlap) = try process(preview, account: account, writing: true, verifyEdition: requireOverlap, progress: progress)
            guard !requireOverlap || overlap else { throw BackupSyncError.unrelatedLibrary }
            if let expectedCounts, expectedCounts != result { throw ReedenError.stalePlan }
            progress?(.applying(processed: preview.rows.count, total: preview.rows.count))
            try Task.checkCancellation()
            if result.inserted>0 || result.updated>0 {try exec(PersonalLibrarySchema.projectWorks,[account]);try exec(PersonalLibrarySchema.projectEditions,[account])}
            // A local import or a conflicting one-time source can change which
            // rows the same remote object would reconcile on the next pass.
            if receipt == nil || receipt?.etag.isEmpty == true {
                if result.inserted > 0 || result.updated > 0 || result.conflicts > 0 {
                    try forgetSyncReceipts(account: account)
                }
            }
            if let receipt {
                try clearDeniedConnection(receipt.clearPause, account: account)
                // Remove legacy receipt rows containing an endpoint after the
                // first successful device refresh. They are never exported.
                try exec("DELETE FROM sync_receipts WHERE account=? AND resource LIKE 'https://%'", [account])
            }
            if let receipt, result.conflicts==0,!receipt.etag.isEmpty {
                try exec("INSERT INTO sync_receipts VALUES(?,?,?) ON CONFLICT(account,resource) DO UPDATE SET etag=excluded.etag",[account,receipt.resource,receipt.etag])
            } else if let receipt {try exec("DELETE FROM sync_receipts WHERE account=? AND resource=?",[account,receipt.resource])}
            try exec("INSERT INTO diagnostics(account,code,inserted,updated,conflicts) VALUES(?,?,?,?,?)",[account,receipt == nil ? "IMPORT_OK":background ? "SYNC_BACKGROUND_OK":"SYNC_OK",String(result.inserted),String(result.updated),String(result.conflicts)])
            try exec("DELETE FROM diagnostics WHERE account=? AND id NOT IN (SELECT id FROM diagnostics WHERE account=? ORDER BY id DESC LIMIT 100)",[account,account])
            try commitCheck?()
            try Task.checkCancellation()
            try exec("COMMIT")
            return result
        } catch {try? exec("ROLLBACK");throw error}
    }
    private static let diagnosticFailures: Set<String> = ["SYNC_BACKGROUND_NOT_MODIFIED","SYNC_BACKGROUND_LIMIT","IMPORT_READ_FAILED","IMPORT_PARSE_FAILED","IMPORT_WRITE_FAILED","IMPORT_ARCHIVE_INVALID","IMPORT_ARCHIVE_UNSUPPORTED","IMPORT_LIMIT","IMPORT_SCHEMA_UNSUPPORTED","IMPORT_IDENTITY_CONFLICT","IMPORT_PRIVACY_UNSUPPORTED","SYNC_FAILED","SYNC_STALE_PLAN","SYNC_LIBRARY_MISMATCH","SYNC_OFFLINE","SYNC_INTERRUPTED","SYNC_NOT_MODIFIED","SYNC_AUTH_REQUIRED","SYNC_RESOURCE_MISSING","SYNC_RATE_LIMIT","SYNC_SERVER_ERROR","SYNC_REDIRECT_DENIED","SYNC_DOWNLOAD_LIMIT","SYNC_FORMAT_INVALID","SYNC_PRIVACY_UNSUPPORTED","SYNC_SOURCE_HELD","SYNC_DIRECTORY_FAILED","SYNC_CONFIG_INVALID","SYNC_CANCELLED","BACKUP_FAILED"]
    private static let diagnosticCodes = diagnosticFailures.union(["IMPORT_OK", "SYNC_OK", "SYNC_BACKGROUND_OK", "CONFLICT_RESOLVED", "EXCHANGE_SENT", "EXCHANGE_APPLIED", "EXCHANGE_RESET", "CLOUD_RESERVED", "CLOUD_VERIFIED"])
    public func recordFailure(account:String,code:String)throws {
        guard Self.diagnosticFailures.contains(code) else{return}
        if code == "IMPORT_PRIVACY_UNSUPPORTED" || code == "SYNC_PRIVACY_UNSUPPORTED" {try holdSource(account:account)}
        try exec("INSERT INTO diagnostics(account,code,inserted,updated,conflicts) VALUES(?,?,0,0,0)",[account,code]);try exec("DELETE FROM diagnostics WHERE account=? AND id NOT IN (SELECT id FROM diagnostics WHERE account=? ORDER BY id DESC LIMIT 100)",[account,account])
    }
    public func summary(account:String)throws->SourceSummary {
        func count(_ sql:String,_ args:[String?])throws->Int? {try statement(sql,args){s in guard sqlite3_step(s)==SQLITE_ROW else{throw ReedenError.database};return int(s,0)}}
        let books=try count("SELECT COUNT(*) FROM source_rows WHERE account=? AND kind='book'",[account]) ?? 0
        let done=try count("SELECT COUNT(*) FROM source_rows WHERE account=? AND kind='book' AND finish IS NOT NULL AND finish<>''",[account]) ?? 0
        let notes=try count("SELECT COUNT(*) FROM source_rows WHERE account=? AND kind='book_notes'",[account]) ?? 0
        let hourly=try count("SELECT SUM(seconds) FROM source_rows WHERE account=? AND kind='read_record_hourly'",[account])
        return try statement("SELECT COUNT(DISTINCT CASE WHEN seconds>0 THEN book_id END),COUNT(DISTINCT CASE WHEN seconds>0 THEN day END),SUM(seconds),SUM(words) FROM source_rows WHERE account=? AND kind='read_record'",[account]){s in guard sqlite3_step(s)==SQLITE_ROW else{throw ReedenError.database};return SourceSummary(books:books,readBooks:int(s,0) ?? 0,days:int(s,1) ?? 0,seconds:int(s,2),words:int(s,3),finished:done,notes:notes,hourlySeconds:hourly)}
    }
    public func books(account:String)throws->[SourceBook] {
        try requireSourceAvailable(account: account)
        return try statement("SELECT b.id,b.title,b.author,b.progress,d.total FROM source_rows b LEFT JOIN (SELECT book_id,SUM(seconds) total FROM source_rows WHERE account=? AND kind='read_record' GROUP BY book_id) d ON d.book_id=b.id WHERE b.account=? AND b.kind='book' ORDER BY b.title COLLATE NOCASE,b.id",[account,account]){s in var out:[SourceBook]=[];while true{switch sqlite3_step(s){case SQLITE_DONE:return out;case SQLITE_ROW:guard let id=str(s,0),let title=str(s,1) else{throw ReedenError.database};out.append(SourceBook(id:id,title:title,author:str(s,2),progress:int(s,3),seconds:int(s,4)));default:throw ReedenError.database}}}
    }
    // A restored archive may contain arbitrary legacy text. Keep it out of
    // exported diagnostics even when the SQLite file itself is well formed.
    private static func validDiagnosticDate(_ value: String?) -> String {
        guard let value, value.utf8.count == 19, ReedenBackup.dateValid(value,day:false) else { return "–" }
        return value
    }
    public func diagnostics(account:String)throws->[DiagnosticEntry] {
        try statement("SELECT id,at,code,inserted,updated,conflicts FROM diagnostics WHERE account=? ORDER BY id DESC LIMIT 100",[account]){s in var out:[DiagnosticEntry]=[];while true{switch sqlite3_step(s){case SQLITE_DONE:return out;case SQLITE_ROW:out.append(DiagnosticEntry(id:int(s,0) ?? 0,date:Self.validDiagnosticDate(str(s,1)),code:str(s,2).flatMap { Self.diagnosticCodes.contains($0) ? $0 : nil } ?? "UNKNOWN",inserted:int(s,3) ?? 0,updated:int(s,4) ?? 0,conflicts:int(s,5) ?? 0));default:throw ReedenError.database}}}
    }
}

public struct DayTotal: Identifiable, Sendable {
    public var id:String {day}; public let day:String,seconds:Int,words:Int?
}
public struct SourceNote: Identifiable, Sendable {
    public let id:String,bookID:String,kind:String,text:String?,comment:String?,section:String?,date:String?
}
extension ReedenStore {
    public func days(account:String,bookID:String?=nil)throws->[DayTotal] {
        try requireSourceAvailable(account: account)
        let sql="SELECT day,SUM(seconds),SUM(words) FROM source_rows WHERE account=? AND kind='read_record'"+(bookID==nil ? "":" AND book_id=?")+" GROUP BY day ORDER BY day DESC"
        return try statement(sql,bookID==nil ? [account]:[account,bookID]){s in var out:[DayTotal]=[];while true{switch sqlite3_step(s){case SQLITE_DONE:return out;case SQLITE_ROW:guard let day=str(s,0),let seconds=int(s,1) else{throw ReedenError.database};out.append(DayTotal(day:day,seconds:seconds,words:int(s,2)));default:throw ReedenError.database}}}
    }
    public func notes(account:String,bookID:String?=nil,query:String="",limit:Int=200,offset:Int=0)throws->[SourceNote] {
        try requireSourceAvailable(account: account)
        guard (1...500).contains(limit),offset>=0,query.utf8.count<=2048 else{throw ReedenError.invalidMetadata}
        var sql="SELECT id,book_id,payload FROM source_rows WHERE account=? AND kind='book_notes'"+(bookID==nil ? "":" AND book_id=?")
        var args:[String?]=bookID==nil ? [account]:[account,bookID]
        if !query.isEmpty {sql += " AND (instr(lower(COALESCE(json_extract(payload,'$.description'),'')),lower(?))>0 OR instr(lower(COALESCE(json_extract(payload,'$.comment'),'')),lower(?))>0 OR instr(lower(COALESCE(json_extract(payload,'$.section_name'),'')),lower(?))>0)";args += [query,query,query]}
        sql += " ORDER BY revision DESC,id LIMIT ? OFFSET ?";args += [String(limit),String(offset)]
        return try statement(sql,args){s in var out:[SourceNote]=[];while true{switch sqlite3_step(s){case SQLITE_DONE:return out;case SQLITE_ROW:guard let id=str(s,0),let book=str(s,1),let raw=str(s,2),let p=try JSONSerialization.jsonObject(with:Data(raw.utf8)) as? [String:Any] else{throw ReedenError.database};out.append(SourceNote(id:id,bookID:book,kind:p["type"] as? String ?? "unknown",text:p["description"] as? String,comment:p["comment"] as? String,section:p["section_name"] as? String,date:p["create_at"] as? String));default:throw ReedenError.database}}}
    }
}

public struct SyncReceipt: Sendable {
    public let resource:String,etag:String
    // Created by the synchronizer after a successful validated response.
    let clearPause: String?
    init(resource:String,etag:String,clearPause:String?=nil){self.resource=resource;self.etag=etag;self.clearPause=clearPause}
}
public enum ShelfFilter:String,CaseIterable,Sendable {case all, reading, finished, unread, notes}
public enum ShelfSort:String,CaseIterable,Sendable {case title, time, recent}
public struct ShelfCategory:Identifiable,Sendable {public let id:String,name:String,count:Int}
public struct ReadingRank:Identifiable,Sendable {public let id:String,title:String,author:String?,seconds:Int,words:Int?}
public struct HourTotal:Identifiable,Sendable {public var id:Int{hour};public let hour:Int,seconds:Int}
public struct PeriodStatistics:Sendable {public let seconds:Int?,words:Int?,days:Int,books:Int,finished:Int,maximumDay:Int?,hourlySeconds:Int?,hours:[HourTotal],ranking:[ReadingRank],daily:[DayTotal]}
public struct BookProfile:Sendable {public let format:String?,isbn:String?,publisher:String?,chapters:Int?,chapterIndex:Int?,wordCount:Int?,lastRead:String?,finished:String?,review:String?,description:String?,category:String?,tags:[String]}
public struct NovelCharacter:Identifiable,Sendable {public let id:String,name:String,aliases:String?,comment:String?}
public struct NovelRelation:Identifiable,Sendable {public let id:String,from:String,to:String,kind:String?,comment:String?}
public struct NovelOutline:Identifiable,Sendable {public let id:String,title:String,offset:Int?}
public struct IntegrityReport:Sendable {public let healthy:Bool,orphanCount:Int,conflictCount:Int}
extension ReedenStore {
    func receipt(account:String,resource:String)throws->String? {try statement("SELECT etag FROM sync_receipts WHERE account=? AND resource=?",[account,resource]){s in switch sqlite3_step(s){case SQLITE_ROW:return str(s,0);case SQLITE_DONE:return nil;default:throw ReedenError.database}}}
    func rows<T>(_ sql:String,_ args:[String?],_ decode:(OpaquePointer)throws->T)throws->[T] {try statement(sql,args){s in var result:[T]=[];while true{switch sqlite3_step(s){case SQLITE_DONE:return result;case SQLITE_ROW:result.append(try decode(s));default:throw ReedenError.database}}}}
    private func json(_ value:String?)throws->[String:Any] {guard let value,let p=try JSONSerialization.jsonObject(with:Data(value.utf8)) as? [String:Any] else {throw ReedenError.database};return p}
    public func shelves(account:String)throws->[ShelfCategory] {
        try requireSourceAvailable(account: account)
        return try rows("SELECT c.id,json_extract(c.payload,'$.name'),COUNT(b.id) FROM source_rows c LEFT JOIN source_rows b ON b.account=c.account AND b.kind='book' AND json_extract(b.payload,'$.category_id')=c.id WHERE c.account=? AND c.kind='category' GROUP BY c.id ORDER BY json_extract(c.payload,'$.name'),c.id",[account]){s in ShelfCategory(id:str(s,0) ?? "",name:str(s,1) ?? "未命名",count:int(s,2) ?? 0)}
    }
    public func searchBooks(account:String,query:String="",filter:ShelfFilter = .all,sort:ShelfSort = .title,category:String?=nil,limit:Int=100,offset:Int=0)throws->[SourceBook] {
        try requireSourceAvailable(account: account)
        guard (1...500).contains(limit),offset>=0,query.utf8.count<=2048 else{throw ReedenError.invalidMetadata}
        var sql="SELECT b.id,b.title,b.author,b.progress,d.total FROM source_rows b LEFT JOIN (SELECT book_id,SUM(seconds) total,MAX(day) recent FROM source_rows WHERE account=? AND kind='read_record' GROUP BY book_id) d ON d.book_id=b.id WHERE b.account=? AND b.kind='book'";var args:[String?]=[account,account]
        if !query.isEmpty {sql += " AND (instr(lower(b.title),lower(?))>0 OR instr(lower(COALESCE(b.author,'')),lower(?))>0 OR instr(COALESCE(json_extract(b.payload,'$.isbn'),''),?)>0 OR EXISTS(SELECT 1 FROM source_rows r JOIN source_rows t ON t.account=r.account AND t.kind='book_tag' AND t.id=json_extract(r.payload,'$.tag_id') WHERE r.account=b.account AND r.kind='book_tag_relation' AND r.book_id=b.id AND instr(lower(json_extract(t.payload,'$.name')),lower(?))>0))";args += [query,query,query,query]}
        if let category {sql += " AND json_extract(b.payload,'$.category_id')=?";args.append(category)}
        switch filter {case .all:break;case .reading:sql += " AND (b.finish IS NULL OR b.finish='') AND (COALESCE(b.progress,0)>0 OR COALESCE(d.total,0)>0)";case .finished:sql += " AND b.finish IS NOT NULL AND b.finish<>''";case .unread:sql += " AND b.progress=0 AND COALESCE(d.total,0)=0 AND (b.finish IS NULL OR b.finish='')";case .notes:sql += " AND EXISTS(SELECT 1 FROM source_rows n WHERE n.account=b.account AND n.kind='book_notes' AND n.book_id=b.id)"}
        switch sort {case .title:sql += " ORDER BY b.title COLLATE NOCASE,b.id";case .time:sql += " ORDER BY d.total DESC,b.id";case .recent:sql += " ORDER BY d.recent DESC,b.id"};sql += " LIMIT ? OFFSET ?";args += [String(limit),String(offset)]
        return try rows(sql,args){s in guard let id=str(s,0),let title=str(s,1) else{throw ReedenError.database};return SourceBook(id:id,title:title,author:str(s,2),progress:int(s,3),seconds:int(s,4))}
    }
    public func statistics(account:String,from:String?=nil,to:String?=nil,limit:Int=30,filter:ReadingStatisticsFilter = .all)throws->PeriodStatistics {
        try requireSourceAvailable(account: account)
        guard (1...100).contains(limit),from.map({ReedenBackup.dateValid($0,day:true)}) ?? true,to.map({ReedenBackup.dateValid($0,day:true)}) ?? true,from==nil || to==nil || from!<=to! else{throw ReedenError.invalidMetadata}
        var predicate="account=? AND kind=?";var bounds:[String?]=[]
        if let from{predicate += " AND day>=?";bounds.append(from)};if let to{predicate += " AND day<=?";bounds.append(to)}
        let bookFilter=try filter.condition(bookAlias:"fb")
        if filter != .all {predicate += " AND EXISTS(SELECT 1 FROM source_rows fb WHERE fb.account=source_rows.account AND fb.kind='book' AND fb.id=source_rows.book_id"+bookFilter.0+")";bounds += bookFilter.1}
        let args:[String?]=[account,"read_record"]+bounds
        let daily=try rows("SELECT day,SUM(seconds),SUM(words) FROM source_rows WHERE \(predicate) GROUP BY day ORDER BY day DESC",args){s in DayTotal(day:str(s,0) ?? "",seconds:int(s,1) ?? 0,words:int(s,2))}
        let totals=try statement("SELECT SUM(seconds),SUM(words),COUNT(DISTINCT CASE WHEN seconds>0 THEN book_id END) FROM source_rows WHERE \(predicate)",args){s in guard sqlite3_step(s)==SQLITE_ROW else{throw ReedenError.database};return(int(s,0),int(s,1),int(s,2) ?? 0)}
        let hours=try rows("SELECT hour,SUM(seconds) FROM source_rows WHERE \(predicate) GROUP BY hour ORDER BY hour",[account,"read_record_hourly"]+bounds){s in HourTotal(hour:int(s,0) ?? 0,seconds:int(s,1) ?? 0)}
        var finishSQL="SELECT COUNT(*) FROM source_rows fb WHERE account=? AND kind='book' AND finish IS NOT NULL AND finish<>''"+bookFilter.0;var fa:[String?]=[account]+bookFilter.1
        if let from{finishSQL += " AND substr(finish,1,10)>=?";fa.append(from)};if let to{finishSQL += " AND substr(finish,1,10)<=?";fa.append(to)}
        let finished=try statement(finishSQL,fa){s in guard sqlite3_step(s)==SQLITE_ROW else{throw ReedenError.database};return int(s,0) ?? 0}
        let rank=try rows("SELECT b.id,b.title,b.author,d.total,d.words FROM (SELECT book_id,SUM(seconds) total,SUM(words) words FROM source_rows WHERE \(predicate) GROUP BY book_id HAVING SUM(seconds)>0) d JOIN source_rows b ON b.account=? AND b.kind='book' AND b.id=d.book_id ORDER BY d.total DESC,b.id LIMIT ?",args+[account,String(limit)]){s in ReadingRank(id:str(s,0) ?? "",title:str(s,1) ?? "",author:str(s,2),seconds:int(s,3) ?? 0,words:int(s,4))}
        return PeriodStatistics(seconds:totals.0,words:totals.1,days:daily.filter{$0.seconds>0}.count,books:totals.2,finished:finished,maximumDay:daily.map(\.seconds).max(),hourlySeconds:hours.isEmpty ? nil:hours.reduce(0){$0+$1.seconds},hours:hours,ranking:rank,daily:daily)
    }
    public func profile(account:String,id:String)throws->BookProfile? {
        try requireSourceAvailable(account: account)
        let p=try statement("SELECT payload FROM source_rows WHERE account=? AND kind='book' AND id=?",[account,id]){s -> [String:Any]? in switch sqlite3_step(s){case SQLITE_ROW:return try json(str(s,0));case SQLITE_DONE:return nil;default:throw ReedenError.database}}
        guard let p else{return nil};let tags=try rows("SELECT json_extract(t.payload,'$.name') FROM source_rows r JOIN source_rows t ON t.account=r.account AND t.kind='book_tag' AND t.id=json_extract(r.payload,'$.tag_id') WHERE r.account=? AND r.kind='book_tag_relation' AND r.book_id=? ORDER BY 1",[account,id]){str($0,0) ?? ""}
        let category=try statement("SELECT json_extract(payload,'$.name') FROM source_rows WHERE account=? AND kind='category' AND id=?",[account,p["category_id"] as? String]){s in switch sqlite3_step(s){case SQLITE_ROW:return str(s,0);case SQLITE_DONE:return nil;default:throw ReedenError.database}}
        return BookProfile(format:p["type"] as? String,isbn:p["isbn"] as? String,publisher:p["publisher"] as? String,chapters:(p["section_num"] as? Int).flatMap{$0>=0 ? $0:nil},chapterIndex:(p["last_read_section_index"] as? Int).flatMap{$0>=0 ? $0:nil},wordCount:(p["word_count"] as? Int).flatMap{$0>=0 ? $0:nil},lastRead:p["last_read_time"] as? String,finished:p["read_finish_time"] as? String,review:p["reviews"] as? String,description:p["description"] as? String,category:category,tags:tags)
    }
    public func characters(account:String,bookID:String)throws->[NovelCharacter] {
        try requireSourceAvailable(account: account)
        return try rows("SELECT id,payload FROM source_rows WHERE account=? AND kind='book_character' AND book_id=? ORDER BY json_extract(payload,'$.sort_order'),id",[account,bookID]){s in let p=try json(str(s,1));return NovelCharacter(id:str(s,0) ?? "",name:p["name"] as? String ?? "未命名",aliases:p["aliases"] as? String,comment:p["comment"] as? String)}}
    public func relations(account:String,bookID:String)throws->[NovelRelation] {
        try requireSourceAvailable(account: account)
        return try rows("SELECT r.id,json_extract(a.payload,'$.name'),json_extract(b.payload,'$.name'),json_extract(r.payload,'$.relation_type'),json_extract(r.payload,'$.comment') FROM source_rows r JOIN source_rows a ON a.account=r.account AND a.kind='book_character' AND a.book_id=r.book_id AND a.id=json_extract(r.payload,'$.from_role_id') JOIN source_rows b ON b.account=r.account AND b.kind='book_character' AND b.book_id=r.book_id AND b.id=json_extract(r.payload,'$.to_role_id') WHERE r.account=? AND r.kind='book_character_relation' AND r.book_id=? ORDER BY r.id",[account,bookID]){s in NovelRelation(id:str(s,0) ?? "",from:str(s,1) ?? "",to:str(s,2) ?? "",kind:str(s,3),comment:str(s,4))}}
    public func outline(account:String,bookID:String)throws->[NovelOutline] {
        try requireSourceAvailable(account: account)
        return try rows("SELECT id,json_extract(payload,'$.title'),json_extract(payload,'$.char_offset') FROM source_rows WHERE account=? AND kind='custom_outline' AND book_id=? AND json_type(payload,'$.title')='text' ORDER BY json_extract(payload,'$.char_offset'),id",[account,bookID]){s in NovelOutline(id:str(s,0) ?? "",title:str(s,1) ?? "",offset:int(s,2))}}
    public func integrity(account:String)throws->IntegrityReport {
        let check=try rows("PRAGMA quick_check",[]){str($0,0) ?? ""};let foreign=try rows("PRAGMA foreign_key_check",[]){str($0,0) ?? ""}
        let orphans=try statement("SELECT COUNT(*) FROM source_rows r WHERE account=? AND book_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM source_rows b WHERE b.account=r.account AND b.kind='book' AND b.id=r.book_id)",[account]){s in guard sqlite3_step(s)==SQLITE_ROW else{throw ReedenError.database};return int(s,0) ?? 0}
        let conflicts=try statement("SELECT COUNT(*) FROM conflicts WHERE account=?",[account]){s in guard sqlite3_step(s)==SQLITE_ROW else{throw ReedenError.database};return int(s,0) ?? 0}
        return IntegrityReport(healthy:check==["ok"] && foreign.isEmpty && orphans==0,orphanCount:orphans,conflictCount:conflicts)
    }
    /// Snapshot all BookLog accounts using SQLite's online backup. Never copy a live WAL database.
    public func exportSnapshot(directory:URL)throws->URL {
        let folder=try BoundedLocalFile.privateFolder(in:directory);let url=folder.appendingPathComponent("BookLog.sqlite")
        do {var dest:OpaquePointer?;guard sqlite3_open_v2(url.path,&dest,SQLITE_OPEN_READWRITE|SQLITE_OPEN_CREATE|SQLITE_OPEN_FULLMUTEX,nil)==SQLITE_OK,let dest else{if let dest{sqlite3_close(dest)};throw ReedenError.database};defer{sqlite3_close(dest)}
            try BoundedLocalFile.protect(url)
            guard let backup=sqlite3_backup_init(dest,"main",db,"main") else{throw ReedenError.database};let step=sqlite3_backup_step(backup,-1),finish=sqlite3_backup_finish(backup);guard step==SQLITE_DONE,finish==SQLITE_OK else{throw ReedenError.database};guard sqlite3_exec(dest,"PRAGMA journal_mode=DELETE; PRAGMA secure_delete=ON; DELETE FROM sync_receipts; VACUUM;",nil,nil,nil)==SQLITE_OK else{throw ReedenError.database};try Task.checkCancellation();return url
        }catch{try? FileManager.default.removeItem(at:folder);throw error}
    }
}

extension ReedenStore {
    /// Validate a user-selected V4–V9 SQLite snapshot without opening it as a writable store,
    /// and copy it into a new isolated directory. Never swaps or overwrites the active archive.
    public func stageRecovery(from input:URL,directory:URL)throws->URL {
        try Self.stageSnapshot(from: input, directory: directory)
    }

    /// Host backup inspection needs no live BookLog connection. The caller
    /// owns the returned temporary folder and must remove it after review.
    public static func stageSnapshot(from input: URL, directory: URL) throws -> URL {
        func str(_ statement: OpaquePointer, _ index: Int32) -> String? {
            guard let bytes = sqlite3_column_text(statement, index) else { return nil }
            return String(cString: bytes)
        }
        guard input.isFileURL else { throw ReedenError.invalidArchive }
        let properties=try input.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey,.isSymbolicLinkKey]);guard properties.isRegularFile==true,properties.isSymbolicLink != true,let size=properties.fileSize,size>0,size<=512*1024*1024 else{throw ReedenError.invalidArchive}
        // SQLite will not load WAL sidecars from the user's directory: first copy only the explicitly selected standalone file.
        let folder=try BoundedLocalFile.privateFolder(in:directory);let staged=folder.appendingPathComponent("BookLog.sqlite")
        do {
            try FileManager.default.copyItem(at:input,to:staged)
            guard (try? FileManager.default.destinationOfSymbolicLink(atPath: staged.path)) == nil,
                  try staged.resourceValues(forKeys: [.fileSizeKey]).fileSize == size
            else { throw ReedenError.invalidArchive }
            try BoundedLocalFile.protect(staged)
            try Task.checkCancellation()
            var source:OpaquePointer?;guard sqlite3_open_v2(staged.path,&source,SQLITE_OPEN_READONLY|SQLITE_OPEN_FULLMUTEX,nil)==SQLITE_OK,let source else{if let source{sqlite3_close(source)};throw ReedenError.invalidArchive};defer{sqlite3_close(source)}
            guard sqlite3_exec(source,"PRAGMA trusted_schema=OFF; PRAGMA query_only=ON;",nil,nil,nil)==SQLITE_OK else{throw ReedenError.invalidArchive}
            func read(_ handle:OpaquePointer,_ sql:String)throws->[[String?]]{var s:OpaquePointer?;guard sqlite3_prepare_v2(handle,sql,-1,&s,nil)==SQLITE_OK,let s else{throw ReedenError.invalidArchive};defer{sqlite3_finalize(s)};var result:[[String?]]=[];while true{switch sqlite3_step(s){case SQLITE_DONE:return result;case SQLITE_ROW:result.append((0..<sqlite3_column_count(s)).map{str(s,$0)});default:throw ReedenError.invalidArchive}}}
            let version: Int
            do { version = try DatabaseBoundary.validate(source, as: .reeden) }
            catch { throw ReedenError.unsupportedVersion }
            guard version >= 4, try read(source,"PRAGMA quick_check")==[["ok"]],try read(source,"PRAGMA foreign_key_check").isEmpty else{throw ReedenError.unsupportedVersion}
            guard try read(source,"SELECT COUNT(*) FROM source_rows WHERE NOT json_valid(payload)")==[["0"]],try read(source,"SELECT COUNT(*) FROM source_rows r WHERE book_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM source_rows b WHERE b.account=r.account AND b.kind='book' AND b.id=r.book_id)")==[["0"]] else{throw ReedenError.invalidMetadata}
            // V4 only accepts public, nondeleted rows. Reject an externally altered snapshot.
            guard try read(source,"SELECT COUNT(*) FROM source_rows WHERE (kind='book' AND (COALESCE(json_extract(payload,'$.is_private'),0)<>0 OR COALESCE(json_extract(payload,'$.is_deleted'),0)<>0)) OR (kind='book_tag' AND COALESCE(json_extract(payload,'$.private'),0)<>0)")==[["0"]],try read(source,"SELECT COUNT(*) FROM sync_receipts")==[["0"]] else{throw ReedenError.unsupportedPrivacyState}
            if version >= 5 {
                // Enforce one-to-one source identities; do not let a modified snapshot relink personal histories.
                guard try read(source,"SELECT COUNT(*) FROM source_rows b WHERE b.kind='book' AND (NOT EXISTS(SELECT 1 FROM works_v5 w WHERE w.account=b.account AND w.id='source:'||b.id AND w.source_book_id=b.id) OR NOT EXISTS(SELECT 1 FROM editions_v5 e WHERE e.account=b.account AND e.id='source:'||b.id AND e.work_id='source:'||b.id AND e.source_book_id=b.id))")==[["0"]],try read(source,"SELECT COUNT(*) FROM works_v5 w WHERE w.source_book_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM source_rows b WHERE b.account=w.account AND b.kind='book' AND b.id=w.source_book_id)")==[["0"]],try read(source,"SELECT COUNT(*) FROM editions_v5 e WHERE e.source_book_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM source_rows b WHERE b.account=e.account AND b.kind='book' AND b.id=e.source_book_id)")==[["0"]] else{throw ReedenError.invalidMetadata}
                guard try read(source,"SELECT COUNT(*) FROM manual_entries_v5 e JOIN runs_v5 r ON r.account=e.account AND r.id=e.run_id WHERE e.day<r.started OR (r.ended IS NOT NULL AND e.day>r.ended)")==[["0"]] else{throw ReedenError.invalidMetadata}
                // A valid SQLite file can still contain contradictory reading rounds.
                // Never activate a history the normal editor would refuse to create.
                guard try read(source, """
                    SELECT COUNT(*) FROM runs_v5 r
                    LEFT JOIN runs_v5 earlier ON earlier.account=r.account
                      AND earlier.edition_id=r.edition_id AND earlier.number=r.number-1
                    WHERE typeof(r.number)<>'integer' OR (r.number>1 AND
                        (earlier.ended IS NULL OR r.started<earlier.ended))
                    """) == [["0"]],
                    try read(source, """
                    SELECT COUNT(*) FROM (
                        SELECT 1 FROM manual_entries_v5 GROUP BY account,day,zone
                        HAVING SUM(seconds)>86400
                    )
                    """) == [["0"]]
                else { throw ReedenError.invalidMetadata }
                for row in try read(source, "SELECT started FROM runs_v5 UNION SELECT ended FROM runs_v5 WHERE ended IS NOT NULL") {
                    try Task.checkCancellation()
                    guard let date = row[0], ReedenBackup.dateValid(date,day:true) else { throw ReedenError.invalidMetadata }
                }
                var coverStmt:OpaquePointer?;guard sqlite3_prepare_v2(source,"SELECT jpeg FROM covers_v5",-1,&coverStmt,nil)==SQLITE_OK,let coverStmt else{throw ReedenError.invalidArchive};defer{sqlite3_finalize(coverStmt)}
                while true {let rc=sqlite3_step(coverStmt);if rc==SQLITE_DONE{break};guard rc==SQLITE_ROW,let raw=str(coverStmt,0),let data=Data(base64Encoded:raw),PersonalCover.valid(data) else{throw ReedenError.invalidMetadata}}
                let dates=try read(source,"SELECT DISTINCT day,zone FROM manual_entries_v5")
                guard dates.allSatisfy({row in guard let day=row[0],let zone=row[1] else{return false};return ReedenBackup.dateValid(day,day:true) && TimeZone(identifier:zone) != nil}) else{throw ReedenError.invalidMetadata}
            }
            guard try read(source, """
                SELECT COUNT(*) FROM conflicts
                WHERE NOT json_valid(payload) OR length(CAST(payload AS BLOB))>2097152
                """) == [["0"]],
                  try read(source, """
                SELECT COUNT(*) FROM conflicts
                WHERE id IS NOT json_extract(payload,'$.id') OR revision IS NOT json_extract(payload,'$.update_at')
                   OR (kind='book' AND (COALESCE(json_extract(payload,'$.is_private'),0)<>0
                                  OR COALESCE(json_extract(payload,'$.is_deleted'),0)<>0))
                   OR (kind='book_tag' AND COALESCE(json_extract(payload,'$.private'),0)<>0)
                """) == [["0"]]
            else { throw ReedenError.invalidMetadata }
            if version >= 6 {
                guard try read(source,"SELECT COUNT(*) FROM conflict_decisions_v6 WHERE NOT json_valid(current_payload) OR NOT json_valid(received_payload)")==[["0"]] else{throw ReedenError.invalidMetadata}
            }
            try Task.checkCancellation()
            return staged
        }catch{try? FileManager.default.removeItem(at:folder);throw error}
    }
}

public enum ConflictFilter: String, Sendable, CaseIterable {
    case all, books, reading, notes, other
}

public struct ImportConflict: Identifiable, Sendable {
    public let id: String
    public let kind: String
    public let sourceID: String
    public let receivedRevision: String
    public let currentRevision: String?
    public let bookTitle: String?
}

extension ReedenStore {
    public func conflictDetails(account: String, limit: Int = 100, offset: Int = 0,
                                filter: ConflictFilter = .all, query: String = "") throws -> [ImportConflict] {
        try requireSourceAvailable(account: account)
        guard (1...500).contains(limit), offset >= 0, query.utf8.count <= 2048, !query.contains("\0")
        else { throw ReedenError.invalidMetadata }
        let predicate: String
        switch filter {
        case .all: predicate = "1"
        case .books: predicate = "c.kind='book'"
        case .reading: predicate = "c.kind IN ('read_record','read_record_hourly')"
        case .notes: predicate = "c.kind='book_notes'"
        case .other: predicate = "c.kind NOT IN ('book','read_record','read_record_hourly','book_notes')"
        }
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return try rows("""
            SELECT c.rowid,c.kind,c.id,c.revision,s.revision,b.title FROM conflicts c
            LEFT JOIN source_rows s ON s.account=c.account AND s.kind=c.kind AND s.id=c.id
            LEFT JOIN source_rows b ON b.account=c.account AND b.kind='book'
              AND b.id=CASE WHEN c.kind='book' THEN c.id ELSE json_extract(c.payload,'$.book_id') END
            WHERE c.account=? AND \(predicate)
              AND (?='' OR instr(lower(b.title),lower(?))>0 OR instr(c.revision,?)>0)
            ORDER BY c.rowid DESC LIMIT ? OFFSET ?
            """, [account,search,search,search,String(limit),String(offset)]) { r in
            ImportConflict(id: str(r,0) ?? "", kind: str(r,1) ?? "", sourceID: str(r,2) ?? "",
                           receivedRevision: str(r,3) ?? "", currentRevision: str(r,4), bookTitle: str(r,5))
        }
    }
}
