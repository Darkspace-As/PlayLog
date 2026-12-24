import SwiftUI

// The tab bar provides selection, tint and scaling for native symbols.
enum NavigationGlyph: String, CaseIterable {
    case today, discover, library, footprint, profile

    var title: String {
        switch self {
        case .today: return "今天"
        case .discover: return "发现"
        case .library: return "游戏库"
        case .footprint: return "足迹"
        case .profile: return "我的"
        }
    }

    var symbol: String {
        switch self {
        case .today: return "calendar"
        case .discover: return "safari"
        case .library: return "books.vertical"
        case .footprint: return "clock.arrow.circlepath"
        case .profile: return "person.crop.circle"
        }
    }
}

extension NavigationGlyph {
    static let standard: [Self] = [.today,.discover,.library,.footprint,.profile]
    static func ordered(_ value:String) -> [Self] {
        let tabs = value.split(separator:",").compactMap { Self(rawValue:String($0)) }
        return tabs.count == allCases.count && Set(tabs) == Set(allCases) ? tabs : standard
    }

    static func moved(_ tab:Self,in value:String,by delta:Int)->String? {
        var order=ordered(value)
        guard delta == -1 || delta == 1,let index=order.firstIndex(of:tab),
              order.indices.contains(index+delta) else {return nil}
        order.swapAt(index,index+delta)
        return order.map(\.rawValue).joined(separator:",")
    }
}

extension NavigationGlyph {
    var label: some View { Label(title,systemImage:symbol) }
}

/// Only the first push from a tab root needs to enter the tracked path.
/// Its payload is an ephemeral view factory, never Codable or persisted.
/// Identity is independent of game/account values and remains stable for a link.
struct PlayLogRootRoute: Hashable {
    let id: UUID
    private let build: @MainActor () -> AnyView

    @MainActor init<Destination: View>(id: UUID = UUID(), @ViewBuilder destination: @escaping @MainActor () -> Destination) {
        self.id = id
        self.build = { AnyView(destination()) }
    }

    @MainActor func makeView() -> AnyView { build() }
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// A single rule, regardless of minimization preference. Subsequent native
/// view-destination links may be unrepresented in the value path; the first
/// route remains present until the entire pushed hierarchy has returned.
enum PlayLogTabPolicy {
    static func hidesTabBar(rootDepth: Int) -> Bool { rootDepth > 0 }
}

struct PlayLogTabVisibility: ViewModifier {
    let hidden: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.toolbarVisibility(hidden ? .hidden : .visible, for: .tabBar)
        } else {
            content.toolbar(hidden ? .hidden : .visible, for: .tabBar)
        }
    }
}

struct PlayLogRootStack<Root: View>: View {
    @State private var path = NavigationPath()
    private let root: @MainActor (Binding<NavigationPath>) -> Root

    init(@ViewBuilder root: @escaping @MainActor (Binding<NavigationPath>) -> Root) { self.root = root }

    var body: some View {
        NavigationStack(path: $path) {
            root($path)
                .navigationDestination(for: PlayLogRootRoute.self) { route in
                    route.makeView().modifier(PlayLogTabVisibility(hidden: true))
                }
                .navigationDestination(for: GameHelpRoute.self) { route in
                    GameHelpDestination(route:route)
                }
                .navigationDestination(for: GameSettingsRoute.self) { route in
                    switch route {
                    case .help: PlayLogHelpCenter()
                    case .diagnostics: GameDiagnosticsPage()
                    }
                }
        }
        // The nearest ancestor managing the tab bar is the system TabView.
        // An explicit visible root restores the bar after native back/swipe.
        .modifier(PlayLogTabVisibility(hidden: PlayLogTabPolicy.hidesTabBar(rootDepth: path.count)))
    }
}

/// Use this at TAB ROOTS only. Nested pages keep their original native links
/// and destination bindings, so the first path entry remains authoritative.
struct PlayLogRootLink<Destination: View, LinkLabel: View>: View {
    @State private var id = UUID()
    private let destination: @MainActor () -> Destination
    private let label: LinkLabel

    init(@ViewBuilder destination: @escaping @MainActor () -> Destination,
         @ViewBuilder label: () -> LinkLabel) {
        self.destination = destination
        self.label = label()
    }

    var body: some View {
        NavigationLink(value: PlayLogRootRoute(id: id, destination: destination)) { label }
    }
}

struct BottomBarSettings: View {
    @AppStorage("playlogTabOrder") private var raw = ""
    var body: some View {
        List {
            Section {
                let tabs=NavigationGlyph.ordered(raw)
                ForEach(tabs,id:\.self) { glyph in
                    glyph.label
                        .frame(minHeight:PlayLogUI.touchTarget)
                        .accessibilityValue("第 \((tabs.firstIndex(of:glyph) ?? 0)+1) 项，共 \(tabs.count) 项")
                        .accessibilityAdjustableAction { direction in
                            let delta:Int
                            switch direction {
                            case .increment: delta=1
                            case .decrement: delta = -1
                            @unknown default: return
                            }
                            if let result=NavigationGlyph.moved(glyph,in:raw,by:delta) { raw=result }
                        }
                }
                .onMove { offsets, destination in
                    var order = NavigationGlyph.ordered(raw)
                    order.move(fromOffsets:offsets,toOffset:destination)
                    raw = order.map(\.rawValue).joined(separator:",")
                }
            } footer: { Text("拖动右侧把手调整位置。五个入口都将保留。") }
            Button("恢复默认顺序") { raw = "" }
        }.environment(\.editMode,.constant(.active))
         .modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:"底部导航"))
    }
}
