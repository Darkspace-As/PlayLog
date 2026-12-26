import Foundation

public struct ReadingStatisticsFilter: Sendable, Equatable, Hashable {
    public var author:String?,format:String?,categoryID:String?,tagID:String?
    public init(author:String?=nil,format:String?=nil,categoryID:String?=nil,tagID:String?=nil){self.author=author;self.format=format;self.categoryID=categoryID;self.tagID=tagID}
    public static let all=Self()
    func condition(bookAlias:String)throws->(String,[String?]) {
        var sql="",args:[String?]=[]
        for (value,expression) in [(author,"\(bookAlias).author"),(format,"json_extract(\(bookAlias).payload,'$.type')"),(categoryID,"json_extract(\(bookAlias).payload,'$.category_id')")] {
            if let value {
                guard !value.isEmpty,value.utf8.count<=2048,!value.contains("\0") else{throw ReedenError.invalidMetadata}
                sql += " AND \(expression)=?";args.append(value)
            }
        }
        if let tagID {guard !tagID.isEmpty,tagID.utf8.count<=512,!tagID.contains("\0") else{throw ReedenError.invalidMetadata}
            sql += " AND EXISTS(SELECT 1 FROM source_rows rr JOIN source_rows tt ON tt.account=rr.account AND tt.kind='book_tag' AND tt.id=json_extract(rr.payload,'$.tag_id') WHERE rr.account=\(bookAlias).account AND rr.kind='book_tag_relation' AND rr.book_id=\(bookAlias).id AND tt.id=?)";args.append(tagID)
        }
        return(sql,args)
    }
}
public enum StatisticsFacet:String,CaseIterable,Sendable {case author,format,category,tag}
public struct StatisticsOption:Identifiable,Sendable,Equatable {public let id:String,name:String}
extension ReedenStore {
    public func statisticsOptions(account:String,facet:StatisticsFacet,query:String="",limit:Int=100,offset:Int=0)throws->[StatisticsOption] {
        try requireSourceAvailable(account: account)
        guard (1...500).contains(limit),offset>=0,query.utf8.count<=2048,!query.contains("\0") else{throw ReedenError.invalidMetadata}
        let inner:String
        switch facet {
        case .author:inner="SELECT DISTINCT author id,author name FROM source_rows WHERE account=? AND kind='book'"
        case .format:inner="SELECT DISTINCT json_extract(payload,'$.type') id,json_extract(payload,'$.type') name FROM source_rows WHERE account=? AND kind='book'"
        case .category:inner="SELECT id,json_extract(payload,'$.name') name FROM source_rows WHERE account=? AND kind='category'"
        case .tag:inner="SELECT id,json_extract(payload,'$.name') name FROM source_rows WHERE account=? AND kind='book_tag'"
        }
        return try rows("SELECT id,name FROM (\(inner)) WHERE id IS NOT NULL AND name IS NOT NULL AND trim(name)<>'' AND instr(lower(name),lower(?))>0 ORDER BY name COLLATE NOCASE,id LIMIT ? OFFSET ?",[account,query,String(limit),String(offset)]){s in guard let id=str(s,0),let name=str(s,1) else{throw ReedenError.database};return StatisticsOption(id:id,name:name)}
    }
}

extension AnnualReview {
    /// Aggregate-only: no titles, author names, tag names, IDs or private notes.
    /// Sharing is user-initiated; source and manual totals stay separate.
    public var aggregateReport:String {
        func value(_ n:Int?)->String {n.map(String.init) ?? "未提供"}
        let speed=wordsPerMinute.map{String(format:"%.1f",$0)} ?? "未提供"
        var lines=["BookLog · \(year) 年阅读回顾","Reeden 阅读时长（秒）：\(value(statistics.seconds))","阅读天数：\(statistics.days)","读过书籍：\(statistics.books)","有完成日期的书籍：\(statistics.finished)","阅读字数：\(value(statistics.words))","手工记录时长（独立，秒）：\(value(manualSeconds))","有字数记录的阅读速度（字/分钟）：\(speed)","速度统计覆盖时长（秒）：\(value(pairedSeconds))","月度阅读（来源秒数 / 字数）"]
        for m in months {lines.append("\(m.month) 月：\(value(m.seconds)) / \(value(m.words))")}
        return lines.joined(separator:"\n")
    }
}
