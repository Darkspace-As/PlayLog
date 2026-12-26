import Foundation
import CoreFoundation

public struct SourceRow: Sendable, Equatable {
    public let table:String, id:String, revision:String, payload:String
    public let bookID:String?, day:String?, hour:Int?, seconds:Int?, words:Int?, title:String?, author:String?, progress:Int?, finish:String?
}
public struct ReedenPreview: Sendable {
    public let rows:[SourceRow]
    public var counts:[String:Int] { Dictionary(grouping:rows,by:{$0.table}).mapValues(\.count) }
}
public enum ReedenBackup {
    private static let common = "id create_at update_at"
    // Explicit allowlists. Never read configuration, chat, token, cloud or AI files.
    private static let fields:[String:String] = [
        "book": "title author type isbn hash publisher translator series series_index category_id read_progress section_num word_count last_read_section_index last_read_para_index last_read_element_index last_read_time read_start_time read_finish_time abandoned_time read_round_no rating is_deleted is_private reviews description publish_time last_read_locator version size",
        "read_record":"book_id date read_seconds word_count",
        "read_record_hourly":"book_id date hour read_seconds word_count",
        "book_notes":"book_id section_index section_name paragraph_index locator start_index end_paragraph_index end_index description comment type style_type style_color_type",
        "category":"name parent_id sort_order", "book_tag":"name group_id color sort_index private", "book_tag_relation":"book_id tag_id",
        "book_character":"book_id name aliases color comment role_type sex sort_order", "book_character_relation":"book_id from_role_id to_role_id relation_type comment sort_order",
        "custom_outline":"book_id action char_offset title anchor_json", "book_list":"name description sort_order", "book_list_relation":"book_id book_list_id title author rating sort_order"
    ]
    private static func string(_ r:[String:Any],_ key:String) -> String? {r[key] as? String}
    static func integer(_ r:[String:Any],_ key:String) -> Int? {guard let n=r[key] as? NSNumber,CFGetTypeID(n) != CFBooleanGetTypeID(),let i=Int(n.stringValue) else {return nil};return i}
    static func dateValid(_ s:String,day:Bool) -> Bool {
        let f=DateFormatter();f.locale=Locale(identifier:"en_US_POSIX");f.calendar=Calendar(identifier:.gregorian);f.timeZone=TimeZone(secondsFromGMT:0);f.dateFormat=day ? "yyyy-MM-dd" : "yyyy-MM-dd HH:mm:ss";f.isLenient=false
        return f.date(from:s).map{f.string(from:$0)==s} ?? false
    }
    static func absoluteRevision(_ s:String) -> Date? {
        guard s.contains("T") else{return nil}
        let f=ISO8601DateFormatter();f.formatOptions=[.withInternetDateTime,.withFractionalSeconds]
        return f.date(from:s.replacingOccurrences(of:" ",with:""))
    }
    static func compareRevision(_ a:String,_ b:String)->ComparisonResult? {
        if a==b {return .orderedSame}
        if !a.contains("T"),!b.contains("T") {return a.compare(b)}
        if let x=absoluteRevision(a),let y=absoluteRevision(b) {return x.compare(y)}
        return nil // Cannot order naive timestamps relative to absolute instants.
    }
    static func decodeRow(table:String,payload:Data)throws->SourceRow {
        guard payload.count<=2*1024*1024,let r=try JSONSerialization.jsonObject(with:payload) as? [String:Any] else{throw ReedenError.invalidMetadata}
        return try decodeRow(table:table,object:r)
    }
    private static func decodeRow(table:String,object r:[String:Any])throws->SourceRow {
        guard let allowed=fields[table] else{throw ReedenError.invalidMetadata}
        let keys=Set((common+" "+allowed).split(separator:" ").map(String.init))
        guard let id=string(r,"id"), !id.isEmpty,id.utf8.count<=512,!id.contains("\0"),let revision=string(r,"update_at"),(dateValid(revision,day:false) || absoluteRevision(revision) != nil) else {throw ReedenError.invalidMetadata}
        let book=string(r,"book_id"),day=string(r,"date"),hour=integer(r,"hour"),sec=integer(r,"read_seconds"),words=integer(r,"word_count"),title=string(r,"title"),progress=integer(r,"read_progress"),finish=string(r,"read_finish_time")
        if table=="book" {guard let title,!title.isEmpty else {throw ReedenError.invalidMetadata}}
        // Do not surface private/deleted books or private tags before dedicated visibility/deletion support.
        let guardedFlags=table=="book" ? ["is_private","is_deleted"] : table=="book_tag" ? ["private"] : []
        for flag in guardedFlags {if let value=r[flag], !(value is NSNull) {guard let n=value as? NSNumber,n.stringValue=="0" else{throw ReedenError.unsupportedPrivacyState}}}
        if table=="read_record" || table=="read_record_hourly" {
            guard book != nil,let day,dateValid(day,day:true),let sec,sec>=0,sec<=172800,table=="read_record" || hour.map({(0...23).contains($0)})==true else {throw ReedenError.invalidMetadata}
        }
        let payload=try JSONSerialization.data(withJSONObject:r.filter{keys.contains($0.key)},options:[.sortedKeys]); guard payload.count<=2*1024*1024 else {throw ReedenError.sizeLimit}
        return SourceRow(table:table,id:id,revision:revision,payload:String(decoding:payload,as:UTF8.self),bookID:book,day:day,hour:hour,seconds:sec,words:words.flatMap{$0>=0 ? $0:nil},title:title,author:string(r,"author"),progress:progress.flatMap{(0...10000).contains($0) ? $0:nil},finish:finish)
    }
    public static func read(_ data:Data) throws -> ReedenPreview {
        try read(data, background: false)
    }
    static func read(_ data: Data, background: Bool) throws -> ReedenPreview {
        let outer = try BackupZIP(data)
        if background {
            guard (outer.entries["manifest.json"]?.size ?? 0) <= 64 * 1024,
                  (outer.entries["metadata.zip"]?.size ?? 0) <= 16 * 1024 * 1024 else { throw ReedenError.sizeLimit }
        }
        guard let manifest=try outer.read("manifest.json"), let m=try JSONSerialization.jsonObject(with:manifest) as? [String:Any],m["format"] as? String=="reeden_full_backup",integer(m,"version")==1 else {throw ReedenError.unsupportedVersion}
        guard let metadata=try outer.read("metadata.zip") else {throw ReedenError.missingTable};let inner=try BackupZIP(metadata)
        var rows:[SourceRow]=[];var total=0
        for table in fields.keys.sorted() {
            try Task.checkCancellation()
            if background, let entry = inner.entries[table + ".json"] {
                guard entry.size <= 8 * 1024 * 1024, entry.size + total <= 16 * 1024 * 1024 else {
                    throw ReedenError.sizeLimit
                }
            }
            guard let bytes=try inner.read(table+".json") else {if table=="book" || table=="read_record" {throw ReedenError.missingTable};continue}
            total+=bytes.count;guard total<=128*1024*1024 else {throw ReedenError.sizeLimit}
            guard let values=try JSONSerialization.jsonObject(with:bytes) as? [[String:Any]],values.count<=100_000,rows.count+values.count<=250_000 else {throw ReedenError.invalidMetadata}
            if background && rows.count + values.count > 50_000 { throw ReedenError.sizeLimit }
            var seen=Set<String>(), logical=Set<String>()
            for (index,r) in values.enumerated() {
                if index % 128 == 0 { try Task.checkCancellation() }
                let row=try decodeRow(table:table,object:r)
                guard seen.insert(row.id).inserted else{throw ReedenError.duplicateIdentity}
                if table=="read_record" || table=="read_record_hourly" {
                    guard let book=row.bookID,let day=row.day else{throw ReedenError.invalidMetadata}
                    let k="\(book.utf8.count):\(book):\(day):\(row.hour ?? -1)";guard logical.insert(k).inserted else{throw ReedenError.duplicateIdentity}
                }
                rows.append(row)
            }
        }
        let ids=Set(rows.filter{$0.table=="book"}.map(\.id));guard rows.allSatisfy({$0.bookID.map{ids.contains($0)} ?? true}) else {throw ReedenError.orphan};return ReedenPreview(rows:rows)
    }
}
