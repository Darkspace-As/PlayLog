import SwiftUI
import UIKit

// PlayLog's own 24-unit, round-stroke navigation glyphs.
// Template rendering lets the native tab bar handle contrast and selection.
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

    private func draw(_ c: CGContext) {
        func line(_ points: [(CGFloat, CGFloat)], closed: Bool = false) {
            guard let first = points.first else { return }
            c.beginPath()
            c.move(to: CGPoint(x: first.0, y: first.1))
            for (x,y) in points.dropFirst() { c.addLine(to:CGPoint(x:x,y:y)) }
            if closed { c.closePath() }
            c.strokePath()
        }
        func box(_ x: CGFloat,_ y: CGFloat,_ w: CGFloat,_ h: CGFloat,_ radius: CGFloat) {
            c.addPath(UIBezierPath(roundedRect:CGRect(x:x,y:y,width:w,height:h),cornerRadius:radius).cgPath)
            c.strokePath()
        }
        func circle(_ x: CGFloat,_ y: CGFloat,_ r: CGFloat) {
            c.strokeEllipse(in:CGRect(x:x-r,y:y-r,width:r*2,height:r*2))
        }
        switch self {
        case .today:
            box(3,3,18,18,5)
            line([(7,14),(10,10),(13,14),(17,8)])
            line([(7,17),(17,17)])
        case .discover:
            // A notched aperture with a four-point discovery marker.
            line([(12,2.8),(21.2,12),(12,21.2),(2.8,12)],closed:true)
            line([(10,10),(15.7,8.3),(14,14),(8.3,15.7)],closed:true)
        case .library:
            box(3,4,7.5,16,2)
            box(13.5,4,7.5,16,2)
            line([(6,8),(7.5,8)])
            line([(16.5,8),(18,8)])
            line([(6,16),(7.5,16)])
            line([(16.5,16),(18,16)])
        case .footprint:
            circle(6,5,2)
            circle(18,19,2)
            line([(6,7),(6,11),(18,11),(18,17)])
            line([(10,5),(20,5)])
            line([(4,19),(14,19)])
        case .profile:
            circle(12,7.4,4)
            c.beginPath()
            c.move(to:CGPoint(x:4,y:20))
            c.addCurve(to:CGPoint(x:20,y:20),control1:CGPoint(x:4,y:12.8),control2:CGPoint(x:20,y:12.8))
            c.addLine(to:CGPoint(x:4,y:20))
            c.closePath()
            c.strokePath()
        }
    }

    var image: UIImage {
        let renderer = UIGraphicsImageRenderer(size:CGSize(width:26,height:26))
        return renderer.image { output in
            let c = output.cgContext
            c.scaleBy(x:26.0/24.0,y:26.0/24.0)
            c.setStrokeColor(UIColor.black.cgColor)
            c.setLineWidth(1.65)
            c.setLineCap(.round)
            c.setLineJoin(.round)
            draw(c)
        }.withRenderingMode(.alwaysTemplate)
    }

    var label: some View {
        Label { Text(title) } icon: { Image(uiImage:image) }
    }
}

extension NavigationGlyph {
    static let standard: [Self] = [.today,.discover,.footprint,.library,.profile]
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
        }.environment(\.editMode,.constant(.active)).navigationTitle("底部导航")
    }
}
