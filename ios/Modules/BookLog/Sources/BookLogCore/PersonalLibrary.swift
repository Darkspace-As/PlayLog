import Foundation
import BookLogSQLite

// Imported history remains authoritative. Manual entries are never added to source totals.
enum PersonalLibrarySchema {
    static let ddl = """
    CREATE TABLE works_v5(account TEXT NOT NULL,id TEXT NOT NULL,title TEXT NOT NULL CHECK(length(title)>0),author TEXT,source_book_id TEXT,PRIMARY KEY(account,id),UNIQUE(account,source_book_id));
    CREATE TABLE editions_v5(account TEXT NOT NULL,id TEXT NOT NULL,work_id TEXT NOT NULL,label TEXT NOT NULL,format TEXT,isbn TEXT,publisher TEXT,source_book_id TEXT,PRIMARY KEY(account,id),UNIQUE(account,source_book_id),FOREIGN KEY(account,work_id) REFERENCES works_v5(account,id));
    CREATE INDEX editions_work_v5 ON editions_v5(account,work_id);
    CREATE TABLE runs_v5(account TEXT NOT NULL,id TEXT NOT NULL,edition_id TEXT NOT NULL,number INTEGER NOT NULL CHECK(number>0),started TEXT NOT NULL,ended TEXT,state TEXT NOT NULL CHECK(state IN ('active','finished','abandoned')),PRIMARY KEY(account,id),UNIQUE(account,edition_id,number),FOREIGN KEY(account,edition_id) REFERENCES editions_v5(account,id),CHECK((state='active' AND ended IS NULL) OR (state<>'active' AND ended IS NOT NULL AND ended>=started)));
    CREATE UNIQUE INDEX one_active_run_v5 ON runs_v5(account,edition_id) WHERE state='active';
    CREATE TABLE manual_entries_v5(account TEXT NOT NULL,id TEXT NOT NULL,run_id TEXT NOT NULL,day TEXT NOT NULL,zone TEXT NOT NULL,seconds INTEGER NOT NULL CHECK(seconds BETWEEN 1 AND 86400),words INTEGER CHECK(words>=0),progress INTEGER CHECK(progress BETWEEN 0 AND 10000),PRIMARY KEY(account,id),FOREIGN KEY(account,run_id) REFERENCES runs_v5(account,id));
    CREATE INDEX entries_run_v5 ON manual_entries_v5(account,run_id,day);
    CREATE TABLE covers_v5(account TEXT NOT NULL,work_id TEXT NOT NULL,jpeg TEXT NOT NULL CHECK(length(jpeg)<=699052),PRIMARY KEY(account,work_id),FOREIGN KEY(account,work_id) REFERENCES works_v5(account,id));
    """
    // One source book -> one work and edition until reviewed identity matching.
    static let projectWorks = """
    INSERT INTO works_v5(account,id,title,author,source_book_id) SELECT account,'source:'||id,title,author,id FROM source_rows WHERE kind='book' AND account=? ON CONFLICT(account,id) DO UPDATE SET title=excluded.title,author=excluded.author;
    """
    static let projectEditions = """
    INSERT INTO editions_v5(account,id,work_id,label,format,isbn,publisher,source_book_id) SELECT account,'source:'||id,'source:'||id,title,json_extract(payload,'$.type'),json_extract(payload,'$.isbn'),json_extract(payload,'$.publisher'),id FROM source_rows WHERE kind='book' AND account=? ON CONFLICT(account,id) DO UPDATE SET label=excluded.label,format=excluded.format,isbn=excluded.isbn,publisher=excluded.publisher;
    """
    static let projectAll = projectWorks.replacingOccurrences(of:" AND account=?",with:"") + projectEditions.replacingOccurrences(of:" AND account=?",with:"")
}
public struct LibraryWork: Identifiable,Sendable,Equatable {public let id:String,title:String,author:String?,sourceBookID:String?}
public struct LibraryEdition: Identifiable,Sendable,Equatable {public let id:String,workID:String,label:String,format:String?,isbn:String?,publisher:String?,sourceBookID:String?}
public enum ReadingRoundState:String,Sendable,CaseIterable {case active,finished,abandoned}
public struct PersonalRound: Identifiable,Sendable,Equatable {public let id:String,editionID:String,number:Int,started:String,ended:String?,state:ReadingRoundState,seconds:Int,entryCount:Int}
public struct ManualReadingEntry: Identifiable,Sendable,Equatable {
    public let id:String,runID:String,day:String,zone:String,seconds:Int,words:Int?,progress:Int?
    public init(id:String=UUID().uuidString,runID:String,day:String,zone:String,seconds:Int,words:Int?=nil,progress:Int?=nil){self.id=id;self.runID=runID;self.day=day;self.zone=zone;self.seconds=seconds;self.words=words;self.progress=progress}
}
public enum PersonalLibraryError:Error,Equatable {case invalid,missing,activeRound,closedRound,duplicateConflict,overlappingDay}
extension ReedenStore {
    private func personalText(_ s:String,limit:Int=512)->Bool {!s.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && s.utf8.count<=limit && !s.contains("\0")}
    private func validatePersonal(_ account:String,_ id:String)throws {guard personalText(account),personalText(id,limit:1024) else{throw PersonalLibraryError.invalid}}
    public func works(account:String,localOnly:Bool=false,query:String="",limit:Int=100,offset:Int=0)throws->[LibraryWork] {
        try requireSourceAvailable(account: account)
        guard personalText(account),query.utf8.count<=2048,(1...500).contains(limit),offset>=0 else{throw PersonalLibraryError.invalid}
        let sql="SELECT id,title,author,source_book_id FROM works_v5 WHERE account=?"+(localOnly ? " AND source_book_id IS NULL":"")+" AND (instr(lower(title),lower(?))>0 OR instr(lower(COALESCE(author,'')),lower(?))>0 OR ?='' OR EXISTS(SELECT 1 FROM editions_v5 e WHERE e.account=works_v5.account AND e.work_id=works_v5.id AND instr(lower(COALESCE(e.isbn,'')),lower(?))>0)) ORDER BY title COLLATE NOCASE,id LIMIT ? OFFSET ?"
        return try rows(sql,[account,query,query,query,query,String(limit),String(offset)]){s in LibraryWork(id:str(s,0) ?? "",title:str(s,1) ?? "",author:str(s,2),sourceBookID:str(s,3))}
    }
    public func workForSource(account:String,sourceBookID:String)throws->LibraryWork? {
        try requireSourceAvailable(account: account)
        return try rows("SELECT id,title,author,source_book_id FROM works_v5 WHERE account=? AND source_book_id=?",[account,sourceBookID]){s in LibraryWork(id:str(s,0) ?? "",title:str(s,1) ?? "",author:str(s,2),sourceBookID:str(s,3))}.first
    }
    public func createWork(account:String,title:String,author:String?=nil)throws->LibraryWork {
        try requireSourceAvailable(account: account)
        guard personalText(account),personalText(title,limit:2048),author.map({personalText($0,limit:2048)}) ?? true else{throw PersonalLibraryError.invalid}
        let id="local:"+UUID().uuidString;try exec("INSERT INTO works_v5 VALUES(?,?,?,?,NULL)",[account,id,title,author]);return LibraryWork(id:id,title:title,author:author,sourceBookID:nil)
    }
    public func editions(account:String,workID:String)throws->[LibraryEdition] {
        try requireSourceAvailable(account: account)
        return try rows("SELECT id,work_id,label,format,isbn,publisher,source_book_id FROM editions_v5 WHERE account=? AND work_id=? ORDER BY source_book_id IS NULL,label,id",[account,workID]){s in LibraryEdition(id:str(s,0) ?? "",workID:str(s,1) ?? "",label:str(s,2) ?? "",format:str(s,3),isbn:str(s,4),publisher:str(s,5),sourceBookID:str(s,6))}
    }
    public func createEdition(account:String,workID:String,label:String,format:String?=nil,isbn:String?=nil,publisher:String?=nil)throws->LibraryEdition {
        try requireSourceAvailable(account: account)
        try validatePersonal(account,workID);guard personalText(label,limit:2048),[format,isbn,publisher].allSatisfy({$0.map{personalText($0,limit:2048)} ?? true}) else{throw PersonalLibraryError.invalid}
        guard !(try rows("SELECT 1 FROM works_v5 WHERE account=? AND id=?",[account,workID]){int($0,0)}).isEmpty else{throw PersonalLibraryError.missing}
        let id="local:"+UUID().uuidString;try exec("INSERT INTO editions_v5 VALUES(?,?,?,?,?,?,?,NULL)",[account,id,workID,label,format,isbn,publisher]);return LibraryEdition(id:id,workID:workID,label:label,format:format,isbn:isbn,publisher:publisher,sourceBookID:nil)
    }
    public func rounds(account:String,editionID:String)throws->[PersonalRound] {
        try requireSourceAvailable(account: account)
        return try rows("SELECT r.id,r.edition_id,r.number,r.started,r.ended,r.state,COALESCE(SUM(e.seconds),0),COUNT(e.id) FROM runs_v5 r LEFT JOIN manual_entries_v5 e ON e.account=r.account AND e.run_id=r.id WHERE r.account=? AND r.edition_id=? GROUP BY r.id ORDER BY r.number DESC",[account,editionID]){s in guard let state=ReadingRoundState(rawValue:str(s,5) ?? "") else{throw PersonalLibraryError.invalid};return PersonalRound(id:str(s,0) ?? "",editionID:str(s,1) ?? "",number:int(s,2) ?? 0,started:str(s,3) ?? "",ended:str(s,4),state:state,seconds:int(s,6) ?? 0,entryCount:int(s,7) ?? 0)}
    }
    // A second window can hold its own SQLite connection. The date bounds,
    // aggregate limit and corresponding write must share one writer lock.
    private func writeRound<Value>(account: String, action: () throws -> Value) throws -> Value {
        try exec("BEGIN IMMEDIATE")
        do {
            try requireSourceAvailable(account: account)
            let result = try action()
            try Task.checkCancellation()
            try exec("COMMIT")
            return result
        } catch {
            try? exec("ROLLBACK")
            throw error
        }
    }

    public func startRound(account: String, editionID: String, day: String) throws -> PersonalRound {
        try writeRound(account: account) {
            try insertRound(account: account, editionID: editionID, day: day)
        }
    }

    private func insertRound(account:String,editionID:String,day:String)throws->PersonalRound {
        try validatePersonal(account,editionID);guard ReedenBackup.dateValid(day,day:true) else{throw PersonalLibraryError.invalid}
        guard !(try rows("SELECT 1 FROM editions_v5 WHERE account=? AND id=?",[account,editionID]){int($0,0)}).isEmpty else{throw PersonalLibraryError.missing}
        let history=try rounds(account:account,editionID:editionID);guard !history.contains(where:{$0.state == .active}) else{throw PersonalLibraryError.activeRound};if let last=history.first,let ended=last.ended,day<ended{throw PersonalLibraryError.invalid}
        let id=UUID().uuidString,number=(history.first?.number ?? 0)+1;try exec("INSERT INTO runs_v5 VALUES(?,?,?,?,?,NULL,'active')",[account,id,editionID,String(number),day]);return PersonalRound(id:id,editionID:editionID,number:number,started:day,ended:nil,state:.active,seconds:0,entryCount:0)
    }
    public func closeRound(account: String, runID: String, day: String, state: ReadingRoundState) throws {
        try writeRound(account: account) {
            try finishRound(account: account, runID: runID, day: day, state: state)
        }
    }

    private func finishRound(account:String,runID:String,day:String,state:ReadingRoundState)throws {
        try validatePersonal(account,runID);guard state != .active,ReedenBackup.dateValid(day,day:true) else{throw PersonalLibraryError.invalid}
        let found=try rows("SELECT started,state,(SELECT MAX(day) FROM manual_entries_v5 WHERE account=r.account AND run_id=r.id) FROM runs_v5 r WHERE account=? AND id=?",[account,runID]){s in (str(s,0) ?? "",str(s,1) ?? "",str(s,2))}.first
        guard let found else{throw PersonalLibraryError.missing};guard found.1=="active" else{throw PersonalLibraryError.closedRound};guard day>=found.0,found.2.map({day >= $0}) ?? true else{throw PersonalLibraryError.invalid}
        try exec("UPDATE runs_v5 SET state=?,ended=? WHERE account=? AND id=?",[state.rawValue,day,account,runID])
    }
    public func manualEntries(account:String,runID:String)throws->[ManualReadingEntry] {
        try requireSourceAvailable(account: account)
        return try rows("SELECT id,run_id,day,zone,seconds,words,progress FROM manual_entries_v5 WHERE account=? AND run_id=? ORDER BY day DESC,id",[account,runID]){s in ManualReadingEntry(id:str(s,0) ?? "",runID:str(s,1) ?? "",day:str(s,2) ?? "",zone:str(s,3) ?? "",seconds:int(s,4) ?? 0,words:int(s,5),progress:int(s,6))}
    }
    @discardableResult public func addManualEntry(account: String, entry: ManualReadingEntry) throws -> Bool {
        try writeRound(account: account) {
            try insertEntry(account: account, entry: entry)
        }
    }

    private func insertEntry(account:String,entry:ManualReadingEntry)throws->Bool {
        try validatePersonal(account,entry.id);try validatePersonal(account,entry.runID)
        guard ReedenBackup.dateValid(entry.day,day:true),TimeZone(identifier:entry.zone) != nil,(1...86400).contains(entry.seconds),entry.words.map({(0...100_000_000).contains($0)}) ?? true,entry.progress.map({(0...10000).contains($0)}) ?? true else{throw PersonalLibraryError.invalid}
        if let old=try rows("SELECT id,run_id,day,zone,seconds,words,progress FROM manual_entries_v5 WHERE account=? AND id=?",[account,entry.id],{s in ManualReadingEntry(id:str(s,0) ?? "",runID:str(s,1) ?? "",day:str(s,2) ?? "",zone:str(s,3) ?? "",seconds:int(s,4) ?? 0,words:int(s,5),progress:int(s,6))}).first {guard old==entry else{throw PersonalLibraryError.duplicateConflict};return false}
        let found=try rows("SELECT started,state FROM runs_v5 WHERE account=? AND id=?",[account,entry.runID]){s in (str(s,0) ?? "",str(s,1) ?? "")}.first;guard let found else{throw PersonalLibraryError.missing};guard found.1=="active" else{throw PersonalLibraryError.closedRound};guard entry.day>=found.0 else{throw PersonalLibraryError.invalid}
        // A day bucket is not proof of non-overlapping exact intervals.
        let total=try rows("SELECT COALESCE(SUM(seconds),0) FROM manual_entries_v5 WHERE account=? AND day=? AND zone=?",[account,entry.day,entry.zone]){int($0,0) ?? 0}.first ?? 0;guard total<=86400-entry.seconds else{throw PersonalLibraryError.overlappingDay}
        try exec("INSERT INTO manual_entries_v5 VALUES(?,?,?,?,?,?,?,?)",[account,entry.id,entry.runID,entry.day,entry.zone,String(entry.seconds),entry.words.map(String.init),entry.progress.map(String.init)]);return true
    }
    public func manualSeconds(account:String)throws->Int? {
        try requireSourceAvailable(account: account)
        return try rows("SELECT SUM(seconds) FROM manual_entries_v5 WHERE account=?",[account]){int($0,0)}.first ?? nil}
}
