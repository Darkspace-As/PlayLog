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
        let latest = AutomaticChecks(stored: defaults.object(forKey: AutomaticChecks.key))
        guard let bytes = latest.updating(change, seen: seen) else {
            value = latest
            return false
        }
        defaults.set(bytes, forKey: AutomaticChecks.key)
        let actual = defaults.object(forKey: AutomaticChecks.key)
        guard (actual as? Data) == bytes else {
            value = AutomaticChecks(stored: Data())
            return false
        }
        value = AutomaticChecks(stored: bytes)
        return !value.needsRepair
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
        case .books: return "前台检查已授权的阅读备份"
        case .film: return "自动加载海报、热门与季集信息"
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
                Text("立即作用于所有窗口，不会撤销授权。手动操作和设备同步仍可进行。")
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
                    Text("仅当前窗口显示的应用可自动检查。具体连接和权限在各应用内管理。")
                }
            }
        }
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
