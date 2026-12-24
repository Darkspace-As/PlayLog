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
    @State private var pairTarget: (local: UUID, remote: UUID)?
    @State private var resetTarget: FilmCloudStatus?
    @State private var confirmingPair = false
    @State private var confirmingReset = false
    @State private var selected: FilmCloudConflict?
    @State private var confirmChoice = false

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
                    paired(status, partner: partner)
                } else {
                    Section {
                        TextField("另一台设备的配对码", text: $input)
                            .textInputAutocapitalization(.characters).autocorrectionDisabled()
                            .accessibilityIdentifier("film.cloud.peer")
                        Button("核对并配对") {
                            guard let peer else { return }
                            pairTarget = (status.local, peer)
                            confirmingPair = true
                        }
                            .disabled(peer == nil || peer == status.local)
                            .accessibilityIdentifier("film.cloud.pair")
                    } footer: {
                        Text("在自己的两台设备上分别生成配对码，私下交换并互填。在此核对设备后，还需另行启用云同步。")
                    }
                }
                Button(status.peer == nil ? "更换配对码" : "解除本机配对", role: .destructive) {
                    resetTarget = status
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
        .confirmationDialog("核对另一台设备", isPresented: $confirmingPair, titleVisibility: .visible, presenting: pairTarget) { target in
            Button("确认配对") {
                update { try await $0.pairCloud(peer: target.remote, expected: target.local) }
            }
            Button("取消", role: .cancel) {}
        } message: { target in Text(target.remote.uuidString) }
        .confirmationDialog("废弃当前配对码？", isPresented: $confirmingReset, titleVisibility: .visible, presenting: resetTarget) { target in
            Button("确认重置", role: .destructive) {
                update { try await FilmLogCloud.revoke($0, databaseURL: databaseURL, local: target.local, expected: target) }
            }
            Button("取消", role: .cancel) {}
        } message: { target in
            Text("本机 \(target.local.uuidString)\n保留本机片库。清除本机同步进度、未确认包和其他版本。远端文件不会被删除。请另行清理宿主云凭据，重新配对双方后使用新的空目录。")
        }
        .sheet(item: $selected) { conflict in comparison(conflict) }
    }

    @ViewBuilder private func paired(_ status: FilmCloudStatus, partner: UUID) -> some View {
        Section("另一台设备") {
            code(partner)
            LabeledContent("已确认发送", value: "\(status.sent) 批")
            LabeledContent("已接收", value: "\(status.received) 批")
            if status.more {
                Label("当前批次确认后将继续传输", systemImage: "rectangle.stack")
                    .foregroundStyle(.secondary)
            }
            if status.requiresOriginalDirectory {
                Label("旧授权仍有待确认的数据。请恢复原目录，核对已有文件。", systemImage: "exclamationmark.triangle")
            } else if status.observed {
                Label("已在云端核对，等待另一台设备确认", systemImage: "clock")
            } else if status.waiting {
                Label("待发布或核对云端文件", systemImage: "arrow.triangle.2.circlepath")
            } else {
                Label("本机没有待确认包", systemImage: "tray")
            }
            Text("两端打开应用切换器 → 加密云同步 → FilmLog，填入相同的专用 WebDAV 目录和独立加密密码，授权自动同步。")
                .foregroundStyle(.secondary)
        }
        Section("需核对的版本") {
            if status.conflicts.isEmpty {
                Label("没有待处理的冲突", systemImage: "checkmark.circle").foregroundStyle(.secondary)
            }
            ForEach(status.conflicts) { item in reviewLink(item, titles: status.titles) }
        }
        if let previous = status.previous {
            Section {
                reviewLink(previous, titles: status.titles)
                ForEach(status.earlier) { item in reviewLink(item, titles: status.titles) }
            } header: {
                Text("可切回的版本")
            } footer: {
                Text("本机最多保留 10 项最近核对时未采用的版本，总计最多 8 MB，每项保留一个。再次切换会保留刚刚替换的版本。解除配对后清除。")
            }
        }
    }

    private func reviewLink(_ item: FilmCloudConflict, titles: [String: String]) -> some View {
        Button {
            confirmChoice = false
            selected = item
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text(item.remote.label).font(.headline)
                Text(item.remote.details(titles)).lineLimit(2).foregroundStyle(.secondary)
            }
        }.accessibilityHint(item.previous ? "比较当前与保留版本" : "比较两台设备上的版本")
    }

    private func comparison(_ conflict: FilmCloudConflict) -> some View {
        NavigationStack {
            List {
                Section("本机版本") {
                    Text(conflict.local?.details(status?.titles ?? [:]) ?? "本机没有此项").textSelection(.enabled)
                }
                Section(conflict.previous ? "保留的另一版本" : "另一台设备") {
                    Text(conflict.remote.details(status?.titles ?? [:])).textSelection(.enabled)
                }
                Section {
                    if !conflict.previous {
                        Button("保留本机版本") { resolve(conflict, remote: false) }
                    }
                    Button(conflict.previous ? "切换到保留版本" : "采用对方版本", role: .destructive) {
                        confirmChoice = true
                    }
                    .confirmationDialog("更新本机记录并在后续同步中使用？", isPresented: $confirmChoice, titleVisibility: .visible) {
                        Button("确认切换") { resolve(conflict, remote: true) }
                        Button("取消", role: .cancel) {}
                    }
                } footer: {
                    Text("所选版本将用于后续同步。若云同步已暂停，请在应用切换器中恢复。")
                }.disabled(busy)
            }
            .navigationTitle(conflict.remote.label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("稍后处理") { selected = nil } } }
        }
    }

    private func code(_ value: UUID) -> some View {
        Text(value.uuidString).font(.body.monospaced()).textSelection(.enabled)
    }

    private func resolve(_ item: FilmCloudConflict, remote: Bool) {
        selected = nil
        update { store in
            try await store.resolveCloud(item, acceptRemote: remote)
            if remote { NotificationCenter.default.post(name: FilmLogCloud.changed, object: databaseURL) }
            NotificationCenter.default.post(name: FilmLogCloud.statusChanged, object: databaseURL)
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
                if previous?.conflicts.count != status?.conflicts.count || previous?.peer != status?.peer {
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

    func details(_ titles: [String: String]) -> String {
        func titleFor(_ work: String) -> String { titles[work] ?? work }
        switch self {
        case let .work(item, status):
            return [item.title, item.id, item.kind.name, status.name, item.originalTitle, item.year,
                    item.overview, item.posterPath].compactMap { $0 }.joined(separator: "\n")
        case let .episode(work, season, _, title, item, active):
            return [titleFor(work), title, "S\(season) E\(item.number) · \(item.title)", item.airDate,
                    item.runtimeMinutes.map { "\($0) 分钟" }, active ? "当前剧集" : "已归档"]
                .compactMap { $0 }.joined(separator: "\n")
        case let .note(work, value):
            return [titleFor(work), value.favorite.map { $0 ? "已收藏" : "未收藏" } ?? "收藏状态未知",
                    value.rating.map { "\($0) 分" }, value.tags.joined(separator: " · "), value.review]
                .compactMap { $0 }.joined(separator: "\n")
        case let .watch(_, work, episode, date, seconds, diary):
            return [titleFor(work), episode.map { "剧集 ID \($0)" }, date?.formatted() ?? "观看日期未知",
                    seconds.map { "\($0) 秒" }, diary].compactMap { $0 }.joined(separator: "\n")
        case let .collection(_, name, works): return ([name] + works.map(titleFor)).joined(separator: "\n")
        }
    }
}
#endif
