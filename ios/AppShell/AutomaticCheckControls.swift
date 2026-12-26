import SwiftUI

/// One writer for all scenes in this process. No cross-process writer is registered.
@MainActor final class AutomaticCheckStore: ObservableObject {
    static let shared = AutomaticCheckStore(defaults: .standard)
    private let defaults: UserDefaults
    @Published private(set) var value: AutomaticChecks

    init(defaults: UserDefaults) {
        self.defaults = defaults
        value = AutomaticChecks(stored: defaults.object(forKey: AutomaticChecks.key))
    }

    func apply(_ change: AutomaticChecks.Change, seen: AutomaticChecks) -> Bool {
        let result = AutomaticChecks.persist(change, seen: seen, in: defaults)
        value = result.state
        if self === AutomaticCheckStore.shared { BookWakeBridge.shared.refresh() }
        return result.saved
    }
}

extension AutomaticChecks {
    var summary: String {
        if needsRepair { return "已暂停，需修复" }
        if pauseAll { return "已全部暂停" }
        if paused.isEmpty { return "按各应用设置" }
        return "已暂停 \(paused.count) 项"
    }
}

@MainActor struct AutomaticCheckControls: View {
    @ObservedObject var store: AutomaticCheckStore
    let modules: [ModuleDescriptor]
    @State private var pending: Request?
    @State private var failed = false

    private struct Request: Identifiable {
        let id = UUID()
        let title: String
        let change: AutomaticChecks.Change
        let seen: AutomaticChecks
    }

    private func detail(_ id: ModuleID) -> String {
        switch id {
        case .games: return "平台账号自动读取与资料匹配"
        case .books: return "检查已授权的阅读备份"
        case .film: return "海报、热门、季集、Simkl 与 Jellyfin 配对"
        case .music: return ""
        }
    }

    private func commit(_ change: AutomaticChecks.Change, seen: AutomaticChecks) {
        if !store.apply(change, seen: seen) { failed = true }
    }

    var body: some View {
        let policy = store.value
        List {
            Section {
                if policy.needsRepair {
                    Label("设置异常，已暂停自动检查", systemImage: "exclamationmark.shield")
                    Button("修复并保持暂停") {
                        commit(.repair, seen: policy)
                    }.accessibilityIdentifier("shell.checks.repair")
                } else {
                    Button {
                        if policy.pauseAll {
                            pending = Request(title: "解除全部暂停？", change: .resume(nil), seen: policy)
                        } else {
                            commit(.pause(nil), seen: policy)
                        }
                    } label: {
                        Label(policy.pauseAll ? "解除全部暂停" : "暂停全部自动检查",
                              systemImage: policy.pauseAll ? "play.circle" : "pause.circle")
                    }
                    .accessibilityIdentifier("shell.checks.all")
                }
            } footer: {
                Text("更改立即作用于所有窗口。暂停也会停止加密云同步。授权保留，仍可手动交换文件。")
            }
            if !policy.needsRepair {
                Section {
                    ForEach(modules) { module in
                        let paused = policy.paused.contains(module.id)
                        Toggle(isOn: Binding(
                            get: { !paused },
                            set: { allow in
                                if allow {
                                    pending = Request(title: "恢复 \(module.name) 的自动检查？",
                                                      change: .resume(module.id), seen: policy)
                                } else {
                                    commit(.pause(module.id), seen: policy)
                                }
                            }
                        )) {
                            Label {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(module.name).font(.headline)
                                    Text(detail(module.id)).font(.subheadline).foregroundStyle(.secondary)
                                }.padding(.vertical, 4)
                            } icon: { Image(systemName: module.icon) }
                        }
                        .disabled(policy.pauseAll)
                        .accessibilityIdentifier("shell.checks." + module.id.rawValue)
                    }
                } header: {
                    Text(policy.pauseAll ? "已全部暂停 · 保留以下选择" : "允许应用按自身设置检查")
                } footer: {
                    Text("暂停某个应用也会暂停它的加密云同步。暂停 FilmLog 时，Simkl 和 Jellyfin 配对的授权、读取与确认保存都会暂停。仍可退出连接，或手动使用个人令牌读取 Jellyfin。")
                }
            }
            BookWakeStatusSection(bridge: .shared, job: .reading)
            BookWakeStatusSection(bridge: .shared, job: .film)
        }
        .onAppear { BookWakeBridge.shared.refresh() }
        .navigationTitle("自动检查").navigationBarTitleDisplayMode(.inline)
        .alert(item: $pending) { request in
            Alert(title: Text(request.title),
                  message: Text("恢复后，已授权的服务可按各应用设置自动访问网络。单独暂停的其他项目保持不变。"),
                  primaryButton: .default(Text("恢复")) { commit(request.change, seen: request.seen) },
                  secondaryButton: .cancel(Text("取消")))
        }
        .alert("未能保存更改", isPresented: $failed) {
            Button("知道了", role: .cancel) {}
        } message: { Text("请核对其他窗口的设置，确认后再试。") }
    }
}
