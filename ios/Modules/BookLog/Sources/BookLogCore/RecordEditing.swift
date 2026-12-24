import Foundation

public enum RecordEditError: Error, Equatable { case invalid, missing, stale, sourceOwned, dayLimit }

extension ReedenStore {
    private func editText(_ value:String, limit:Int=2048)->Bool {
        !value.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && value.utf8.count<=limit && !value.contains("\0")
    }
    public func workByID(account:String,id:String)throws->LibraryWork? {
        try requireSourceAvailable(account: account)
        return try rows("SELECT id,title,author,source_book_id FROM works_v5 WHERE account=? AND id=?",[account,id]){s in LibraryWork(id:str(s,0) ?? "",title:str(s,1) ?? "",author:str(s,2),sourceBookID:str(s,3))}.first
    }
    public func editWork(account:String,expected:LibraryWork,title:String,author:String?)throws {
        guard editText(title),author.map({editText($0)}) ?? true else{throw RecordEditError.invalid}
        try exec("BEGIN IMMEDIATE");do {
            guard let actual=try workByID(account:account,id:expected.id) else{throw RecordEditError.missing}
            guard actual==expected else{throw RecordEditError.stale};guard actual.sourceBookID==nil else{throw RecordEditError.sourceOwned}
            try exec("UPDATE works_v5 SET title=?,author=? WHERE account=? AND id=?",[title,author,account,actual.id]);try exec("COMMIT")
        }catch{try? exec("ROLLBACK");throw error}
    }
    public func editEdition(account:String,expected:LibraryEdition,label:String,format:String?,isbn:String?,publisher:String?)throws {
        guard editText(label),[format,isbn,publisher].allSatisfy({$0.map{editText($0)} ?? true}) else{throw RecordEditError.invalid}
        try exec("BEGIN IMMEDIATE");do {
            guard let actual=try editions(account:account,workID:expected.workID).first(where:{$0.id==expected.id}) else{throw RecordEditError.missing}
            guard actual==expected else{throw RecordEditError.stale};guard actual.sourceBookID==nil else{throw RecordEditError.sourceOwned}
            try exec("UPDATE editions_v5 SET label=?,format=?,isbn=?,publisher=? WHERE account=? AND id=?",[label,format,isbn,publisher,account,actual.id]);try exec("COMMIT")
        }catch{try? exec("ROLLBACK");throw error}
    }
    // Compare the complete prior entry, not just its ID, to protect against stale sheets.
    // Corrections in closed rounds are allowed, but must remain within the original dates.
    public func editManualEntry(account:String,expected:ManualReadingEntry,replacement:ManualReadingEntry)throws {
        guard replacement.id==expected.id,replacement.runID==expected.runID,ReedenBackup.dateValid(replacement.day,day:true),TimeZone(identifier:replacement.zone) != nil,(1...86400).contains(replacement.seconds),replacement.words.map({(0...100_000_000).contains($0)}) ?? true,replacement.progress.map({(0...10000).contains($0)}) ?? true else{throw RecordEditError.invalid}
        try exec("BEGIN IMMEDIATE");do {
            guard let actual=try manualEntries(account:account,runID:expected.runID).first(where:{$0.id==expected.id}) else{throw RecordEditError.missing}
            guard actual==expected else{throw RecordEditError.stale}
            guard let bounds=try rows("SELECT started,ended FROM runs_v5 WHERE account=? AND id=?",[account,actual.runID],{(str($0,0) ?? "",str($0,1))}).first,replacement.day>=bounds.0,bounds.1.map({replacement.day<=$0}) ?? true else{throw RecordEditError.invalid}
            let total=try rows("SELECT COALESCE(SUM(seconds),0) FROM manual_entries_v5 WHERE account=? AND day=? AND zone=? AND id<>?",[account,replacement.day,replacement.zone,actual.id]){int($0,0) ?? 0}.first ?? 0
            guard total<=86400-replacement.seconds else{throw RecordEditError.dayLimit}
            try exec("UPDATE manual_entries_v5 SET day=?,zone=?,seconds=?,words=?,progress=? WHERE account=? AND id=?",[replacement.day,replacement.zone,String(replacement.seconds),replacement.words.map(String.init),replacement.progress.map(String.init),account,actual.id]);try exec("COMMIT")
        }catch{try? exec("ROLLBACK");throw error}
    }
    public func deleteManualEntry(account:String,expected:ManualReadingEntry)throws {
        try exec("BEGIN IMMEDIATE");do {
            guard let actual=try manualEntries(account:account,runID:expected.runID).first(where:{$0.id==expected.id}) else{throw RecordEditError.missing}
            guard actual==expected else{throw RecordEditError.stale}
            try exec("DELETE FROM manual_entries_v5 WHERE account=? AND id=?",[account,actual.id]);try exec("COMMIT")
        }catch{try? exec("ROLLBACK");throw error}
    }
}
