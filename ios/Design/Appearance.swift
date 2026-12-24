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
enum ShelfPresentationPreference {
    static let choices=["automatic","grid","list","tree"]
    static func resolved(_ raw:String,legacyGrid:Bool?)->String {
        guard choices.contains(raw) else {return "automatic"}
        if raw=="automatic",let legacyGrid {return legacyGrid ? "grid":"list"}
        return raw
    }
    static func choose(_ value:String,defaults:UserDefaults = .standard) -> String {
        defaults.removeObject(forKey:"shelfGrid")
        return choices.contains(value) ? value:"automatic"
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
        case .arena, .studio, .stream: PlayLogUI.compactRadius
        case .focus, .journal: PlayLogUI.cardRadius
        case .cinema: PlayLogUI.featureRadius
        }
    }
    var gap: CGFloat { dashboard ? PlayLogUI.small : self == .cinema ? PlayLogUI.section : PlayLogUI.standard }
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

/// Shared spatial contract for V4. Themes may vary density and semantic
/// surfaces, but not invent square cards or unrelated spacing scales.
enum PlayLogUI {
    static let tiny: CGFloat = 4
    static let tight: CGFloat = 8
    static let small: CGFloat = 12
    static let standard: CGFloat = 16
    static let section: CGFloat = 24
    static let pageMargin: CGFloat = 16
    static let compactRadius: CGFloat = 16
    static let cardRadius: CGFloat = 18
    static let featureRadius: CGFloat = 20
    static let coverRadius: CGFloat = 10
    static let touchTarget: CGFloat = 44

    /// Inset-grouped lists already supply the horizontal group margin.
    /// Adding a second margin clips rails and misaligns module surfaces.
    static func moduleHorizontalInset(_ layout: PlayLogLayout) -> CGFloat {
        layout == .focus || layout == .stream ? pageMargin : 0
    }

    static func metricWidth(total: CGFloat, count: Int, spacing: CGFloat) -> CGFloat {
        guard count > 0 else { return 0 }
        return max(0, (total - CGFloat(count - 1) * spacing) / CGFloat(count))
    }
}

struct PlayLogCard: ViewModifier {
    @Environment(\.playlogLayout) private var layout
    @Environment(\.playlogPalette) private var palette
    var hero = false
    var inset: CGFloat = PlayLogUI.standard
    func body(content: Content) -> some View {
        content.padding(inset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(hero ? layout.heroSurface(palette) : AnyShapeStyle(Color(uiColor: .secondarySystemGroupedBackground)),
                        in: RoundedRectangle(cornerRadius: layout.radius, style: .continuous))
    }
}

struct PlayLogModuleRow: ViewModifier {
    @Environment(\.playlogLayout) private var layout
    func body(content: Content) -> some View {
        let horizontal = PlayLogUI.moduleHorizontalInset(layout)
        content.listRowInsets(EdgeInsets(top: PlayLogUI.tiny, leading: horizontal,
                                        bottom: PlayLogUI.tight, trailing: horizontal))
            .listRowBackground(Color.clear).listRowSeparator(.hidden)
    }
}

/// The entire row uses the tallest measured cell at the same width. A long
/// localized metric or larger text cannot create a shorter neighboring card.
/// Accessibility sizes use the caller's vertically stacked presentation.
struct PlayLogEqualMetricRow: Layout {
    var spacing: CGFloat = PlayLogUI.tight

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let naturalWidth = {
            (subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0) * CGFloat(subviews.count)
            + CGFloat(subviews.count - 1) * spacing
        }
        let width = proposal.width.flatMap { $0.isFinite ? max(0, $0) : nil } ?? naturalWidth()
        let cellWidth = PlayLogUI.metricWidth(total: width, count: subviews.count, spacing: spacing)
        let cellProposal = ProposedViewSize(width: cellWidth, height: nil)
        return CGSize(width: width, height: subviews.map { $0.sizeThatFits(cellProposal).height }.max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let cellWidth = PlayLogUI.metricWidth(total: bounds.width, count: subviews.count, spacing: spacing)
        for (index, subview) in subviews.enumerated() {
            subview.place(at: CGPoint(x: bounds.minX + CGFloat(index) * (cellWidth + spacing), y: bounds.minY),
                          anchor: .topLeading,
                          proposal: ProposedViewSize(width: cellWidth, height: bounds.height))
        }
    }
}

/// Shared heading hierarchy and metric geometry for discovery and all
/// game detail sources. Compact layout never truncates accessibility text.
struct PlayLogSectionHeading: View {
    let title:String
    var body:some View {
        Text(title).font(.title3.weight(.semibold))
            .accessibilityAddTraits(.isHeader)
    }
}

/// Shared disclosure row for pushed game pages. The caller owns the native
/// NavigationLink; the label never creates its own navigation stack or tab bar.
struct PlayLogDisclosureRow: View {
    let title: String
    let symbol: String
    var detail: String? = nil
    @Environment(\.playlogAccent) private var accent

    var body: some View {
        HStack(spacing: PlayLogUI.small) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(accent)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: PlayLogUI.tiny) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                if let detail, !detail.isEmpty {
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
            }.fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: PlayLogUI.tight)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .frame(minHeight: PlayLogUI.touchTarget, alignment: .leading)
        .modifier(PlayLogCard(inset: PlayLogUI.tight))
        .accessibilityElement(children: .combine)
    }
}

struct PlayLogDetailMetrics: View {
    let values:[(String,String)] // (value, label)
    @Environment(\.dynamicTypeSize) private var type
    var body:some View {
        let columns=type.isAccessibilitySize ? 1 : (values.count == 3 ? 3 : 2)
        VStack(spacing:PlayLogUI.tight) {
            ForEach(Array(stride(from:0,to:values.count,by:columns)),id:\.self) { start in
                PlayLogEqualMetricRow {
                    ForEach(start..<min(start+columns,values.count),id:\.self) { i in
                        VStack(alignment:.leading,spacing:PlayLogUI.tiny) {
                            Text(values[i].0).font(.headline).monospacedDigit().fixedSize(horizontal:false,vertical:true)
                            Text(values[i].1).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                        }.modifier(PlayLogCard(inset:PlayLogUI.small)).accessibilityElement(children:.combine)
                    }
                }
            }
        }
    }
}

struct PlayLogDetailArtwork: ViewModifier {
    @Environment(\.playlogLayout) private var layout
    let title:String
    let subtitle:String
    func body(content:Content)->some View {
        content.overlay(alignment:.bottomLeading) {
            VStack(alignment:.leading,spacing:PlayLogUI.tiny) {
                Text(title).font(.title2.bold()).lineLimit(3).accessibilityAddTraits(.isHeader)
                if !subtitle.isEmpty {Text(subtitle).font(.subheadline)}
            }.foregroundStyle(.white).padding(PlayLogUI.standard).padding(.top,PlayLogUI.section)
                .frame(maxWidth:.infinity,alignment:.leading)
                .background(LinearGradient(colors:[.clear,.black.opacity(0.92)],startPoint:.top,endPoint:.bottom))
        }.clipShape(RoundedRectangle(cornerRadius:layout.radius,style:.continuous))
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

private struct PlayLogGlassKey:EnvironmentKey {static let defaultValue=true}
extension EnvironmentValues {
    var playlogGlass:Bool {
        get {self[PlayLogGlassKey.self]}
        set {self[PlayLogGlassKey.self]=newValue}
    }
}
/// Use the same readable surface on toolbars and bottom actions. The existing
/// boolean preference remains authoritative, including Reduce Transparency.
enum PlayLogChromeSurface {
    static func usesMaterial(_ enabled:Bool,reduceTransparency:Bool)->Bool {
        enabled && !reduceTransparency
    }
    static func style(_ enabled:Bool,reduceTransparency:Bool,layout:PlayLogLayout)->AnyShapeStyle {
        guard usesMaterial(enabled,reduceTransparency:reduceTransparency) else {
            return AnyShapeStyle(Color(uiColor:.systemBackground))
        }
        let material:Material=layout == .cinema ? .ultraThin:layout == .focus ? .thin:.regular
        return AnyShapeStyle(material)
    }
}
struct PlayLogActionSurface:ViewModifier {
    @Environment(\.playlogGlass) private var glass
    @Environment(\.accessibilityReduceTransparency) private var reduce
    @Environment(\.playlogLayout) private var layout
    func body(content:Content)->some View {
        content
            .background(PlayLogChromeSurface.style(glass,reduceTransparency:reduce,layout:layout))
            .overlay(alignment:.top){Divider().accessibilityHidden(true)}
    }
}

/// Use Apple's system Liquid Glass rather than overriding its appearance.
/// Keep the pre-iOS 26 material preference for older devices.
struct PlayLogChrome: ViewModifier {
    let glass: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.playlogLayout) private var layout
    @ViewBuilder func body(content:Content) -> some View {
        if #available(iOS 26, *) {
            content
        } else {
            content
                .toolbarBackground(PlayLogChromeSurface.style(glass,reduceTransparency:reduceTransparency,layout:layout),for:.navigationBar,.tabBar)
                .toolbarBackground(.visible,for:.navigationBar,.tabBar)
        }
    }
}

struct PlayLogNativeTabs: ViewModifier {
    @AppStorage("playlogTabMinimize") private var minimize = false
    @ViewBuilder func body(content:Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            content.tabBarMinimizeBehavior(minimize ? .onScrollDown : .never)
        } else {
            content
        }
        #else
        content
        #endif
    }
}

/// Title and secondary-page chrome. PlayLogRootStack owns the authoritative
/// first-route visibility; deeper native destinations retain a hidden preference.
struct PlayLogPageChrome: ViewModifier {
    let title: String
    var root = false
    @ViewBuilder func body(content:Content) -> some View {
        let page = content.navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        if root {
            page
        } else {
            page.modifier(PlayLogTabVisibility(hidden:true))
        }
    }
}

struct PlayLogPageSurface: ViewModifier {
    @Environment(\.playlogLayout) private var layout
    @Environment(\.playlogPalette) private var palette
    func body(content:Content) -> some View {
        content.background(layout.surface(palette))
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
    @AppStorage("playlogTabMinimize") private var minimizeTabs = false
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
                NavigationLink { shelfSettings } label: { Label("游戏库布局",systemImage:"square.grid.2x2") }.accessibilityIdentifier("appearance.shelf")
                NavigationLink { BottomBarSettings() } label: { Label("底部导航顺序",systemImage:"arrow.up.arrow.down") }.accessibilityIdentifier("appearance.tabs")
                if #available(iOS 26, *), UIDevice.current.userInterfaceIdiom == .phone {
                    // A single native list row keeps its label, control, hit
                    // target and VoiceOver semantics together.
                    Toggle("滚动时收缩悬浮栏",isOn:$minimizeTabs)
                        .toggleStyle(.switch)
                        .accessibilityIdentifier("appearance.tabMinimize")
                }
            }
        }.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:"外观与主题"))
    }

    private var layoutSettings: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:20) {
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
                         .accessibilityIdentifier("appearance.layout."+value.rawValue)
                    }
                }
            }.padding(18)
        }.navigationTitle("界面风格").navigationBarTitleDisplayMode(.inline).toolbar(.hidden,for:.tabBar)
    }

    private var preview:some View {
        VStack(alignment:.leading,spacing:14) {
            Text("主题示例").font(.caption)
            Text("12 小时 30 分").font(.title.bold()).monospacedDigit()
            HStack(alignment:.bottom,spacing:8) {
                ForEach(Array([24,45,18,64,34,27,55].enumerated()),id:\.offset) { index,height in
                    VStack(spacing:5) {
                        RoundedRectangle(cornerRadius:layout.dashboard ? 3 : 7)
                            .fill(layout.neutralHero ? current.accent.opacity(index==6 ? 1 : 0.38) : Color.white.opacity(index==6 ? 1 : 0.38))
                            .frame(height:CGFloat(height))
                        Text(["一","二","三","四","五","六","日"][index]).font(.caption2)
                    }.frame(maxWidth:.infinity)
                }
            }.accessibilityHidden(true)
        }.foregroundStyle(layout.heroInk).padding(16)
         .background(layout.heroSurface(current),in:.rect(cornerRadius:layout.radius))
         .accessibilityLabel("主题示例，非实际游玩数据")
    }

    private var colorSettings: some View {
        List {
            preview.listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            Section {
                NavigationLink { paletteSettings } label: {
                    LabeledContent { Text(current.title) } label: { Label("主题配色",systemImage:"paintpalette") }
                }.accessibilityIdentifier("appearance.palette")
                NavigationLink { modeSettings } label: {
                    LabeledContent { Text((PlayLogMode(rawValue:mode) ?? .system).title) } label: {Label("显示模式",systemImage:"sun.max")}
                }.accessibilityIdentifier("appearance.mode")
                NavigationLink { materialSettings } label: {
                    LabeledContent { Text(glass ? "开启":"关闭") } label: {Label("液态模糊",systemImage:"rectangle.on.rectangle.angled")}
                }.accessibilityIdentifier("appearance.material")
            }
        }.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:"配色与显示"))
    }

    private var paletteSettings:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                preview
                LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:type.isAccessibilitySize ? 1:2),spacing:10) {
                    ForEach(PlayLogPalette.allCases) { value in
                        Button { palette=value.rawValue } label:{
                            VStack(alignment:.leading,spacing:10) {
                                RoundedRectangle(cornerRadius:7).fill(LinearGradient(colors:value.hero,startPoint:.leading,endPoint:.trailing))
                                    .frame(height:44).overlay(alignment:.bottomLeading) {
                                        Circle().fill(value.accent).frame(width:16,height:16).overlay(Circle().strokeBorder(.white.opacity(0.85),lineWidth:1)).padding(7)
                                    }
                                HStack {
                                    Text(value.title).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                                    Spacer(minLength:0)
                                    if palette==value.rawValue {Image(systemName:"checkmark.circle.fill").foregroundStyle(value.accent)}
                                }
                            }.padding(10).frame(maxWidth:.infinity,alignment:.leading)
                             .background(Color(uiColor:.secondarySystemGroupedBackground),in:.rect(cornerRadius:12))
                             .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(palette==value.rawValue ? value.accent:.clear,lineWidth:1.5))
                        }.buttonStyle(.plain)
                         .accessibilityAddTraits(palette==value.rawValue ? .isSelected:[])
                         .accessibilityIdentifier("appearance.palette."+value.rawValue)
                    }
                }
            }.padding(16)
        }.background(layout.surface(current)).navigationTitle("主题配色").navigationBarTitleDisplayMode(.inline).toolbar(.hidden,for:.tabBar)
    }

    private var modeSettings:some View {
        Form {
            Section {
                Picker("显示模式",selection:$mode) {
                    ForEach(PlayLogMode.allCases) { value in Text(value.title).tag(value.rawValue) }
                }.pickerStyle(.inline)
            }
            Section {preview.listRowInsets(EdgeInsets()).listRowBackground(Color.clear)}
        }.navigationTitle("显示模式").navigationBarTitleDisplayMode(.inline).toolbar(.hidden,for:.tabBar)
    }

    private var materialSettings:some View {
        Form {
            Section {
                Toggle("液态模糊",isOn:$glass).accessibilityIdentifier("appearance.glass")
            } footer: {
                Text("旧版 iOS 导航栏与固定操作区的材质偏好；iOS 26 及以后导航玻璃效果由系统设置控制。")
            }
            Section("材质预览") {
                ZStack(alignment:.bottom) {
                    LinearGradient(colors:current.hero,startPoint:.topLeading,endPoint:.bottomTrailing)
                    HStack(spacing:24) {
                        ForEach([NavigationGlyph.today,.library,.profile],id:\.self){tab in
                            VStack(spacing:4){Image(systemName:tab.symbol);Text(tab.title).font(.caption2)}
                        }
                    }.padding(12).frame(maxWidth:.infinity).modifier(PlayLogActionSurface())
                }.frame(height:112).clipShape(.rect(cornerRadius:12)).accessibilityHidden(true)
            }
        }.navigationTitle("液态模糊").navigationBarTitleDisplayMode(.inline).toolbar(.hidden,for:.tabBar)
    }

    private var shelfSettings: some View {
        Form {
            Picker("游戏库布局",selection:Binding(get:{
                ShelfPresentationPreference.resolved(shelfPresentation,legacyGrid:UserDefaults.standard.object(forKey:"shelfGrid") as? Bool)
            },set:{ choice in
                shelfPresentation = ShelfPresentationPreference.choose(choice)
            })) {
                Text("跟随界面风格").tag("automatic")
                Text("固定封面墙").tag("grid")
                Text("固定列表").tag("list")
                Text("平台树").tag("tree")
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
