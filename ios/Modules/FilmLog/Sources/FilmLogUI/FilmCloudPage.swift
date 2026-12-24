#if os(iOS)
import SwiftUI
import FilmLogCore

@MainActor struct FilmCloudPage: View {
    let databaseURL: URL
    @State private var status: FilmCloudStatus?
    @State private var input = ""
    @State private var busy = false
    @State private var loaded = false
    @State private var message: String?
    @State private var confirmingPair = false
    @State private var confirmingReset = false
    @State private var selected: FilmCloudConflict?

    private var peer: UUID? {
        UUID(uuidString: input.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    var body: some View {
        List {
            if let status {
                Section("本机配对码") {
                    code(status.local)
                        .accessibilityIdentifier("film.cloud.local")
                }
                if let partner = status.peer {
                    Section("另一台设备") {
                        code(partner)
                        LabeledContent("已确认发送", value: "\(status.sent) 批")
                        LabeledContent("已接收", value: "\(status.received) 批")
                        if status.waiting { Label("等待同步或对方确认", systemImage: "clock") }
                        Text("两端打开应用切换器 → 加密云同步 → FilmLog，填入相同的专用 WebDAV 目录和独立加密密码，授权自动同步。")
                            .foregroundStyle(.secondary)
                    }
                    Section("需核对的版本") {
                        if status.conflicts.isEmpty {
                            Label("没有待处理的冲突", systemImage: "checkmark.circle").foregroundStyle(.secondary)
                        }
                        ForEach(status.conflicts) { item in
                            Button { selected = item } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(item.remote.label).font(.headline)
                                    Text(item.remote.details).lineLimit(2).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                } else {
                    Section {
                        TextField("另一台设备的配对码", text: $input)
                            .textInputAutocapitalization(.characters).autocorrectionDisabled()
                            .accessibilityIdentifier("film.cloud.peer")
                        Button("核对并配对") { confirmingPair = true }
                            .disabled(peer == nil || peer == status.local)
                            .accessibilityIdentifier("film.cloud.pair")
                    } footer: {
                        Text("在自己的两台设备上分别生成配对码，私下交换并互填。在此核对设备后，还需另行启用云同步。")
                    }
                }
                Button(status.peer == nil ? "更换配对码" : "解除本机配对", role: .destructive) {
                    confirmingReset = true
                }.accessibilityIdentifier("film.cloud.reset")
            } else if loaded {
                Section {
                    Button("生成本机配对码") { update { _ = try await $0.prepareCloud() } }
                        .accessibilityIdentifier("film.cloud.prepare")
                } footer: {
                    Text("仅支持两台设备。生成配对码不会联网或上传档案。")
                }
            }
            if busy { ProgressView("正在核对本机档案") }
            if let message { Text(message).foregroundStyle(.secondary) }
            Section {
                Button("刷新配对状态") { update() }
            } footer: {
                Text("同步包含作品、观看状态、季集、手动观影记录、日记、评分、影评和片单。平台账号、采集历史和待确认预览留在本机。不会根据缺失记录推断删除。冲突期间保留本机版本，核对后再同步。")
            }
        }
        .navigationTitle("设备配对与同步")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .disabled(busy)
        .task { update() }
        .onReceive(NotificationCenter.default.publisher(for: FilmLogCloud.statusChanged)) { note in
            if let url = note.object as? URL, url.standardizedFileURL == databaseURL.standardizedFileURL { update() }
        }
        .confirmationDialog("核对另一台设备", isPresented: $confirmingPair, titleVisibility: .visible) {
            Button("确认配对") {
                guard let local = status?.local, let peer else { return }
                update { try await $0.pairCloud(peer: peer, expected: local) }
            }
            Button("取消", role: .cancel) {}
        } message: { Text(peer?.uuidString ?? "") }
        .confirmationDialog("废弃当前配对码？", isPresented: $confirmingReset, titleVisibility: .visible) {
            Button("确认重置", role: .destructive) {
                guard let local = status?.local else { return }
                update { try await $0.unpairCloud(localID: local) }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("保留本机片库。清除本机同步进度、未确认包和未采纳的对方版本。远端文件不会被删除。请同时停用宿主的影视云同步，重新配对双方后使用新的空目录。")
        }
        .sheet(item: $selected) { conflict in
            NavigationStack {
                List {
                    Section("本机版本") { Text(conflict.local?.details ?? "本机没有此项").textSelection(.enabled) }
                    Section("另一台设备") { Text(conflict.remote.details).textSelection(.enabled) }
                    Section {
                        Button("保留本机版本") { resolve(conflict, remote: false) }
                        Button("采用对方版本", role: .destructive) { resolve(conflict, remote: true) }
                    } footer: {
                        Text("所选版本将用于后续同步。若云同步已暂停，请在应用切换器中恢复。")
                    }
                }
                .navigationTitle(conflict.remote.label)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("稍后处理") { selected = nil } } }
            }
        }
    }

    private func code(_ value: UUID) -> some View {
        Text(value.uuidString).font(.body.monospaced()).textSelection(.enabled)
    }

    private func resolve(_ item: FilmCloudConflict, remote: Bool) {
        selected = nil
        update { store in
            try await store.resolveCloud(item, acceptRemote: remote)
            NotificationCenter.default.post(name: FilmLogCloud.changed, object: databaseURL)
        }
    }

    private func update(_ action: @escaping @MainActor (FilmStore) async throws -> Void = { _ in }) {
        guard !busy else { return }
        busy = true
        message = nil
        Task {
            defer { busy = false }
            do {
                let store = try await FilmLogCloud.store(databaseURL)
                do { try await action(store) }
                catch { message = "未修改。请核对配对码及最新版本后重试。" }
                let previous = status
                status = try await store.cloudStatus()
                if previous?.conflicts.count != status?.conflicts.count {
                    NotificationCenter.default.post(name: FilmLogCloud.statusChanged, object: databaseURL)
                }
                if status?.peer != nil { input = "" }
                loaded = true
            } catch {
                message = "无法核对配对状态。请确认设备已解锁并重新读取。"
            }
        }
    }
}

private extension FilmCloudRow {
    var label: String {
        switch self {
        case .work: return "作品与观看状态"
        case .episode: return "剧集资料"
        case .note: return "私人档案"
        case .watch: return "观看记录"
        case .collection: return "片单"
        }
    }

    var details: String {
        switch self {
        case let .work(item, status):
            return [item.title, item.id, item.kind.name, status.name, item.originalTitle, item.year,
                    item.overview, item.posterPath].compactMap { $0 }.joined(separator: "\n")
        case let .episode(work, season, _, title, item, active):
            return [work, title, "S\(season) E\(item.number) · \(item.title)", item.airDate,
                    item.runtimeMinutes.map { "\($0) 分钟" }, active ? "当前剧集" : "已归档"]
                .compactMap { $0 }.joined(separator: "\n")
        case let .note(work, value):
            return [work, value.favorite == true ? "已收藏" : "未收藏",
                    value.rating.map { "\($0) 分" }, value.tags.joined(separator: " · "), value.review]
                .compactMap { $0 }.joined(separator: "\n")
        case let .watch(_, work, episode, date, seconds, diary):
            return [work, episode.map { "剧集 ID \($0)" }, date?.formatted() ?? "观看日期未知",
                    seconds.map { "\($0) 秒" }, diary].compactMap { $0 }.joined(separator: "\n")
        case let .collection(_, name, works): return ([name] + works).joined(separator: "\n")
        }
    }
}
#endif
