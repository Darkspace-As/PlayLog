import SwiftUI
import UniformTypeIdentifiers
import CryptoKit

struct TransferFile:FileDocument {
    static var readableContentTypes:[UTType] {[.json]}
    var data:Data
    init(_ data:Data=Data()){self.data=data}
    init(configuration:ReadConfiguration) throws {
        guard let data=configuration.file.regularFileContents,data.count<=MobileTransfer.limit else {throw TransferFailure.large}
        self.data=data
    }
    func fileWrapper(configuration:WriteConfiguration) throws -> FileWrapper {FileWrapper(regularFileWithContents:data)}
}

/// Bound reads at the handle as well as at preflight. A dangling link must
/// not be treated as permission to create or replace a missing marker.
enum TransferDisk {
    private static func stream(_ url:URL,limit:Int,cancellable:Bool,
                               consume:(Data,Int) throws -> Void) throws -> Int? {
        let fm=FileManager.default
        let attributes:[FileAttributeKey:Any]
        do {attributes=try fm.attributesOfItem(atPath:url.path)}
        catch let e as NSError where e.domain==NSCocoaErrorDomain &&
            (e.code==NSFileReadNoSuchFileError || e.code==NSFileNoSuchFileError) {return nil}
        guard attributes[.type] as? FileAttributeType == .typeRegular,
              let size=(attributes[.size] as? NSNumber)?.intValue,size>0 else {throw TransferFailure.invalid}
        guard size<=limit else {throw TransferFailure.large}
        let file=try FileHandle(forReadingFrom:url)
        defer {try? file.close()}
        var offset=0
        while let bytes=try file.read(upToCount:min(size-offset+1,256*1024)),!bytes.isEmpty {
            if cancellable {try Task.checkCancellation()}
            guard bytes.count<=size-offset else {throw TransferFailure.changedFile}
            try consume(bytes,offset)
            offset+=bytes.count
        }
        let final=try fm.attributesOfItem(atPath:url.path)
        guard offset==size,final[.type] as? FileAttributeType == .typeRegular,
              final[.size] as? NSNumber == attributes[.size] as? NSNumber,
              final[.systemFileNumber] as? NSNumber == attributes[.systemFileNumber] as? NSNumber,
              final[.modificationDate] as? Date == attributes[.modificationDate] as? Date else {throw TransferFailure.changedFile}
        return offset
    }
    static func readIfPresent(_ url:URL,limit:Int,cancellable:Bool=true) throws -> Data? {
        var result=Data()
        let size=try stream(url,limit:limit,cancellable:cancellable) {bytes,_ in result.append(bytes)}
        return size==nil ? nil:result
    }
    // Verify the complete original without loading another full-size copy.
    // Only the marker for a write that already succeeded can defer cancellation.
    static func verify(_ url:URL,expected:Data?,cancellable:Bool=true) throws {
        let size=try stream(url,limit:expected?.count ?? 0,cancellable:cancellable) {bytes,offset in
            guard let expected else {throw TransferFailure.changedFile}
            let start=expected.startIndex+offset
            guard bytes==expected[start..<(start+bytes.count)] else {throw TransferFailure.changedFile}
        }
        guard size==expected?.count else {throw TransferFailure.changedFile}
    }
    static func read(_ url:URL,limit:Int) throws -> Data {
        guard let data=try readIfPresent(url,limit:limit) else {throw TransferFailure.offline}
        return data
    }
}

/// Local write-ahead receipt. Only digests are stored, never the exported file.
/// A crash may leave either the exact prior file or the intended replacement.
/// Once verified, narrow acceptance to the new file even if defaults are stale.
struct OutgoingReceipt {
    let url: URL
    let device: UUID

    private struct Marker: Codable {
        let device: UUID
        let previous: Data?
        let intended: Data
    }

    func permits(_ actual: Data?, legacy: Data?) throws -> Bool {
        guard let bytes=try TransferDisk.readIfPresent(url,limit:1024) else {
            // Only a fresh folder without a prior receipt may start empty.
            return actual == legacy
        }
        let marker = try JSONDecoder().decode(Marker.self, from: bytes)
        guard marker.device == device, marker.intended.count == 32,
              marker.previous.map({ $0.count == 32 }) ?? true else { throw TransferFailure.invalid }
        return actual == marker.previous || actual == marker.intended
    }

    func stage(previous: Data?, intended: Data) throws {
        guard intended.count==32,previous.map({$0.count==32}) ?? true else {throw TransferFailure.invalid}
        let marker = Marker(device: device, previous: previous, intended: intended)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(marker).write(to: url, options: [.atomic, .completeFileProtection])
    }

    func confirm(_ digest: Data) throws {
        if let bytes=try TransferDisk.readIfPresent(url,limit:1024) {
            let marker=try JSONDecoder().decode(Marker.self,from:bytes)
            guard marker.device==device,marker.previous==digest || marker.intended==digest else {
                throw TransferFailure.changedFile
            }
            if marker.previous==digest && marker.intended==digest {return}
        }
        try stage(previous: digest, intended: digest)
    }
}

/// File coordination callbacks may run outside the original Swift task.
/// Recheck the shared cancellation state before every new external operation.
final class TransferOperation:@unchecked Sendable {
    private let lock=NSLock()
    private var stopped=false
    func cancel() {
        lock.lock();defer {lock.unlock()}
        stopped=true
    }
    func check() throws {
        try Task.checkCancellation()
        lock.lock();defer {lock.unlock()}
        if stopped {throw CancellationError()}
    }
}

enum TransferFolder {
    static func fingerprint(_ data:Data)->Data {Data(SHA256.hash(data:data))}
    static func read(_ file:URL,limit:Int=MobileTransfer.limit,operation:TransferOperation?=nil) throws -> Data {
        try operation?.check()
        let values=try file.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey,.isSymbolicLinkKey,.ubiquitousItemDownloadingStatusKey,.ubiquitousItemHasUnresolvedConflictsKey])
        if values.ubiquitousItemHasUnresolvedConflicts==true {throw TransferFailure.conflict}
        if values.ubiquitousItemDownloadingStatus == .notDownloaded {
            try FileManager.default.startDownloadingUbiquitousItem(at:file);throw TransferFailure.offline
        }
        guard values.isRegularFile==true,values.isSymbolicLink != true else {throw TransferFailure.invalid}
        guard let size=values.fileSize,size<=limit else {throw TransferFailure.large}
        var problem:NSError?
        var result:Result<Data,Error> = .failure(TransferFailure.offline)
        NSFileCoordinator().coordinate(readingItemAt:file,options:[],error:&problem) {url in
            result=Result {
                try operation?.check()
                return try TransferDisk.read(url,limit:limit)
            }
        }
        if let problem {throw problem}
        try operation?.check()
        let data=try result.get()
        guard data.count<=limit else {throw TransferFailure.large}
        return data
    }

    static func exchange(_ bookmark:Data,packet:MobileTransfer,previous:Data?,receipt:OutgoingReceipt,
                         operation:TransferOperation=TransferOperation()) throws -> ([MobileTransfer],Int,Data) {
        try operation.check()
        var stale=false
        let root=try URL(resolvingBookmarkData:bookmark,options:[],relativeTo:nil,bookmarkDataIsStale:&stale)
        guard !stale,root.startAccessingSecurityScopedResource() else {throw TransferFailure.permission}
        defer {root.stopAccessingSecurityScopedResource()}
        return try exchange(in:root,packet:packet,previous:previous,receipt:receipt,operation:operation)
    }

    static func exchange(in root:URL,packet:MobileTransfer,previous:Data?=nil,receipt:OutgoingReceipt?=nil,
                         operation:TransferOperation=TransferOperation()) throws -> ([MobileTransfer],Int,Data) {
        try operation.check()
        let fm=FileManager.default
        let own=root.appendingPathComponent(packet.fileName)
        let files=try fm.contentsOfDirectory(at:root,includingPropertiesForKeys:nil)
        let encoded=try packet.encode()
        let digest=fingerprint(encoded)
        guard receipt == nil || receipt?.device == packet.device else {throw TransferFailure.invalid}
        _=try MobileTransfer.decode(encoded)
        var problem:NSError?
        var result:Result<Void,Error> = .failure(TransferFailure.offline)
        try operation.check()
        NSFileCoordinator().coordinate(writingItemAt:own,options:.forReplacing,error:&problem){url in
            result=Result {
                try operation.check()
                var actual: Data?
                if fm.fileExists(atPath:url.path) {
                    let values=try url.resourceValues(forKeys:[.isSymbolicLinkKey,.isRegularFileKey,.fileSizeKey,.ubiquitousItemHasUnresolvedConflictsKey,.ubiquitousItemDownloadingStatusKey])
                    if values.ubiquitousItemDownloadingStatus == .notDownloaded {
                        try fm.startDownloadingUbiquitousItem(at:url)
                        throw TransferFailure.offline
                    }
                    guard values.isRegularFile==true,values.isSymbolicLink != true,values.ubiquitousItemHasUnresolvedConflicts != true,
                          (values.fileSize ?? Int.max)<=MobileTransfer.limit else {throw TransferFailure.conflict}
                }
                if let prior=try TransferDisk.readIfPresent(url,limit:MobileTransfer.limit) {
                    if prior==encoded {
                        if let receipt {
                            // An identical file can be adopted on first use. Never
                            // overwrite a damaged or foreign pending receipt.
                            guard try receipt.permits(digest,legacy:previous ?? digest) else {throw TransferFailure.changedFile}
                            try operation.check()
                            try receipt.confirm(digest)
                        }
                        return
                    }
                    actual=fingerprint(prior)
                    guard try MobileTransfer.decode(prior).device==packet.device else {throw TransferFailure.conflict}
                }
                if let receipt {
                    guard try receipt.permits(actual,legacy:previous) else {throw TransferFailure.changedFile}
                    try operation.check()
                    try receipt.stage(previous:actual,intended:digest)
                } else if actual != nil && actual != previous { throw TransferFailure.changedFile }
                try operation.check()
                try encoded.write(to:url,options:.atomic)
                guard try TransferDisk.read(url,limit:MobileTransfer.limit)==encoded else {throw TransferFailure.conflict}
                try receipt?.confirm(digest)
            }
        }
        if let problem {throw problem}
        try result.get()
        try operation.check()
        var peers=[MobileTransfer](),skipped=0,bytes=0
        let ordered=files.sorted{$0.lastPathComponent<$1.lastPathComponent}
        for file in ordered where file.lastPathComponent.hasPrefix("PlayLog-") && file.pathExtension=="json" && file.lastPathComponent != packet.fileName {
            try operation.check()
            guard UUID(uuidString:String(file.deletingPathExtension().lastPathComponent.dropFirst(8))) != nil else {continue}
            do {
                guard peers.count<12,bytes<48_000_000 else {throw TransferFailure.large}
                let data=try read(file,limit:min(MobileTransfer.limit,48_000_000-bytes),operation:operation)
                guard data.count<=48_000_000-bytes else {throw TransferFailure.large}
                bytes+=data.count
                let peer=try MobileTransfer.decode(data)
                guard peer.fileName==file.lastPathComponent,peer.device != packet.device else {throw TransferFailure.invalid}
                peers.append(peer)
            } catch is CancellationError {throw CancellationError()}
            catch {skipped+=1}
        }
        try operation.check()
        return (peers,skipped,digest)
    }
}

/// Private, device-local replay metadata. Never retain omitted profiles, names,
/// notes, artwork or sessions here. A missing row is not consent to re-import it.
struct PeerCheckpoint:Codable {
    static let limit=24_000_000
    static let window=32
    let recent:[Data]
    let omitted:[String:Int]

    init(digest:Data) throws {
        guard digest.count==32 else {throw TransferFailure.invalid}
        recent=[digest];omitted=[:]
    }

    private init(recent:[Data],omitted:[String:Int]) {
        self.recent=recent;self.omitted=omitted
    }
    var valid:Bool {
        (1...Self.window).contains(recent.count) && recent.allSatisfy{$0.count==32} &&
        Set(recent).count==recent.count && omitted.count<=150_000 &&
        omitted.allSatisfy{$0.key.utf8.count==44 && Data(base64Encoded:$0.key)?.count==32 && $0.value>=0}
    }
    func advancing(from previous:MobileTransfer,to incoming:MobileTransfer,digest:Data,
                   hash:(Data)->Data) throws -> (Self,Set<String>) {
        guard previous.device==incoming.device,digest.count==32 else {throw TransferFailure.invalid}
        if digest==recent.first {return (self,[])}
        guard !recent.contains(digest) else {throw TransferFailure.changedPeer}
        var missing=omitted
        var restored=Set<String>()
        func key(_ name:String)->String {hash(Data((incoming.device.uuidString+"|"+name).utf8)).base64EncodedString()}
        func compare<T>(_ old:[T],_ next:[T],id:(T)->String,revision:(T)->Int={_ in 0}) {
            let ids=Set(next.map(id))
            for item in old where !ids.contains(id(item)) {
                missing[key(id(item))]=revision(item)
            }
            if !omitted.isEmpty {
                let oldIDs=Set(old.map(id))
                for item in next where !oldIDs.contains(id(item)) {
                    let name=id(item),hashed=key(name)
                    if missing.removeValue(forKey:hashed) != nil {restored.insert(name)}
                }
            }
        }
        compare(previous.rows,incoming.rows,id:{TransferKey.row($0.id)},revision:{$0.rev})
        compare(previous.accounts,incoming.accounts,id:{TransferKey.account($0.uid)})
        compare(previous.accounts,incoming.accounts,id:{TransferKey.alias($0)})
        compare(previous.personal.profiles,incoming.personal.profiles,id:{TransferKey.profile($0.identity)})
        compare(previous.personal.shelves,incoming.personal.shelves,id:{TransferKey.shelf($0.id)})
        guard missing.count<=150_000 else {throw TransferFailure.large}
        return (Self(recent:Array(([digest]+recent).prefix(Self.window)),omitted:missing),restored)
    }
}

/// Stage both sides of a baseline transition. If power fails during either
/// atomic replacement, the actual legacy packet determines which side applies.
struct PeerCheckpointStore {
    let url:URL
    let device:UUID
    private struct Marker:Codable {
        let version:Int
        let device:UUID
        let states:[PeerCheckpoint]
    }
    func read(digest:Data,required:Bool) throws -> PeerCheckpoint {
        guard let data=try TransferDisk.readIfPresent(url,limit:PeerCheckpoint.limit) else {
            guard !required else {throw TransferFailure.changedPeer}
            return try PeerCheckpoint(digest:digest)
        }
        let marker=try JSONDecoder().decode(Marker.self,from:data)
        guard marker.version==1,marker.device==device,(1...2).contains(marker.states.count),
              marker.states.allSatisfy(\.valid),
              Set(marker.states.compactMap{$0.recent.first}).count==marker.states.count,
              let found=marker.states.first(where:{$0.recent.first==digest}) else {throw TransferFailure.changedPeer}
        return found
    }
    func stage(previous:PeerCheckpoint?,next:PeerCheckpoint) throws {
        let states=previous.flatMap{$0.recent.first==next.recent.first ? nil:[$0,next]} ?? [next]
        guard states.allSatisfy(\.valid) else {throw TransferFailure.invalid}
        let bytes=try JSONEncoder().encode(Marker(version:1,device:device,states:states))
        guard bytes.count<=PeerCheckpoint.limit else {throw TransferFailure.large}
        try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try bytes.write(to:url,options:[.atomic,.completeFileProtection])
    }
}

/// A separate, opt-in file exchange. One explicit reply per turn. The legacy
/// v1 snapshot and watched-folder transport never see these documents.
struct GameRelay:Codable {
    typealias Header=GameRelayHeader
    private struct Document:Codable {let payload:GameRelay;let checksum:Data}
    var format="playlog-game-relay"
    var version=1
    let header:Header
    var changes:MobileTransfer
    var name:String {"GameExchange-\(changes.label)-\(header.turn)"}

    static func bytes<T:Encodable>(_ value:T) throws -> Data {
        let encoder=JSONEncoder()
        encoder.outputFormatting=[.sortedKeys,.withoutEscapingSlashes]
        return try encoder.encode(value)
    }
    func encode() throws -> Data {
        let digest=TransferFolder.fingerprint(try Self.bytes(self))
        let data=try Self.bytes(Document(payload:self,checksum:digest))
        guard data.count<=MobileTransfer.limit else {throw TransferFailure.large}
        return data
    }
    static func decode(_ data:Data) throws -> Self {
        guard data.count<=MobileTransfer.limit else {throw TransferFailure.large}
        let file=try JSONDecoder().decode(Document.self,from:data)
        let item=file.payload
        guard try TransferFolder.fingerprint(Self.bytes(item))==file.checksum,
              item.format=="playlog-game-relay",item.version==1,
              (1..<Int.max).contains(item.header.turn),
              item.header.turn==1
                ? item.header.recipient==nil && item.header.parent==nil
                : item.header.recipient != nil && item.header.parent?.count==32 else {throw TransferFailure.invalid}
        try item.changes.validateLocal()
        return item
    }

    /// Hash actual content, excluding revisions assigned independently when
    /// importing a session or profile. A reply can acknowledge an empty diff.
    struct Index:Codable {
        var entries=[String:Data]()
        private func key(_ id:String)->String {
            TransferFolder.fingerprint(Data(id.utf8)).base64EncodedString()
        }
        var valid:Bool {
            entries.count<=150_000 && entries.allSatisfy{
                $0.key.utf8.count==44 && Data(base64Encoded:$0.key)?.count==32 && $0.value.count==32
            }
        }
        func contains(_ id:String)->Bool {entries[key(id)] != nil}
        private func identity(_ profile:PortableAccount) throws -> Data {
            TransferFolder.fingerprint(try GameRelay.bytes([profile.uid,profile.externalID,profile.publicPlayerID]))
        }
        func unlinked(_ peer:MobileTransfer,current:MobileTransfer) throws -> Set<[String]> {
            let provided=Set(peer.accounts.map(\.key))
            var local=[[String]:Data]()
            for profile in current.accounts {local[profile.key]=try identity(profile)}
            var checked=Set<[String]>(),blocked=Set<[String]>()
            for row in peer.rows {
                guard let alias=row.account,!alias.isEmpty else {continue}
                let pair=[row.platform,alias]
                guard !provided.contains(pair),checked.insert(pair).inserted else {continue}
                let prior=entries[key("alias|"+row.platform+"|"+alias)]
                if prior != local[pair] {blocked.insert(pair)}
            }
            return blocked
        }
        func verifyOwners(_ accounts:[PortableAccount]) throws {
            for profile in accounts {
                let alias=key(TransferKey.alias(profile))
                if let known=entries[alias],try identity(profile) != known {throw TransferFailure.conflict}
            }
        }
        // A legacy link has no child list. Only a known, unchanged parent
        // proves that its products, challenges and completions still exist.
        func verifyCoverage(_ current:MobileTransfer,legacy:Bool) throws {
            try verifyOwners(current.accounts)
            var missing=Set(entries.keys)
            func visit(_ id:String) throws -> Data? {
                try Task.checkCancellation()
                let k=key(id)
                missing.remove(k)
                return entries[k]
            }
            for row in current.rows {_=try visit(TransferKey.row(row.id))}
            for shelf in current.personal.shelves {_=try visit(TransferKey.shelf(shelf.id))}
            for account in current.accounts {
                _=try visit(TransferKey.alias(account))
                if let old=try visit(TransferKey.account(account.uid)),legacy,
                   try TransferFolder.fingerprint(GameRelay.bytes(account)) != old {throw TransferFailure.conflict}
            }
            for profile in current.personal.profiles {
                if let old=try visit(TransferKey.profile(profile.identity)),legacy {
                    var content=profile;content.revision=""
                    guard try TransferFolder.fingerprint(GameRelay.bytes(content))==old else {throw TransferFailure.conflict}
                }
            }
            guard missing.isEmpty else {throw TransferFailure.conflict}
        }
        mutating func filter(_ packet:MobileTransfer,changed:Bool) throws -> MobileTransfer {
            func include<T:Encodable>(_ id:String,_ value:T) throws -> Bool {
                try Task.checkCancellation()
                let k=key(id),digest=TransferFolder.fingerprint(try GameRelay.bytes(value))
                let different=entries[k] != digest
                if changed {entries[k]=digest}
                return different==changed
            }
            var result=packet
            result.rows=try packet.rows.filter {row in
                var content=row;content.rev=1
                return try include(TransferKey.row(row.id),content)
            }
            result.accounts=try packet.accounts.filter {
                if changed {entries[key(TransferKey.alias($0))]=try identity($0)}
                return try include(TransferKey.account($0.uid),$0)
            }
            result.personal.profiles=try packet.personal.profiles.filter {profile in
                var content=profile;content.revision=""
                return try include(TransferKey.profile(profile.identity),content)
            }
            result.personal.shelves=try packet.personal.shelves.filter {
                try include(TransferKey.shelf($0.id),$0)
            }
            guard entries.count<=150_000 else {throw TransferFailure.large}
            return result
        }
    }

    /// Local-only provenance. A manually staged resend can never become an
    /// automatic upload. A nil parent is permitted only for initial creation.
    struct CloudReceipt:Codable {
        let approval:Data
        let expected:Data?
        let children:[Data]
        var observed:Bool?
        // Only a committed inbound cloud turn can retire this exact receipt.
        var acceptedTransaction:UUID?
        func matches(_ token:Data)->Bool {
            token.count==48 && TransferFolder.fingerprint(token)==approval
        }
        // An account or a personal profile is transferred as one record.
        // Protect individual products, challenges and completion history too.
        static func members(_ packet:MobileTransfer) throws -> Set<Data> {
            var known=Set<Data>()
            func include(_ parts:[String]) throws {
                try Task.checkCancellation()
                guard known.count<80_000 else {throw TransferFailure.large}
                known.insert(TransferFolder.fingerprint(try GameRelay.bytes(parts)))
            }
            for account in packet.accounts {
                for game in account.games {try include(["game",account.uid,game.id])}
            }
            for profile in packet.personal.profiles {
                let key=TransferKey.profile(profile.identity)
                for challenge in profile.challenges {try include(["challenge",key,challenge.id])}
                for date in profile.completionDates {try include(["completion",key,String(date)])}
            }
            return known
        }
        // Keep manual transfers available past the automated child limit.
        // In that case the stricter legacy parent check remains in force.
        static func manualMembers(_ packet:MobileTransfer,previous:[Data]=[]) throws -> [Data]? {
            do {
                let all=try members(packet).union(previous)
                guard all.count<=80_000 else {return nil}
                return all.sorted{$0.lexicographicallyPrecedes($1)}
            } catch TransferFailure.large {return nil}
        }
        init(binding:Data,expected:Data?,local:MobileTransfer) throws {
            self.approval=TransferFolder.fingerprint(binding);self.expected=expected
            children=try Self.members(local).sorted{$0.lexicographicallyPrecedes($1)}
        }
    }
    struct CloudGrant {
        let binding:Data
        let authorize:@Sendable () throws -> Void
        func check() throws {
            try Task.checkCancellation()
            try authorize()
            try Task.checkCancellation()
        }
    }
    struct Link:Codable {
        let owner:UUID
        let session:UUID
        let partner:UUID?
        let turn:Int
        let head:Data
        var index:Index
        let resend:GameRelay?
        var cloud:CloudReceipt?
        // Local only. Optional so v1 state checksums and relay bytes survive.
        var manualChildren:[Data]?
        var children:[Data]? {cloud?.children ?? manualChildren}
        var waiting:Bool {resend != nil}
        private func challenge(_ nonce:Data) throws -> Data {
            guard let partner,partner != owner,turn>=2,nonce.count==16 else {throw TransferFailure.permission}
            let fields=["playlog.games.mailbox.v1",owner.uuidString,partner.uuidString,
                        session.uuidString,String(turn),head.base64EncodedString(),nonce.base64EncodedString()]
            return nonce+TransferFolder.fingerprint(try GameRelay.bytes(fields))
        }
        func binding() throws -> Data {
            // Each explicit endpoint configuration has a distinct nonce. A new
            // endpoint cannot claim a pending upload staged under old consent.
            try challenge(withUnsafeBytes(of:UUID().uuid){Data($0)})
        }
        func accepts(_ token:Data) throws -> Bool {
            guard token.count==48 else {return false}
            if cloud?.matches(token)==true {return true}
            return try challenge(Data(token.prefix(16)))==token
        }
    }
    struct State:Codable {
        var version=1
        var link:Link?
        var retired=[UUID]()
        func validate(owner:UUID) throws {
            guard version==1,retired.count<=4096,Set(retired).count==retired.count else {throw TransferFailure.invalid}
            guard let link else {return}
            guard link.owner==owner,!retired.contains(link.session),link.partner != owner,
                  link.head.count==32,(1..<Int.max).contains(link.turn),link.index.valid,
                  link.partner != nil || (link.turn==1 && link.waiting) else {throw TransferFailure.invalid}
            if let children=link.children {
                guard link.cloud==nil || link.manualChildren==nil,children.count<=80_000,
                      children.allSatisfy({$0.count==32}),Set(children).count==children.count else {
                    throw TransferFailure.invalid
                }
            }
            if let cloud=link.cloud {
                guard cloud.approval.count==32,link.partner != nil,link.turn>=3,
                      link.waiting ? cloud.acceptedTransaction==nil : cloud.observed != true,
                      cloud.expected.map({$0.count==32}) ?? true,
                      link.waiting ? (cloud.expected==nil || cloud.expected==link.resend?.header.parent)
                                   : cloud.expected==link.head else {throw TransferFailure.invalid}
            }
            if let packet=link.resend {
                let data=try packet.encode()
                _=try GameRelay.decode(data)
                guard packet.changes.device==owner,packet.header.session==link.session,
                      packet.header.turn==link.turn,packet.header.recipient==link.partner,
                      TransferFolder.fingerprint(data)==link.head else {throw TransferFailure.invalid}
            }
        }
        func draft(_ local:MobileTransfer) throws -> GameRelay {
            try validate(owner:local.device)
            guard retired.count<4096 else {throw TransferFailure.large}
            if let resend=link?.resend {return resend}
            try local.validateLocal()
            var next=link?.index ?? Index()
            let diff=try next.filter(local,changed:true)
            if let link,try !link.index.unlinked(diff,current:local).isEmpty {throw TransferFailure.conflict}
            let header=Header(session:link?.session ?? UUID(),turn:(link?.turn ?? 0)+1,
                              recipient:link?.partner,parent:link?.head)
            let outgoing=GameRelay(header:header,changes:diff)
            _=try outgoing.encode()
            return outgoing
        }
        func advancing(_ packet:GameRelay,owner:UUID,sending:Bool) throws -> Self {
            try validate(owner:owner)
            let data=try packet.encode()
            _=try GameRelay.decode(data)
            let header=packet.header,source=packet.changes.device
            guard retired.count<4096,!retired.contains(header.session),sending==(source==owner),
                  sending ? header.recipient==link?.partner : header.recipient==(link==nil ? nil:owner)
            else {throw TransferFailure.permission}
            if let link {
                guard link.waiting != sending,header.session==link.session,header.turn==link.turn+1,
                      header.parent==link.head,sending || link.partner==nil || link.partner==source
                else {throw TransferFailure.changedPeer}
            } else if header.turn != 1 {throw TransferFailure.changedPeer}
            var next=link?.index ?? Index()
            _=try next.filter(packet.changes,changed:true)
            var result=self
            result.link=Link(owner:owner,session:header.session,partner:sending ? header.recipient:source,
                             turn:header.turn,head:TransferFolder.fingerprint(data),index:next,
                             resend:sending ? packet:nil)
            return result
        }

        /// Reconstruct a comparison base solely from matching local facts.
        /// Local deletions stay protected even when a changed record returns.
        func comparison(_ peer:MobileTransfer,current:MobileTransfer) throws -> (MobileTransfer,Set<String>) {
            var index=link?.index ?? Index()
            let touchedRows=Set(peer.rows.map(\.id))
            let touchedProfiles=Set(peer.personal.profiles.map(\.identity))
            let touchedShelves=Set(peer.personal.shelves.map(\.id))
            let touchedAccounts=Set(peer.accounts.map(\.uid))
            let aliases=Set(peer.accounts.map(\.key))
            var touched=current
            touched.rows.removeAll{!touchedRows.contains($0.id)}
            touched.personal.profiles.removeAll{!touchedProfiles.contains($0.identity)}
            touched.personal.shelves.removeAll{!touchedShelves.contains($0.id)}
            touched.accounts.removeAll{!touchedAccounts.contains($0.uid) && !aliases.contains($0.key)}
            let same=try index.filter(touched,changed:false)
            var known=Set<String>()
            func protect(_ id:String) {if index.contains(id) {known.insert(id)}}
            for row in peer.rows {protect(TransferKey.row(row.id))}
            for profile in peer.accounts {
                protect(TransferKey.account(profile.uid));protect(TransferKey.alias(profile))
            }
            for profile in peer.personal.profiles {protect(TransferKey.profile(profile.identity))}
            for shelf in peer.personal.shelves {protect(TransferKey.shelf(shelf.id))}
            let previous=MobileTransfer(device:peer.device,accounts:same.accounts,rows:same.rows,personal:same.personal)
            return (previous,known)
        }
        func closing() throws -> Self {
            guard let link,retired.count<4096 else {throw TransferFailure.stalePreview}
            var result=self;result.retired.append(link.session);result.link=nil
            return result
        }
    }

    struct Store {
        var url=URL.applicationSupportDirectory.appendingPathComponent("game-relay.v1.json")
        private let limit=44_000_000
        private struct File:Codable {let state:State;let checksum:Data}
        private var marker:URL {url.appendingPathExtension("known")}
        /// Record and outbox advance together, before presenting the exporter.
        /// A cancelled or failed export can be reissued byte for byte.
        func read(owner:UUID) throws -> State {
            guard let data=try TransferDisk.readIfPresent(url,limit:limit) else {
                guard try TransferDisk.readIfPresent(marker,limit:64)==nil else {throw TransferFailure.changedPeer}
                return State()
            }
            let file=try JSONDecoder().decode(File.self,from:data)
            guard try file.checksum==TransferFolder.fingerprint(GameRelay.bytes(file.state)) else {
                throw TransferFailure.changedPeer
            }
            try file.state.validate(owner:owner)
            return file.state
        }
        fileprivate struct Publication:Sendable {
            let destination:URL
            let data:Data
        }
        fileprivate func prepare(_ next:State,replacing old:State,owner:UUID) throws -> Publication {
            try Task.checkCancellation()
            try next.validate(owner:owner)
            guard try GameRelay.bytes(read(owner:owner))==GameRelay.bytes(old) else {throw TransferFailure.stalePreview}
            let digest=TransferFolder.fingerprint(try GameRelay.bytes(next))
            let data=try GameRelay.bytes(File(state:next,checksum:digest))
            guard data.count<=limit else {throw TransferFailure.large}
            try Task.checkCancellation()
            return Publication(destination:url,data:data)
        }
        // Publish only after a successful CAS. An asynchronous preparation
        // additionally requires an unchanged source and a live host grant.
        fileprivate func publish(_ value:Publication) throws {
            guard value.destination==url else {throw TransferFailure.stalePreview}
            try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
            try value.data.write(to:url,options:[.atomic,.completeFileProtection])
            if !FileManager.default.fileExists(atPath:marker.path) {
                try Data([1]).write(to:marker,options:[.atomic,.completeFileProtection])
            }
        }
        func commit(_ next:State,replacing old:State,owner:UUID) throws {
            try publish(prepare(next,replacing:old,owner:owner))
        }
    }
}

/// Before changing multiple stores, retain the exact accepted source. A replay
/// is a fresh merge against current data, never a replacement of the archive.
struct PendingReception:Codable {
    let packet:MobileTransfer
    let folderID:String?
    let paired:Bool
    var transaction:UUID?
    var authorization:UUID?
    var relay:GameRelayHeader?
    var keepExisting:Bool?
    var relayDigest:Data?
    enum Step:Int,Codable {
        case accounts=1,journal=2,personal=3
        var caution:String {
            let store:String
            switch self {
            case .accounts:store="账号"
            case .journal:store="游戏库"
            case .personal:store="个人资料"
            }
            return store+"写入时中断，结果尚未确认。继续将保留本机"+store+"，跳过该项。建议先另存原接收文件。"
        }
        var label:String {
            switch self {
            case .accounts:return "账号已核对，继续核对游戏库和个人资料。"
            case .journal:return "游戏库已核对，继续核对个人资料。"
            case .personal:return "个人资料已核对，继续核对接收回执。"
            }
        }
    }
    var through:Step?
    // Derived only from the separate local intent, never accepted in a packet.
    var uncertain:Step?
    var caution:String? {uncertain?.caution}
    func finished(_ step:Step)->Bool {(through?.rawValue ?? 0)>=step.rawValue}

    func matches(_ other:Self) throws -> Bool {
        guard transaction==other.transaction,authorization==other.authorization,
              folderID==other.folderID,paired==other.paired,through==other.through,uncertain==other.uncertain,relay==other.relay,
              keepExisting==other.keepExisting,relayDigest==other.relayDigest else {return false}
        return try packet.encode()==other.packet.encode()
    }
    func mayResume(enabled:Bool,folder:String?,authorization:UUID?) -> Bool {
        paired && enabled && folder != nil && folder==folderID && self.authorization==authorization
    }
}

struct ReceptionStore {
    var url:URL = URL.applicationSupportDirectory.appendingPathComponent("mobile-reception.v1.json")
    private struct Progress:Codable {let transaction:UUID;let through:PendingReception.Step}
    private func marker(_ id:UUID)->URL {url.appendingPathExtension(id.uuidString+".step")}
    private func intent(_ id:UUID)->URL {url.appendingPathExtension(id.uuidString+".writing")}
    // The cursor is private to one ordered receive. Its in-memory bytes
    // represent the exact durable source, including legacy JSON formatting.
    struct Cursor:Sendable {
        fileprivate let bytes:Data
        fileprivate(set) var operation:PendingReception
    }
    private func progress(_ id:UUID,writing:Bool=false,cancellable:Bool=true) throws -> PendingReception.Step? {
        let file=writing ? intent(id):marker(id)
        guard let data=try TransferDisk.readIfPresent(file,limit:512,cancellable:cancellable) else {return nil}
        let stored=try JSONDecoder().decode(Progress.self,from:data)
        guard stored.transaction==id else {throw TransferFailure.invalid}
        return stored.through
    }
    private func existing() throws -> Cursor? {
        guard let bytes=try TransferDisk.readIfPresent(url,limit:MobileTransfer.limit+2048) else {return nil}
        var item=try JSONDecoder().decode(PendingReception.self,from:bytes)
        try item.packet.validateLocal()
        guard item.through==nil,item.uncertain==nil,!item.paired || item.folderID != nil,
              item.relay==nil || (!item.paired && item.folderID==nil && item.transaction != nil) else {throw TransferFailure.invalid}
        if let id=item.transaction {
            item.through=try progress(id)
            item.uncertain=try progress(id,writing:true)
            if let step=item.uncertain,item.finished(step) {throw TransferFailure.invalid}
        }
        return Cursor(bytes:bytes,operation:item)
    }
    func read() throws -> PendingReception? {try existing()?.operation}
    static func prepare(_ item:PendingReception) throws -> Cursor {
        guard item.through==nil,item.uncertain==nil else {throw TransferFailure.stalePreview}
        try item.packet.validateLocal()
        let encoder=JSONEncoder()
        encoder.outputFormatting=[.sortedKeys,.withoutEscapingSlashes]
        let bytes=try encoder.encode(item)
        guard bytes.count<=MobileTransfer.limit+2048 else {throw TransferFailure.large}
        return Cursor(bytes:bytes,operation:item)
    }
    func start(_ cursor:Cursor) throws {
        try Task.checkCancellation()
        guard cursor.operation.through==nil,try read()==nil else {throw TransferFailure.unfinished}
        if let id=cursor.operation.transaction {
            guard try progress(id)==nil,try progress(id,writing:true)==nil else {throw TransferFailure.stalePreview}
        }
        try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try cursor.bytes.write(to:url,options:[.atomic,.completeFileProtection])
    }
    @discardableResult func begin(_ item:PendingReception) throws -> Cursor {
        if let prior=try existing() {
            guard try prior.operation.matches(item) else {throw TransferFailure.unfinished}
            return prior
        }
        let cursor=try Self.prepare(item)
        try start(cursor)
        return cursor
    }
    private func verify(_ cursor:Cursor,cancellable:Bool) throws {
        do {try TransferDisk.verify(url,expected:cursor.bytes,cancellable:cancellable)}
        catch TransferFailure.changedFile {throw TransferFailure.stalePreview}
        catch TransferFailure.large {throw TransferFailure.stalePreview}
        try verifyProgress(cursor,cancellable:cancellable)
    }
    private func verifyProgress(_ cursor:Cursor,cancellable:Bool) throws {
        guard let id=cursor.operation.transaction else {return}
        guard try progress(id,cancellable:cancellable)==cursor.operation.through,
              try progress(id,writing:true,cancellable:cancellable)==cursor.operation.uncertain else {
            throw TransferFailure.stalePreview
        }
    }
    // Reserve the small protected step file before touching the actual store.
    // Promotion uses a same-directory rename, so even a failed rename leaves
    // the prior step and an explicit "outcome unknown" for manual review.
    func perform(_ cursor:inout Cursor,step:PendingReception.Step,write:() throws -> Void) throws {
        try Task.checkCancellation()
        guard let id=cursor.operation.transaction else {try write();return}
        guard cursor.operation.uncertain==nil,!cursor.operation.finished(step) else {throw TransferFailure.stalePreview}
        try verifyProgress(cursor,cancellable:true)
        let file=intent(id)
        try JSONEncoder().encode(Progress(transaction:id,through:step))
            .write(to:file,options:[.atomic,.completeFileProtection])
        cursor.operation.uncertain=step
        do {
            try Task.checkCancellation()
            try write()
        } catch {
            // The personal cache can fail verification *after* setting its
            // defaults. That outcome is ambiguous, unlike a pre-write failure.
            if step == .personal,(error as? SyncProblem) == .rejected {throw error}
            // If cleanup fails, retain the conservative review path.
            if (try? verifyProgress(cursor,cancellable:false)) != nil,
               (try? FileManager.default.removeItem(at:file)) != nil {cursor.operation.uncertain=nil}
            throw error
        }
        try promote(&cursor,cancellable:false)
    }
    func preserveReviewedStore(_ cursor:inout Cursor) throws {
        try Task.checkCancellation()
        try promote(&cursor,cancellable:true)
    }
    private func promote(_ cursor:inout Cursor,cancellable:Bool) throws {
        guard let id=cursor.operation.transaction,let step=cursor.operation.uncertain else {throw TransferFailure.stalePreview}
        try verify(cursor,cancellable:cancellable)
        if cancellable {try Task.checkCancellation()}
        guard rename(intent(id).path,marker(id).path)==0 else {
            throw NSError(domain:NSPOSIXErrorDomain,code:Int(errno))
        }
        cursor.operation.through=step
        cursor.operation.uncertain=nil
    }
    // A cancelled task must still mark an already durable store. Never
    // advance a replaced source, a different transaction or a newer step.
    func markCommitted(_ cursor:inout Cursor,through step:PendingReception.Step) throws {
        guard let id=cursor.operation.transaction else {return}
        guard cursor.operation.uncertain==nil,!cursor.operation.finished(step) else {throw TransferFailure.stalePreview}
        try verify(cursor,cancellable:false)
        try JSONEncoder().encode(Progress(transaction:id,through:step))
            .write(to:marker(id),options:[.atomic,.completeFileProtection])
        cursor.operation.through=step
    }
    func advance(_ item:PendingReception,through step:PendingReception.Step) throws -> PendingReception {
        guard item.transaction != nil else {return item}
        guard var cursor=try existing(),try cursor.operation.matches(item) else {throw TransferFailure.stalePreview}
        try markCommitted(&cursor,through:step)
        return cursor.operation
    }
    func complete(_ cursor:Cursor) throws {
        try verify(cursor,cancellable:true)
        try remove(cursor.operation.transaction)
    }
    func complete(expected:PendingReception?=nil) throws {
        if let expected {
            guard let current=try read(),try current.matches(expected) else {throw TransferFailure.stalePreview}
        }
        try remove(expected?.transaction)
    }
    private func remove(_ transaction:UUID?) throws {
        do {try FileManager.default.removeItem(at:url)}
        catch let error as CocoaError where error.code == .fileNoSuchFile {}
        if let id=transaction {
            try? FileManager.default.removeItem(at:marker(id))
            try? FileManager.default.removeItem(at:intent(id))
        }
    }
}

@MainActor final class FolderSync:ObservableObject {
    // Bookmarks, outgoing receipts and interrupted transfers are device-wide.
    static let shared=FolderSync()
    static let pairingRevoked=Notification.Name("PlayLog.GameRelayPairingRevoked")
    private func invalidateCloudPairing(_ prior:GameRelay.Link?) {
        guard let prior,prior.turn>=2,prior.partner != nil else {return}
        NotificationCenter.default.post(name:Self.pairingRevoked,object:nil)
    }
    private var nextAutomatic:ContinuousClock.Instant?
    @Published var peers:[MobileTransfer]=[]
    @Published var status=""
    @Published var working=false
    @Published private(set) var progress=""
    @Published private(set) var reports=[UUID:String]()
    private var operation:TransferOperation?
    private var cleanupAfterStop:URL?
    @Published var last:Date?
    @Published var enabled=UserDefaults.standard.data(forKey:"playlog.folder") != nil
    @Published var changed=0
    private let reception=ReceptionStore()
    @Published private(set) var recoveryStatus=""
    @Published private(set) var needsRecovery=FileManager.default.fileExists(atPath:ReceptionStore().url.path)
    private var folderID:String? {
        guard let raw=UserDefaults.standard.string(forKey:"playlog.folder.id"),UUID(uuidString:raw) != nil else {return nil}
        return raw
    }
    fileprivate nonisolated static func pendingRelayDigest(_ item:PendingReception) throws -> Data {
        var original=item
        original.relayDigest=nil;original.through=nil;original.uncertain=nil
        return TransferFolder.fingerprint(try GameRelay.bytes(original))
    }
    func recovery() throws -> PendingReception? {
        do {
            let item=try reception.read()
            if let item,item.relay != nil || item.relayDigest != nil || item.keepExisting != nil {
                guard item.relay != nil,try item.relayDigest==Self.pendingRelayDigest(item) else {
                    throw TransferFailure.invalid
                }
            }
            needsRecovery=item != nil
            recoveryStatus=item?.caution ?? item?.through?.label ?? ""
            return item
        } catch {
            needsRecovery=true
            throw error
        }
    }
    // A crash can leave only the cleanup of a fully committed cloud receive.
    // Never replay writes or infer completion from partial progress markers.
    fileprivate func finishCommittedCloudReceipt(_ link:GameRelay.Link,incoming:Data?,
                                                  grant:GameRelay.CloudGrant) throws {
        guard let pending=try reception.read() else {return}
        guard !working,pending.uncertain==nil,!link.waiting,let receipt=link.cloud,receipt.matches(grant.binding),
              let transaction=receipt.acceptedTransaction,pending.transaction==transaction,
              pending.keepExisting==false,pending.authorization==nil,
              let header=pending.relay,let incoming,header.session==link.session,header.turn==link.turn,
              header.recipient==link.owner,pending.packet.device==link.partner,
              try pending.relayDigest==Self.pendingRelayDigest(pending),
              TransferFolder.fingerprint(incoming)==link.head,
              try GameRelay(header:header,changes:pending.packet).encode()==incoming else {
            throw TransferFailure.unfinished
        }
        try grant.check()
        try reception.complete(expected:pending)
        recoveryStatus="";needsRecovery=false
        generation=UUID()
    }
    func canResumePair(_ item:PendingReception)->Bool {
        item.mayResume(enabled:enabled,folder:folderID,authorization:authorization(item.packet.device))
    }
    func finishRecovery(_ reviewed:PendingReception) throws {
        guard !working else {throw TransferFailure.busy}
        if let header=reviewed.relay {
            guard let latest=try recovery(),try latest.matches(reviewed) else {throw TransferFailure.stalePreview}
            let owner=MobileTransfer.deviceID,state=try relayStore.read(owner:owner)
            if !state.retired.contains(header.session) {
                var closed=state
                if let active=state.link {
                    guard active.session==header.session else {throw TransferFailure.stalePreview}
                    closed=try state.closing()
                } else {closed.retired.append(header.session)}
                try relayStore.commit(closed,replacing:state,owner:owner)
                generation=UUID()
                invalidateCloudPairing(state.link)
            }
        }
        try reception.complete(expected:reviewed)
        needsRecovery=false
        status="已保留当前本机内容。目录和原始备份未更改。"
    }
    @Published private(set) var conflicts=UserDefaults.standard.stringArray(forKey:"mobile.conflicts.v1") ?? []
    func clearHistory() {
        conflicts=[];UserDefaults.standard.removeObject(forKey:"mobile.conflicts.v1")
    }
    private func remember(_ reports:[String]) {
        guard !reports.isEmpty else {return}
        var unique=Set<String>()
        conflicts=Array((reports+conflicts).filter{unique.insert($0).inserted}.prefix(50))
        UserDefaults.standard.set(conflicts,forKey:"mobile.conflicts.v1")
    }
    private(set) var generation=UUID()
    private var prefix:String {"mobile.paired."+(folderID ?? "")+"."}
    func paired(_ id:UUID)->Bool {UserDefaults.standard.bool(forKey:prefix+id.uuidString)}
    private func baseline(_ id:UUID)->URL {URL.applicationSupportDirectory.appendingPathComponent(prefix+id.uuidString+".json")}
    private func authorization(_ id:UUID)->UUID? {
        UserDefaults.standard.string(forKey:prefix+"revoked."+id.uuidString).flatMap(UUID.init(uuidString:))
    }
    private func checkpoint(_ id:UUID)->PeerCheckpointStore {
        let file=URL.applicationSupportDirectory.appendingPathComponent(prefix+id.uuidString+".history.json")
        return PeerCheckpointStore(url:file,device:id)
    }
    private func requiresCheckpoint(_ id:UUID)->Bool {
        UserDefaults.standard.bool(forKey:prefix+"history."+id.uuidString)
    }
    func cancelRun() {
        guard working else {return}
        operation?.cancel()
        generation=UUID()
        progress="正在停止…"
        status="已停止本轮后续处理。已完成的写入会保留。"
    }
    func unpair(_ id:UUID){
        guard folderID != nil else {return}
        cancelRun()
        generation=UUID()
        reports[id]="已停止自动接收"
        status="已停止接收设备 "+String(id.uuidString.prefix(8))+"，本机记录保留。"
        UserDefaults.standard.set(UUID().uuidString,forKey:prefix+"revoked."+id.uuidString)
        UserDefaults.standard.removeObject(forKey:prefix+id.uuidString)
        UserDefaults.standard.removeObject(forKey:prefix+"history."+id.uuidString)
        try? FileManager.default.removeItem(at:checkpoint(id).url)
        try? FileManager.default.removeItem(at:baseline(id))
        objectWillChange.send()
    }
    private var outgoingURL: URL? {
        guard let folderID, let id=UUID(uuidString:folderID) else {return nil}
        return URL.applicationSupportDirectory.appendingPathComponent("playlog-outgoing-"+id.uuidString+".json")
    }
    func stop(){
        cancelRun()
        nextAutomatic=nil
        if working {cleanupAfterStop=outgoingURL}
        else if let outgoingURL {try? FileManager.default.removeItem(at:outgoingURL)}
        generation=UUID()
        UserDefaults.standard.removeObject(forKey:prefix+"outgoing")
        let keys=UserDefaults.standard.dictionaryRepresentation().keys.filter{$0.hasPrefix(prefix)}
        for key in keys {
            if let id=UUID(uuidString:String(key.dropFirst(prefix.count))) {unpair(id)}
        }
        for key in UserDefaults.standard.dictionaryRepresentation().keys where key.hasPrefix(prefix) {
            UserDefaults.standard.removeObject(forKey:key)
        }
        UserDefaults.standard.removeObject(forKey:"playlog.folder")
        UserDefaults.standard.removeObject(forKey:"playlog.folder.id")
        enabled=false;peers=[];reports=[:];clearHistory();last=nil;status="已停止，原目录中的文件仍保留。"
    }
    func choose(_ url:URL) throws {
        guard !working else {throw TransferFailure.busy}
        guard url.startAccessingSecurityScopedResource() else {throw TransferFailure.permission}
        defer {url.stopAccessingSecurityScopedResource()}
        let bookmark=try url.bookmarkData(options:.minimalBookmark,includingResourceValuesForKeys:nil,relativeTo:nil)
        stop()
        UserDefaults.standard.set(UUID().uuidString,forKey:"playlog.folder.id")
        UserDefaults.standard.set(bookmark,forKey:"playlog.folder")
        enabled=true;status="已选择目录，等待首次同步。"
    }
    private let relayStore=GameRelay.Store()

    struct RelayStatus:Equatable {
        let id:UUID
        let turn:Int
        let partner:UUID?
        let waiting:Bool
        let hasCloudReceipt:Bool
        let deliveryConfirmed:Bool
        let legacyPairing:Bool
        let head:Data
    }
    struct RelayDraft {
        let packet:GameRelay
        let generation:UUID
        let preview:Data
        let source:Data?
        let replay:Bool
    }
    func relayStatus() throws -> RelayStatus? {
        try relayStore.read(owner:MobileTransfer.deviceID).link.map {
            RelayStatus(id:$0.session,turn:$0.turn,partner:$0.partner,waiting:$0.waiting,
                        hasCloudReceipt:$0.cloud != nil,deliveryConfirmed:$0.cloud?.observed==true,
                        legacyPairing:$0.children==nil,head:$0.head)
        }
    }
    fileprivate func publishCloud(_ publication:GameRelay.Store.Publication,grant:GameRelay.CloudGrant) throws {
        guard !working else {throw TransferFailure.busy}
        try grant.check()
        try relayStore.publish(publication)
        generation=UUID()
        objectWillChange.send()
    }
    func relayRecoveryPlan(_ personal:PlayerJournalModel) throws -> (GameRelay,TransferMerge,Review) {
        guard !working,let item=try recovery(),let header=item.relay else {throw TransferFailure.stalePreview}
        let (merge,review)=try plan(item.packet,personal:personal,useBaseline:false,relay:header,keepExisting:item.keepExisting)
        guard review.interrupted,review.recovery==item.transaction,review.keepExisting==(item.keepExisting ?? false)
        else {throw TransferFailure.stalePreview}
        return (GameRelay(header:header,changes:item.packet),merge,review)
    }
    func relayDraft(_ personal:PlayerJournalModel) throws -> RelayDraft {
        guard !working,try recovery()==nil,personal.canMergeLocal,personal.reloadCache() else {throw TransferFailure.busy}
        let state=try relayStore.read(owner:MobileTransfer.deviceID)
        let packet:GameRelay,source:Data?
        if let retry=state.link?.resend {
            packet=retry;source=nil
        } else {
            let local=try MobileTransfer.current()
            guard personal.validBundle(local.personal) else {throw TransferFailure.invalid}
            packet=try state.draft(local)
            source=TransferFolder.fingerprint(try local.encode())
        }
        guard personal.validBundle(packet.changes.personal) else {throw TransferFailure.invalid}
        return RelayDraft(packet:packet,generation:generation,preview:TransferFolder.fingerprint(try packet.encode()),
                          source:source,replay:state.link?.waiting==true)
    }
    func issueRelay(_ draft:RelayDraft,personal:PlayerJournalModel) throws -> Data {
        guard generation==draft.generation,!working,try recovery()==nil,
              personal.canMergeLocal,personal.reloadCache() else {throw TransferFailure.stalePreview}
        let owner=MobileTransfer.deviceID,state=try relayStore.read(owner:owner)
        let data=try draft.packet.encode()
        guard TransferFolder.fingerprint(data)==draft.preview else {throw TransferFailure.stalePreview}
        if draft.replay {
            guard try state.link?.resend?.encode()==data else {throw TransferFailure.stalePreview}
            return data
        }
        let now=try MobileTransfer.current()
        guard personal.validBundle(now.personal),try TransferFolder.fingerprint(now.encode())==draft.source else {
            throw TransferFailure.stalePreview
        }
        var next=try state.advancing(draft.packet,owner:owner,sending:true)
        next.link?.manualChildren=try GameRelay.CloudReceipt.manualMembers(now)
        try relayStore.commit(next,replacing:state,owner:owner)
        generation=UUID()
        invalidateCloudPairing(state.link)
        objectWillChange.send()
        return data
    }
    func closeRelay(_ expected:RelayStatus) throws {
        guard !working,try recovery()==nil,try relayStatus()==expected else {throw TransferFailure.stalePreview}
        let owner=MobileTransfer.deviceID,state=try relayStore.read(owner:owner)
        try relayStore.commit(state.closing(),replacing:state,owner:owner)
        generation=UUID()
        invalidateCloudPairing(state.link)
        objectWillChange.send()
    }
    struct Review:Equatable {
        let generation:UUID
        let revision:Int
        let local:Data
        let incoming:Data
        let baseline:Data?
        let recovery:UUID?
        let through:PendingReception.Step?
        let uncertain:PendingReception.Step?
        let interrupted:Bool
        let resumePaired:Bool
        let permission:UUID?
        let relay:GameRelayHeader?
        let keepExisting:Bool
        let relayBase:Data?
    }
    private struct Preparation {
        let merge:TransferMerge
        let review:Review
        let prior:PeerCheckpoint?
        let next:PeerCheckpoint?
        let pending:PendingReception?
        let exchange:(GameRelay.State,GameRelay.State)?
    }
    private func prepare(_ peer:MobileTransfer,personal:PlayerJournalModel,useBaseline:Bool,
                         relay:GameRelayHeader?=nil,keepExisting:Bool?=nil) throws -> Preparation {
        guard relay==nil || !useBaseline else {throw TransferFailure.permission}
        guard personal.canMergeLocal,personal.reloadCache() else {throw TransferFailure.busy}
        guard !useBaseline || peer.device != MobileTransfer.deviceID else {throw TransferFailure.invalid}
        let pending=try recovery()
        let preserve=pending?.keepExisting ?? keepExisting ?? false
        guard !preserve || relay != nil,keepExisting==nil || keepExisting==preserve else {
            throw TransferFailure.stalePreview
        }
        if let pending {
            guard try pending.packet.encode()==peer.encode() else {throw TransferFailure.unfinished}
            guard pending.relay==relay,useBaseline==canResumePair(pending) else {throw TransferFailure.permission}
        }
        guard personal.validBundle(peer.personal) else {throw TransferFailure.invalid}
        let digest=TransferFolder.fingerprint(try peer.encode())
        var old:MobileTransfer?
        var prior:PeerCheckpoint?,next:PeerCheckpoint?
        var restored=Set<String>()
        if useBaseline {
            if paired(peer.device) {
                let data=try TransferDisk.read(baseline(peer.device),limit:MobileTransfer.limit)
                let known=try MobileTransfer.decode(data)
                guard known.device==peer.device,personal.validBundle(known.personal) else {throw TransferFailure.invalid}
                old=known
                let start=try checkpoint(peer.device).read(digest:TransferFolder.fingerprint(data),
                                                            required:requiresCheckpoint(peer.device))
                let result=try start.advancing(from:known,to:peer,digest:digest,hash:TransferFolder.fingerprint)
                prior=start;next=result.0;restored=result.1
            } else {next=try PeerCheckpoint(digest:digest)}
        }
        let book=try AccountLedger(scope:"local").load()
        let now=try MobileTransfer.current()
        guard personal.validBundle(now.personal) else {throw TransferFailure.invalid}
        var exchange:(GameRelay.State,GameRelay.State)?
        var relayBase:Data?,alreadyCommitted=false
        var unlinked=Set<[String]>()
        if let relay {
            let package=GameRelay(header:relay,changes:peer)
            let state=try relayStore.read(owner:now.device)
            relayBase=TransferFolder.fingerprint(try GameRelay.bytes(state))
            if pending != nil,let link=state.link,!link.waiting,link.session==relay.session,
               link.partner==peer.device,link.turn==relay.turn,try link.head==TransferFolder.fingerprint(package.encode()) {
                // Crash between persisting the new turn and removing the receipt.
                // An explicit manual recovery invalidates prior cloud consent.
                if link.cloud != nil {
                    var reset=state
                    reset.link?.cloud=nil
                    exchange=(state,reset)
                }
                alreadyCommitted=true
            } else {
                exchange=(state,try state.advancing(package,owner:now.device,sending:false))
                let comparison=try state.comparison(peer,current:now)
                old=preserve ? nil:comparison.0
                restored=comparison.1
                unlinked=try (state.link?.index ?? GameRelay.Index()).unlinked(peer,current:now)
            }
        }
        var merge=try TransferMerge(peer,current:now,book:book,previous:old,reappeared:restored,
                                    independentRevisions:relay != nil,unlinked:unlinked)
        if alreadyCommitted {
            merge.profiles=book.accounts;merge.events=[];merge.personal=now.personal
            merge.changedAccounts=0;merge.changedPersonal=0;merge.conflicts=[]
        }
        if var pending {
            // An unconfirmed write is never replayed. Continuing requires a
            // fresh, explicit review which also binds the exact pending step.
            if let step=pending.uncertain {pending.through=step}
            if pending.finished(.accounts) {
                // An edit or removal made after a committed step wins on resume.
                // Sessions cannot be linked to an account removed in the meantime.
                merge.profiles=book.accounts;merge.changedAccounts=0
                if pending.finished(.journal) {merge.events=[]}
                else {
                    let missing=Set(peer.accounts.filter{source in
                        !now.accounts.contains{$0.uid==source.uid && $0.key==source.key}
                    }.map(\.key))
                    merge.events.removeAll{missing.contains([$0.platform,$0.account ?? ""])}
                }
                if pending.finished(.personal) {merge.personal=now.personal;merge.changedPersonal=0}
            }
        }
        guard personal.validBundle(merge.personal) else {throw TransferFailure.invalid}
        let encoder=JSONEncoder()
        encoder.outputFormatting=[.sortedKeys,.withoutEscapingSlashes]
        let review=Review(generation:generation,revision:book.revision,
                          local:TransferFolder.fingerprint(try now.encode()),incoming:digest,
                          baseline:try prior.map{TransferFolder.fingerprint(try encoder.encode($0))},
                          recovery:pending?.transaction,through:pending?.through,uncertain:pending?.uncertain,interrupted:pending != nil,
                          resumePaired:pending != nil && useBaseline,permission:authorization(peer.device),
                          relay:relay,keepExisting:preserve,relayBase:relayBase)
        return Preparation(merge:merge,review:review,prior:prior,next:next,pending:pending,exchange:exchange)
    }
    func plan(_ peer:MobileTransfer,personal:PlayerJournalModel,useBaseline:Bool,
              relay:GameRelayHeader?=nil,keepExisting:Bool?=nil) throws -> (TransferMerge,Review) {
        let item=try prepare(peer,personal:personal,useBaseline:useBaseline,relay:relay,keepExisting:keepExisting)
        return (item.merge,item.review)
    }
    private func alreadyAccepted(_ peer:MobileTransfer) throws -> Bool {
        let previous=try TransferDisk.read(baseline(peer.device),limit:MobileTransfer.limit)
        guard try previous==peer.encode() else {return false}
        _=try checkpoint(peer.device).read(digest:TransferFolder.fingerprint(previous),
                                            required:requiresCheckpoint(peer.device))
        return true
    }

    // Manual, folder and authorized cloud receives share one ordered write
    // sequence and the same durable progress markers after each store.
    private func writeStores(_ merge:TransferMerge,revision:Int,personal:PlayerJournalModel,
                             cursor:inout ReceptionStore.Cursor,grant:GameRelay.CloudGrant?,
                             journal:GameJournalUpdate?=nil,accounts:CloudAccounts.Update?=nil) throws {
        try Task.checkCancellation()
        func commit(_ step:PendingReception.Step,_ write:() throws -> Void) throws {
            do {
                try reception.perform(&cursor,step:step,write:write)
            } catch {
                if let warning=cursor.operation.caution {recoveryStatus=warning}
                throw error
            }
            recoveryStatus=cursor.operation.through?.label ?? ""
            try Task.checkCancellation()
        }
        if merge.changedAccounts>0 {
            try commit(.accounts) {
                if let grant {
                    guard let accounts else {throw TransferFailure.invalid}
                    try accounts.publish(authorize:grant.check)
                } else {_=try AccountLedger(scope:"local").commit(merge.profiles,at:revision)}
            }
        }
        if !merge.events.isEmpty {
            try commit(.journal) {
                if let grant {
                    guard let journal else {throw TransferFailure.invalid}
                    try LocalJournal.publishCloud(journal,authorize:grant.check)
                } else {_=try LocalJournal.save(merge.events)}
            }
        }
        if merge.changedPersonal>0 {
            try commit(.personal) {
                try grant?.check()
                try personal.applyTransfer(merge.personal)
            }
        }
    }

    // Reuse the ledger's validation and encoding away from the main actor.
    // Only a packet that touches accounts needs this additional source image.
    struct CloudAccounts:Sendable {
        private static let limit=MobileTransfer.limit*2
        private let original:Data
        let book:AccountLedger.Book
        init() throws {
            let bytes=try TransferDisk.read(AccountLedger(scope:"local").file,limit:Self.limit)
            book=try AccountLedger.decode(bytes)
            original=bytes
        }
        struct Update:Sendable {
            fileprivate let original,bytes:Data
            func publish(authorize:() throws -> Void) throws {
                let url=AccountLedger(scope:"local").file
                do {try TransferDisk.verify(url,expected:original)}
                catch TransferFailure.changedFile {throw LedgerError.stale}
                catch TransferFailure.large {throw LedgerError.stale}
                try Task.checkCancellation()
                try authorize()
                try bytes.write(to:url,options:[.atomic,.completeFileProtection])
            }
        }
        func preparing(_ accounts:[BrowserProfile]) throws -> Update {
            try Task.checkCancellation()
            let bytes=try AccountLedger.encode(.init(version:1,revision:book.revision+1,accounts:accounts))
            guard bytes.count<=Self.limit else {throw TransferFailure.large}
            return Update(original:original,bytes:bytes)
        }
    }
    fileprivate struct CloudArrival:Sendable {
        let cursor:ReceptionStore.Cursor
        let accounts:CloudAccounts.Update?
        let journal:GameJournalUpdate?
        let merge:TransferMerge
        let revision:Int
        let approval:Data
        let publication:GameRelay.Store.Publication
    }
    fileprivate func receiveCloud(_ input:CloudArrival,grant:GameRelay.CloudGrant) throws {
        try grant.check()
        guard !working,input.merge.conflicts.isEmpty,try reception.read()==nil,
              input.approval==TransferFolder.fingerprint(grant.binding) else {throw TransferFailure.conflict}
        let personal=PlayerJournalModel()
        if input.merge.changedPersonal>0 {
            personal.configure(nil,key:"")
            guard personal.canMergeLocal else {throw TransferFailure.busy}
        }
        var cursor=input.cursor
        try grant.check()
        try reception.start(cursor)
        needsRecovery=true
        defer {changed+=1}
        try writeStores(input.merge,revision:input.revision,personal:personal,cursor:&cursor,grant:grant,
                        journal:input.journal,accounts:input.accounts)
        try grant.check()
        try relayStore.publish(input.publication)
        generation=UUID()
        try grant.check()
        try reception.complete(cursor)
        needsRecovery=false
    }

    func receive(_ peer:MobileTransfer,personal:PlayerJournalModel,pair:Bool,review:Review?=nil) throws -> String {
        guard review==nil || !working else {throw TransferFailure.busy}
        let prepared=try prepare(peer,personal:personal,useBaseline:pair,relay:review?.relay,keepExisting:review?.keepExisting)
        let merge=prepared.merge,current=prepared.review
        if let review {
            guard review==current else {throw TransferFailure.stalePreview}
        } else {
            guard pair && paired(peer.device),prepared.pending==nil else {throw TransferFailure.stalePreview}
        }
        if pair {
            guard enabled,folderID != nil else {throw TransferFailure.permission}
            if prepared.pending==nil {
                guard let latest=peers.first(where:{$0.device==peer.device}),
                      try latest.encode()==peer.encode() else {throw TransferFailure.stalePreview}
            }
        }
        var operation=prepared.pending ?? PendingReception(packet:peer,folderID:pair ? folderID:nil,paired:pair,
                                                           transaction:UUID(),authorization:pair ? authorization(peer.device):nil,
                                                           relay:current.relay,keepExisting:current.relay==nil ? nil:current.keepExisting)
        // Never commit even one local store under an expired grant. Switching
        // a pending paired request to a one-off needs a separate preview.
        if pair && !canResumePair(operation) {throw TransferFailure.permission}
        if operation.relay != nil && prepared.pending==nil {
            operation.relayDigest=try Self.pendingRelayDigest(operation)
        }
        var cursor=try reception.begin(operation)
        if let uncertain=cursor.operation.uncertain {
            guard review?.uncertain==uncertain else {throw TransferFailure.stalePreview}
            try reception.preserveReviewedStore(&cursor)
            recoveryStatus=uncertain.label
        }
        needsRecovery=true
        defer {changed+=1}
        try writeStores(merge,revision:current.revision,personal:personal,cursor:&cursor,grant:nil)
        if pair {
            guard canResumePair(operation),let next=prepared.next else {throw TransferFailure.permission}
            let history=checkpoint(peer.device)
            try history.stage(previous:prepared.prior,next:next)
            try peer.encode().write(to:baseline(peer.device),options:[.atomic,.completeFileProtection])
            UserDefaults.standard.set(true,forKey:prefix+"history."+peer.device.uuidString)
            UserDefaults.standard.set(true,forKey:prefix+peer.device.uuidString)
            try history.stage(previous:nil,next:next)
        }
        if let (old,accepted)=prepared.exchange {
            var next=accepted
            if old.link==nil || old.link?.children != nil {
                // A received diff alone cannot establish coverage of an old
                // manual session. Only a full local export can re-establish it.
                next.link?.manualChildren=try GameRelay.CloudReceipt.manualMembers(peer,previous:old.link?.children ?? [])
            }
            try relayStore.commit(next,replacing:old,owner:MobileTransfer.deviceID)
            generation=UUID()
            invalidateCloudPairing(old.link)
        }
        if !merge.conflicts.isEmpty {
            remember([peer.label+" · 已保留本机内容，冲突 "+String(merge.conflicts.count)+" 项"])
        }
        try reception.complete(cursor)
        needsRecovery=false
        return merge.summary
    }

    func run(_ personal:PlayerJournalModel,automatic:Bool=false) async {
        let clock=ContinuousClock()
        guard !Task.isCancelled else {return}
        if automatic,let nextAutomatic,clock.now<nextAutomatic {return}
        guard !working,enabled,personal.canMergeLocal,let bookmark=UserDefaults.standard.data(forKey:"playlog.folder") else {return}
        let operation=TransferOperation()
        self.operation=operation
        working=true;progress="正在核对本机档案"
        defer {
            nextAutomatic=enabled ? clock.now.advanced(by:.seconds(60)):nil
            if let cleanupAfterStop {try? FileManager.default.removeItem(at:cleanupAfterStop)}
            cleanupAfterStop=nil
            self.operation=nil
            working=false;progress=""
        }
        let token=generation
        do {
            guard try recovery()==nil else {
                GameDiagnostics.shared.record(.folderInterrupted)
                status="上次接收未完成。请先核对恢复；不会自动发送中间数据。"
                return
            }
            let packet=try MobileTransfer.current()
            guard personal.validBundle(packet.personal) else {throw TransferFailure.invalid}
            let previous=UserDefaults.standard.data(forKey:prefix+"outgoing")
            guard let outgoingURL else {throw TransferFailure.permission}
            let receipt=OutgoingReceipt(url:outgoingURL,device:packet.device)
            progress="正在核对目录文件"
            let worker=Task.detached(priority:.utility) {
                try TransferFolder.exchange(bookmark,packet:packet,previous:previous,receipt:receipt,operation:operation)
            }
            let (inbox,bad,digest)=try await withTaskCancellationHandler(operation:{
                try await worker.value
            },onCancel:{operation.cancel();worker.cancel()})
            try operation.check()
            guard token==generation,enabled else {return}
            if digest != previous {UserDefaults.standard.set(digest,forKey:prefix+"outgoing")}
            guard personal.canMergeLocal else {throw TransferFailure.busy}
            peers=inbox;reports=[:]
            var failures=bad,unchanged=0
            let accepted=peers.filter{paired($0.device)}
            for (index,peer) in accepted.enumerated() {
                progress="正在核对设备 \(index+1)/\(accepted.count)"
                await Task.yield()
                try operation.check()
                guard token==generation,enabled,paired(peer.device) else {return}
                do {
                    if try alreadyAccepted(peer) {unchanged+=1;reports[peer.device]="与上次一致";continue}
                    reports[peer.device]=try receive(peer,personal:personal,pair:true)
                } catch is CancellationError {throw CancellationError()}
                catch {
                    let issue=(error as? TransferFailure)?.errorDescription ?? "未完成合并，请核对本机回执"
                    reports[peer.device]=issue
                    failures+=1;remember([peer.label+" · "+issue])
                    if needsRecovery {break}
                }
            }
            last=Date()
            status="本机文件已核对 · 其他设备 \(peers.count) 台"
            if unchanged>0 {status+=" · 未变化 "+String(unchanged)+" 台"}
            if failures>0 {status+=" · \(failures) 个文件待下载或合并"}
            if needsRecovery {status+=" · 请先核对恢复"}
            if !conflicts.isEmpty {status+=" · 待查看提示 \(conflicts.count) 项"}
            GameDiagnostics.shared.record(needsRecovery ? .folderInterrupted :
                (failures > 0 || !conflicts.isEmpty ? .folderPartial : .folderSynced))
        } catch {
            if token == generation && !Task.isCancelled {
                GameDiagnostics.shared.record(.folderFailed)
                status="同步未完成。"+error.localizedDescription
            }
        }
    }
}


/// A paired, single-message mailbox. The host owns endpoint authorization,
/// authenticated encryption, conditional PUT and scheduling. All mutations
/// stay on the main actor. A worker may only return a checked, read-only plan.
@MainActor enum GameRelayCloud {
    static let pairingRevoked:Notification.Name=FolderSync.pairingRevoked
    struct RetryableChange:Error,Sendable {}

    // The application owns these paths and replaces each file atomically.
    // Track both identity and metadata so same-size replacements invalidate
    // a worker result. Never treat an unreadable path as an absent file.
    private struct FileVersion:Equatable {
        let number:UInt64
        let length:UInt64
        let modified:Date
        init?(_ url:URL) throws {
            let attrs:[FileAttributeKey:Any]
            do {attrs=try FileManager.default.attributesOfItem(atPath:url.path)}
            catch let e as NSError where e.domain==NSCocoaErrorDomain &&
                (e.code==NSFileReadNoSuchFileError || e.code==NSFileNoSuchFileError) {return nil}
            guard attrs[.type] as? FileAttributeType == .typeRegular,
                  let number=attrs[.systemFileNumber] as? NSNumber,
                  let length=attrs[.size] as? NSNumber,
                  let modified=attrs[.modificationDate] as? Date else {throw TransferFailure.invalid}
            self.number=number.uint64Value;self.length=length.uint64Value;self.modified=modified
        }
    }
    private struct Source:Equatable {
        let owner:String?
        let generation:UUID
        let working:Bool
        let files:[FileVersion?]
        let personal:[Data?]
        @MainActor init(library:Bool) throws {
            owner=UserDefaults.standard.string(forKey:"mobile.device.v1")
            generation=FolderSync.shared.generation
            working=FolderSync.shared.working
            let url=GameRelay.Store().url
            var paths=[url,url.appendingPathExtension("known")]
            if library {
                paths += [ReceptionStore().url,AccountLedger(scope:"local").file,LocalJournal.url]
                personal=try ["playlog.personal.v2.local","playlog.personal.local"].map { key in
                    guard let raw=UserDefaults.standard.object(forKey:key) else {return nil}
                    guard let bytes=raw as? Data else {throw TransferFailure.invalid}
                    return bytes
                }
            } else {personal=[]}
            files=try paths.map{try FileVersion($0)}
        }
    }

    /// No mutation or transport permission crosses the suspension point.
    /// Only a successful read with changed inputs can request another pass.
    private static func read<T:Sendable>(library:Bool,_ work:@escaping @Sendable () throws -> T) async throws -> T {
        try Task.checkCancellation()
        let before=try Source(library:library)
        let job=Task.detached(priority:.utility) {
            try Task.checkCancellation()
            return try work()
        }
        let result=try await withTaskCancellationHandler(operation:{try await job.value},onCancel:{job.cancel()})
        try Task.checkCancellation()
        guard try before==Source(library:library) else {throw RetryableChange()}
        return result
    }

    private struct Snapshot {
        let book:AccountLedger.Book
        let accounts:FolderSync.CloudAccounts?
        let journal:GameJournalUpdate.Source?
        let link:GameRelay.Link
        let current:MobileTransfer
        let members:Set<Data>

        // Two individually valid devices can exceed the v1 limits together.
        // Reuse the journal's revision checks and ordering. Keep the exact
        // serialized output only until the authorized atomic replacement.
        func preflight(_ merge:TransferMerge) throws -> (result:MobileTransfer,journal:GameJournalUpdate?) {
            guard merge.changedAccounts>0 || merge.changedPersonal>0 || !merge.events.isEmpty else {return (current,nil)}
            var result=current
            result.accounts=merge.profiles.map(PortableAccount.init)
            result.personal=merge.personal
            guard result.accounts.count<=200 else {throw TransferFailure.large}
            guard try GameRelay.CloudReceipt.members(result).isSuperset(of:members) else {throw TransferFailure.conflict}
            var write:GameJournalUpdate?
            if !merge.events.isEmpty {
                guard let journal else {throw TransferFailure.invalid}
                let prepared=try GameJournalUpdate.prepare(merge.events,source:journal)
                result.rows=prepared.rows
                write=prepared.write
            }
            try Task.checkCancellation()
            _=try result.encode()
            return (result,write)
        }

        func verifies(_ data:Data) throws -> Bool {
            guard let receipt=link.cloud,receipt.observed != true,let pending=link.resend,try pending.encode()==data else {return false}
            // Only values in this exact outbox must still match. Coverage was
            // checked for the entire library without re-encoding every row.
            let sent=pending.changes
            let same=try GameRelay.State(link:link).comparison(sent,current:current).0
            return same.accounts.count==sent.accounts.count && same.rows.count==sent.rows.count &&
                same.personal.profiles.count==sent.personal.profiles.count &&
                same.personal.shelves.count==sent.personal.shelves.count
        }
    }

    /// Read an established local ledger without creating a device ID or
    /// migrating a legacy account file during a background eligibility check.
    private nonisolated static func paired() throws -> GameRelay.State? {
        try Task.checkCancellation()
        guard let raw=UserDefaults.standard.string(forKey:"mobile.device.v1"),
              let owner=UUID(uuidString:raw) else {return nil}
        let state=try GameRelay.Store().read(owner:owner)
        guard let link=state.link,link.turn>=2,link.partner != nil else {return nil}
        return state
    }
    private nonisolated static func snapshot(_ link:GameRelay.Link,preparingJournal:Bool=false,
                                             preparingAccounts:Bool=false) throws -> Snapshot {
        guard try ReceptionStore().read()==nil else {throw TransferFailure.unfinished}
        let accounts=try preparingAccounts ? FolderSync.CloudAccounts():nil
        let book=try accounts?.book ?? AccountLedger(scope:"local").read()
        let journal=try preparingJournal ? LocalJournal.cloudSource():nil
        let current=MobileTransfer(device:link.owner,accounts:book.accounts.map(PortableAccount.init),
                                   rows:try journal?.rows ?? LocalJournal.read(),personal:try PlayerJournalModel.checkedLocalBundle())
        try Task.checkCancellation()
        try current.validateLocal()
        try Task.checkCancellation()
        guard PlayerJournalModel.validTransferBundle(current.personal) else {throw TransferFailure.invalid}
        try link.index.verifyCoverage(current,legacy:link.children==nil)
        let present=try GameRelay.CloudReceipt.members(current)
        if let children=link.children,!present.isSuperset(of:children) {throw TransferFailure.conflict}
        return Snapshot(book:book,accounts:accounts,journal:journal,link:link,current:current,members:present)
    }

    static func binding() async throws -> Data {
        try await read(library:true) {
            guard let link=try paired()?.link else {throw TransferFailure.permission}
            _=try snapshot(link)
            return try link.binding()
        }
    }
    // A negative validation is final for this request. Never reinterpret
    // an invalid binding or outdated outbox as a transient local edit.
    private struct Rejected:Error {}
    static func validate(binding:Data) async throws -> Bool {
        // This identity gate is also used for a read-only encrypted rescue
        // download. An interrupted local journal must not prevent that path.
        do {
            return try await read(library:false) {
                guard let link=try paired()?.link,try link.accepts(binding) else {throw Rejected()}
                return true
            }
        } catch is Rejected {return false}
    }
    static func validateOutgoing(binding:Data,data:Data) async throws -> Bool {
        guard data.count<=MobileTransfer.limit else {return false}
        do {
            return try await read(library:true) {
                guard let link=try paired()?.link,link.cloud?.matches(binding)==true,
                      try snapshot(link).verifies(data) else {throw Rejected()}
                return true
            }
        } catch is Rejected {return false}
    }

    private struct Mailbox:Sendable {
        let state:GameRelay.State
        let link:GameRelay.Link
        let digest:Data?
        let remote:GameRelay?
        let confirmation:GameRelay.Store.Publication?
    }
    private nonisolated static func mailbox(binding:Data,incoming:Data?) throws -> Mailbox {
        guard let state=try paired(),let link=state.link,try link.accepts(binding) else {throw TransferFailure.permission}
        let digest=incoming.map(TransferFolder.fingerprint)
        if let pending=link.resend,digest==link.head {
            guard try pending.encode()==incoming else {throw TransferFailure.changedPeer}
            var write:GameRelay.Store.Publication?
            if let receipt=link.cloud,receipt.observed != true {
                var confirmed=state
                confirmed.link?.cloud?.observed=true
                write=try GameRelay.Store().prepare(confirmed,replacing:state,owner:link.owner)
            }
            return Mailbox(state:state,link:link,digest:digest,remote:nil,confirmation:write)
        }
        try Task.checkCancellation()
        let remote=try incoming.map(GameRelay.decode)
        if let remote {
            guard remote.header.session==link.session,try remote.encode()==incoming else {throw TransferFailure.changedPeer}
        }
        return Mailbox(state:state,link:link,digest:digest,remote:remote,confirmation:nil)
    }

    // A cloud receive requires a clean comparison against all three stores.
    // Prepare both the merge and the exact next relay state off the main actor.
    // No pending transaction is resumed through this path.
    private nonisolated static func arrival(_ input:Mailbox,binding:Data) throws -> FolderSync.CloudArrival {
        guard let remote=input.remote else {throw TransferFailure.invalid}
        let link=input.link,peer=remote.changes
        let base=try snapshot(link,preparingJournal:!peer.rows.isEmpty,preparingAccounts:!peer.accounts.isEmpty)
        try link.index.verifyOwners(peer.accounts)
        let (prior,known)=try input.state.comparison(peer,current:base.current)
        let unlinked=try link.index.unlinked(peer,current:base.current)
        let merge=try TransferMerge(peer,current:base.current,book:base.book,previous:prior,
                                    reappeared:known,independentRevisions:true,unlinked:unlinked)
        guard merge.conflicts.isEmpty else {throw TransferFailure.conflict}
        guard PlayerJournalModel.validTransferBundle(peer.personal),
              PlayerJournalModel.validTransferBundle(merge.personal) else {throw TransferFailure.invalid}
        let (result,journal)=try base.preflight(merge)
        var accounts:FolderSync.CloudAccounts.Update?
        if merge.changedAccounts>0 {
            guard let source=base.accounts else {throw TransferFailure.invalid}
            accounts=try source.preparing(merge.profiles)
        }
        try Task.checkCancellation()
        var operation=PendingReception(packet:peer,folderID:nil,paired:false,transaction:UUID(),
                                       relay:remote.header,keepExisting:false)
        operation.relayDigest=try FolderSync.pendingRelayDigest(operation)
        var next=try input.state.advancing(remote,owner:link.owner,sending:false)
        var receipt=try GameRelay.CloudReceipt(binding:binding,expected:input.digest,local:result)
        receipt.acceptedTransaction=operation.transaction
        next.link?.cloud=receipt
        let publication=try GameRelay.Store().prepare(next,replacing:input.state,owner:link.owner)
        let cursor=try ReceptionStore.prepare(operation)
        return FolderSync.CloudArrival(cursor:cursor,accounts:accounts,journal:journal,merge:merge,revision:base.book.revision,
                                       approval:receipt.approval,publication:publication)
    }

    private struct Outbox:Sendable {
        let data:Data
        let publication:GameRelay.Store.Publication
    }
    private nonisolated static func reply(binding:Data,mailbox:Data?) throws -> Outbox {
        guard let state=try paired(),let link=state.link,!link.waiting,try link.accepts(binding),
              mailbox==link.head || (mailbox==nil && link.cloud==nil) else {throw TransferFailure.changedPeer}
        let source=try snapshot(link)
        let packet=try state.draft(source.current)
        try Task.checkCancellation()
        let data=try packet.encode()
        var next=try state.advancing(packet,owner:link.owner,sending:true)
        next.link?.cloud=try GameRelay.CloudReceipt(binding:binding,expected:mailbox,local:source.current)
        let publication=try GameRelay.Store().prepare(next,replacing:state,owner:link.owner)
        return Outbox(data:data,publication:publication)
    }

    static func step(binding:Data,incoming:Data?,authorize:@escaping @Sendable () throws -> Void) async throws -> Data? {
        let grant=GameRelay.CloudGrant(binding:binding,authorize:authorize)
        try grant.check()
        let sync=FolderSync.shared
        guard !sync.working else {return nil}
        if let incoming,incoming.count>MobileTransfer.limit {throw TransferFailure.large}
        let input=try await read(library:false) {try mailbox(binding:binding,incoming:incoming)}
        let link=input.link,digest=input.digest,remote=input.remote
        try grant.check()
        try sync.finishCommittedCloudReceipt(link,incoming:incoming,grant:grant)

        if let pending=link.resend {
            if digest==link.head {
                // Confirmed delivery forbids a later rollback to a missing
                // file or a predecessor. This path never scans the library.
                if let confirmation=input.confirmation {try sync.publishCloud(confirmation,grant:grant)}
                return nil
            }
            if incoming==nil,link.cloud==nil {return nil} // Never publish a manual outbox.
            if let proof=link.cloud,proof.matches(binding),proof.observed != true,digest==proof.expected {
                let retry=try await read(library:true) {
                    let bytes=try pending.encode()
                    guard try snapshot(link).verifies(bytes) else {throw TransferFailure.conflict}
                    return bytes
                }
                try grant.check()
                return retry
            }
            guard let remote,remote.changes.device==link.partner,remote.header.recipient==link.owner,
                  remote.header.turn==link.turn+1,remote.header.parent==link.head else {throw TransferFailure.changedPeer}
        } else {
            guard digest==link.head || (incoming==nil && link.cloud==nil) else {throw TransferFailure.changedPeer}
        }

        if link.waiting {
            let prepared=try await read(library:true) {try arrival(input,binding:binding)}
            try grant.check()
            try sync.receiveCloud(prepared,grant:grant)
        }
        // Even with no local edits, a reply gives the peer the next turn.
        // The host rate-limits polling. The issued bytes survive process loss.
        try grant.check()
        let outgoing=try await read(library:true) {try reply(binding:binding,mailbox:digest)}
        try sync.publishCloud(outgoing.publication,grant:grant)
        try grant.check()
        return outgoing.data
    }
}
