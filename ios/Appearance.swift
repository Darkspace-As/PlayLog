import SwiftUI
import UIKit

enum PlayLogPalette: String, CaseIterable, Identifiable {
    case sea, blue, violet, amber
    var id: String { rawValue }
    var title: String {
        switch self {
        case .sea: "海盐青"
        case .blue: "深海蓝"
        case .violet: "暮色紫"
        case .amber: "暖砂橙"
        }
    }
    private var hues: (UIColor,UIColor) {
        switch self {
        case .sea: (UIColor(red:0.03,green:0.47,blue:0.48,alpha:1),UIColor(red:0.47,green:0.87,blue:0.82,alpha:1))
        case .blue: (UIColor(red:0.14,green:0.36,blue:0.69,alpha:1),UIColor(red:0.57,green:0.75,blue:1,alpha:1))
        case .violet: (UIColor(red:0.47,green:0.33,blue:0.71,alpha:1),UIColor(red:0.79,green:0.67,blue:1,alpha:1))
        case .amber: (UIColor(red:0.60,green:0.33,blue:0.10,alpha:1),UIColor(red:0.96,green:0.75,blue:0.53,alpha:1))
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
        }
    }
}
enum PlayLogMode: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: String { switch self { case .system: "跟随系统"; case .light: "浅色"; case .dark: "深色" } }
    var scheme: ColorScheme? { switch self { case .system: nil; case .light: .light; case .dark: .dark } }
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
    func body(content:Content) -> some View {
        content
            .toolbarBackground(glass ? AnyShapeStyle(Material.regular) : AnyShapeStyle(Color(uiColor:.systemBackground)),for:.navigationBar,.tabBar)
            .toolbarBackground(.visible,for:.navigationBar,.tabBar)
    }
}

struct AppearanceSettings: View {
    @AppStorage("appearanceMode") private var mode = PlayLogMode.system.rawValue
    @AppStorage("appearancePalette") private var palette = PlayLogPalette.sea.rawValue
    @AppStorage("appearanceGlass") private var glass = true
    private var current: PlayLogPalette { PlayLogPalette(rawValue:palette) ?? .sea }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:20) {
                Text("显示模式").font(.headline)
                Picker("显示模式",selection:$mode) {
                    ForEach(PlayLogMode.allCases) { value in Text(value.title).tag(value.rawValue) }
                }.pickerStyle(.segmented)
                Text("主题配色").font(.headline)
                LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:10) {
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
                VStack(alignment:.leading,spacing:15) {
                    Text("主题预览 · 近七天").font(.caption)
                    Text("12 小时 30 分").font(.title.bold())
                    HStack(alignment:.bottom,spacing:8) {
                        ForEach(Array([24,45,18,64,34,27,55].enumerated()),id:\.offset) { index,height in
                            VStack(spacing:5) {
                                Capsule().fill(index==6 ? Color.white : Color.white.opacity(0.38)).frame(height:CGFloat(height))
                                Text(["一","二","三","四","五","六","日"][index]).font(.caption2)
                            }.frame(maxWidth:.infinity)
                        }
                    }
                }.foregroundStyle(.white).padding(20)
                 .background(LinearGradient(colors:current.hero,startPoint:.topLeading,endPoint:.bottomTrailing),in:.rect(cornerRadius:18))
                 .accessibilityLabel("主题示例")
            }.padding(18)
        }.navigationTitle("外观与主题").navigationBarTitleDisplayMode(.inline).toolbar(.hidden,for:.tabBar)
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
