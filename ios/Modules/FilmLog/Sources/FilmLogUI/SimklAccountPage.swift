#if os(iOS)
import SwiftUI
import FilmLogCore

@MainActor struct SimklReviewLink: View {
    @ObservedObject var model: LibraryModel
    let connection: SimklConnection
    var body: some View {
        if let count = connection.pending?.batch.received ?? connection.reviewCount {
            NavigationLink {
                SimklAccountPage(model: model, connection: connection)
            } label: {
                Label("Simkl 待核对 · \(count) 项", systemImage: "tray.and.arrow.down")
            }
        }
    }
}

@MainActor struct SimklAccountPage: View {
    @ObservedObject var model: LibraryModel
    let connection: SimklConnection
    @Environment(\.filmLogAutomaticRefreshAllowed) private var automaticAllowed
    @Environment(\.filmLogInteractiveAuthorizationAllowed) private var interactive
    @Environment(\.filmLogBackgroundRefreshSupported) private var backgroundSupport
    @Environment(\.scenePhase) private var phase
    @State private var browser = SimklBrowser()
    @State private var webActive = false
    private var permitted: Bool { phase != .background && (interactive ?? automaticAllowed) }
    @State private var clientID = ""
    @State private var task: Task<Void, Never>?
    @State private var confirmDisconnect = false
    @State private var changes = Set<UUID>()
    @State private var skip = false

    var body: some View {
        Form {
            if !automaticAllowed && !(webActive && permitted) {
                Section { Label("宿主已暂停 Simkl 授权和同步", systemImage: "pause.circle") }
            }
            if connection.connected { account } else { setup }
            if connection.busy {
                if let device = connection.device {
                    Section("等待 Simkl 批准") {
                        Text(device.userCode).font(.title2.monospaced().bold())
                            .privacySensitive()
                            .accessibilityLabel("授权码 " + device.userCode.map(String.init).joined(separator: " "))
                        Link("前往 Simkl 批准", destination: device.approval)
                            .disabled(!connection.available)
                        LabeledContent("授权码到期", value: device.expires.formatted(date: .omitted, time: .standard))
                    }
                }
                Section {
                    ProgressView("正在处理…")
                    if task != nil { Button("停止", role: .cancel) { task?.cancel() } }
                }
            }
            if let preview = connection.pending { review(preview) }
            if let message = connection.message { Section("结果") { Text(message) } }
            Section {
                NavigationLink {
                    SimklHelpPage()
                } label: {
                    Label("登录与自动检查", systemImage: "questionmark.circle")
                }.accessibilityIdentifier("film.simkl.help")
                    .disabled(connection.busy)
            }
            if connection.connected {
                Section {
                    Button("断开连接", role: .destructive) { confirmDisconnect = true }
                        .disabled(connection.busy && !connection.checkingAutomatically)
                        .confirmationDialog("断开 Simkl 连接？", isPresented: $confirmDisconnect, titleVisibility: .visible) {
                            Button("请求撤销授权并移除本机连接", role: .destructive) {
                                task = Task { await connection.disconnect(remote: true) }
                            }
                            Button("仅移除本机连接", role: .destructive) {
                                task = Task { await connection.disconnect(remote: false) }
                            }
                        } message: { Text("保留已导入的作品和观看记录。") }
                }
            }
        }.navigationTitle("Simkl").toolbar(.hidden, for: .tabBar)
            .background(SimklWindowAnchor(browser: browser).frame(width: 0, height: 0))
            .onAppear { connection.load() }
            .onChange(of: permitted) { _, allowed in if webActive && !allowed { task?.cancel() } }
            .onDisappear { task?.cancel() }
            .onChange(of: connection.available) { _, allowed in
                if !webActive && !allowed && connection.device == nil && !connection.suspended { task?.cancel() }
            }
            .onChange(of: connection.pending?.id) { _, _ in changes = []; skip = false }
    }

    @ViewBuilder private var setup: some View {
        Section {
            TextField("AUTH V2 Client ID", text: $clientID)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .accessibilityIdentifier("film.simkl.client")
            Button("使用 Simkl 登录") {
                guard phase == .active, permitted, !webActive else { return }
                webActive = true
                task = Task {
                    defer { webActive = false }
                    await connection.connectBrowser {
                        try await SimklOAuth.web(clientID: clientID) { url in
                            guard permitted && connection.available else { throw CancellationError() }
                            let callback = try await browser.open(url)
                            // AuthenticationServices can deliver the callback
                            // just before the scene becomes active again.
                            for _ in 0..<100 {
                                try Task.checkCancellation()
                                guard permitted else { throw CancellationError() }
                                if phase == .active && connection.available { return callback }
                                try await Task.sleep(nanoseconds: 100_000_000)
                            }
                            throw CancellationError()
                        }
                    }
                }
            }.disabled(!SimklOAuth.validClient(clientID) || !permitted || phase != .active)
                .accessibilityIdentifier("film.simkl.browser")
            Button("使用设备码授权") {
                task = Task { await connection.connect(clientID: clientID) }
            }.disabled(!SimklOAuth.validClient(clientID))
                .accessibilityIdentifier("film.simkl.authorize")
        } header: { Text("Simkl OAuth 2.0") } footer: {
            Text("仅请求读取权限。批准后，访问令牌和刷新令牌保存在本机钥匙串。")
        }.disabled(connection.busy || !connection.available)
        Section {
            NavigationLink("已有令牌 · 仅预览数量") { OtherProviderPage(provider: .simkl) }
                .disabled(connection.busy || !connection.available)
        }
    }

    @ViewBuilder private var account: some View {
        Section {
            if connection.suspended {
                Label("读取已停用，请重试撤销或移除本机连接", systemImage: "lock.trianglebadge.exclamationmark")
            } else {
                Label("已连接 · 只读", systemImage: "checkmark.shield")
            }
            if connection.needsRestart {
                Label("档案已变化，请从头核对后再启用自动检查。", systemImage: "arrow.clockwise.circle")
            }
            if !connection.suspended && connection.hasCursor && !connection.needsRestart {
                Toggle("回到影视时检查变化", isOn: Binding(
                    get: { connection.automatic }, set: { connection.setAutomatic($0) }))
                    .disabled(!connection.automatic && (connection.busy || !connection.available))
                    .accessibilityIdentifier("film.simkl.foreground")
            }
            if !connection.suspended && connection.pending == nil {
                Button(connection.needsRestart ? "从头读取并预览" : "读取并预览") {
                    task = Task { await connection.read(model, restart: connection.needsRestart) }
                }.disabled(model.busy || !model.ready || connection.busy || !connection.available)
            }
        }.disabled(connection.busy && !connection.checkingAutomatically)
        if connection.automatic || connection.backgroundEnabled {
            Section("自动检查") {
                if connection.automatic {
                    Picker("前台最短间隔", selection: Binding(
                        get: { connection.foregroundInterval }, set: { connection.setForegroundInterval($0) })) {
                        ForEach(SimklConnection.ForegroundInterval.allCases, id: \.rawValue) { interval in
                            Text(interval.title).tag(interval)
                        }
                    }.disabled(connection.busy)
                        .accessibilityIdentifier("film.simkl.interval")
                }
                if let last = connection.lastAutomaticAttempt {
                    LabeledContent("上次尝试", value: last.formatted(date: .abbreviated, time: .shortened))
                }
                if connection.retrying {
                    Label("网络或服务暂不可用，已延长重试间隔", systemImage: "clock.arrow.circlepath")
                }
                if connection.automatic, connection.pending == nil, connection.reviewCount == nil,
                   let next = connection.earliestForeground, next > Date() {
                    LabeledContent("前台最早可检查", value: next.formatted(date: .abbreviated, time: .shortened))
                }
            }
        }
        if (backgroundSupport && connection.canEnableBackground) || connection.backgroundEnabled {
            Section {
                Toggle("后台检查片库变化", isOn: Binding(
                    get: { connection.backgroundEnabled }, set: { connection.setBackground($0) }))
                    .disabled(connection.busy || (!connection.backgroundEnabled && (!connection.available || !backgroundSupport)))
                    .accessibilityIdentifier("film.simkl.background")
                if let date = connection.reviewDate, let count = connection.reviewCount {
                    LabeledContent("上次检测到变化", value: date.formatted(date: .abbreviated, time: .shortened))
                    if connection.pending == nil {
                        LabeledContent("待核对", value: "\(count) 项")
                        Button("清除待核对内容", role: .destructive) { connection.clearReview() }
                            .disabled(connection.busy)
                    }
                }
            } footer: {
                Text("由系统安排，需设备已解锁。暂存在本机，确认后才更新片库。关闭时清除本机暂存。")
            }
        }
    }

    @ViewBuilder private func review(_ preview: SimklPreview) -> some View {
        Section("本次变化") {
            if preview.batch.parts > 1 {
                LabeledContent("已核对分段", value: "\(preview.batch.parts) 份")
            }
            LabeledContent("收到", value: "\(preview.batch.received) 项")
            LabeledContent("片库已有", value: "\(preview.existing) 部")
            if preview.batch.removals {
                Label("远端有移除操作，本机作品保留。", systemImage: "info.circle")
            }
            if !preview.additions.isEmpty {
                NavigationLink("新增作品 · \(preview.additions.count)") {
                    List(preview.additions) { entry in
                        FilmRow(item: entry.item, status: entry.status)
                    }.navigationTitle("新增作品")
                }
            }
            if !preview.changes.isEmpty {
                NavigationLink("选择状态更新 · \(changes.count)/\(preview.changes.count)") {
                    List(preview.changes) { row in
                        Toggle(isOn: Binding(get: { changes.contains(row.id) }, set: { enabled in
                            if enabled { changes.insert(row.id) } else { changes.remove(row.id) }
                        })) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(row.item.title).font(.headline)
                                let local = preview.originalStatuses[row.id]?.name ?? "未知"
                                Text("\(local) → \(row.status.name)").foregroundStyle(.secondary)
                            }
                        }
                    }.navigationTitle("状态更新")
                }
            }
            if preview.batch.skipped > 0 {
                Toggle("跳过 \(preview.batch.skipped) 个无法确定的项目", isOn: $skip)
            }
            Button("确认并更新同步位置") {
                let selection = changes, allowSkipping = skip
                task = Task {
                    await connection.apply(model, changes: selection, skip: allowSkipping, expected: preview.id)
                }
            }.disabled(!connection.available || model.busy || !model.ready || (preview.batch.skipped > 0 && !skip))
            Button("放弃预览", role: .cancel) { connection.clearReview() }
        }.disabled(connection.busy)
    }
}

struct SimklHelpPage: View {
    var body: some View {
        List {
            Section("授权方式") {
                Text("输入 Simkl AUTH V2 的公开 Client ID。使用系统浏览器时，请在移动应用注册页精确登记下方回调。也可单独申请设备码。")
                Text(SimklOAuth.redirect).font(.callout.monospaced()).textSelection(.enabled)
                    .accessibilityIdentifier("film.simkl.redirect")
            }
            Section("片库检查") {
                Text("首次读取并确认后，可选择回到影视时检查变化。支持后台刷新的安装还需要有效的增量时间，开启后由系统决定何时检查。锁屏、暂停或权限失效时不采集。")
                Text("前台和后台两次自动读取至少相隔 15 分钟。前台可单独延长间隔，限流或网络故障后两者会共同退避，最长 4 小时。小批变化暂存于本机钥匙串，较大批次仅保留数量和时间，需重新读取。放弃预览不会推进同步位置。")
            }
            Section("确认与冲突") {
                Text("只按明确的 TMDB 标识添加作品。已有状态默认保留，不按状态补写观看记录，也不删除本机作品。")
                Text("确认前若本机片库变化，请重新选择。远端发生变化时需重新读取。更换档案后，先从头核对，再按需开启自动检查。")
            }
            Section("隐私与断开") {
                Text("每次读取和确认前核对远端账号，身份不符会暂停连接。待核对时暂停后台检查，处理或清除后恢复。令牌只存于本机钥匙串。换账号前请先撤销授权。仅移除本机连接不会撤销远端权限。若无法连接，请在 Simkl 的应用管理页核对并撤销。")
            }
        }.navigationTitle("Simkl 帮助").toolbar(.hidden, for: .tabBar)
    }
}
#endif
