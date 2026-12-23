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

    var label: some View { Label(title,systemImage:symbol) }
}

extension NavigationGlyph {
    static let standard: [Self] = [.today,.discover,.library,.footprint,.profile]
    static func ordered(_ value:String) -> [Self] {
        let tabs = value.split(separator:",").compactMap { Self(rawValue:String($0)) }
        return tabs.count == allCases.count && Set(tabs) == Set(allCases) ? tabs : standard
    }
}

struct BottomBarSettings: View {
    @AppStorage("playlogTabOrder") private var raw = ""
    var body: some View {
        List {
            Section {
                ForEach(NavigationGlyph.ordered(raw),id:\.self) { glyph in glyph.label }
                .onMove { offsets, destination in
                    var order = NavigationGlyph.ordered(raw)
                    order.move(fromOffsets:offsets,toOffset:destination)
                    raw = order.map(\.rawValue).joined(separator:",")
                }
            } footer: { Text("拖动右侧把手调整位置。五个入口都将保留。") }
            Button("恢复默认顺序") { raw = "" }
        }.environment(\.editMode,.constant(.active)).navigationTitle("底部导航").navigationBarTitleDisplayMode(.inline).toolbar(.hidden,for:.tabBar)
    }
}
