import Foundation
import CryptoKit

enum TransferFailure:LocalizedError {
    case invalid,large,conflict,permission,busy,offline,changedFile,changedPeer,stalePreview,unfinished
    var errorDescription:String? {
        switch self {
        case .invalid: return "文件格式或内容不正确，未合并。"
        case .large: return "跨设备文件超过 24 MB，请先使用独立备份。"
        case .conflict: return "文件存在多个版本或已更新。请保留各版本后重试。"
        case .permission: return "无法访问目录，请在文件中重新选择。"
        case .busy: return "数据正在更新，稍后再试。"
        case .offline: return "文件尚未下载或服务不可用，请联网后重试。"
        case .changedFile: return "目录中的本机文件与上次写入不一致，已暂停替换。请保留原文件，先单独导出，再选择空文件夹同步。"
        case .unfinished: return "上次接收尚未完成，请在跨设备同步中核对恢复。"
        case .changedPeer: return "来源设备回到了旧快照，或新回执已丢失。请保留原件，核对来源设备和目录版本。"
        case .stalePreview: return "预览后数据或文件夹已变动，请重新预览。"
        }
    }
}

// Only these fields travel between devices. WebKit identifiers and automatic login
// preferences are deliberately local, even when the same profile is restored.
struct PortableAccount: Codable,Equatable {
    let uid:String
    let site:LibrarySite
    let alias:String
    let nickname:String?
    let remoteName:String?
    let externalID:String?
    let publicPlayerID:String?
    let portrait:Data?
    let games:[Candidate]
    let selected:[String]
    let lastRead:Date?
    let lastImport:Date?
    var key:[String] {[site.rawValue,alias]}
    init(_ account:BrowserProfile) {
        uid=account.transferID ?? SHA256.hash(data:Data(account.id.uuidString.utf8)).map{String(format:"%02x",$0)}.joined()
        site=account.site;alias=account.alias;nickname=account.nickname;remoteName=account.remoteName
        externalID=account.externalID;publicPlayerID=account.publicPlayerID;portrait=account.portrait;games=account.library
        selected=account.checked.sorted();lastRead=account.lastRead;lastImport=account.lastImport
    }
    var valid:Bool {
        guard uid.count==64,uid.allSatisfy({$0.isHexDigit}),!alias.isEmpty,alias.count<=128,
              !alias.contains("\u{0}"),(portrait?.count ?? 0)<=500_000,games.count<=10000,
              [nickname,remoteName,externalID].allSatisfy({($0?.count ?? 0)<=200}),
              publicPlayerID==nil || (site == .gog && publicPlayerID?.range(of:"^[1-9][0-9]{0,19}$",options:.regularExpression) != nil),
              games.allSatisfy(\.valid),Set(games.map(\.id)).count==games.count,
              selected.count<=games.count,Set(selected).count==selected.count,
              Set(selected).isSubset(of:Set(games.map(\.id))) else {return false}
        return true
    }
    func local(_ current:BrowserProfile?=nil) -> BrowserProfile {
        var p=current ?? BrowserProfile(site:site,alias:alias,id:UUID())
        p.transferID=uid;p.nickname=nickname;p.remoteName=remoteName;p.externalID=externalID;p.publicPlayerID=publicPlayerID ?? current?.publicPlayerID
        p.portrait=portrait;p.games=games;p.count=games.count;p.selectedIDs=Set(selected)
        p.lastRead=lastRead;p.lastImport=lastImport
        // A portable snapshot is not a new provider read on this device.
        p.observedFields=nil
        p.chosenCovers=nil;p.pendingCovers=nil
        p.catalogueChecks=nil
        if let current,let chosen=current.chosenCovers,!chosen.isEmpty {
            let prior=Dictionary(grouping:current.library.filter{chosen.contains($0.id)},by:\.id)
            var retained=Set<String>()
            p.games=games.map { game in
                guard let copies=prior[game.id],copies.count==1,let local=copies.first,
                      local.title==game.title else {return game}
                var protected=game
                protected.cover=local.cover
                retained.insert(game.id)
                return protected
            }
            p.chosenCovers=retained
            p.pendingCovers=retained.intersection(current.pendingArtwork)
        }
        if current==nil || current?.externalID != p.externalID || current?.publicPlayerID != p.publicPlayerID {
            p.automatic=false;p.issue="已从文件恢复，更新前需登录或确认玩家 ID"
        }
        return p
    }
}

struct MobileTransfer:Codable,Identifiable {
    static let limit=24_000_000
    var format="playlog-mobile"
    var version=1
    let device:UUID
    var id:UUID {device}
    var accounts:[PortableAccount]
    var rows:[Session]
    var personal:PersonalBundle
    var fileName:String {"PlayLog-"+device.uuidString+".json"}
    var label:String {String(device.uuidString.prefix(8))}
    var summary:String {"账号 \(accounts.count) · 游戏与场次 \(rows.count) · 档案 \(personal.profiles.count) · 列表 \(personal.shelves.count)"}
    static var deviceID:UUID {
        let key="mobile.device.v1"
        if let raw=UserDefaults.standard.string(forKey:key),let id=UUID(uuidString:raw){return id}
        let id=UUID();UserDefaults.standard.set(id.uuidString,forKey:key);return id
    }
    @MainActor static func current() throws -> Self {
        let book=try AccountLedger(scope:"local").load()
        return Self(device:deviceID,accounts:book.accounts.map(PortableAccount.init),
                    rows:try LocalJournal.read(),personal:try PlayerJournalModel.checkedLocalBundle())
    }
    func encode() throws -> Data {
        let encoder=JSONEncoder()
        encoder.outputFormatting=[.sortedKeys,.withoutEscapingSlashes]
        let data=try encoder.encode(self)
        guard data.count<=Self.limit else {throw TransferFailure.large}
        return data
    }
    static func decode(_ data:Data) throws -> Self {
        guard data.count<=limit else {throw TransferFailure.large}
        let value=try JSONDecoder().decode(Self.self,from:data)
        try value.validateContents()
        return value
    }
    // Revalidate in-memory previews and decoded receipts without allocating
    // another copy of the entire decoded library. Enforce the same byte limit.
    func validateLocal() throws {
        try Task.checkCancellation()
        _=try encode()
        try validateContents()
    }
    private func validateContents() throws {
        try Task.checkCancellation()
        guard format=="playlog-mobile",version==1,accounts.count<=200,
              Set(accounts.map(\.key)).count==accounts.count,
              Set(accounts.map(\.uid)).count==accounts.count,
              accounts.allSatisfy(\.valid),rows.count<=100_000 else {throw TransferFailure.invalid}
        var ids=Set<String>()
        ids.reserveCapacity(rows.count)
        for row in rows {
            try Task.checkCancellation()
            guard ids.insert(row.id).inserted,row.validHistoryEvent,row.rev<Int.max,row.deleted != true,!row.title.isEmpty,
                  !row.platform.isEmpty,row.end<253402300800,row.kind=="library" || row.end>row.start,
                  (0...100_000_000).contains(row.minutes ?? 0),row.title.count<=2000,
                  row.cover?.isEmpty != false || URL(string:row.cover ?? "")?.scheme=="https"
            else {throw TransferFailure.invalid}
        }
    }
}

enum TransferKey {
    static func row(_ id:String)->String {"row|"+id}
    static func account(_ uid:String)->String {"account|"+uid}
    static func alias(_ p:PortableAccount)->String {"alias|"+p.site.rawValue+"|"+p.alias}
    static func profile(_ id:PersonalIdentity)->String {
        "profile|"+String(id.platform.utf8.count)+"|"+id.platform+"|"+id.kind+"|"+id.value
    }
    static func shelf(_ id:String)->String {"shelf|"+id}
}

struct GameRelayHeader:Codable,Equatable {
    let session:UUID
    let turn:Int
    let recipient:UUID?
    let parent:Data?
}

struct TransferMerge {
    var profiles:[BrowserProfile]
    var events=[Session]()
    var changedAccounts=0
    var conflicts=[String]()
    var personal:PersonalBundle
    var changedPersonal=0
    var summary:String {"账号 \(changedAccounts) · 游戏与场次 \(events.count) · 个人资料与列表 \(changedPersonal) · 冲突 \(conflicts.count)"}

    // Only the shared comparison base may authorize updating an existing
    // record. In a relay, revisions belong to different local journals. The
    // previous values there were matched by content before invoking the merge.
    init(_ incoming:MobileTransfer,current:MobileTransfer,book:AccountLedger.Book,previous:MobileTransfer?,reappeared:Set<String>=[],
         independentRevisions:Bool=false,unlinked:Set<[String]>=[]) throws {
        guard previous==nil || previous?.device==incoming.device else {throw TransferFailure.invalid}
        // Pending receptions and older local snapshots can be decoded separately
        // from a fresh file import. Refuse ambiguous keys before building indexes.
        try book.validate()
        for packet in [current,incoming,previous].compactMap({$0}) {
            guard Set(packet.rows.map(\.id)).count==packet.rows.count,
                  Set(packet.personal.profiles.map(\.identity)).count==packet.personal.profiles.count else {
                throw TransferFailure.invalid
            }
        }
        profiles=book.accounts;personal=current.personal
        var blocked=unlinked
        if !unlinked.isEmpty {conflicts.append("账号关联已变化，已略过相关场次 · "+String(unlinked.count)+" 个账号")}
        var byKey=Dictionary(uniqueKeysWithValues:profiles.enumerated().map{([$0.element.site.rawValue,$0.element.alias],$0.offset)})
        for account in incoming.accounts {
            try Task.checkCancellation()
            let old=previous?.accounts.first{$0.uid==account.uid}
            if let old {
                let stale=(old.lastRead.flatMap {prior in account.lastRead.map{$0<prior}} ?? false)
                if old.key != account.key || stale {
                    blocked.insert(account.key);conflicts.append("账号身份或时间回退 · "+account.alias);continue
                }
            } else if previous?.accounts.contains(where:{$0.key==account.key})==true {
                blocked.insert(account.key);conflicts.append("账号标识已变更 · "+account.alias);continue
            }
            if let index=byKey[account.key] {
                let local=PortableAccount(profiles[index])
                if local.uid != account.uid || (local.externalID != nil && local.externalID != account.externalID) ||
                    (local.publicPlayerID != nil && account.publicPlayerID != nil && local.publicPlayerID != account.publicPlayerID) {
                    blocked.insert(account.key);conflicts.append("账号归属不同 · "+account.alias);continue
                }
                if local==account || old==account {continue}
                if local==old {profiles[index]=account.local(profiles[index]);changedAccounts+=1}
                else {conflicts.append("账号 · "+account.alias)}
            } else if old == nil && !current.accounts.contains(where:{$0.uid==account.uid}) &&
                !reappeared.contains(TransferKey.account(account.uid)) && !reappeared.contains(TransferKey.alias(account)) {
                byKey[account.key]=profiles.count
                profiles.append(account.local());changedAccounts+=1
            } else {blocked.insert(account.key);conflicts.append("已移除或重名 · "+account.alias)}
        }
        let localRows=Dictionary(uniqueKeysWithValues:current.rows.map{($0.id,$0)})
        let oldRows=Dictionary(uniqueKeysWithValues:(previous?.rows ?? []).map{($0.id,$0)})
        func same(_ a:Session?,_ b:Session) -> Bool {
            guard var copy=a else {return false}
            copy.rev=b.rev
            return copy==b
        }
        var knownLibrary=Set(current.rows.compactMap(\.libraryProductKey))
        for var row in incoming.rows {
            try Task.checkCancellation()
            let local=localRows[row.id], old=oldRows[row.id]
            if let old,!independentRevisions,row.rev < old.rev || (row.rev == old.rev && row != old) {
                throw TransferFailure.conflict
            }
            if same(local,row) || same(old,row) {continue}
            if blocked.contains([row.platform,row.account ?? ""]) {continue}
            if let local {
                // A paired device can update metadata but cannot repurpose an
                // existing library ID to another product or duplicate a sibling.
                guard same(old,local),local.platform==row.platform,local.kind==row.kind,local.account==row.account,
                      local.kind != "library" || local.appId == row.appId else {
                    conflicts.append("游戏或场次 · "+row.title);continue
                }
                if independentRevisions {
                    guard row.appId==local.appId,
                          row.kind != "library" || (row.minutes ?? -1) >= (local.minutes ?? -1) else {
                        conflicts.append("商品标识已变更或累计时长回退 · "+row.title)
                        continue
                    }
                }
                row.rev=local.rev
            } else {
                guard old==nil,!reappeared.contains(TransferKey.row(row.id)) else {conflicts.append("已在本机移除 · "+row.title);continue}
                if let key=row.libraryProductKey,!knownLibrary.insert(key).inserted {
                    conflicts.append("已有同账号商品 · "+row.title);continue
                }
                row.rev=0
            }
            events.append(row)
        }
        let indices=Dictionary(uniqueKeysWithValues:personal.profiles.enumerated().map{($0.element.identity,$0.offset)})
        let previousProfiles=Dictionary(uniqueKeysWithValues:(previous?.personal.profiles ?? []).map{($0.identity,$0)})
        for var p in incoming.personal.profiles {
            try Task.checkCancellation()
            let old=previousProfiles[p.identity]
            if old==p {continue}
            if let index=indices[p.identity] {
                let local=personal.profiles[index]
                if p==local {continue}
                let preservesHistory=Set(local.pastCompletions ?? []).isSubset(of:Set(p.pastCompletions ?? []))
                let preservesLast=Set(local.completionDates).isSubset(of:Set(p.completionDates)) ||
                    (!independentRevisions && local.status=="通关" && p.status=="通关")
                guard old==local,preservesHistory,preservesLast else {conflicts.append("个人档案 · "+p.identity.value);continue}
                if independentRevisions && (p.revision.isEmpty || p.revision==local.revision) {
                    p.revision=UUID().uuidString.replacingOccurrences(of:"-",with:"").lowercased()
                }
                personal.profiles[index]=p
            } else {
                guard old==nil,!reappeared.contains(TransferKey.profile(p.identity)) else {conflicts.append("已移除的个人档案");continue}
                if p.revision.isEmpty {p.revision=UUID().uuidString.replacingOccurrences(of:"-",with:"").lowercased()}
                personal.profiles.append(p)
            }
            changedPersonal+=1
        }
        for item in incoming.personal.shelves {
            try Task.checkCancellation()
            let old=previous?.personal.shelves.first{$0.id==item.id}
            if old==item || personal.shelves.contains(item) {continue}
            if personal.shelves.contains(where:{$0.id != item.id && PersonalIdentity.normalized($0.name)==PersonalIdentity.normalized(item.name)}) {
                conflicts.append("同名列表 · "+item.name);continue
            }
            if let i=personal.shelves.firstIndex(where:{$0.id==item.id}) {
                guard personal.shelves[i]==old else {conflicts.append("列表 · "+item.name);continue}
                personal.shelves[i]=item
            } else if old==nil && !reappeared.contains(TransferKey.shelf(item.id)) {personal.shelves.append(item)}
            else {conflicts.append("已移除列表 · "+item.name);continue}
            changedPersonal+=1
        }
    }
}
