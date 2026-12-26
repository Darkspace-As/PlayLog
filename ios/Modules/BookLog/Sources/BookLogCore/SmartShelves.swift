import Foundation

// A smart shelf stores a query, not a second copy of the source books.
// Names and rules are account-local and do not write to Reeden.
enum SmartShelfSchema {
    static let ddl = """
    CREATE TABLE smart_shelves_v7(account TEXT NOT NULL,id TEXT NOT NULL,name TEXT NOT NULL CHECK(length(name)>0 AND length(name)<=120),query TEXT NOT NULL CHECK(length(query)<=2048),filter TEXT NOT NULL CHECK(filter IN ('all','reading','finished','unread','notes')),sort TEXT NOT NULL CHECK(sort IN ('title','time','recent')),category_id TEXT,PRIMARY KEY(account,id),UNIQUE(account,name COLLATE NOCASE));
    """
}
public struct SmartShelf: Identifiable, Sendable, Equatable {
    public let id:String,name:String,query:String,filter:ShelfFilter,sort:ShelfSort,categoryID:String?
}
public enum SmartShelfError: Error, Equatable {case invalid,duplicateName,missing,changed}
extension ReedenStore {
    private func validShelfText(_ value:String,limit:Int,empty:Bool=false)->Bool {
        value.utf8.count<=limit && !value.contains("\0") && (empty || !value.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
    }
    private func validatedShelf(account:String,name:String,query:String,categoryID:String?)throws->String {
        let cleaned=name.trimmingCharacters(in:.whitespacesAndNewlines)
        guard validShelfText(account,limit:512),validShelfText(cleaned,limit:120),validShelfText(query,limit:2048,empty:true),categoryID.map({validShelfText($0,limit:512)}) ?? true else{throw SmartShelfError.invalid}
        if let categoryID {guard try !rows("SELECT id FROM source_rows WHERE account=? AND kind='category' AND id=?",[account,categoryID],{str($0,0)}).isEmpty else{throw SmartShelfError.invalid}}
        return cleaned
    }
    public func smartShelves(account:String)throws->[SmartShelf] {
        try requireSourceAvailable(account: account)
        guard validShelfText(account,limit:512) else{throw SmartShelfError.invalid}
        return try rows("SELECT id,name,query,filter,sort,category_id FROM smart_shelves_v7 WHERE account=? ORDER BY name COLLATE NOCASE,id",[account]){s in
            guard let id=str(s,0),let name=str(s,1),let query=str(s,2),let f=ShelfFilter(rawValue:str(s,3) ?? ""),let order=ShelfSort(rawValue:str(s,4) ?? "") else{throw SmartShelfError.invalid}
            return SmartShelf(id:id,name:name,query:query,filter:f,sort:order,categoryID:str(s,5))
        }
    }
    public func saveSmartShelf(account:String,expected:SmartShelf?=nil,name:String,query:String,filter:ShelfFilter,sort:ShelfSort,categoryID:String?=nil)throws->SmartShelf {
        try requireSourceAvailable(account: account)
        let cleaned=try validatedShelf(account:account,name:name,query:query,categoryID:categoryID),existing=try smartShelves(account:account)
        if let expected {guard let current=existing.first(where:{$0.id==expected.id}) else{throw SmartShelfError.missing};guard current==expected else{throw SmartShelfError.changed}}
        let id=expected?.id ?? UUID().uuidString
        guard !existing.contains(where:{$0.id != id && $0.name.compare(cleaned,options:.caseInsensitive) == .orderedSame}) else{throw SmartShelfError.duplicateName}
        if expected==nil && existing.count>=200{throw SmartShelfError.invalid}
        try exec("INSERT INTO smart_shelves_v7 VALUES(?,?,?,?,?,?,?) ON CONFLICT(account,id) DO UPDATE SET name=excluded.name,query=excluded.query,filter=excluded.filter,sort=excluded.sort,category_id=excluded.category_id",[account,id,cleaned,query,filter.rawValue,sort.rawValue,categoryID])
        return SmartShelf(id:id,name:cleaned,query:query,filter:filter,sort:sort,categoryID:categoryID)
    }
    public func deleteSmartShelf(account:String,expected:SmartShelf)throws {
        guard let current=try smartShelves(account:account).first(where:{$0.id==expected.id}) else{throw SmartShelfError.missing};guard current==expected else{throw SmartShelfError.changed}
        try exec("DELETE FROM smart_shelves_v7 WHERE account=? AND id=?",[account,expected.id])
    }
    public func smartShelfBooks(account:String,id:String,limit:Int=100,offset:Int=0)throws->[SourceBook] {
        guard let shelf=try smartShelves(account:account).first(where:{$0.id==id}) else{throw SmartShelfError.missing}
        return try searchBooks(account:account,query:shelf.query,filter:shelf.filter,sort:shelf.sort,category:shelf.categoryID,limit:limit,offset:offset)
    }
}
