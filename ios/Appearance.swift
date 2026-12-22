import SwiftUI
import UIKit

enum PlayLogPalette: String, CaseIterable, Identifiable {
    case sea, blue, violet, amber, graphite, sky, jade, rose
    var id: String { rawValue }
    var title: String {
        switch self {
        case .sea: "海盐青"
        case .blue: "深海蓝"
        case .violet: "暮色紫"
        case .amber: "暖砂橙"
        case .graphite: "石墨灰"
        case .sky: "晴空蓝"
        case .jade: "翡翠绿"
        case .rose: "绯红"
        }
    }
    private var hues: (UIColor,UIColor) {
        switch self {
        case .sea: (UIColor(red:0.03,green:0.47,blue:0.48,alpha:1),UIColor(red:0.47,green:0.87,blue:0.82,alpha:1))
        case .blue: (UIColor(red:0.14,green:0.36,blue:0.69,alpha:1),UIColor(red:0.57,green:0.75,blue:1,alpha:1))
        case .violet: (UIColor(red:0.47,green:0.33,blue:0.71,alpha:1),UIColor(red:0.79,green:0.67,blue:1,alpha:1))
        case .amber: (UIColor(red:0.60,green:0.33,blue:0.10,alpha:1),UIColor(red:0.96,green:0.75,blue:0.53,alpha:1))
        case .graphite: (UIColor(red:0.26,green:0.29,blue:0.32,alpha:1),UIColor(red:0.82,green:0.84,blue:0.87,alpha:1))
        case .sky: (UIColor(red:0.07,green:0.41,blue:0.65,alpha:1),UIColor(red:0.55,green:0.83,blue:1,alpha:1))
        case .jade: (UIColor(red:0.09,green:0.43,blue:0.31,alpha:1),UIColor(red:0.50,green:0.87,blue:0.70,alpha:1))
        case .rose: (UIColor(red:0.64,green:0.18,blue:0.33,alpha:1),UIColor(red:1,green:0.67,blue:0.76,alpha:1))
        }
    }
    var accent: Color {
        let pair = hues
        return Color(uiColor:UIColor { traits in traits.userInterfaceStyle == .dark ? pair.1 : pair.0 })
    }
    var hero: [Color] {
        switch self {
        case .sea: [Color(red:0.07,green:0.15,blue:0.25),Color(red:0.08,green:0.37,blue:0.39)]
        case .blue: [Color(red:0.08,green:0.15,blue:0.29),Color(red:0.17,green:0.37,blue:0.62)]
        case .violet: [Color(red:0.15,green:0.11,blue:0.28),Color(red:0.40,green:0.28,blue:0.59)]
        case .amber: [Color(red:0.22,green:0.16,blue:0.11),Color(red:0.58,green:0.35,blue:0.18)]
        case .graphite: [Color(red:0.14,green:0.16,blue:0.20),Color(red:0.33,green:0.37,blue:0.42)]
        case .sky: [Color(red:0.08,green:0.19,blue:0.29),Color(red:0.22,green:0.48,blue:0.67)]
        case .jade: [Color(red:0.09,green:0.21,blue:0.17),Color(red:0.20,green:0.49,blue:0.35)]
        case .rose: [Color(red:0.25,green:0.14,blue:0.21),Color(red:0.58,green:0.32,blue:0.44)]
        }
    }
}
enum PlayLogMode: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: String { switch self { case .system: "跟随系统"; case .light: "浅色"; case .dark: "深色" } }
    var scheme: ColorScheme? { switch self { case .system: nil; case .light: .light; case .dark: .dark } }
}

// Original visual presets: independent of color and brightness, and never
// affect saved sessions, account state or synchronization.
enum PlayLogLayout: String, CaseIterable, Identifiable {
    case journal, arena, focus, stream, cinema, studio
    var id: String { rawValue }
    var title: String {
        switch self {
        case .journal: "游迹经典"
        case .arena: "游戏聚合"
        case .focus: "静谧极简"
        case .stream: "时间信息流"
        case .cinema: "光影展厅"
        case .studio: "数据工作台"
        }
    }
    var subtitle: String {
        switch self {
        case .journal: "均衡卡片与清晰层级"
        case .arena: "紧凑数据、横向封面、排行"
        case .focus: "纯净背景、留白、轻量列表"
        case .stream: "按日分组、连续足迹"
        case .cinema: "大幅封面、沉浸浏览"
        case .studio: "整齐指标、紧凑统计"
        }
    }
    var neutralHero: Bool { self == .focus || self == .stream || self == .studio }
    var dashboard: Bool { self == .arena || self == .studio }
    var defaultGrid: Bool { self == .cinema }
    var verticalDiscover: Bool { self == .focus || self == .stream || self == .cinema }
    var radius: CGFloat {
        switch self {
        case .arena, .studio: 9
        case .stream: 10
        case .focus: 16
        case .journal: 18
        case .cinema: 24
        }
    }
    var gap: CGFloat { self == .arena || self == .studio ? 9 : self == .cinema ? 20 : 15 }
    var heroInk: Color { neutralHero ? .primary : .white }
    var heroSecondary: Color { neutralHero ? .secondary : .white.opacity(0.72) }
    var historyWidth: CGFloat { self == .arena || self == .studio ? 82 : self == .cinema ? 100 : self == .focus ? 36 : 46 }
    var historyHeight: CGFloat { self == .stream ? 46 : self == .focus ? 44 : self == .arena || self == .studio ? 47 : self == .cinema ? 62 : 58 }
    func heroSurface(_ palette:PlayLogPalette) -> AnyShapeStyle {
        neutralHero ? AnyShapeStyle(Color(uiColor:.secondarySystemGroupedBackground)) :
            AnyShapeStyle(LinearGradient(colors:palette.hero,startPoint:.topLeading,endPoint:.bottomTrailing))
    }
    func surface(_ palette:PlayLogPalette) -> Color {
        // System semantic surfaces preserve contrast in both modes.
        self == .stream || self == .focus ? Color(uiColor:.systemBackground) : Color(uiColor:.systemGroupedBackground)
    }
}

private struct PlayLogLayoutKey: EnvironmentKey { static let defaultValue = PlayLogLayout.arena }
private struct PlayLogPaletteKey: EnvironmentKey { static let defaultValue = PlayLogPalette.sea }
extension EnvironmentValues {
    var playlogLayout: PlayLogLayout {
        get { self[PlayLogLayoutKey.self] }
        set { self[PlayLogLayoutKey.self] = newValue }
    }
    var playlogPalette: PlayLogPalette {
        get { self[PlayLogPaletteKey.self] }
        set { self[PlayLogPaletteKey.self] = newValue }
    }
}

struct LayoutMiniature: View {
    let layout:PlayLogLayout
    let palette:PlayLogPalette
    private var stats:some View {
        VStack(alignment:.leading,spacing:4) {
            Capsule().fill(layout.heroSecondary).frame(width:24,height:3)
            Capsule().fill(layout.heroInk).frame(width:46,height:6)
            HStack(alignment:.bottom,spacing:4) {
                ForEach(Array([6,12,8,19,13].enumerated()),id:\.offset) { i,height in
                    RoundedRectangle(cornerRadius:2).fill(layout.neutralHero ? palette.accent.opacity(0.55) : Color.white.opacity(0.55))
                        .frame(height:CGFloat(height)).frame(maxWidth:.infinity)
                }
            }
        }.padding(7).background(layout.heroSurface(palette),in:.rect(cornerRadius:layout.radius/2))
    }
    private var entries:some View {
        VStack(alignment:.leading,spacing:4) {
            ForEach(0..<3) { _ in
                HStack(spacing:4) {
                    RoundedRectangle(cornerRadius:layout == .stream ? 6 : 2).fill(palette.accent.opacity(0.33))
                        .frame(width:layout == .arena ? 27 : layout == .focus ? 11 : 16,height:11)
                    VStack(alignment:.leading,spacing:3) {
                        Capsule().fill(Color.primary.opacity(0.45)).frame(height:3)
                        Capsule().fill(Color.secondary.opacity(0.2)).frame(width:22,height:2)
                    }
                }
            }
        }
    }
    var body:some View {
        VStack(spacing:5) {
            HStack {
                Capsule().fill(Color.primary.opacity(0.45)).frame(width:28,height:4)
                Spacer()
                Capsule().fill(palette.accent).frame(width:13,height:4)
            }
            if layout == .studio {
                HStack(alignment:.top,spacing:5) { stats;entries.frame(maxWidth:.infinity) }
            } else {
                stats
                if layout == .cinema {
                    HStack(spacing:4) {
                        ForEach(0..<3) { _ in RoundedRectangle(cornerRadius:4).fill(palette.accent.opacity(0.35)).frame(height:18) }
                    }
                } else {entries}
            }
            Spacer(minLength:0)
            HStack {
                ForEach(0..<5) { index in
                    RoundedRectangle(cornerRadius:2).strokeBorder(index==0 ? palette.accent : Color.secondary.opacity(0.65),lineWidth:1).frame(width:7,height:7).frame(maxWidth:.infinity)
                }
            }.padding(3).background(Color.secondary.opacity(0.08),in:.rect(cornerRadius:layout.dashboard || layout == .stream ? 2 : 9))
        }.padding(8).frame(height:132).frame(maxWidth:.infinity)
         .background(Color(uiColor:.systemBackground),in:.rect(cornerRadius:10))
         .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(Color.secondary.opacity(0.13)))
         .accessibilityHidden(true)
    }
}

private struct PlayLogAccent: EnvironmentKey { static let defaultValue:Color = PlayLogPalette.sea.accent }
extension EnvironmentValues {
    var playlogAccent: Color {
        get { self[PlayLogAccent.self] }
        set { self[PlayLogAccent.self] = newValue }
    }
}

struct PlayLogChrome: ViewModifier {
    let glass: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.playlogLayout) private var layout
    private var material:Material { layout == .cinema ? .ultraThin : layout == .focus ? .thin : .regular }
    func body(content:Content) -> some View {
        content
            .toolbarBackground(glass && !reduceTransparency ? AnyShapeStyle(material) : AnyShapeStyle(Color(uiColor:.systemBackground)),for:.navigationBar,.tabBar)
            .toolbarBackground(.visible,for:.navigationBar,.tabBar)
    }
}

struct PlayLogListChrome:ViewModifier {
    var squareRows = false
    @Environment(\.playlogLayout) private var layout
    @Environment(\.playlogPalette) private var palette
    @ViewBuilder func body(content:Content) -> some View {
        if squareRows || layout == .focus || layout == .stream {
            content.listStyle(.plain).scrollContentBackground(.hidden).background(layout.surface(palette))
        } else {
            content.listStyle(.insetGrouped).scrollContentBackground(.hidden).background(layout.surface(palette))
        }
    }
}

struct AppearanceSettings: View {
    @AppStorage("appearanceMode") private var mode = PlayLogMode.system.rawValue
    @AppStorage("appearancePalette") private var palette = PlayLogPalette.sea.rawValue
    @AppStorage("appearanceGlass") private var glass = true
    @AppStorage("appearanceLayout") private var layoutKey = PlayLogLayout.arena.rawValue
    @AppStorage("shelfPresentation") private var shelfPresentation = "automatic"
    @Environment(\.dynamicTypeSize) private var type
    private var layout:PlayLogLayout { PlayLogLayout(rawValue:layoutKey) ?? .arena }
    private var current: PlayLogPalette { PlayLogPalette(rawValue:palette) ?? .sea }
    var body: some View {
        List {
            Section {
                NavigationLink { layoutSettings } label: {
                    LabeledContent { Text(layout.title) } label: { Label("界面风格",systemImage:"rectangle.3.group") }
                }.accessibilityIdentifier("appearance.layouts")
                NavigationLink { colorSettings } label: {
                    LabeledContent { Text(current.title) } label: { Label("配色与显示",systemImage:"circle.lefthalf.filled") }
                }.accessibilityIdentifier("appearance.colors")
            }
            Section {
                NavigationLink { shelfSettings } label: { Label("游戏库布局",systemImage:"square.grid.2x2") }
                NavigationLink { BottomBarSettings() } label: { Label("底部导航顺序",systemImage:"arrow.up.arrow.down") }
            }
        }.navigationTitle("外观与主题").navigationBarTitleDisplayMode(.inline).toolbar(.hidden,for:.tabBar)
    }

    private var layoutSettings: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:20) {
                Text("界面风格").font(.headline)
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:10),count:type.isAccessibilitySize ? 1 : 2),spacing:10) {
                    ForEach(PlayLogLayout.allCases) { value in
                        Button { layoutKey=value.rawValue } label: {
                            VStack(alignment:.leading,spacing:5) {
                                LayoutMiniature(layout:value,palette:current)
                                HStack(spacing:4) {
                                    Text(value.title).font(.subheadline.bold())
                                    Spacer(minLength:0)
                                    if layout == value { Image(systemName:"checkmark.circle.fill").foregroundStyle(current.accent) }
                                }
                                Text(value.subtitle).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                            }.padding(8).frame(maxWidth:.infinity,alignment:.leading)
                             .background(Color.secondary.opacity(0.06),in:.rect(cornerRadius:12))
                             .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(layout == value ? current.accent : .clear,lineWidth:1.5))
                        }.buttonStyle(.plain)
                         .accessibilityAddTraits(layout == value ? .isSelected : [])
                    }
                }
            }.padding(18)
        }.navigationTitle("界面风格").navigationBarTitleDisplayMode(.inline).toolbar(.hidden,for:.tabBar)
    }

    private var colorSettings: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:20) {
                VStack(alignment:.leading,spacing:15) {
                    Text("主题预览 · 近七天").font(.caption)
                    Text("12 小时 30 分").font(.title.bold())
                    HStack(alignment:.bottom,spacing:8) {
                        ForEach(Array([24,45,18,64,34,27,55].enumerated()),id:\.offset) { index,height in
                            VStack(spacing:5) {
                                RoundedRectangle(cornerRadius:layout.dashboard ? 3 : 7).fill(layout.neutralHero ? current.accent.opacity(index==6 ? 1 : 0.38) : Color.white.opacity(index==6 ? 1 : 0.38)).frame(height:CGFloat(height))
                                Text(["一","二","三","四","五","六","日"][index]).font(.caption2)
                            }.frame(maxWidth:.infinity)
                        }
                    }
                }.foregroundStyle(layout.heroInk).padding(20)
                 .background(layout.heroSurface(current),in:Rectangle())
                 .accessibilityLabel("主题示例")
                Text("显示模式").font(.headline)
                Picker("显示模式",selection:$mode) {
                    ForEach(PlayLogMode.allCases) { value in Text(value.title).tag(value.rawValue) }
                }.pickerStyle(.segmented)
                Text("主题配色").font(.headline)
                LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:type.isAccessibilitySize ? 1 : 2),spacing:10) {
                    ForEach(PlayLogPalette.allCases) { value in
                        Button { palette = value.rawValue } label: {
                            HStack(spacing:10) {
                                Circle().fill(value.accent).frame(width:28,height:28)
                                Text(value.title).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                                Spacer(minLength:0)
                                if palette == value.rawValue { Image(systemName:"checkmark.circle.fill").foregroundStyle(value.accent) }
                            }.padding(14).frame(minHeight:58)
                             .background(Color.secondary.opacity(0.07),in:.rect(cornerRadius:14))
                             .overlay(RoundedRectangle(cornerRadius:14).stroke(palette == value.rawValue ? value.accent : Color.clear,lineWidth:1.5))
                        }.buttonStyle(.plain)
                         .accessibilityAddTraits(palette == value.rawValue ? .isSelected : [])
                    }
                }
                Toggle(isOn:$glass) {
                    VStack(alignment:.leading,spacing:4) {
                        Text("液态模糊").font(.subheadline.weight(.medium))
                        Text("顶部栏与底部栏使用系统半透明材质").font(.caption).foregroundStyle(.secondary)
                    }
                }.tint(current.accent).padding(14).background(Color.secondary.opacity(0.07),in:.rect(cornerRadius:14))
            }.padding(18)
        }.navigationTitle("配色与显示").navigationBarTitleDisplayMode(.inline).toolbar(.hidden,for:.tabBar)
    }

    private var shelfSettings: some View {
        Form {
            Picker("游戏库布局",selection:Binding(get:{
                if shelfPresentation == "automatic", let grid = UserDefaults.standard.object(forKey:"shelfGrid") as? Bool {
                    return grid ? "grid" : "list"
                }
                return shelfPresentation
            },set:{ choice in
                UserDefaults.standard.removeObject(forKey:"shelfGrid")
                shelfPresentation = choice
            })) {
                Text("跟随界面风格").tag("automatic")
                Text("固定封面墙").tag("grid")
                Text("固定列表").tag("list")
            }.pickerStyle(.inline)
            Text("当前风格「"+layout.title+"」默认使用"+(layout.defaultGrid ? "封面墙" : "列表")+"。").font(.footnote).foregroundStyle(.secondary)
        }.navigationTitle("游戏库布局").navigationBarTitleDisplayMode(.inline).toolbar(.hidden,for:.tabBar)
    }
}

private struct PlayLogArchiveKey: EnvironmentKey {
    static let defaultValue: String? = nil
}
extension EnvironmentValues {
    var playlogArchive: String? {
        get { self[PlayLogArchiveKey.self] }
        set { self[PlayLogArchiveKey.self] = newValue }
    }
}

private struct PlayLogProofKey: EnvironmentKey {
    static let defaultValue: Archive.Proof? = nil
}
extension EnvironmentValues {
    var playlogProof: Archive.Proof? {
        get { self[PlayLogProofKey.self] }
        set { self[PlayLogProofKey.self] = newValue }
    }
}
