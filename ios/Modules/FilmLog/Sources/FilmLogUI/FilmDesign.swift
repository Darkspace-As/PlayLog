#if os(iOS)
import SwiftUI
import UIKit
import FilmLogCore

private struct FilmAutomaticRefreshKey: EnvironmentKey {
    static let defaultValue = true
}

private struct FilmInteractiveAuthorizationKey: EnvironmentKey {
    static let defaultValue: Bool? = nil
}

public extension EnvironmentValues {
    var filmLogInteractiveAuthorizationAllowed: Bool? {
        get { self[FilmInteractiveAuthorizationKey.self] }
        set { self[FilmInteractiveAuthorizationKey.self] = newValue }
    }

    var filmLogAutomaticRefreshAllowed: Bool {
        get { self[FilmAutomaticRefreshKey.self] }
        set { self[FilmAutomaticRefreshKey.self] = newValue }
    }
}

struct FilmSurface: View {
    @Environment(\.colorScheme) private var scheme
    @AppStorage("FilmLog.theme") private var theme = FilmTheme.midnight
    var body: some View {
        Color(uiColor:.systemGroupedBackground).overlay(alignment:.top) {
            LinearGradient(colors:[theme.tint.opacity(scheme == .dark ? 0.15 : 0.065),.clear],startPoint:.top,endPoint:.bottom).frame(maxHeight:420)
        }.ignoresSafeArea()
    }
}
extension View {
    func filmSurface() -> some View { scrollContentBackground(.hidden).background(FilmSurface()) }
}

enum PosterLayout: String, CaseIterable { case gallery, cinema, dense, list
    var title: String { switch self { case .gallery: "经典海报墙"; case .cinema: "影院展厅"; case .dense: "紧凑海报"; case .list: "清单" } }
    var icon: String { switch self { case .gallery: "square.grid.3x3"; case .cinema: "square.grid.2x2"; case .dense: "square.grid.4x3.fill"; case .list: "list.bullet" } }
    var minimum: CGFloat { switch self { case .cinema: 148; case .dense: 80; default: 100 } }
}

@MainActor struct DiscoveryShelf: View {
    let items: [CatalogItem]
    @ObservedObject var model: LibraryModel
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            if let lead = items.first {
                NavigationLink { WorkPage(model:model,item:lead) } label: {
                    HStack(alignment:.center,spacing:18) {
                        VStack(alignment:.leading,spacing:10) {
                            Label("本周热门",systemImage:"sparkle").font(.caption.weight(.semibold)).foregroundStyle(Color.accentColor)
                            Text(lead.title).font(.title2.bold()).foregroundStyle(.primary).lineLimit(3)
                            Text([lead.year,lead.kind.name].compactMap{$0}.joined(separator:" · ")).font(.subheadline).foregroundStyle(.secondary)
                            Text("查看详情").font(.subheadline.weight(.semibold)).foregroundStyle(Color.accentColor)
                        }.frame(maxWidth:.infinity,alignment:.leading)
                        FilmPoster(item:lead).frame(width:106,height:159)
                    }.padding(16).background(Color.accentColor.opacity(0.09),in:RoundedRectangle(cornerRadius:20))
                }.buttonStyle(.plain)
            }
            ScrollView(.horizontal,showsIndicators:false) {
                HStack(alignment:.top,spacing:12) { ForEach(Array(items.dropFirst())) { item in
                    NavigationLink { WorkPage(model:model,item:item) } label:{ VStack(alignment:.leading,spacing:6) { FilmPoster(item:item).frame(width:102,height:153); Text(item.title).font(.subheadline.weight(.medium)).foregroundStyle(.primary).lineLimit(2) }.frame(width:102,alignment:.leading) }.buttonStyle(.plain)
                } }
            }
        }.padding(.vertical,8)
    }
}


// Keep public posters in a module-owned memory cache. No shared HTTP cache,
// authentication, redirects, persistent cookies, or browsing history on disk.
@MainActor struct FilmPosterImage: View {
    let url: URL
    let placeholder: Image
    @Environment(\.scenePhase) private var phase
    @Environment(\.filmLogAutomaticRefreshAllowed) private var automatic
    private struct Request: Equatable { let url: URL?; let automatic: Bool }
    @State private var loaded: (URL, UIImage)?
    private static let images: NSCache<NSURL, UIImage> = {
        let cache = NSCache<NSURL, UIImage>()
        cache.totalCostLimit = 32 * 1024 * 1024
        cache.countLimit = 120
        return cache
    }()
    static func clearCache() { images.removeAllObjects() }

    var body: some View {
        Group {
            if let loaded, loaded.0 == url {
                Image(uiImage: loaded.1).resizable().scaledToFill()
            } else { placeholder.font(.title2).foregroundStyle(.secondary) }
        }
        .task(id: Request(url: phase == .active ? url : nil, automatic: automatic)) {
            guard phase == .active else { return }
            if let hit = Self.images.object(forKey: url as NSURL) {
                loaded = (url, hit)
                return
            }
            guard automatic, !Task.isCancelled, url.host == "image.tmdb.org",
                  let bytes = try? await SyncTransport.read(URLRequest(url: url, timeoutInterval: 15)),
                  !Task.isCancelled, let image = UIImage(data: bytes),
                  let thumbnail = await image.byPreparingThumbnail(ofSize: CGSize(width: 342, height: 513)),
                  !Task.isCancelled else { return }
            Self.images.setObject(thumbnail, forKey: url as NSURL, cost: 342 * 513 * 4)
            loaded = (url, thumbnail)
        }
    }
}
#endif
