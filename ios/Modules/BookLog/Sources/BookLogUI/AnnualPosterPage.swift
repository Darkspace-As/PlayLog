#if os(iOS)
import SwiftUI
import UIKit
import CoreTransferable
import UniformTypeIdentifiers
import BookLogCore

private enum PosterStyle: String, CaseIterable, Identifiable {
    case paper, pine, night
    var id: String { rawValue }
    var title: String { switch self { case .paper: return "纸墨"; case .pine: return "松间"; case .night: return "墨夜" } }
    var background: Color { switch self { case .paper: return Color(red:0.96,green:0.93,blue:0.87); case .pine: return Color(red:0.91,green:0.95,blue:0.91); case .night: return Color(red:0.11,green:0.15,blue:0.17) } }
    var ink: Color { self == .night ? Color(red:0.94,green:0.95,blue:0.91) : Color(red:0.18,green:0.23,blue:0.21) }
    var accent: Color { switch self { case .paper: return Color(red:0.53,green:0.37,blue:0.20); case .pine: return Color(red:0.25,green:0.45,blue:0.33); case .night: return Color(red:0.66,green:0.84,blue:0.75) } }
}
private struct PosterPNG: Transferable {
    let data: Data
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { poster in poster.data }
    }
}
@MainActor struct AnnualPosterPage: View {
    // Aggregate-only model; no raw review or account objects are accepted by this page.
    let data: AnnualPosterData
    @State private var style = PosterStyle.paper
    @State private var image: UIImage?
    @State private var bytes: Data?
    @State private var renderFailed = false
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Picker("海报样式", selection: $style) {
                    ForEach(PosterStyle.allCases) { item in Text(item.title).tag(item) }
                }.pickerStyle(.segmented)
                if let image {
                    Image(uiImage: image).resizable().scaledToFit().frame(maxWidth: 420)
                        .clipShape(RoundedRectangle(cornerRadius: 20)).accessibilityHidden(true)
                    // Explicit system share sheet; PNG lives in memory only.
                    if let bytes {
                        ShareLink(item: PosterPNG(data: bytes), preview: SharePreview("BookLog 年度阅读", image: Image(uiImage: image))) {
                            Label("分享年度海报", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                        }.buttonStyle(.borderedProminent)
                    }
                    Text("仅包含汇总统计").font(.caption).foregroundStyle(.secondary)
                } else if renderFailed {
                    ContentUnavailableView("生成失败", systemImage: "exclamationmark.circle")
                    Button("重试", action: render)
                } else { ProgressView() }
            }.padding(16)
        }
        .navigationTitle("年度海报").navigationBarTitleDisplayMode(.inline).toolbar(.hidden, for: .tabBar)
        .onAppear(perform: render)
        .onChange(of: style) { _, _ in render() }
    }
    private func render() {
        // Never share stale bytes from a previous style.
        image = nil; bytes = nil; renderFailed = false
        let renderer = ImageRenderer(content: PosterCanvas(data: data, style: style).environment(\.dynamicTypeSize, .medium))
        renderer.scale = 3
        guard let result = renderer.uiImage, let png = result.pngData(), png.count <= 10 * 1024 * 1024 else { renderFailed = true; return }
        image = result; bytes = png
    }
}
private struct PosterCanvas: View {
    let data: AnnualPosterData
    let style: PosterStyle
    private func duration(_ seconds: Int?) -> String {
        guard let seconds else { return "未提供" }
        if seconds < 60 { return "\(seconds) 秒" }
        return "\(seconds/3600)h \(seconds%3600/60)m"
    }
    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.system(size: 12)).opacity(0.8)
            Text(value).font(.system(size: 23, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.5)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Label("BookLog", systemImage: "book.closed.fill").font(.system(size: 16, weight: .semibold))
                Spacer()
                Text(String(data.year)).font(.system(size: 20, weight: .semibold, design: .rounded))
            }.foregroundStyle(style.accent)
            VStack(alignment: .leading, spacing: 8) {
                Text("年度阅读回顾").font(.system(size: 29, weight: .bold))
                Text("Reeden 阅读时长").font(.system(size: 13)).opacity(0.8)
                Text(duration(data.sourceSeconds)).font(.system(size: 42, weight: .bold, design: .rounded)).minimumScaleFactor(0.4).lineLimit(1)
            }
            HStack(spacing: 12) { metric("阅读天数", String(data.days)); metric("读过书籍", String(data.books)); metric("有完成日期", String(data.finished)) }
            HStack(spacing: 16) { metric("阅读字数", data.words.map { $0.formatted() } ?? "未提供"); metric("手工记录 · 独立", duration(data.manualSeconds)) }
            VStack(alignment: .leading, spacing: 8) {
                Text("月度阅读").font(.system(size: 15, weight: .semibold))
                HStack(alignment: .bottom, spacing: 5) {
                    let maxSeconds = max(1, data.monthSeconds.compactMap { $0 }.max() ?? 1)
                    ForEach(0..<12, id: \.self) { i in
                        VStack(spacing: 5) {
                            ZStack(alignment: .bottom) {
                                RoundedRectangle(cornerRadius: 4).fill(style.ink.opacity(0.07)).frame(height: 84)
                                if let seconds = data.monthSeconds[i] {
                                    RoundedRectangle(cornerRadius: 4).fill(style.accent).frame(height: max(2, CGFloat(seconds) / CGFloat(maxSeconds) * 84))
                                } else {
                                    RoundedRectangle(cornerRadius: 3).strokeBorder(style.ink.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [2,2])).frame(height: 7)
                                }
                            }
                            Text(String(i+1)).font(.system(size: 9, design: .monospaced))
                        }.frame(maxWidth: .infinity)
                    }
                }
                Text("虚线：来源未提供该月记录").font(.system(size: 10)).opacity(0.8)
            }
            Spacer(minLength: 0)
            Text("我的阅读世界 · BookLog").font(.system(size: 12, weight: .medium)).foregroundStyle(style.accent)
        }
        .foregroundStyle(style.ink)
        .padding(25).frame(width: 360, height: 540, alignment: .topLeading).background(style.background)
    }
}
#endif
