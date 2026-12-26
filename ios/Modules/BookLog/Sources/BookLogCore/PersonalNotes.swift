import Foundation

public enum PersonalNoteKind:String,CaseIterable,Sendable {case note,quote,review}
public struct PersonalNote:Identifiable,Sendable,Equatable {
    public let id:String,workID:String,kind:PersonalNoteKind,title:String,body:String,created:String,modified:String,revision:Int
}
extension ReedenStore {
    private func validNote(title:String,body:String)->Bool {
        !title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && title.utf8.count<=512 && !body.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && body.utf8.count<=128*1024 && !title.contains("\0") && !body.contains("\0")
    }
    private func noteClock()->String {ISO8601DateFormatter().string(from:Date())}
    public func personalNotes(account:String,workID:String?=nil,query:String="",limit:Int=100,offset:Int=0)throws->[PersonalNote] {
        try requireSourceAvailable(account: account)
        guard (1...500).contains(limit),offset>=0,query.utf8.count<=2048 else{throw RecordEditError.invalid}
        var sql="SELECT id,work_id,kind,title,body,created,modified,revision FROM personal_notes_v6 WHERE account=?";var args:[String?]=[account]
        if let workID {sql += " AND work_id=?";args.append(workID)}
        if !query.isEmpty {sql += " AND (instr(lower(title),lower(?))>0 OR instr(lower(body),lower(?))>0)";args += [query,query]}
        sql += " ORDER BY modified DESC,id LIMIT ? OFFSET ?";args += [String(limit),String(offset)]
        return try rows(sql,args){s in guard let kind=PersonalNoteKind(rawValue:str(s,2) ?? "") else{throw ReedenError.database};return PersonalNote(id:str(s,0) ?? "",workID:str(s,1) ?? "",kind:kind,title:str(s,3) ?? "",body:str(s,4) ?? "",created:str(s,5) ?? "",modified:str(s,6) ?? "",revision:int(s,7) ?? 0)}
    }
    public func personalNote(account:String,id:String)throws->PersonalNote? {
        try requireSourceAvailable(account: account)
        return try rows("SELECT id,work_id,kind,title,body,created,modified,revision FROM personal_notes_v6 WHERE account=? AND id=?",[account,id]){s in guard let kind=PersonalNoteKind(rawValue:str(s,2) ?? "") else{throw ReedenError.database};return PersonalNote(id:str(s,0) ?? "",workID:str(s,1) ?? "",kind:kind,title:str(s,3) ?? "",body:str(s,4) ?? "",created:str(s,5) ?? "",modified:str(s,6) ?? "",revision:int(s,7) ?? 0)}.first
    }
    public func createPersonalNote(account:String,workID:String,kind:PersonalNoteKind,title:String,body:String)throws->PersonalNote {
        guard validNote(title:title,body:body) else{throw RecordEditError.invalid};guard try workByID(account:account,id:workID) != nil else{throw RecordEditError.missing}
        let id=UUID().uuidString,now=noteClock();try exec("INSERT INTO personal_notes_v6 VALUES(?,?,?,?,?,?,?,?,1)",[account,id,workID,kind.rawValue,title,body,now,now]);return PersonalNote(id:id,workID:workID,kind:kind,title:title,body:body,created:now,modified:now,revision:1)
    }
    public func updatePersonalNote(account:String,expected:PersonalNote,kind:PersonalNoteKind,title:String,body:String)throws {
        guard validNote(title:title,body:body) else{throw RecordEditError.invalid}
        try exec("BEGIN IMMEDIATE");do {
            guard let current=try personalNote(account:account,id:expected.id) else{throw RecordEditError.missing};guard current==expected else{throw RecordEditError.stale}
            try exec("UPDATE personal_notes_v6 SET kind=?,title=?,body=?,modified=?,revision=revision+1 WHERE account=? AND id=?",[kind.rawValue,title,body,noteClock(),account,expected.id]);try exec("COMMIT")
        }catch{try? exec("ROLLBACK");throw error}
    }
    public func deletePersonalNote(account:String,expected:PersonalNote)throws {
        try exec("BEGIN IMMEDIATE");do {
            guard let current=try personalNote(account:account,id:expected.id) else{throw RecordEditError.missing};guard current==expected else{throw RecordEditError.stale}
            try exec("DELETE FROM personal_notes_v6 WHERE account=? AND id=?",[account,expected.id]);try exec("COMMIT")
        }catch{try? exec("ROLLBACK");throw error}
    }
}
