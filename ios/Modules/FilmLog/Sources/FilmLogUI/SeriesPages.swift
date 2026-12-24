#if os(iOS)
import SwiftUI
import FilmLogCore

@MainActor struct SeriesPage: View {
    @ObservedObject var model: LibraryModel
    let entry: LibraryEntry
    @State private var summaries: [SeasonSummary] = []
    @State private var cached: [StoredSeason] = []
    @State private var loading = false
    @State private var message: String?
    @State private var revision = UUID()
    private var numbers: [Int] { Set(summaries.map(\.number) + cached.map(\.number)).sorted() }
    var body: some View {
        List {
            if loading { ProgressView("读取季集…") }
            if let message { Section { Label(message, systemImage: "info.circle").font(.subheadline); Button("重试") { revision = UUID() } } }
            if !loading && numbers.isEmpty && message == nil { ContentUnavailableView("暂无季集资料", systemImage: "tv") }
            Section("季与特别篇") {
                ForEach(numbers, id: \.self) { number in
                    let summary = summaries.first { $0.number == number }, stored = cached.first { $0.number == number }
                    NavigationLink {
                        SeasonPage(model:model,entry:entry,summary:summary,number:number)
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(summary?.title ?? stored?.title ?? "第 \(number) 季").font(.headline)
                            if let stored {
                                let progress = stored.progress(events:model.events)
                                if number == 0 { Text("特别篇 · \(stored.activeEpisodes.filter { stored.completedIDs(events:model.events).contains($0.id) }.count)/\(stored.activeEpisodes.count) 已看").font(.caption).foregroundStyle(.secondary) }
                                else { ProgressView(value:Double(progress.completed),total:Double(max(1,progress.total))); Text("\(progress.completed)/\(progress.total) 集 · 本地资料").font(.caption).foregroundStyle(.secondary) }
                            } else { Text(summary?.episodeCount.map { "\($0) 集 · 待读取" } ?? "集数未知").font(.caption).foregroundStyle(.secondary) }
                        }.padding(.vertical,4)
                    }
                }
            }
        }.filmSurface().navigationTitle("季集管理").toolbar(.hidden, for:.tabBar)
            .toolbar { ToolbarItem(placement:.topBarTrailing) { Button { revision = UUID() } label: { Image(systemName:"arrow.clockwise") }.disabled(loading).accessibilityLabel("刷新季集") } }
            .task(id:revision) { await load() }
    }
    private func load() async {
        loading = true; message = nil; defer { loading = false }
        do { cached = try await model.cachedSeasons(entry); guard !Task.isCancelled else { return }
            guard let token = try FilmCredential.read(), let id = Int64(entry.item.externalID) else { message = "未配置 TMDB，保留本地季集。"; return }
            let rows = try await TMDBSeries.seasons(seriesID:id,token:token); guard !Task.isCancelled else { return }; summaries = rows
        } catch { if !Task.isCancelled { message = "暂时无法刷新，已缓存的季集仍可使用。" } }
    }
}

@MainActor private struct SeasonPage: View {
    @ObservedObject var model: LibraryModel
    let entry: LibraryEntry
    let summary: SeasonSummary?
    let number: Int
    @State private var stored: StoredSeason?
    @State private var loading = false
    @State private var message: String?
    @State private var revision = UUID()
    var body: some View {
        List {
            if let stored {
                let progress = stored.progress(events:model.events), done = stored.completedIDs(events:model.events)
                Section {
                    VStack(alignment:.leading,spacing:10) {
                        Text(number == 0 ? "特别篇" : "本季进度").font(.headline)
                        if number == 0 { Text("\(stored.activeEpisodes.filter { done.contains($0.id) }.count)/\(stored.activeEpisodes.count) 集") }
                        else { Text("\(progress.completed) / \(progress.total) 集").font(.title.bold().monospacedDigit()); ProgressView(value:Double(progress.completed),total:Double(max(1,progress.total))) }
                        Text("资料更新 \(stored.updatedAt.formatted(date:.abbreviated,time:.omitted))").font(.caption).foregroundStyle(.secondary)
                    }.padding(.vertical,8)
                }
                Section("剧集") {
                    ForEach(stored.activeEpisodes) { episode in
                        NavigationLink { EpisodePage(model:model,entry:entry,episode:episode) } label: {
                            HStack(spacing:12) {
                                Image(systemName:done.contains(episode.id) ? "checkmark.circle.fill" : "circle").foregroundStyle(done.contains(episode.id) ? Color.accentColor : Color.secondary).font(.title2)
                                VStack(alignment:.leading,spacing:4) { Text("E\(episode.remote.number) · \(episode.remote.title)").font(.headline); Text([episode.remote.airDate,episode.remote.runtimeMinutes.map { "\($0) 分钟片长" },episode.remote.special ? "特别篇" : nil].compactMap{$0}.joined(separator:" · ")).font(.caption).foregroundStyle(.secondary) }
                                Spacer()
                                if progress.next == episode.id { Text("下一集").font(.caption.weight(.semibold)).foregroundStyle(Color.accentColor) }
                            }.padding(.vertical,4)
                        }
                    }
                }
                let retired = stored.episodes.filter { !$0.active }
                if !retired.isEmpty { Section("历史资料") { ForEach(retired) { episode in NavigationLink(episode.remote.title) { EpisodePage(model:model,entry:entry,episode:episode) } } } }
            }
            if loading { ProgressView("读取剧集…") }
            if let message { Section { Text(message).foregroundStyle(.secondary); Button("重试") { revision = UUID() } } }
        }.filmSurface().navigationTitle(stored?.title ?? summary?.title ?? "季详情").toolbar(.hidden, for:.tabBar)
            .toolbar { ToolbarItem(placement:.topBarTrailing) { Button { revision = UUID() } label: { Image(systemName:"arrow.clockwise") }.disabled(loading).accessibilityLabel("刷新剧集") } }
            .task(id:revision) { await load() }
    }
    private func load() async {
        loading = true; message = nil; defer { loading = false }
        do {
            stored = try await model.cachedSeasons(entry).first { $0.number == number }
            guard !Task.isCancelled else { return }
            guard let summary, let token = try FilmCredential.read(), let id = Int64(entry.item.externalID) else { if stored == nil { message = "尚无缓存，请先连接 TMDB 并刷新季集。" }; return }
            let started = Date(), remote = try await TMDBSeries.season(seriesID:id,summary:summary,token:token)
            try Task.checkCancellation(); let updated = try await model.cacheSeason(remote,entry:entry,seriesID:id,at:started)
            if !Task.isCancelled { stored = updated }
        } catch { if !Task.isCancelled { message = "读取失败，原有季集和记录已保留。" } }
    }
}

@MainActor private struct EpisodePage: View {
    @ObservedObject var model: LibraryModel
    let entry: LibraryEntry
    let episode: StoredEpisode
    @State private var date = Date()
    @State private var eventID = UUID()
    @State private var saved = false
    private var history: [WatchEvent] { model.events.filter { $0.target.work == entry.id && $0.target.episode == episode.id } }
    var body: some View {
        List {
            Section { VStack(alignment:.leading,spacing:8) { Text("E\(episode.remote.number)").font(.title2.bold()).foregroundStyle(Color.accentColor); Text(episode.remote.title).font(.title.bold()); if let value = episode.remote.runtimeMinutes { Text("片长 \(value) 分钟").foregroundStyle(.secondary) } }.padding(.vertical,10) }
            Section("我的记录") {
                LabeledContent("观看记录",value:"\(history.count) 次")
                NavigationLink("全部历史") { HistoryPage(events:history,entries:[entry]) }
                if episode.active {
                    DatePicker("观看日期",selection:$date,in:...Date())
                    Button(saved ? "已记录 · 再次观看" : "记录本集已看") { Task { if await model.recordEpisode(entry,episode:episode.id,date:date,eventID:eventID) { saved = true; eventID = UUID() } } }.disabled(model.busy)
                }
            }
        }.filmSurface().navigationTitle("单集详情").toolbar(.hidden,for:.tabBar)
            .onChange(of:date) { _,_ in eventID = UUID(); saved = false }
    }
}
#endif
