import SwiftUI
import FilmLogUI
import UniformTypeIdentifiers

private extension CloudLane {
    var title: String {
        switch self {
        case .games: "PlayLog"
        case .books: "BookLog"
        case .film: "FilmLog"
        }
    }
    var icon: String {
        switch self {
        case .games: "gamecontroller"
        case .books: "books.vertical"
        case .film: "film.stack"
        }
    }
    var workflow: String {
        switch self {
        case .games: "跨设备同步 → 双向增量交换"
        case .books: "连接与导入 → 设备间同步"
        case .film: "档案 → 设置 → 设备配对与同步"
        }
    }
    var preparation: String {
        self == .film ? "请在两端的“\(workflow)”互填配对码。" : "先在“\(workflow)”完成一次手工往返。"
    }
    var recovery: String {
        self == .film ? "请在 FilmLog 的“\(workflow)”核对分歧，处理后回到此处重试。取回的文件仅用于留存，无法作为整库备份导入。"
            : "手动处理请前往“\(workflow)”，推进轮次后重新授权。"
    }
}

private extension CloudFailure {
    var detail: String {
        switch self {
        case .configuration: return "检查 HTTPS 目录、独立密码和钥匙串。如有残留设置，请先移除本机授权。"
        case .authentication: return "服务器拒绝访问，请核对应用专用密码和目录权限。"
        case .incompatible: return "请检查文件大小及服务器的强 ETag、条件写入和重定向设置。"
        case .altered: return "不能解锁云端文件，请核对目录、应用和加密密码。"
        case .conflict: return "配对、档案或记录需要核对。请先保留备份，再手动检查本轮文件。"
        case .disappeared: return "云端文件已不在原处。请检查目录或从云端历史版本恢复。"
        case .localChange: return "本机档案刚刚更新，下次将按新内容重新核对。"
        case .stale: return "另一台设备更新了文件。下次会重新读取。"
        case .storage: return "暂时无法安全写入档案或恢复副本。请检查存储空间和档案状态。"
        case .temporary: return "暂时无法连接，请稍后重试。"
        }
    }
}

private extension CloudConsent {
    var summary: String {
        if frozen != nil { return "已暂停，待核对" }
        if automaticPaused { return "已暂停自动收发" }
        if serverDeadline(now: Date()) != nil { return "等待服务器恢复" }
        switch outcome {
        case nil: return "已授权"
        case .uploading: return "上次检查未结束"
        case .uploaded: return "已提交，等待对端"
        case .waiting: return "等待对端"
        case .failed: return "稍后重试"
        case .cancelled: return "上次已取消"
        }
    }
}

/// One current, device-local receipt. Never render raw server responses,
/// account identifiers, URLs, ETags or any of the grant's secret fields.
@MainActor private struct CloudDiagnostics: View {
    let lane: CloudLane
    @ObservedObject var manager: CloudManager
    var body: some View {
        List {
            if let record = manager.records[lane] {
                Section("本机检查") {
                    LabeledContent("应用", value: lane.title)
                    LabeledContent("自动收发", value: record.automaticPaused ? "已关闭" : "已开启")
                    if let last = record.last {
                        LabeledContent("最近检查") { Text(last, format: .dateTime.month().day().hour().minute()) }
                    }
                    if let automatic = record.lastAutomatic {
                        LabeledContent("发起方式", value: automatic ? "自动" : "手动")
                    }
                    if let date = record.lastSuccess {
                        LabeledContent("最近成功") { Text(date, format: .dateTime.month().day().hour().minute()) }
                    }
                }
                Section {
                    LabeledContent("状态", value: manager.busy.contains(lane) ? "检查中" : record.summary)
                    if let reason = record.frozen ?? record.lastFailure {
                        Label(reason.detail, systemImage: "exclamationmark.triangle")
                    }
                    if let date = record.serverDeadline(now: Date()) {
                        LabeledContent("服务器要求等待至") { Text(date, format: .dateTime.month().day().hour().minute()) }
                    }
                } footer: {
                    Text("成功表示本机完成一次检查或提交。请在另一台设备核对是否已接收。撤销本机授权会清除此处的信息。")
                }
            } else {
                ContentUnavailableView("已移除本机授权", systemImage: "lock.slash")
            }
        }.navigationTitle("同步诊断").navigationBarTitleDisplayMode(.inline)
    }
}

@MainActor struct CloudSettings: View {
    @ObservedObject var manager: CloudManager
    var body: some View {
        List {
            Section {
                ForEach(CloudLane.allCases, id: \.self) { lane in
                    NavigationLink {
                        MailboxSettings(lane: lane, manager: manager)
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(lane.title)
                                Text(manager.busy.contains(lane) ? "检查中" : manager.records[lane]?.summary ?? "未连接")
                                    .foregroundStyle(.secondary).font(.subheadline)
                            }.padding(.vertical, 3)
                        } icon: { Image(systemName: lane.icon) }
                    }.accessibilityIdentifier("shell.cloud." + lane.rawValue)
                }
            } footer: {
                Text("每个应用独立授权，仅与已配对的另一台设备自动交换。云同步不会向第三方平台写入记录。")
            }
            NavigationLink("配对、安全与恢复") {
                List {
                    Section("首次连接") {
                        Text("游戏和书籍先手动完成一次发送、回传与接收。影视先在两端互填配对码。在两台设备上为同一应用填写相同的专用 WebDAV 目录和加密密码。每对设备使用单独目录。")
                        Text("目录须已存在，支持 HTTPS、Basic 认证、强 ETag 与条件 PUT。请使用只允许访问该目录的专用账号，并启用服务器版本历史。")
                    }
                    Section("自动交换") {
                        Text("应用打开时和系统安排的后台刷新都可收发。即使本机没有变化，也可能需要回传空回执。仅自动合并安全的增量，删除和分歧需人工处理。自动写入遇到版本变化时，只重新读取并核对一次。若再次变化，将推迟至下次检查。")
                        Text("关闭自动收发会取消当前请求并保留配对，仍可手动处理。服务器限流期间，自动和手动请求都会等待。此设置不影响平台采集。")
                        Text("加密密码与服务器应用密码分开保管。两者保存在本机解锁后可访问的钥匙串，忘记加密密码无法找回。云端仍可见文件名、大小和访问时间。")
                    }
                    Section("遇到冲突") {
                        Text("先暂停另一端，分别备份。游戏或书籍可取回加密文件，在设备间交换页核对。手动推进轮次后重新授权。影视请到设备配对与同步中处理分歧，再回来重试。")
                        Text("撤销不会删除远端文件，也不能收回已经发出的请求。更换账号或设备前，请先核对上一轮是否送达。")
                    }
                }.navigationTitle("配对与恢复").navigationBarTitleDisplayMode(.inline)
            }
        }.navigationTitle("加密云同步").navigationBarTitleDisplayMode(.inline)
    }
}

@MainActor private struct MailboxSettings: View {
    let lane: CloudLane
    @ObservedObject var manager: CloudManager
    @Environment(\.scenePhase) private var scene
    @State private var directory = ""
    @State private var username = ""
    @State private var cellular = true
    @ObservedObject private var wake = BookWakeBridge.shared
    @State private var access = ""
    @State private var passphrase = ""
    @State private var confirmation = ""
    @State private var message: String?
    @State private var confirming = false
    @State private var removing = false
    @State private var seen: UUID?
    @State private var request: Task<Void, Never>?
    @State private var export: ExportFile?
    @State private var exporting = false
    @State private var conflicts = 0

    private struct ReviewKey: Equatable {
        let active: Bool
        let grant: UUID?
        let date: Date?
    }

    private var reviewKey: ReviewKey {
        let record = manager.records[lane]
        return ReviewKey(active: lane == .film && !busy && scene == .active && manager.available(lane),
                         grant: record?.grant, date: record?.last)
    }

    private var busy: Bool { manager.busy.contains(lane) || request != nil }
    private var ready: Bool {
        BackupLock.validPassword(passphrase) && passphrase == confirmation &&
        (try? CloudAccount.endpoint(lane: lane, directory: directory, username: username,
                                    access: access, passphrase: passphrase)) != nil
    }

    private func clearSecrets() {
        access = ""
        passphrase = ""
        confirmation = ""
    }

    private func perform(_ operation: @escaping @MainActor () async throws -> Void) {
        guard request == nil, scene == .active else { return }
        message = nil
        request = Task {
            defer { request = nil; BookWakeBridge.shared.refresh() }
            do { try await operation() }
            catch is CancellationError { message = "检查已取消。" }
            catch {
                if let date = manager.records[lane]?.serverDeadline(now: Date()) {
                    message = "服务器要求稍后重试。请在 " + date.formatted(date: .abbreviated, time: .shortened) + " 后再试。"
                } else { message = (error as? CloudFailure ?? .configuration).detail }
            }
        }
    }

    private func run(_ id: UUID, recovery: Bool = false) {
        perform {
            let result = try await manager.run(lane, grant: id, automatic: false, recovery: recovery)
            try Task.checkCancellation()
            if case .recovery(let bytes) = result, manager.records[lane]?.grant == id {
                export = ExportFile(bytes)
                exporting = true
            }
        }
    }

    var body: some View {
        Form {
            if let record = manager.records[lane] {
                Section {
                    LabeledContent("状态", value: busy ? "检查中" : record.summary)
                    LabeledContent("云端文件", value: lane.filename)
                    NavigationLink {
                        CloudDiagnostics(lane: lane, manager: manager)
                    } label: {
                        Label("同步诊断", systemImage: "stethoscope")
                    }.accessibilityIdentifier("shell.cloud.diagnostics")
                    if let until = record.serverDeadline(now: Date()) {
                        LabeledContent("服务器要求等待至") {
                            Text(until, format: .dateTime.month().day().hour().minute())
                        }.accessibilityIdentifier("shell.cloud.serverDeadline")
                    }
                    if !busy && manager.available(lane) {
                        let interval = wake.states[lane.job]?.interval ?? .read(.standard, key: lane.job.intervalKey)
                        let now = Date()
                        if let time = record.earliest(interval, now: now), time > now {
                            LabeledContent("最早自动检查") {
                                Text(time, format: .dateTime.month().day().hour().minute())
                            }.accessibilityIdentifier("shell.cloud.earliest")
                        }
                    }
                    if reviewKey.active && conflicts > 0 {
                        Label("有 \(conflicts) 项分歧，请到 FilmLog 的“需核对的版本”处理。", systemImage: "list.bullet.clipboard")
                            .accessibilityIdentifier("shell.cloud.film.conflicts")
                    }
                    if let frozen = record.frozen {
                        Label(frozen.detail, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.secondary).accessibilityIdentifier("shell.cloud.paused")
                    }
                    Button(record.frozen == nil ? "立即同步" : "重新核对并尝试同步") { run(record.grant) }
                        .disabled(busy || !manager.available(lane))
                    Button("取回云端加密文件") { run(record.grant, recovery: true) }
                        .disabled(busy || !manager.available(lane))
                } footer: { Text(lane.recovery) }
                Section {
                    Toggle("自动收发", isOn: Binding(
                        get: { manager.records[lane]?.automaticPaused == false },
                        set: { enabled in
                            do {
                                try manager.setPaused(lane, grant: record.grant,
                                                      seen: record.automaticPaused, paused: !enabled)
                                message = nil
                            } catch { message = "授权状态已变化，请重新核对自动收发设置。" }
                        }))
                        .accessibilityIdentifier("shell.cloud.automatic")
                    Toggle("允许使用蜂窝网络", isOn: Binding(
                        get: { manager.records[lane]?.allowsCellular ?? false },
                        set: { enabled in
                            do {
                                try manager.setCellular(lane, grant: record.grant,
                                                        seen: record.allowsCellular, allowed: enabled)
                                message = nil
                            } catch { message = "网络偏好未保存，请核对授权后重试。" }
                        }))
                        .accessibilityIdentifier("shell.cloud.cellular")
                } footer: {
                    Text("暂停自动收发会保留配对，仍可手动同步。蜂窝设置也适用于密文取回。关闭任一开关会取消当前请求。")
                }
                BookWakeStatusSection(bridge: wake, job: lane.job)
            } else {
                Section {
                    TextField("https:// 目录地址，以 / 结尾", text: $directory).keyboardType(.URL)
                    TextField("用户名", text: $username)
                    SecureField("服务器应用专用密码", text: $access)
                    Toggle("允许使用蜂窝网络", isOn: $cellular)
                        .accessibilityIdentifier("shell.cloud.cellular")
                } header: { Text("WebDAV 专用目录") }
                footer: { Text("\(lane.preparation)两端将在此目录读写 \(lane.filename)。") }
                Section {
                    SecureField("加密密码，至少 12 个字符", text: $passphrase)
                    SecureField("再次输入加密密码", text: $confirmation)
                    if !confirmation.isEmpty && passphrase != confirmation {
                        Text("两次加密密码不一致。").foregroundStyle(.secondary)
                    } else if !passphrase.isEmpty && access == passphrase {
                        Text("请将加密密码与服务器密码分开。").foregroundStyle(.secondary)
                    }
                    Button("授权自动同步") { confirming = true }
                        .disabled(!ready || busy || !manager.available(lane))
                        .accessibilityIdentifier("shell.cloud.authorize")
                } footer: { Text("两端使用相同的独立加密密码。请另行保管，忘记后无法恢复。") }
            }
            if busy { ProgressView("正在核对") }
            if !manager.available(lane) {
                Text("请先在切换器中打开并启用该应用，解除自动检查暂停并解锁设备。")
            }
            if let message { Text(message).foregroundStyle(.secondary).accessibilityIdentifier("shell.cloud.message") }
            Section {
                Button(manager.records[lane] == nil ? "清理本机残留授权" : "撤销本机授权", role: .destructive) {
                    seen = manager.records[lane]?.grant
                    removing = true
                }.disabled(manager.records[lane] == nil && busy)
            }
        }
        .task(id: reviewKey) {
            let key = reviewKey
            conflicts = 0
            guard key.active, key.grant != nil else { return }
            let count = try? await FilmLogCloud.conflictCount(databaseURL: BookWakeBridge.filmDatabase)
            guard !Task.isCancelled, key == reviewKey else { return }
            conflicts = count ?? 0
        }
        .privacySensitive()
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .navigationTitle(lane.title + " 云同步").navigationBarTitleDisplayMode(.inline)
        .alert("允许 \(lane.title) 自动收发？", isPresented: $confirming) {
            Button("授权并检查") {
                perform {
                    try await manager.connect(lane, directory: directory, username: username,
                                              access: access, passphrase: passphrase, allowsCellular: cellular)
                    clearSecrets()
                    guard let grant = manager.records[lane]?.grant else { throw CancellationError() }
                    _ = try await manager.run(lane, grant: grant, automatic: false)
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将在本机钥匙串保存凭据，前台和系统后台可自动合并与回传。请确认已启用版本历史并允许此应用读写专用目录。\n\(directory)")
        }
        .confirmationDialog("撤销本机授权？", isPresented: $removing, titleVisibility: .visible) {
            Button("移除凭据并停止同步", role: .destructive) {
                do {
                    try manager.disconnect(lane, seen: seen)
                    clearSecrets()
                    directory = ""
                    username = ""
                    message = "已移除本机授权，云端文件保持不变。"
                } catch { message = "授权状态已变化或钥匙串不可用，请核对后重试。" }
            }
        } message: { Text("已发出的请求可能仍会送达。") }
        .fileExporter(isPresented: $exporting, document: export, contentType: .data,
                      defaultFilename: lane.filename) { result in
            export = nil
            if case .failure = result { message = "文件未保存，请重试。" }
        }
        .onChange(of: scene) { _, phase in
            if phase == .background { clearSecrets(); request?.cancel() }
        }
        .onDisappear { request?.cancel(); clearSecrets() }
    }
}
