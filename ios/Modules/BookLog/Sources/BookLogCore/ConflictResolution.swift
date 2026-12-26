import Foundation

// Keep the reviewed versions in the local archive, never in diagnostic exports.
// A decision is tied to the exact current and incoming payloads, not just timestamps.
enum ConflictResolutionSchema {
    static let ddl = """
    CREATE TABLE conflict_decisions_v6(account TEXT NOT NULL,kind TEXT NOT NULL,source_id TEXT NOT NULL,current_revision TEXT NOT NULL,current_payload TEXT NOT NULL,received_revision TEXT NOT NULL,received_payload TEXT NOT NULL,decision TEXT NOT NULL CHECK(decision IN ('keepCurrent','acceptIncoming')),created TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,PRIMARY KEY(account,kind,source_id,current_revision,current_payload,received_revision,received_payload));
    CREATE TABLE personal_notes_v6(account TEXT NOT NULL,id TEXT NOT NULL,work_id TEXT NOT NULL,kind TEXT NOT NULL CHECK(kind IN ('note','quote','review')),title TEXT NOT NULL,body TEXT NOT NULL,created TEXT NOT NULL,modified TEXT NOT NULL,revision INTEGER NOT NULL CHECK(revision>0),PRIMARY KEY(account,id),FOREIGN KEY(account,work_id) REFERENCES works_v5(account,id));
    CREATE INDEX personal_notes_work_v6 ON personal_notes_v6(account,work_id,modified DESC,id);
    """
}
public enum ConflictChoice:String,Sendable {case keepCurrent,acceptIncoming}
public enum ConflictReviewError:Error,Equatable {case missing,stale,unmatched,identityChanged}
public struct ConflictValue:Sendable,Equatable {
    public let revision:String,title:String?,author:String?,day:String?,hour:Int?,seconds:Int?,words:Int?,progress:Int?
    public let excerpt: String?
    public let comment: String?
    public let section: String?
    public let isbn: String?
    public let publisher: String?
    public let translator: String?
    init(_ row:SourceRow){
        let payload = try? JSONSerialization.jsonObject(with: Data(row.payload.utf8)) as? [String:Any]
        isbn = row.table == "book" ? payload?["isbn"] as? String : nil
        publisher = row.table == "book" ? payload?["publisher"] as? String : nil
        translator = row.table == "book" ? payload?["translator"] as? String : nil
        excerpt = row.table == "book_notes" ? payload?["description"] as? String : nil
        comment = row.table == "book_notes" ? payload?["comment"] as? String : nil
        section = row.table == "book_notes" ? payload?["section_name"] as? String : nil
        revision=row.revision;title=row.title;author=row.author;day=row.day;hour=row.hour;seconds=row.seconds;words=row.words;progress=row.progress}
}
public struct ConflictReview:Sendable,Equatable {
    public let id:String,kind:String,current:ConflictValue?,incoming:ConflictValue,canResolve:Bool,changedFields:[String]
    public let canKeepCurrent: Bool
    public let editionMismatch: Bool
    public let bookTitle: String?
    // Opaque review snapshot prevents overwriting a changed row or recycled row ID.
    let account:String,sourceID:String,currentPayload:String?,incomingPayload:String
}
extension ReedenStore {
    private static func differentEditions(_ left: String?, _ right: String?) -> Bool {
        guard let a = OpenLibrarySearch.editionCodes(left).primary,
              let b = OpenLibrarySearch.editionCodes(right).primary else { return false }
        return a != b
    }

    func sourceIdentityChanged(account:String,row:SourceRow)throws->Bool {
        if row.table == "book" {
            let existing = try rows("""
                SELECT json_extract(payload,'$.isbn') FROM source_rows WHERE account=? AND kind='book' AND id=?
                """, [account,row.id]) { str($0,0) }.first ?? nil
            return Self.differentEditions(existing, ConflictValue(row).isbn)
        }
        let old=try rows("SELECT book_id,day,hour FROM source_rows WHERE account=? AND kind=? AND id=?",[account,row.table,row.id]){s in (str(s,0),str(s,1),int(s,2))}.first
        guard let old else{return false};if old.0 != row.bookID{return true}
        return (row.table=="read_record" || row.table=="read_record_hourly") && (old.1 != row.day || old.2 != row.hour)
    }
    func wasResolved(account:String,row:SourceRow,currentRevision:String,currentPayload:String)throws->Bool {
        let result=try rows("SELECT 1 FROM conflict_decisions_v6 WHERE account=? AND kind=? AND source_id=? AND ((decision='keepCurrent' AND current_revision=? AND current_payload=? AND received_revision=? AND received_payload=?) OR (decision='acceptIncoming' AND received_revision=? AND received_payload=? AND current_revision=? AND current_payload=?)) LIMIT 1",[account,row.table,row.id,currentRevision,currentPayload,row.revision,row.payload,currentRevision,currentPayload,row.revision,row.payload]){int($0,0)}
        return !result.isEmpty
    }
    public func reviewConflict(account:String,id:String)throws->ConflictReview {
        try requireSourceAvailable(account: account)
        guard let candidate=try rows("SELECT kind,id,revision,payload FROM conflicts WHERE account=? AND rowid=?",[account,id],{s in (str(s,0) ?? "",str(s,1) ?? "",str(s,2) ?? "",str(s,3) ?? "")}).first else{throw ConflictReviewError.missing}
        let incoming=try ReedenBackup.decodeRow(table:candidate.0,payload:Data(candidate.3.utf8))
        guard incoming.id==candidate.1,incoming.revision==candidate.2,incoming.payload==candidate.3 else{throw ReedenError.invalidMetadata}
        let old=try current(account,incoming)
        let currentRow=try old.map{try ReedenBackup.decodeRow(table:candidate.0,payload:Data($0.1.utf8))}
        let sameIdentity = currentRow.map {
            $0.id == incoming.id && $0.bookID == incoming.bookID && $0.day == incoming.day && $0.hour == incoming.hour
        } ?? false
        let bookTitle: String?
        if let bookID = incoming.bookID {
            bookTitle = try rows("SELECT title FROM source_rows WHERE account=? AND kind='book' AND id=?",
                                 [account,bookID]) { str($0,0) }.first ?? nil
        } else { bookTitle = nil }
        let a=try old.map{try JSONSerialization.jsonObject(with:Data($0.1.utf8)) as? [String:Any]} ?? nil
        let b=try JSONSerialization.jsonObject(with:Data(incoming.payload.utf8)) as? [String:Any] ?? [:]
        func canonical(_ value:Any?) -> Data? {value.flatMap{try? JSONSerialization.data(withJSONObject:$0,options:[.sortedKeys,.fragmentsAllowed])}}
        let changed=Set(a?.keys.map{$0} ?? []).union(b.keys).filter{canonical(a?[$0]) != canonical(b[$0])}.sorted()
        // Accept only values actually shown in the review UI. Other metadata must remain pending.
        let visible: Set<String>
        switch incoming.table {
        case "book": visible = ["update_at","title","author","read_progress","word_count","publisher","translator","isbn"]
        case "read_record","read_record_hourly": visible = ["update_at","read_seconds","word_count","date","hour"]
        case "book_notes": visible = ["update_at","description","comment"]
        default: visible = []
        }
        let supported = !visible.isEmpty && Set(changed).isSubset(of: visible)
        let textFields: Set<String> = ["description","comment","title","author","publisher","translator","isbn"]
        let safeValues = changed.allSatisfy { key in
            [a?[key], b[key]].allSatisfy { item in
                guard let item, !(item is NSNull) else { return true }
                if textFields.contains(key) {
                    guard let text = item as? String else { return false }
                    return !text.contains("\0") && text.utf8.count <= 32_768
                }
                if key == "read_progress" { return ReedenBackup.integer([key:item],key).map { (0...10000).contains($0) } ?? false }
                if key == "word_count" { return ReedenBackup.integer([key:item],key).map { $0 >= 0 } ?? false }
                return true
            }
        }
        let canKeep = try sameIdentity && supported && safeValues && !logicalCollision(account,incoming)
        let mismatch = incoming.table == "book" && Self.differentEditions(a?["isbn"] as? String, b["isbn"] as? String)
        let canAccept = canKeep && !mismatch && currentRow.map {
            ReedenBackup.compareRevision($0.revision,incoming.revision) != .orderedDescending
        } == true
        return ConflictReview(id: id, kind: candidate.0, current: currentRow.map(ConflictValue.init),
                              incoming: ConflictValue(incoming), canResolve: canAccept,
                              changedFields: changed, canKeepCurrent: canKeep, editionMismatch: mismatch,
                              bookTitle: bookTitle, account: account, sourceID: candidate.1,
                              currentPayload: old?.1, incomingPayload: candidate.3)
    }
    public func resolveConflict(account:String,expected:ConflictReview,choice:ConflictChoice)throws {
        guard expected.account==account else{throw ConflictReviewError.missing}
        try exec("BEGIN IMMEDIATE");do {
            let actual=try reviewConflict(account:account,id:expected.id)
            guard actual==expected else{throw ConflictReviewError.stale}
            guard (choice == .keepCurrent ? actual.canKeepCurrent : actual.canResolve),let old=actual.current,let oldPayload=actual.currentPayload else{throw ConflictReviewError.unmatched}
            let incoming=try ReedenBackup.decodeRow(table:actual.kind,payload:Data(actual.incomingPayload.utf8))
            if choice == .acceptIncoming {
                if let book=incoming.bookID {guard !(try rows("SELECT 1 FROM source_rows WHERE account=? AND kind='book' AND id=?",[account,book]){int($0,0)}).isEmpty else{throw ConflictReviewError.identityChanged}}
                try upsertSource(account:account,row:incoming)
                if incoming.table=="book" {try exec(PersonalLibrarySchema.projectWorks,[account]);try exec(PersonalLibrarySchema.projectEditions,[account])}
            }
            try exec("INSERT INTO conflict_decisions_v6(account,kind,source_id,current_revision,current_payload,received_revision,received_payload,decision) VALUES(?,?,?,?,?,?,?,?) ON CONFLICT DO UPDATE SET decision=excluded.decision,created=CURRENT_TIMESTAMP",[account,actual.kind,actual.sourceID,old.revision,oldPayload,incoming.revision,incoming.payload,choice.rawValue])
            try exec("DELETE FROM conflicts WHERE account=? AND rowid=?",[account,actual.id])
            // Always re-read remote content on next refresh after explicit review.
            try forgetSyncReceipts(account:account)
            try exec("INSERT INTO diagnostics(account,code,inserted,updated,conflicts) VALUES(?,?,0,?,0)",[account,"CONFLICT_RESOLVED",choice == .acceptIncoming ? "1":"0"])
            try exec("DELETE FROM diagnostics WHERE account=? AND id NOT IN (SELECT id FROM diagnostics WHERE account=? ORDER BY id DESC LIMIT 100)",[account,account])
            try exec("COMMIT")
        }catch{try? exec("ROLLBACK");throw error}
    }
    public func conflictDecisionCount(account:String)throws->Int {try rows("SELECT COUNT(*) FROM conflict_decisions_v6 WHERE account=?",[account]){int($0,0) ?? 0}.first ?? 0}
}

extension ReedenStore {
    public func pendingConflicts(account: String) throws -> Int {
        try requireSourceAvailable(account: account)
        return try rows("SELECT COUNT(*) FROM conflicts WHERE account=?", [account]) { int($0,0) ?? 0 }.first ?? 0
    }
}
