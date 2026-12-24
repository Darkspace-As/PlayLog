import SwiftUI

func playedSeconds(_ rows: [Session], since: Int = 0) -> Int {
    var boundary = since
    var seconds = 0
    for row in rows.filter(\.countsAsPlay).sorted(by: { $0.start < $1.start }) {
        seconds += max(0, row.end - max(row.start, boundary))
        boundary = max(row.end, boundary)
    }
    return seconds
}

func duration(_ rows: [Session], since: Int = 0) -> String {
    let seconds = playedSeconds(rows,since:since)
    return "\(seconds / 3600) 小时 \(seconds % 3600 / 60) 分"
}

@main @MainActor struct PlayLog: App {
    @UIApplicationDelegateAdaptor(PlayLogAppDelegate.self) private var delegate
    var body: some Scene { WindowGroup { PlayLogHost() } }
}

@MainActor struct Home: View {
    @StateObject private var folderSync=FolderSync.shared
    @Environment(\.scenePhase) private var mobilePhase
    @Environment(\.colorScheme) private var systemScheme
    @StateObject private var versionGroups = GameGroupsModel()
    @StateObject private var personal = PlayerJournalModel()
    @AppStorage("appearanceMode") private var appearanceMode = PlayLogMode.system.rawValue
    @AppStorage("appearancePalette") private var appearancePalette = PlayLogPalette.sea.rawValue
    @AppStorage("appearanceGlass") private var appearanceGlass = true
    @AppStorage("appearanceLayout") private var appearanceLayout = PlayLogLayout.arena.rawValue
    @Environment(\.dynamicTypeSize) private var textSize
    private var layout:PlayLogLayout { PlayLogLayout(rawValue:appearanceLayout) ?? .arena }
    private var palette: PlayLogPalette { PlayLogPalette(rawValue:appearancePalette) ?? .sea }
    private var themeMode: PlayLogMode { PlayLogMode(rawValue:appearanceMode) ?? .system }
    @State private var selected = Date.now
    @State private var remember = true
    @State private var editing: SessionDraft?
    private func edit(_ row:Session) {
        editing=SessionDraft(original:row,scope:connected ? scope:nil,pending:pendingRows.first(where:{$0.id==row.id}))
    }

    @State private var confirmedRows = [Session]()
    @State private var pendingRows = [Session]()
    @State private var pendingProblems = [String:String]()
    @State private var serverCursor = 0
    @State private var historyProof: Archive.Proof?
    @State private var historyChanged = false
    @State private var archiveId: String?
    @State private var archiveChanged = false
    @State private var legacyPending = 0
    @State private var otherPending = 0
    @State private var showLegacyRecovery = false
    @State private var showArchiveSwitch = false

    private var scope: String { Archive.scope(host,archiveId ?? "") }
    private var toolScope: String? {
        guard !archiveChanged, !historyChanged else { return nil }
        if !connected { return "local" }
        guard let id = archiveId, Archive.valid(id), historyProof != nil else { return nil }
        return id
    }
    private func checkPendingArchives() {
        legacyPending = (try? PendingJournal.read(host).count) ?? 0
        otherPending = (try? PendingJournal.otherCount(host:host,scope:scope)) ?? 0
    }
    private func pauseArchive(history:Bool = false) {
        historyChanged = history
        GameDiagnostics.shared.record(history ? .historyChanged : .archiveChanged)
        archiveChanged = true
        versionGroups.configure(URL(string:host),key:key,archive:archiveId,proof:nil)
        personal.configure(URL(string:host),key:key,archive:archiveId,proof:nil)
        recorderSnapshot = nil
        recorderFailed = false
        message = history ? "同步暂停 · 服务器历史已回退或不同，原记录已保留" : "同步暂停 · 服务器档案已变化，原记录已保留"
    }

    private func mergeRows() {
        var index = Dictionary(uniqueKeysWithValues:confirmedRows.map { ($0.id,$0) })
        for row in pendingRows { index[row.id] = row }
        rows = index.values.sorted { $0.start == $1.start ? $0.id < $1.id : $0.start > $1.start }
    }

    private func reconcileQueue(_ queue:[Session]) {
        guard pendingRows != queue else {return}
        let latest=Dictionary(uniqueKeysWithValues:queue.map{($0.id,$0)})
        let previous=Dictionary(uniqueKeysWithValues:pendingRows.map{($0.id,$0)})
        pendingProblems=pendingProblems.filter {latest[$0.key] != nil && latest[$0.key]==previous[$0.key]}
        pendingRows=queue
        mergeRows()
    }

    @MainActor func submit(_ value: Session, draft: SessionDraft) async throws {
        guard draft.scope == (connected ? scope:nil) else {throw SyncProblem.archiveChanged}
        if !connected {
            rows = try LocalJournal.save([value])
            return
        }
        guard value.kind == nil,
              [value.title,value.platform,value.device,value.note ?? "",value.account ?? "",value.cover ?? "",value.achievement ?? ""].allSatisfy({$0.count<=2000}) else { throw SyncProblem.rejected }
        pendingRows = try PendingJournal.update(scope) { queue in
            try draft.enqueue(value,in:&queue,confirmed:confirmedRows)
        }
        pendingProblems[value.id] = nil
        mergeRows()
        message = "\(pendingRows.count) 条已保存，等待同步"
        await refresh()
    }

    @MainActor private func resolvePending(_ row:Session,copy:Bool) async {
        guard connected,!busy,!archiveChanged,!historyChanged,pendingRows.contains(row),
              !copy || (pendingProblems[row.id]=="其他设备已修改" && row.deleted != true && row.kind==nil) else { return }
        do {
            pendingRows = try PendingJournal.update(scope) { queue in
                guard queue.contains(row) else {throw SyncProblem.conflict}
                queue.removeAll { $0.id == row.id }
                if copy {
                    var replacement = row
                    replacement.id = UUID().uuidString;replacement.rev = 0;replacement.deleted = false
                    queue.append(replacement)
                }
            }
            pendingProblems[row.id] = nil
            mergeRows()
            await refresh()
        } catch { message = "暂时无法保存同步队列，请重试" }
    }

    private var queueView: some View {
        PendingWrites(rows:pendingRows,confirmed:confirmedRows,problems:pendingProblems,busy:busy || archiveChanged || historyChanged,message:message,
                      retry:{ await refresh() },resolve:{ row,copy in await resolvePending(row,copy:copy) },
                      edit:edit)
    }

    func createEntry(_ game: Session? = nil) {
        let end = Int(Date.now.timeIntervalSince1970)
        edit(Session(id:UUID().uuidString,title:game?.title ?? "",platform:game?.platform ?? "本地",device:"iPhone",start:end-1800,end:end,rev:0,account:game?.account,cover:game?.cover,appId:game?.appId))
    }

    // An address being typed in another window is never a request target.
    @State private var host = UserDefaults.standard.string(forKey:"host") ?? ""
    @State private var connectionIntent:GameConnectionIntent?
    @State private var key = ""
    @State private var rows = [Session]()
    @State private var message = "本机档案"
    @State private var busy = false
    @State private var localArchiveCount = 0
    @State private var localPersonalCount = 0
    @State private var showLocalMerge = false
    @State private var mergingLocal = false
    @State private var localMergeNote = ""

    private struct ArchiveInfo: Decodable { let id: String; let cursor: Int; let checkpoint: String }
    private struct ArchiveFailure: Decodable { let error: String? }
    private func archiveFailure(_ body: Data) -> SyncProblem {
        (try? JSONDecoder().decode(ArchiveFailure.self,from:body).error) == "history_changed" ? .historyChanged : .archiveChanged
    }
    private struct ArchiveCopy: Encodable { let archiveId: String; let rows: [Session]; let personal: PersonalBundle? }
    private struct ArchiveReceipt: Decodable { let added, existing, retained, total: Int; let personal:PersonalReceipt? }
    private struct RecoveryExport: Encodable {
        let confirmed: [Session]
        let pending: [Session]
        let cursor: Int
    }
    private var recoveryText: String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted,.sortedKeys]
        guard let data = try? encoder.encode(RecoveryExport(confirmed:confirmedRows,pending:pendingRows,cursor:serverCursor)) else { return nil }
        return String(data:data,encoding:.utf8)
    }

    private func localArchiveRows() throws -> [Session] {
        try LocalJournal.read().filter { $0.deleted != true }
    }

    private func checkLocalArchive() {
        do {
            let bundle=try PlayerJournalModel.checkedLocalBundle()
            localPersonalCount=bundle.profiles.count+bundle.shelves.count
            localArchiveCount=try localArchiveRows().count
        } catch { localMergeNote = "本机档案暂时无法读取，原文件未改动。" }
    }

    @MainActor private func mergeLocalArchive() async {
        guard connected,!archiveChanged,!mergingLocal,let pinned = archiveId,let base = URL(string:host) else { return }
        guard !busy else { localMergeNote = "正在同步，请稍后再合并本机档案。";return }
        let target = host,credential = key
        mergingLocal = true
        defer { mergingLocal = false }
        do {
            let snapshot = try localArchiveRows()
            let bundle=try PlayerJournalModel.checkedLocalBundle()
            guard !snapshot.isEmpty || bundle.hasData else { localMergeNote = "没有需要合并的本机记录。";return }
            var info = URLRequest(url:base.appending(path:"archive/info"),timeoutInterval:20)
            info.setValue("Bearer "+credential,forHTTPHeaderField:"Authorization")
            let (identity,response) = try await URLSession.shared.data(for:info)
            guard (response as? HTTPURLResponse)?.statusCode == 200,connected,host == target,key == credential else { throw SyncProblem.rejected }
            let remote = try JSONDecoder().decode(ArchiveInfo.self,from:identity)
            guard remote.id == pinned else { pauseArchive();throw SyncProblem.archiveChanged }
            var request = URLRequest(url:base.appending(path:"archive/import"),timeoutInterval:60)
            request.httpMethod = "POST"
            request.setValue("Bearer "+credential,forHTTPHeaderField:"Authorization")
            request.setValue("application/json",forHTTPHeaderField:"Content-Type")
            try Archive.protectVerified(&request,pinned,historyProof)
            request.httpBody = try JSONEncoder().encode(ArchiveCopy(archiveId:pinned,rows:snapshot,personal:bundle.hasData ? bundle:nil))
            let (data,result) = try await URLSession.shared.data(for:request)
            guard connected,host==target,key==credential,archiveId==pinned else {return}
            if (result as? HTTPURLResponse)?.statusCode == 412 { let failure = archiveFailure(data); pauseArchive(history:failure == .historyChanged);throw failure }
            guard (result as? HTTPURLResponse)?.statusCode == 200,connected,host == target,key == credential else { throw SyncProblem.rejected }
            let receipt = try JSONDecoder().decode(ArchiveReceipt.self,from:data)
            guard receipt.total == snapshot.count,receipt.added >= 0,receipt.added <= receipt.total,
                  receipt.existing >= 0,receipt.existing <= receipt.total-receipt.added,
                  receipt.retained == receipt.total-receipt.added-receipt.existing,
                  (bundle.hasData ? receipt.personal?.matches(bundle) == true : receipt.personal == nil) else { throw SyncProblem.rejected }
            localMergeNote = "新增 \(receipt.added) 条，已存在 \(receipt.existing) 条，保留服务器版本 \(receipt.retained) 条。本机原件保留。"+(receipt.personal.map{" "+$0.message} ?? "")
            mergingLocal = false
            await refresh()
        } catch {
            localMergeNote = "未确认合并结果，请稍后重试。原档案不会被清空。"
        }
    }

    func loadLocal() {
        versionGroups.configure(nil,key:"")
        personal.configure(nil,key:"")
        do { rows = try LocalJournal.read(); localArchiveCount = rows.count; message = "本机档案" }
        catch { GameDiagnostics.shared.record(.localReadFailed); rows = []; message = "本机档案暂时无法读取，请稍后重试" }
    }
    @State private var connected = false
    @State private var recorderSnapshot: RecorderSnapshot?
    @State private var recorderReceived = Date.distantPast
    @State private var recorderFailed = false
    @State private var presenceBusy = false

    private func refreshPresence() async {
        guard connected,!archiveChanged,!presenceBusy,let pinned = archiveId,let base = URL(string:host) else { return }
        let target = host,credential = key
        presenceBusy = true
        defer { presenceBusy = false }
        do {
            var req = URLRequest(url:base.appending(path:"presence"),timeoutInterval:8)
            req.setValue("Bearer "+credential,forHTTPHeaderField:"Authorization")
            try Archive.protectVerified(&req,pinned,historyProof)
            let (data,response) = try await URLSession.shared.data(for:req)
            guard !Task.isCancelled,connected,host == target,key == credential,archiveId == pinned else { return }
            if (response as? HTTPURLResponse)?.statusCode == 412 { pauseArchive(history:archiveFailure(data) == .historyChanged);return }
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw SyncProblem.rejected }
            recorderSnapshot = try JSONDecoder().decode(RecorderSnapshot.self,from:data)
            recorderReceived = .now
            recorderFailed = false
        } catch {
            if !Task.isCancelled,connected,host == target,key == credential { recorderFailed = true }
        }
    }

    @MainActor func refresh() async {
        guard !busy,!mergingLocal, let base = URL(string:host),base.scheme == "https",
              base.host != nil,!key.isEmpty else { return }
        busy = true
        let isNewConnection = !connected
        var offerLocalCopy = false
        defer {
            busy = false
            if offerLocalCopy { showLocalMerge = true }
        }
        let target = host
        let credential = key
        do {
            if isNewConnection {
                connectionIntent = remember ? GameConnectionIntent(previous:try Archive.savedConnection()) : nil
            }
            var identityRequest = URLRequest(url:base.appending(path:"archive/info"),timeoutInterval:20)
            identityRequest.setValue("Bearer "+credential,forHTTPHeaderField:"Authorization")
            let (identityData,identityResponse) = try await URLSession.shared.data(for:identityRequest)
            guard (identityResponse as? HTTPURLResponse)?.statusCode == 200 else { throw SyncProblem.rejected }
            try Task.checkCancellation()
            let info = try JSONDecoder().decode(ArchiveInfo.self,from:identityData)
            let pinned = info.id
            guard Archive.valid(pinned),Archive.Proof(cursor:info.cursor,checkpoint:info.checkpoint).valid else { throw SyncProblem.rejected }
            if let archiveId, archiveId != pinned { throw SyncProblem.archiveChanged }
            guard Archive.syncLocks.acquire(pinned) else {
                message = "另一窗口正在同步，请稍后刷新"
                return
            }
            defer { Archive.syncLocks.release(pinned) }
            let queueScope = Archive.scope(target,pinned)
            let initialQueue = try PendingJournal.read(queueScope)
            let cache = Archive.read(target,pinned)
            let prior = connected ? confirmedRows : cache.rows
            let priorCursor = connected ? serverCursor : cache.revision
            let priorProof = [connected ? historyProof : cache.proof,Archive.storedProof(target,pinned)].compactMap{$0}.max(by:{$0.cursor < $1.cursor})
            // A pre-checkpoint cache cannot be trusted merely because its cursor exists.
            // Replay immutable history and verify every cached confirmed revision.
            let upgrading = priorProof == nil
            var expected = Dictionary(uniqueKeysWithValues:prior.filter{$0.rev > 0}.map{($0.rev,$0)})
            if !connected {
                archiveId = pinned; confirmedRows = prior; serverCursor = priorCursor
                historyProof = priorProof;pendingRows = initialQueue;connected = true
                // Even if the next page times out, remote rows must never use
                // the local journal and group models from the previous scope.
                versionGroups.configure(base,key:credential,archive:pinned,proof:priorProof)
                personal.configure(base,key:credential,archive:pinned,proof:priorProof)
                mergeRows()
            }
            if upgrading && initialQueue.contains(where: { row in
                row.rev > 0 && !prior.contains(where:{$0.id == row.id && $0.rev == row.rev})
            }) { throw SyncProblem.historyChanged }
            var data = Dictionary(uniqueKeysWithValues:(upgrading ? [] : prior).map { ($0.id,$0) })
            var cursor = upgrading ? 0 : priorCursor
            var proof = priorProof ?? Archive.Proof.zero
            repeat {
                let url = base.appending(path:"events").appending(queryItems:[URLQueryItem(name:"after",value:String(cursor))])
                var req = URLRequest(url:url,timeoutInterval:20)
                req.setValue("Bearer "+credential,forHTTPHeaderField:"Authorization")
                try Archive.protect(&req,pinned,proof)
                let (body,response) = try await URLSession.shared.data(for:req)
                if (response as? HTTPURLResponse)?.statusCode == 412 { throw archiveFailure(body) }
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.userAuthenticationRequired) }
                try Task.checkCancellation()
                let page = try JSONDecoder().decode([Session].self,from:body)
                for row in page {
                    guard row.validHistoryEvent,row.rev > cursor else { throw SyncProblem.rejected }
                    if upgrading,let previous = expected.removeValue(forKey:row.rev),previous != row { throw SyncProblem.historyChanged }
                    if (data[row.id]?.rev ?? -1) <= row.rev { data[row.id] = row }
                    cursor = row.rev
                }
                let observed = try Archive.Proof.read(response,revision:cursor)
                if observed.cursor == proof.cursor && observed != proof { throw SyncProblem.historyChanged }
                if observed.cursor >= proof.cursor { proof = observed }
                if page.count < 500 { break }
            } while true
            if upgrading && (!expected.isEmpty || cursor < priorCursor) { throw SyncProblem.historyChanged }
            // A different window may already have advanced the retained proof.
            // A truncated history cannot replace its last confirmed rows.
            guard cursor >= proof.cursor else {throw SyncProblem.historyChanged}
            let queue = try PendingJournal.read(queueScope)
            try Archive.saveProof(target,pinned,proof)
            if remember {
                if let intent=connectionIntent {
                    if try intent.canPersist(over:Archive.savedConnection()) {
                        try Archive.remember(target,credential,pinned)
                        UserDefaults.standard.set(target,forKey:"host")
                    }
                    connectionIntent=nil
                }
                try Archive.write(target,pinned,Array(data.values),cursor:cursor,proof:proof)
            }
            confirmedRows = Array(data.values)
            serverCursor = cursor
            historyProof = proof
            reconcileQueue(queue)
            archiveId = pinned
            archiveChanged = false
            historyChanged = false
            connected = true
            checkPendingArchives()
            if isNewConnection {
                checkLocalArchive()
                offerLocalCopy = localArchiveCount > 0 || localPersonalCount > 0
            }
            versionGroups.configure(base,key:credential,archive:pinned,proof:historyProof)
            personal.configure(base,key:credential,archive:pinned,proof:historyProof)
            mergeRows()
            try Task.checkCancellation()
            await versionGroups.refresh()
            try Task.checkCancellation()
            await personal.refresh()
            // Independent records can still sync when another one conflicts.
            reconcileQueue(try PendingJournal.read(queueScope))
            for sent in queue {
                if Task.isCancelled || mobilePhase != .active { break }
                guard pendingRows.first(where:{$0.id == sent.id}) == sent else { continue }
                if pendingProblems[sent.id] != nil { continue }
                var req = URLRequest(url:base.appending(path:"events"),timeoutInterval:20)
                req.httpMethod = "POST"
                req.setValue("Bearer "+credential,forHTTPHeaderField:"Authorization")
                req.setValue("application/json",forHTTPHeaderField:"Content-Type")
                try Archive.protectVerified(&req,pinned,historyProof)
                req.httpBody = try JSONEncoder().encode(sent)
                let (body,response) = try await URLSession.shared.data(for:req)
                let status = (response as? HTTPURLResponse)?.statusCode
                if status == 412 { throw archiveFailure(body) }
                if status == 409 || status == 400 {
                    reconcileQueue(try PendingJournal.read(queueScope))
                    guard pendingRows.contains(sent) else {continue}
                    pendingProblems[sent.id] = status == 409 ? "其他设备已修改" : "记录格式需要修正"
                    // The conflict payload is not a history page. Only ingest its
                    // confirmed version through a later verified GET.
                    continue
                }
                guard status == 200 else { throw SyncProblem.rejected }
                let received = try JSONDecoder().decode(Session.self,from:body)
                guard received.acknowledges(sent),
                      !confirmedRows.contains(where:{$0.id != received.id && $0.rev == received.rev}) else { throw SyncProblem.rejected }
                // Save the confirmed version without advancing the GET cursor:
                // another device may have written intervening revisions.
                let acknowledged = try Archive.Proof.read(response,revision:received.rev)
                if let current = historyProof,current.cursor == acknowledged.cursor,current != acknowledged { throw SyncProblem.historyChanged }
                let nextProof = (historyProof?.cursor ?? 0) > acknowledged.cursor ? (historyProof ?? acknowledged) : acknowledged
                var nextRows = confirmedRows.filter { $0.id != received.id }
                nextRows.append(received)
                try Archive.saveProof(target,pinned,nextProof)
                if remember { try Archive.write(target,pinned,nextRows,cursor:serverCursor,proof:nextProof) }
                // Publish only after the receipt, checkpoint and durable cache agree.
                confirmedRows = nextRows
                historyProof = nextProof
                let remaining = try PendingJournal.update(queueScope) { queue in
                    if let index = queue.firstIndex(where:{$0.id == sent.id}) {
                        if queue[index] == sent { queue.remove(at:index) }
                        else if queue[index].rev == sent.rev { queue[index].rev = received.rev }
                    }
                }
                reconcileQueue(remaining)
                pendingProblems[sent.id] = nil
                mergeRows()
            }
            mergeRows()
            if !Task.isCancelled { GameDiagnostics.shared.record(pendingProblems.isEmpty ? .serverSynced : .pendingConflict) }
            message = pendingRows.isEmpty ? "已同步 · "+Date.now.formatted(date:.omitted,time:.shortened) :
                      "\(pendingRows.count) 条待同步"+(pendingProblems.isEmpty ? "" : " · 有冲突")
        } catch SyncProblem.historyChanged {
            pauseArchive(history:true)
            mergeRows()
        } catch SyncProblem.archiveChanged {
            pauseArchive()
            mergeRows()
        } catch {
            if Task.isCancelled { mergeRows(); return }
            if archiveChanged { pauseArchive(history:historyChanged);return }
            GameDiagnostics.shared.record(.serverUnavailable)
            if connected {
                message = pendingRows.isEmpty ? "暂时离线 · 已保留档案" : "离线 · \(pendingRows.count) 条已保存在本机"
                mergeRows()
            } else { message = "连接失败，请检查服务器或连接码" }
        }
    }

    var visible: [Session] { rows.filter { $0.deleted != true && $0.kind != "library" } }
    func history(_ items: [Session]) -> some View {
        let starts = Set(items.enumerated().filter { i,item in
            i == 0 || !Calendar.current.isDate(item.date,inSameDayAs:items[i-1].date)
        }.map { $0.element.id })
        return ForEach(items) { item in
            if layout == .stream && starts.contains(item.id) {
                Text(item.date.formatted(date:.abbreviated,time:.omitted))
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
            }
            Button { edit(item) } label: {
                HStack(spacing:layout.gap) {
                    GameCover(title:item.title,source:item.cover ?? "",steam:item.platform=="Steam" ? Int(item.appId ?? ""):nil,resolution:.thumbnail)
                     .frame(width:layout.historyWidth,height:layout.historyHeight)
                     .clipShape(RoundedRectangle(cornerRadius:PlayLogUI.coverRadius,style:.continuous))
                    VStack(alignment:.leading,spacing:4) {
                        Text(item.title).font(.subheadline.bold()).foregroundStyle(.primary)
                        ViewThatFits(in:.horizontal) {
                            HStack(spacing:5) {
                                PlatformCaption(name:item.platform)
                                Text(item.date.formatted(date:.abbreviated,time:.shortened)).font(.caption).foregroundStyle(.secondary)
                            }.fixedSize(horizontal:true,vertical:false)
                            VStack(alignment:.leading,spacing:3) {
                                PlatformCaption(name:item.platform)
                                Text(item.date.formatted(date:.abbreviated,time:.shortened)).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        if layout == .stream,let note=item.note,!note.isEmpty {
                            Text(note).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                        }
                        if textSize.isAccessibilitySize {
                            Text(duration([item])).font(.caption.bold()).foregroundStyle(palette.accent)
                        }
                    }
                    Spacer(minLength:4)
                    if !textSize.isAccessibilitySize {
                        Text(duration([item])).font(.caption.bold()).monospacedDigit().foregroundStyle(palette.accent)
                    }
                }.padding(.vertical,layout.dashboard ? 2 : 5)
            }.buttonStyle(.plain)
        }
    }
    private var overviewMetrics:some View {
        let calendar=Calendar.current
        return HomeOverview(input:HomeOverviewInput(rows:rows,links:versionGroups.snapshot.groups,
            day:calendar.startOfDay(for:.now),calendar:calendar))
    }

    @ViewBuilder private func todaySection(_ module:TodayModule)->some View {
        switch module {
        case .metrics:
            overviewMetrics.modifier(PlayLogModuleRow())
        case .week:
            WeeklySummary(rows:visible,message:message)
                .modifier(PlayLogCard(hero:true))
                .modifier(PlayLogModuleRow())
        case .resume:
            if let toolScope {
                ResumeRail(rows:rows,record:{createEntry($0)},recordNew:{createEntry()}).id(toolScope)
            }
        case .tools:
            if let toolScope {
                ToolShelf(scope:toolScope,rows:rows.filter { $0.deleted != true },home:true).id(toolScope)
            }
        case .reports:
            Section {
                PlayLogRootLink {
                    PlayReport(rows:visible,identityRows:rows.filter { $0.deleted != true })
                } label: { Label("游玩统计",systemImage:"chart.bar.fill") }
                if let toolScope {
                    PlayLogRootLink {
                        PlayRecaps(rows:rows.filter { $0.deleted != true },record:{createEntry($0)}).id(toolScope)
                    } label: { Label("待玩与回顾",systemImage:"clock.arrow.circlepath") }
                }
                PlayLogRootLink { AnnualPlayReport(rows:visible,identityRows:rows.filter { $0.deleted != true }) } label: { Label("年度游戏报告",systemImage:"calendar") }.accessibilityIdentifier("today.annual")
            }
        case .recent:
            let recent=RecentPlayPreview.events(visible)
            Section {
                if recent.isEmpty {
                    Button {createEntry()} label:{Label("记录第一场游戏",systemImage:"plus.circle").font(.subheadline)}
                } else {
                    history(Array(recent.prefix(RecentPlayPreview.limit)))
                    if recent.count>RecentPlayPreview.limit {
                        PlayLogRootLink {
                            List {history(recent)}.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:"最近游玩"))
                        } label:{Label("全部游玩记录 · \(recent.count)",systemImage:"clock.arrow.circlepath")}
                        .accessibilityIdentifier("today.recent.more")
                    }
                }
                PlayLogRootLink {DayActivityPage(snapshot:DayActivitySnapshot(rows:rows,day:.now),day:.now)} label:{
                    Label("今天玩了啥",systemImage:"calendar.day.timeline.left")
                }.accessibilityIdentifier("today.activity")
            } header:{PlayLogSectionHeading(title:"最近游玩")}
        }
    }

    private var todayTab: some View {
        PlayLogRootStack { _ in
            List {
                if connected && (recorderFailed || !(recorderSnapshot?.devices.isEmpty ?? true)) {
                    RecorderStatusPanel(snapshot:recorderSnapshot,received:recorderReceived,failed:recorderFailed,
                                        confirmed:Set(confirmedRows.map(\.id)))
                }
                if connected && !pendingRows.isEmpty {
                    PlayLogRootLink { queueView } label: { Label("\(pendingRows.count) 条待同步记录",systemImage:"arrow.triangle.2.circlepath").foregroundStyle(palette.accent) }
                }
                if let toolScope {
                    TodaySections(scope:toolScope) { module in todaySection(module) }.id(toolScope)
                } else {
                    todaySection(.week)
                    todaySection(.reports)
                    todaySection(.recent)
                }
            }.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:"今天",root:true))
            .toolbar {
                ToolbarItem(placement:.topBarLeading) { GameSwitcherButton() }
                ToolbarItem(placement:.topBarLeading) {
                    if let toolScope {
                        PlayLogRootLink {TodaySettings(scope:toolScope).id(toolScope)} label: {
                            Label("首页组件",systemImage:"slider.horizontal.3")
                        }.accessibilityIdentifier("today.edit")
                    }
                }
                ToolbarItem(placement:.topBarTrailing) {
                    Button { createEntry() } label: { Label("记录游玩",systemImage:"plus.circle.fill") }
                    .accessibilityIdentifier("today.record")
                    .disabled(busy && !connected)
                }
            }.refreshable { await refresh(); await refreshPresence() }
        }
    }

    private var discoverTab: some View {
        Discover(entries:rows.filter { $0.deleted != true },base:connected ? URL(string:host) : nil,key:key)
            .id(ActivityScope(base:connected ? URL(string:host) : nil,key:key,archive:archiveChanged ? nil : archiveId))
    }

    private var libraryTab: some View {
        PlayLogRootStack { _ in
            GameShelf(entries:rows.filter { $0.deleted != true },base:connected ? URL(string:host) : nil,key:key,record:{ createEntry($0) }) { edit($0) }
        }
    }

    private var footprintTab: some View {
        PlayLogRootStack { _ in
            let day=DayActivitySnapshot(rows:rows,day:selected)
            List {
                ActivityCalendar(rows:visible,selected:$selected)
                Section {
                    PlayLogRootLink { DayActivityPage(snapshot:day,day:selected) } label: {
                        Label(Calendar.current.isDateInToday(selected) ? "今天玩了啥":"当天活动",systemImage:"clock.arrow.circlepath")
                    }.accessibilityIdentifier("footprint.day")
                }
                Section("当天游玩 · \(day.plays.count)") {
                    if day.plays.isEmpty {Text("暂无已记录场次").foregroundStyle(.secondary)}
                    DayActivityRows(rows:Array(day.plays.prefix(3)),kind:.play)
                    if day.plays.count>3 {PlayLogRootLink {DayActivityPage(snapshot:day,day:selected)} label:{Text("更多")}}
                }
                Section("当天入库 · \(day.imports.count)") {
                    if day.imports.isEmpty {Text("暂无已知入库事件").foregroundStyle(.secondary)}
                    DayActivityRows(rows:Array(day.imports.prefix(3)),kind:.imported)
                    if day.imports.count>3 {PlayLogRootLink {DayActivityPage(snapshot:day,day:selected)} label:{Text("更多")}}
                }
                Section("手动记录的成就 · \(day.achievementNotes.count)") {
                    if day.achievementNotes.isEmpty {Text("暂无手动记录").foregroundStyle(.secondary)}
                    DayActivityRows(rows:Array(day.achievementNotes.prefix(3)),kind:.note)
                    if day.achievementNotes.count>3 {PlayLogRootLink {DayActivityPage(snapshot:day,day:selected)} label:{Text("更多")}}
                }
            }.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:"足迹",root:true))
        }
    }

    @State private var players: [BrowserProfile] = []
    @State private var playerScope: String?
    @State private var playerReadError = false
    @State private var playerReload = 0

    private func accountPage(_ id: UUID? = nil) -> some View {
        Accounts(base:connected ? URL(string:host) : nil,key:key,reload:{
            if connected { await refresh() } else { loadLocal() }
        },initialPlayer:id)
    }

    private func loadPlayers(_ target:String?) async {
        guard let target else { players=[]; playerScope=nil; return }
        let ledger = AccountLedger(scope:target)
        do {
            // Reading and validating large libraries should not block the tab.
            // Only the original main-actor loader may migrate an older ledger.
            let snapshot = try await Task.detached(priority:.userInitiated) { () throws -> AccountLedger.Book? in
                do { return try ledger.read() }
                catch let failure as NSError where failure.domain == NSCocoaErrorDomain && failure.code == NSFileReadNoSuchFileError {
                    return nil
                }
            }.value
            guard !Task.isCancelled, target == toolScope else { return }
            let book = try snapshot ?? ledger.load()
            players = book.accounts
            playerReadError = false
        } catch {
            guard !Task.isCancelled, target == toolScope else { return }
            playerReadError = true
            if playerScope != target { players = [] }
        }
        playerScope = target
    }

    @ViewBuilder private func playerHeader(path: Binding<NavigationPath>) -> some View {
        if let target = toolScope {
            Section {
                if playerScope != target {
                    ProgressView("正在读取账号")
                } else if playerReadError {
                    VStack(alignment:.leading,spacing:8) {
                        Label("账号暂时无法读取，原有数据已保留。",systemImage:"exclamationmark.icloud")
                        Button("重新读取") { playerReload += 1 }
                    }.font(.subheadline)
                } else if !players.isEmpty {
                    AccountDeck(profiles:players) { player in
                        let id = player.id
                        path.wrappedValue.append(PlayLogRootRoute { accountPage(id) })
                    }.modifier(PlayLogModuleRow())
                } else if !connected {
                    PlayLogRootLink { accountPage() } label: {
                        NewPlayerHero(link:true)
                    }.listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                }
            }
        }
    }

    private var profileTab: some View {
        PlayLogRootStack { path in
            List {
                playerHeader(path:path)
                Section {
                    PlayLogRootLink { accountPage() } label: { Label("游戏账号",systemImage:"person.2.fill") }.accessibilityIdentifier("profile.accounts")
                    PlayLogRootLink { PersonalAchievementCenter(rows:rows.filter { $0.deleted != true },profiles:playerScope == toolScope && toolScope != nil ? players : [],base:connected ? URL(string:host):nil,key:key) } label: { Label("成就与里程碑",systemImage:"trophy") }
                    PlayLogRootLink {
                        PriceWatchShelf(base:connected ? URL(string:host) : nil,key:key,entries:rows.filter { $0.deleted != true })
                    } label: { Label("收藏与降价提醒",systemImage:"bookmark") }.accessibilityIdentifier("profile.wishlist")
                }
                Section {
                    PlayLogRootLink { syncSettings } label: { Label("同步与备份",systemImage:"arrow.triangle.2.circlepath.icloud") }
                        .accessibilityIdentifier("profile.sync")
                    if let toolScope {
                        PlayLogRootLink {
                            ToolShelf(scope:toolScope,rows:rows.filter { $0.deleted != true },home:false).id(toolScope)
                        } label: {
                            Label("小程序",systemImage:"square.grid.2x2")
                        }.accessibilityIdentifier("profile.tools")
                    } else { Text("小程序已暂停，请先确认档案连接。") }
                    PlayLogRootLink { AppearanceSettings() } label: { Label("外观与主题",systemImage:"paintpalette") }
                        .accessibilityIdentifier("profile.appearance")
                    PlayLogRootLink { DevicePlatformStatistics(rows:rows) } label: {
                        Label("设备与平台统计",systemImage:"chart.pie")
                    }.accessibilityIdentifier("profile.devices")
                    PlayLogRootLink { PlayLogSettingsHelp() } label: { Label("设置",systemImage:"gearshape") }
                        .accessibilityIdentifier("profile.settings")
                }

            }.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:"我的",root:true))
             .task(id:[toolScope ?? "",String(playerReload)]) { await loadPlayers(toolScope) }
        }
    }


    private var syncSettings: some View {
        Form {
            Section {
                NavigationLink { serverSettings } label: {
                    LabeledContent { Text(archiveChanged ? "同步暂停" : (connected ? "已连接" : "本机")) }
                        label: { Label("个人服务器与档案",systemImage:"server.rack") }
                }.accessibilityIdentifier("sync.server")
                if archiveChanged { Text(message).font(.caption).foregroundStyle(.orange) }
                if connected && !pendingRows.isEmpty {
                    NavigationLink { queueView } label: { Label("待同步记录",systemImage:"arrow.triangle.2.circlepath") }
                }
                if connected,!archiveChanged,let base = URL(string:host) {
                    NavigationLink { Devices(base:base,key:key) } label: { Label("设备授权",systemImage:"iphone.and.arrow.forward") }
                }
            } header: { Text("连接") }
            Section {
                NavigationLink {
                    AgentArchivePanel(allowProjection:!connected && !busy,onProject:{if !connected {loadLocal()}})
                } label:{Label("PC 游戏档案 · PlayLog Agent",systemImage:"desktopcomputer.and.arrow.down")}
                    .accessibilityIdentifier("sync.agent")
            } header:{Text("电脑采集器")}
            Section {
                if !connected {
                    NavigationLink { MobileSyncPanel(sync:folderSync) } label: {
                        Label("跨设备同步 · iCloud 与网盘",systemImage:"icloud")
                    }
                } else if !archiveChanged,let url=URL(string:host) {
                    NavigationLink {ServerTransfers(base:url,key:key)} label:{Label("服务器快照",systemImage:"externaldrive.badge.icloud")}
                }
                NavigationLink { PersonalBackupView() } label: { Label("个人档案备份",systemImage:"archivebox") }
                NavigationLink { JournalBackupView(reload:{ loadLocal() }) } label: {
                    Label("本机游戏库与场次",systemImage:"internaldrive")
                }.disabled(connected || busy)
            } header: { Text("文件备份与恢复") }
        }.modifier(PlayLogPageChrome(title:"同步与备份"))
    }

    private var serverSettings: some View {
        Form {
            Section("档案位置") {
                LabeledContent("当前档案",value:archiveChanged ? "同步暂停" : (connected ? "个人服务器" : "本机"))
                if archiveChanged { Text(message).font(.caption).foregroundStyle(.orange) }
                if connected && (localArchiveCount > 0 || localPersonalCount > 0) {
                    Button {
                        showLocalMerge = true
                    } label: {
                        HStack {
                            Label("合并本机档案",systemImage:"icloud.and.arrow.up")
                            Spacer()
                            if mergingLocal { ProgressView() }
                            else { Text("\(localArchiveCount+localPersonalCount) 项").font(.subheadline).foregroundStyle(.secondary) }
                        }
                    }.disabled(busy || mergingLocal || archiveChanged)
                }
                if connected && !localMergeNote.isEmpty {
                    Text(localMergeNote).font(.caption).foregroundStyle(.secondary)
                }
            }
            Section {
                TextField("https://",text:$host).textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField("同步密钥",text:$key)
                Toggle("记住连接并缓存档案",isOn:$remember)
            } header: { Text("个人服务器同步") } footer: {
                Text("连接后显示服务器档案。离线记录只同步到原档案；更换档案后不会误传。切回本机不会删除待同步记录。")
            }.disabled(connected || busy)
            Text(message).foregroundStyle(archiveChanged ? Color.orange : Color.primary)
            if archiveChanged && historyChanged {
                Text("原档案仍在本机。若历史已回退，需安全恢复服务器；原档案恢复正常后也可直接重试。").font(.caption)
                if let recoveryText { ShareLink(item:recoveryText) { Label("分享保留档案",systemImage:"square.and.arrow.up") } }
            } else if archiveChanged {
                Button("连接新档案") { showArchiveSwitch = true }.disabled(busy || mergingLocal)
            }
            if connected && otherPending > 0 {
                Section("保留的旧记录") {
                    Text("\(otherPending) 条属于旧档案或旧版队列，未上传。").font(.caption)
                    if legacyPending > 0 && !archiveChanged {
                        Button("恢复旧版待同步记录") { showLegacyRecovery = true }.disabled(busy)
                    }
                }
            }
            Button(connected ? "刷新" : "连接") { Task { await refresh() } }
                .disabled(busy || mergingLocal || key.isEmpty || URL(string:host)?.scheme != "https" || URL(string:host)?.host == nil)
            if connected {
                Button("切回本机",role:.destructive) {
                    do {
                        if remember {try Archive.clear(host:host,key:key,identity:archiveId)}
                    } catch {
                        message="无法确认已移除记住的连接，请解锁设备后重试。"
                        return
                    }
                    connectionIntent=nil; connected=false; archiveId=nil;archiveChanged=false; key=""; confirmedRows=[];pendingRows=[];pendingProblems=[:];serverCursor=0;historyProof=nil;historyChanged=false;localMergeNote="";loadLocal()
                }.disabled(busy || mergingLocal)
            }
        }.navigationTitle("个人服务器与档案").navigationBarTitleDisplayMode(.inline).toolbar(.hidden,for:.tabBar)
    }

    @AppStorage("playlogTabOrder") private var tabOrder = ""
    @State private var activeTab: NavigationGlyph = .today
    @ViewBuilder private func page(_ tab:NavigationGlyph) -> some View {
        switch tab {
        case .today: todayTab
        case .discover: discoverTab
        case .footprint: footprintTab
        case .library: libraryTab
        case .profile: profileTab
        }
    }

    var body: some View {
        TabView(selection:$activeTab) {
            ForEach(NavigationGlyph.ordered(tabOrder),id:\.self) { tab in
                page(tab).modifier(PlayLogChrome(glass:appearanceGlass)).tabItem { Label(tab.title,systemImage:tab.symbol) }.tag(tab)
            }
        }.modifier(PlayLogNativeTabs()).environmentObject(versionGroups).environmentObject(personal).environment(\.playlogArchive,archiveId).environment(\.playlogProof,archiveChanged ? nil : historyProof).tint(palette.accent).environment(\.playlogAccent,palette.accent).environment(\.playlogLayout,layout).environment(\.playlogPalette,palette).environment(\.playlogGlass,appearanceGlass).environment(\.colorScheme, themeMode.scheme ?? systemScheme)
        .alert("合并本机游戏档案？",isPresented:$showLocalMerge) {
            Button("合并档案") { Task { await mergeLocalArchive() } }
            Button("暂不合并",role:.cancel) {}
        } message: {
            Text("将 \(localArchiveCount) 条本机游戏和游玩记录、\(localPersonalCount) 项个人档案与智能列表添加到当前同步档案。服务器已有或已删除的记录不覆盖，本机原件保留。")
        }
        .alert("连接新档案？",isPresented:$showArchiveSwitch) {
            Button("连接新档案") {
                guard archiveChanged,!historyChanged,!busy,!mergingLocal else { return }
                connected = false;archiveId = nil;archiveChanged = false
                confirmedRows = [];pendingRows = [];pendingProblems = [:];serverCursor = 0;historyProof = nil;historyChanged = false
                recorderSnapshot = nil;localMergeNote = ""
                loadLocal()
                Task { await refresh() }
            }
            Button("取消",role:.cancel) {}
        } message: { Text("旧档案的待同步记录仍保存在本机，不会添加到新档案。连接后只显示新的档案。") }
        .alert("确认旧版记录归属？",isPresented:$showLegacyRecovery) {
            Button("恢复并同步") {
                guard let archiveId,!archiveChanged,!busy else { return }
                do {
                    pendingRows = try PendingJournal.adoptLegacy(host:host,identity:archiveId)
                    checkPendingArchives()
                    mergeRows()
                    Task { await refresh() }
                } catch { message = "无法恢复旧队列，原记录未修改。" }
            }
            Button("取消",role:.cancel) {}
        } message: { Text("旧版本没有档案身份。只有确认这些记录原本就属于当前服务器档案时才恢复。") }
        .sheet(item:$editing,onDismiss:{ if connected { Task { await refresh() } } }) { item in
            EntryEditor(entry:item.original,library:rows.filter { $0.deleted != true && ($0.kind == "library" || $0.countsAsPlay) },submit:{try await submit($0,draft:item)},canDelete:rows.contains(where:{ $0.id == item.id }),localMode:!connected)
        }
        .onChange(of:folderSync.changed) {_,_ in if !connected {loadLocal()} }
        .onReceive(NotificationCenter.default.publisher(for:GamePublicRunner.libraryChanged)) { _ in
            if !connected && mobilePhase == .active {pendingAccountReload=true}
        }
        .onChange(of:pendingAccountReload && !busy && editing==nil) {_,ready in
            guard ready else {return}
            pendingAccountReload=false
            if !connected && mobilePhase == .active {playerReload+=1;loadLocal()}
        }
        .task(id: mobilePhase) { await resumeSession() }
        .task(id: folderPolling) {
            guard folderPolling else { return }
            await poll(every: .seconds(60), next: $nextFolderPoll) {
                if !connected && !busy && editing == nil { await folderSync.run(personal,automatic:true) }
            }
        }
        .task(id: publicAccountPolling) {
            guard publicAccountPolling else {return}
            await poll(every:.seconds(60), next:$nextPublicAccountPoll) {
                await checkPublicAccounts()
            }
        }
        .task(id: presencePolling) {
            if !connected { recorderSnapshot = nil; recorderFailed = false }
            guard presencePolling else { return }
            await poll(every: .seconds(15), next: $nextPresencePoll) { await refreshPresence() }
        }
    }

    @State private var sessionReady = false
    @State private var nextArchivePoll: ContinuousClock.Instant?
    @State private var nextFolderPoll: ContinuousClock.Instant?
    @State private var pendingAccountReload=false
    @State private var nextPublicAccountPoll: ContinuousClock.Instant?
    @Environment(\.gameAutomaticRefreshAllowed) private var automaticAccounts
    private var publicAccountPolling:Bool {
        sessionReady && mobilePhase == .active && !connected && automaticAccounts
    }
    private func checkPublicAccounts() async {
        func current()->Bool {publicAccountPolling && !busy && editing==nil && !Task.isCancelled}
        guard current() else {return}
        do {
            let result=try await GamePublicRunner.shared.refresh(active:current)
            guard current(),let result,result.checked>0 else {return}
            if result.updated==0 {playerReload+=1}
        } catch is CancellationError {return}
        catch let error as NSError where error.domain==NSCocoaErrorDomain && error.code==NSFileReadNoSuchFileError {
            // A foreground check never creates or migrates a missing ledger.
            return
        } catch {
            guard current() else {return}
            GameDiagnostics.shared.record(.accountChanged)
            playerReload+=1
        }
    }
    @State private var nextPresencePoll: ContinuousClock.Instant?
    private var folderPolling: Bool { sessionReady && mobilePhase == .active && !connected }
    private var presencePolling: Bool { sessionReady && mobilePhase == .active && connected }

    // Keep deadlines across short app switches. Never launch a new write in
    // an inactive root, or reread credentials over an existing in-memory draft.
    private func poll(every interval: Duration, next: Binding<ContinuousClock.Instant?>,
                      action: () async -> Void) async {
        let clock = ContinuousClock()
        while !Task.isCancelled && mobilePhase == .active {
            if let deadline = next.wrappedValue {
                do { try await clock.sleep(until: deadline) } catch { return }
            }
            guard !Task.isCancelled, mobilePhase == .active else { return }
            next.wrappedValue = clock.now.advanced(by: interval)
            await action()
            if !Task.isCancelled { next.wrappedValue = clock.now.advanced(by: interval) }
        }
    }

    private func resumeSession() async {
        guard !Task.isCancelled, mobilePhase == .active else { return }
        if !sessionReady {
            // Mark before the first suspension so a rapid activation cannot
            // restore a second time over ongoing edits.
            sessionReady = true
            if let saved = Archive.credentials(host) {
                remember = true
                key = saved.key
                if let identity = saved.identity {
                    archiveId = identity
                    let cache = Archive.read(host,identity)
                    confirmedRows = cache.rows
                    serverCursor = cache.revision
                    historyProof = [cache.proof,Archive.storedProof(host,identity)].compactMap{$0}.max(by:{$0.cursor < $1.cursor})
                    do { pendingRows = try PendingJournal.read(scope) }
                    catch { message = "暂时无法读取待同步记录，未覆盖原文件" }
                    connected = true
                    checkLocalArchive()
                    checkPendingArchives()
                    versionGroups.configure(URL(string:host),key:key,archive:identity,proof:historyProof)
                    personal.configure(URL(string:host),key:key,archive:identity,proof:historyProof)
                    mergeRows()
                } else { loadLocal() }
                nextArchivePoll = ContinuousClock().now.advanced(by: .seconds(25))
                await refresh()
                if !Task.isCancelled { nextArchivePoll = ContinuousClock().now.advanced(by: .seconds(25)) }
            } else { loadLocal() }
        } else if !connected && !busy {
            loadLocal()
        }
        await poll(every: .seconds(25), next: $nextArchivePoll) {
            if connected { await refresh() }
        }
    }
}
