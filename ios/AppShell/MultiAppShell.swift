import SwiftUI

/// Keep a stable identity for each opened root, independent of the user's menu order.
struct MultiAppShell<Root: View>: View {
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("app.darkspace.shell.preferences.v1") private var stored = Data()
    @SceneStorage("app.darkspace.shell.window.v1") private var windowSelection = ""
    @State private var mounted = Set<ModuleID>()
    @State private var presenting = false
    @State private var pending: ShellPreferences?
    @State private var opening: ModuleID?
    @State private var editingBase: ShellPreferences?
    @State private var settingsChanged = false
    let root: (ModuleID, @escaping () -> Void) -> Root

    init(@ViewBuilder root: @escaping (ModuleID, @escaping () -> Void) -> Root) {
        self.root = root
    }

    private var preferences: ShellPreferences { ShellPreferences.restore(stored).forWindow(windowSelection) }

    var body: some View {
        let current = preferences.current
        ZStack {
            ForEach(ModuleDescriptor.installed) { module in
                let visible = current == module.id
                if visible || mounted.contains(module.id) {
                    root(module.id) {
                        guard preferences.current == module.id else { return }
                        editingBase = preferences
                        presenting = true
                    }
                    .environment(\.scenePhase, visible ? scenePhase : .inactive)
                    .opacity(visible ? 1 : 0)
                    .allowsHitTesting(visible)
                    .accessibilityHidden(!visible)
                    .disabled(!visible)
                    .zIndex(visible ? 1 : 0)
                }
            }
        }
        .onChange(of: current, initial: true) { _, next in
            mounted.insert(next)
            windowSelection = next.rawValue
        }
        .alert("另一窗口已更新应用设置", isPresented: $settingsChanged) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text("本次更改未保存，请重新打开切换器。")
        }
        .sheet(isPresented: $presenting, onDismiss: {
            defer { pending = nil; editingBase = nil; opening = nil }
            guard let pending, let editingBase else { return }
            let latest = ShellPreferences.restore(stored)
            guard let shared = latest.applying(pending, from: editingBase, opening: opening),
                  let data = try? JSONEncoder().encode(shared) else {
                settingsChanged = true
                return
            }
            stored = data
            windowSelection = shared.forWindow(pending.last).last
        }) {
            ModuleSwitcher(draft: editingBase ?? preferences) { updated, target in
                pending = updated
                opening = target
                presenting = false
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }
}

private struct ModuleSwitcher: View {
    @State var draft: ShellPreferences
    let apply: (ShellPreferences, ModuleID?) -> Void
    @Environment(\.dismiss) private var dismiss

    private var ordered: [ModuleDescriptor] {
        draft.order.compactMap { key in ModuleDescriptor.installed.first { $0.id.rawValue == key } }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(ordered.filter { draft.enabled($0.id) }) { module in
                        Button {
                            draft.select(module.id)
                            apply(draft, module.id)
                        } label: {
                            HStack(spacing: 16) {
                                Image(systemName: module.icon)
                                    .font(.title2).frame(width: 36).foregroundStyle(.tint)
                                Text(module.name).font(.headline).foregroundStyle(.primary)
                                Spacer()
                                if module.id == draft.current {
                                    Image(systemName: "checkmark").accessibilityLabel("当前应用")
                                }
                            }.padding(.vertical, 6).contentShape(Rectangle())
                        }.accessibilityIdentifier("shell.open." + module.id.rawValue)
                    }
                }
                Section {
                    NavigationLink {
                        management
                    } label: {
                        Label("管理应用", systemImage: "slider.horizontal.3")
                    }.accessibilityIdentifier("shell.manage")
                    NavigationLink {
                        BackupCenter(modules: ordered, preferences: draft) { id in
                            draft.select(id)
                            apply(draft, id)
                        }
                    } label: {
                        Label("备份与恢复", systemImage: "externaldrive")
                    }.accessibilityIdentifier("shell.backup")
                }
            }
            .navigationTitle("切换应用").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { apply(draft, nil) }.accessibilityIdentifier("shell.done")
                }
            }
        }
    }

    private var management: some View {
        List {
            Section {
                ForEach(ordered) { module in
                    Toggle(isOn: Binding(get: { draft.enabled(module.id) }, set: {
                        draft.setEnabled($0, for: module.id)
                    })) {
                        Label(module.name, systemImage: module.icon)
                    }
                    .disabled(draft.enabled(module.id) && draft.order.count - draft.disabled.count == 1)
                    .accessibilityIdentifier("shell.enable." + module.id.rawValue)
                }.onMove { offsets, destination in
                    var ids = draft.order
                    ids.move(fromOffsets: offsets, toOffset: destination)
                    draft.reorder(ids)
                }
            } footer: {
                Text("至少保留一个应用。停用会隐藏入口，所有记录仍保存在本机。")
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("管理应用").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("完成") { apply(draft, nil) }.accessibilityIdentifier("shell.apply")
            }
        }
    }
}

#if DEBUG
// Exercise distinct roots without mounting a real account or opening an archive.
struct ShellPreview: PreviewProvider {
    static var previews: some View {
        MultiAppShell { id, present in
            if id == .games {
                NavigationStack { Button("切换应用", action: present).navigationTitle("示例一") }
            } else {
                TabView {
                    Button("切换应用", action: present).tabItem { Label("示例二", systemImage: "book") }
                    Text("示例").tabItem { Label("摘要", systemImage: "list.bullet") }
                }
            }
        }.defaultAppStorage(UserDefaults(suiteName: "app.darkspace.shell.preview")!)
    }
}
#endif
