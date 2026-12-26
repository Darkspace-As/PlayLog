import SwiftUI
import UIKit

/// Keep one hosting controller per opened module. UIKit-backed tab bars can
/// still appear in accessibility queries when their SwiftUI parent is hidden,
/// so only attach the selected controller to the window. The coordinator
/// retains the inactive controller and its SwiftUI navigation state.
@MainActor private struct ModuleSurface<Content: View>: UIViewControllerRepresentable {
    let content: Content
    let visible: Bool

    func makeCoordinator() -> UIHostingController<Content> {
        UIHostingController(rootView: content)
    }

    func makeUIViewController(context: Context) -> UIViewController {
        UIViewController()
    }

    func updateUIViewController(_ container: UIViewController, context: Context) {
        let child = context.coordinator
        child.rootView = content
        if visible {
            guard child.parent == nil else { return }
            container.addChild(child)
            child.view.frame = container.view.bounds
            child.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            container.view.addSubview(child.view)
            child.didMove(toParent: container)
        } else if child.parent === container {
            Self.detach(child)
        }
    }

    static func dismantleUIViewController(_ container: UIViewController,
                                         coordinator: UIHostingController<Content>) {
        if coordinator.parent === container { detach(coordinator) }
    }

    private static func detach(_ child: UIViewController) {
        child.willMove(toParent: nil)
        child.view.removeFromSuperview()
        child.removeFromParent()
    }
}

/// Keep a stable identity for each opened root, independent of the user's menu order.
@MainActor struct MultiAppShell<Root: View>: View {
    @ObservedObject private var automatic: AutomaticCheckStore
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(ShellPreferences.storageKey) private var stored = Data()
    @SceneStorage("app.darkspace.shell.window.v1") private var windowSelection = ""
    @State private var phoneSelection = ""
    @State private var mounted = Set<ModuleID>()
    @State private var presenting = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var pending: ShellPreferences?
    @State private var opening: ModuleID?
    @State private var editingBase: ShellPreferences?
    @State private var settingsChanged = false
    let root: (ModuleID, Bool, Bool, @escaping () -> Void) -> Root

    init(automatic: AutomaticCheckStore,
         @ViewBuilder root: @escaping (ModuleID, Bool, Bool, @escaping () -> Void) -> Root) {
        self.automatic = automatic
        self.root = root
    }

    // Scene restoration is per-window on iPad. An iPhone has one root, so a
    // stale scene snapshot must not supersede its persisted last selection
    // on a cold launch. A pinned startup still applies only at launch.
    private var isPhone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    private var preferences: ShellPreferences {
        ShellPreferences.restore(stored).forWindow(isPhone ? phoneSelection : windowSelection)
    }

    var body: some View {
        let window = preferences
        let current = window.current
        ZStack {
            ForEach(ModuleDescriptor.installed) { module in
                let visible = current == module.id
                if visible || mounted.contains(module.id) {
                    let permitted = automatic.value.permits(module.id, in: window, active: scenePhase == .active)
                    let interactive = automatic.value.permitsBrowserSession(
                        module.id, in: window, background: scenePhase == .background)
                    let content = root(module.id, permitted, interactive) {
                        guard preferences.current == module.id else { return }
                        editingBase = preferences
                        presenting = true
                    }
                    .environment(\.scenePhase, visible || scenePhase == .background ? scenePhase : .inactive)
                    .disabled(!visible)
                    ModuleSurface(content: content, visible: visible)
                        .ignoresSafeArea(.container)
                        .allowsHitTesting(visible)
                        .accessibilityHidden(!visible)
                        .zIndex(visible ? 1 : 0)
                }
            }
        }
        .onChange(of: stored) { _, _ in BookWakeBridge.shared.refresh() }
        .onChange(of: current, initial: true) { _, next in
            mounted.insert(next)
            if !isPhone { windowSelection = next.rawValue }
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
            let selected = shared.forWindow(pending.last).last
            if isPhone { phoneSelection = selected }
            else { windowSelection = selected }
        }) {
            ModuleSwitcher(draft: editingBase ?? preferences, automatic: automatic) { updated, target in
                pending = updated
                opening = target
                presenting = false
            }
            .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }
}

@MainActor private struct ModuleSwitcher: View {
    @ObservedObject var automatic: AutomaticCheckStore
    @State private var draft: ShellPreferences
    private let original: ShellPreferences
    @State private var showingDiscard = false
    @ScaledMetric(relativeTo: .title2) private var iconWidth: CGFloat = 36

    init(draft: ShellPreferences, automatic: AutomaticCheckStore, apply: @escaping (ShellPreferences, ModuleID?) -> Void) {
        self.automatic = automatic
        original = draft
        _draft = State(initialValue: draft)
        self.apply = apply
    }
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
                                    .font(.title2).frame(width: iconWidth).foregroundStyle(.tint)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(module.name).font(.headline).foregroundStyle(.primary)
                                    if module.id == draft.startup {
                                        Label("启动应用", systemImage: "pin.fill")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                if module.id == draft.current {
                                    Image(systemName: "checkmark").accessibilityLabel("当前应用")
                                }
                            }.padding(.vertical, 6).contentShape(Rectangle())
                        }
                        .accessibilityAddTraits(module.id == draft.current ? .isSelected : [])
                        .accessibilityIdentifier("shell.open." + module.id.rawValue)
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
                    NavigationLink {
                        CloudSettings(manager: .shared)
                    } label: {
                        Label("加密云同步", systemImage: "icloud.and.arrow.up")
                    }.accessibilityIdentifier("shell.cloud")
                    NavigationLink {
                        AutomaticCheckControls(store: automatic, modules: ordered)
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("自动检查")
                                Text(automatic.value.summary).font(.subheadline).foregroundStyle(.secondary)
                            }
                        } icon: { Image(systemName: "arrow.triangle.2.circlepath") }
                    }.accessibilityIdentifier("shell.checks")
                }
            }
            .navigationTitle("切换应用").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        if draft == original { dismiss() } else { showingDiscard = true }
                    }.accessibilityIdentifier("shell.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { apply(draft, nil) }.accessibilityIdentifier("shell.done")
                }
            }
        }
        .interactiveDismissDisabled(draft != original)
        .confirmationDialog("放弃未保存的应用设置？", isPresented: $showingDiscard, titleVisibility: .visible) {
            Button("放弃更改", role: .destructive) { dismiss() }.accessibilityIdentifier("shell.discard")
            Button("继续编辑", role: .cancel) {}
        }
    }

    private var management: some View {
        List {
            Section {
                Picker("新窗口打开", selection: Binding(
                    get: { draft.startup },
                    set: { draft.setStartup($0) }
                )) {
                    Text("上次使用的应用").tag(nil as ModuleID?)
                    ForEach(ordered.filter { draft.enabled($0.id) }) { module in
                        Label(module.name, systemImage: module.icon).tag(Optional(module.id))
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("shell.startup")
            } footer: {
                Text("恢复已有窗口时，优先回到该窗口上次打开的应用。")
            }
            Section {
                ForEach(ordered) { module in
                    Toggle(isOn: Binding(get: { draft.enabled(module.id) }, set: {
                        draft.setEnabled($0, for: module.id)
                    })) {
                        Label(module.name, systemImage: module.icon)
                    }
                    .disabled(draft.enabled(module.id) && draft.order.count - draft.disabled.count == 1)
                    .accessibilityIdentifier("shell.enable." + module.id.rawValue)
                    .accessibilityActions {
                        if draft.order.first != module.id.rawValue {
                            Button("上移") { draft.step(module.id, up: true) }
                        }
                        if draft.order.last != module.id.rawValue {
                            Button("下移") { draft.step(module.id, up: false) }
                        }
                    }
                }.onMove { offsets, destination in
                    var ids = draft.order
                    ids.move(fromOffsets: offsets, toOffset: destination)
                    draft.reorder(ids)
                }
            } header: {
                Text("显示与排序")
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
        let storage = UserDefaults(suiteName: "app.darkspace.shell.preview")!
        return MultiAppShell(automatic: AutomaticCheckStore(defaults: storage)) { id, _, _, present in
            if id == .games {
                NavigationStack { Button("切换应用", action: present).navigationTitle("示例一") }
            } else {
                TabView {
                    Button("切换应用", action: present).tabItem { Label("示例二", systemImage: "book") }
                    Text("示例").tabItem { Label("摘要", systemImage: "list.bullet") }
                }
            }
        }.defaultAppStorage(storage)
    }
}
#endif
