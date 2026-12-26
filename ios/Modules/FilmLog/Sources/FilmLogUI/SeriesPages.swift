#if os(iOS)
import SwiftUI
import Combine
import FilmLogCore

@MainActor struct SeriesPage: View {
    @ObservedObject var model: LibraryModel
    let entry: LibraryEntry
    @State private var showEpisode = false
    @State private var summaries: [SeasonSummary] = []
    @State private var cached: [StoredSeason] = []
    @State private var loading = false
    @State private var message: String?
    @State private var revision = UUID()
    @Environment(\.filmLogAutomaticRefreshAllowed) private var automatic
    @State private var requested = false
    private struct Refresh: Equatable { let revision: UUID; let automatic: Bool }
    private func requestRefresh() { requested = true; revision = UUID() }
    private var numbers: [Int] { Set(summaries.map(\.number) + cached.map(\.number)).sorted() }
    var body: some View {
        List {
            if entry.item.source == .manual {
                Button { showEpisode = true } label: { Label("添加单集", systemImage: "plus") }
                    .disabled(model.busy)
            }
            if loading { ProgressView("读取季集…") }
            if let message { Section { Label(message, systemImage: "info.circle").font(.subheadline); Button("重试") { requestRefresh() } } }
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
            .toolbar { ToolbarItem(placement:.topBarTrailing) { Button { requestRefresh() } label: { Image(systemName:"arrow.clockwise") }.disabled(loading).accessibilityLabel("刷新季集") } }
            .task(id: Refresh(revision: revision, automatic: automatic)) {
                let manual = requested
                requested = false
                await load(online: manual || automatic)
            }
            .sheet(isPresented: $showEpisode, onDismiss: { revision = UUID() }) {
                NavigationStack { LocalEpisodePage(model: model, entry: entry) }
            }
    }
    private func load(online: Bool) async {
        loading = true; message = nil; defer { loading = false }
        do { cached = try await model.cachedSeasons(entry); guard !Task.isCancelled else { return }
            guard online, entry.item.source == .tmdbTV else { return }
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
    @Environment(\.filmLogAutomaticRefreshAllowed) private var automatic
    @State private var requested = false
    private struct Refresh: Equatable { let revision: UUID; let automatic: Bool }
    private func requestRefresh() { requested = true; revision = UUID() }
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
            if let message { Section { Text(message).foregroundStyle(.secondary); Button("重试") { requestRefresh() } } }
        }.filmSurface().navigationTitle(stored?.title ?? summary?.title ?? "季详情").toolbar(.hidden, for:.tabBar)
            .toolbar { ToolbarItem(placement:.topBarTrailing) { Button { requestRefresh() } label: { Image(systemName:"arrow.clockwise") }.disabled(loading).accessibilityLabel("刷新剧集") } }
            .task(id: Refresh(revision: revision, automatic: automatic)) {
                let manual = requested
                requested = false
                await load(online: manual || automatic)
            }
    }
    private func load(online: Bool) async {
        loading = true; message = nil; defer { loading = false }
        do {
            stored = try await model.cachedSeasons(entry).first { $0.number == number }
            guard !Task.isCancelled else { return }
            guard online else {
                if stored == nil { message = "尚无本地剧集，可手动刷新。" }
                return
            }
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
    @State private var edited: StoredEpisode?
    @State private var showAirDate = false
    private var current: StoredEpisode { edited ?? episode }
    @State private var date = Date()
    @State private var eventID = UUID()
    @State private var saved = false
    @State private var details = ViewingDetails()
    private var history: [WatchEvent] { model.events.filter { $0.target.work == entry.id && $0.target.episode == episode.id } }
    var body: some View {
        List {
            Section { VStack(alignment:.leading,spacing:8) { Text("E\(episode.remote.number)").font(.title2.bold()).foregroundStyle(Color.accentColor); Text(episode.remote.title).font(.title.bold()); if let value = episode.remote.runtimeMinutes { Text("片长 \(value) 分钟").foregroundStyle(.secondary) } }.padding(.vertical,10) }
            Section {
                LabeledContent("播出日期", value: current.remote.airDate ?? "未知")
                if entry.item.source == .manual && episode.active {
                    Button("修改播出日期") { showAirDate = true }
                        .disabled(model.busy)
                }
            }
            Section("我的记录") {
                LabeledContent("观看记录",value:"\(history.count) 次")
                NavigationLink("全部历史") { HistoryPage(events:history,entries:[entry]) }
                if episode.active {
                    DatePicker("观看日期",selection:$date,in:...Date())
                    ViewingFields(details: $details)
                    Button(saved ? "已记录 · 再次观看" : "记录本集已看") {
                        Task {
                            if await model.recordEpisode(entry,episode:episode.id,date:date,eventID:eventID,details:details) {
                                saved = true
                                details = ViewingDetails()
                                eventID = UUID()
                            }
                        }
                    }.disabled(model.busy || !details.valid)
                }
            }
        }.filmSurface().navigationTitle("单集详情").toolbar(.hidden,for:.tabBar)
            .onChange(of:date) { _,_ in eventID = UUID(); saved = false }
            .sheet(isPresented: $showAirDate) {
                NavigationStack {
                    EditAirDatePage(model: model, entry: entry, episode: current) { edited = $0 }
                }
            }
    }
}

@MainActor private struct EditAirDatePage: View {
    @ObservedObject var model: LibraryModel
    let entry: LibraryEntry
    let episode: StoredEpisode
    let saved: (StoredEpisode) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()
    @State private var message: String?
    @State private var confirmClear = false

    var body: some View {
        Form {
            LabeledContent("当前日期", value: episode.remote.airDate ?? "未知")
            DatePicker("播出日期", selection: $date, displayedComponents: .date)
            if episode.remote.airDate != nil {
                Button("清除播出日期", role: .destructive) { confirmClear = true }
                    .confirmationDialog("清除播出日期？", isPresented: $confirmClear) {
                        Button("清除日期", role: .destructive) { Task { await update(nil) } }
                    }
            }
            if let message { Text(message).foregroundStyle(.secondary) }
        }.navigationTitle("播出日期")
            .disabled(model.busy)
            .onAppear {
                guard let day = episode.remote.airDate, BroadcastDay.isValid(day) else { return }
                let values = day.split(separator: "-").compactMap { Int($0) }
                let calendar = Calendar(identifier: .gregorian)
                if let existing = calendar.date(from: DateComponents(year: values[0], month: values[1], day: values[2], hour: 12)),
                   BroadcastDay.label(for: existing) == day { date = existing }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.disabled(model.busy) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { Task { await update(BroadcastDay.label(for: date)) } }
                        .disabled(model.busy || BroadcastDay.label(for: date) == episode.remote.airDate)
                }
            }
    }
    private func update(_ day: String?) async {
        do {
            let result = try await model.editAirDate(entry, expected: episode, day: day)
            saved(result)
            dismiss()
        } catch FilmError.conflict { message = "单集资料已更改，请返回后重新打开。" }
        catch { message = "保存失败，原有日期保留。" }
    }
}

@MainActor private struct LocalEpisodePage: View {
    @ObservedObject var model: LibraryModel
    let entry: LibraryEntry
    @Environment(\.dismiss) private var dismiss
    @State private var season = 1
    @State private var number = ""
    @State private var title = ""
    @State private var includeAirDate = false
    @State private var airDate = Date()
    @State private var message: String?
    var body: some View {
        Form {
            Stepper(season == 0 ? "特别篇" : "第 \(season) 季", value: $season, in: 0...10000)
            TextField("集数", text: $number).keyboardType(.numberPad)
            TextField("单集标题（选填）", text: $title)
            Toggle("填写播出日期", isOn: $includeAirDate)
            if includeAirDate { DatePicker("播出日期", selection: $airDate, displayedComponents: .date) }
            if let message { Text(message).foregroundStyle(.secondary) }
        }.navigationTitle("添加单集")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        guard let value = Int(number) else { return }
                        Task {
                            do {
                                try await model.addLocalEpisode(entry, season: season, number: value, title: title,
                                                                airDate: includeAirDate ? BroadcastDay.label(for: airDate) : nil)
                                dismiss()
                            } catch FilmError.conflict { message = "此集已在片库中。" }
                            catch { message = "无法添加，请检查集数与标题。" }
                        }
                    }.disabled(model.busy || !(1...100000).contains(Int(number) ?? 0))
                }
            }
    }
}

@MainActor struct BroadcastPage: View {
    @ObservedObject var model: LibraryModel
    @Environment(\.timeZone) private var zone
    @Environment(\.scenePhase) private var phase
    @State private var rows: [Broadcast] = []
    @State private var loading = true
    @State private var failed = false
    @State private var animeOnly = false
    @State private var hideSeen = false
    @State private var window: BroadcastDay.Window = .all
    @State private var today = Date()
    @State private var revision = UUID()

    var body: some View {
        let watched = Set(model.events.filter {
            $0.source.profile == model.profile && $0.source.provider == .manual
        }.map(\.target))
        let anime = Set(model.entries.filter { $0.item.kind == .anime }.map(\.id))
        let visible = BroadcastDay.filter(rows, window: window, now: today, zone: zone).filter { item in
            (!animeOnly || anime.contains(item.work)) && (!hideSeen || !watched.contains(target(item)))
        }
        let dates = Dictionary(grouping: visible, by: \.day)
        return List {
            Section {
                Picker("播出范围", selection: $window) {
                    Text("全部日期").tag(BroadcastDay.Window.all)
                    Text("七天内（含今天）").tag(BroadcastDay.Window.week)
                    Text("今天之前").tag(BroadcastDay.Window.earlier)
                }
                Toggle("只看动漫", isOn: $animeOnly)
                    .accessibilityIdentifier("film.calendar.anime")
                Toggle("隐藏已看单集", isOn: $hideSeen)
                    .accessibilityIdentifier("film.calendar.hideSeen")
            }
            if loading { ProgressView() }
            else if failed {
                Button("读取失败，重试") { revision = UUID() }
            } else if rows.isEmpty {
                ContentUnavailableView("暂无播出日期", systemImage: "calendar",
                    description: Text("在想看或在看的作品中添加单集播出日期，或读取季集资料。"))
                    .accessibilityIdentifier("film.calendar.empty")
            } else if dates.isEmpty {
                ContentUnavailableView {
                    Label("没有符合筛选的单集", systemImage: "line.3.horizontal.decrease.circle")
                } description: {
                    Text("试试其他播出范围或显示已看单集。")
                } actions: {
                    Button("重置筛选") { window = .all; hideSeen = false; animeOnly = false }
                }
            } else {
                daySections(dates, watched: watched)
            }
        }.navigationTitle("追剧与新番日历").toolbar(.hidden, for: .tabBar)
            .onChange(of: phase) { _, value in if value == .active { today = Date() } }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in today = Date() }
            .task(id: revision) {
                today = Date()
                loading = true
                failed = false
                defer { if !Task.isCancelled { loading = false } }
                do {
                    let result = try await model.broadcasts()
                    try Task.checkCancellation()
                    rows = result
                } catch { if !Task.isCancelled { failed = true } }
            }
    }

    private func daySections(_ dates: [String:[Broadcast]], watched: Set<Target>) -> some View {
        ForEach(dates.keys.sorted(), id: \.self) { day in
            Section(day == BroadcastDay.label(for: today, zone: zone) ? "今天 · " + day : day) {
                ForEach(dates[day] ?? []) { item in
                    if let entry = model.entries.first(where: { $0.id == item.work }) {
                        NavigationLink {
                            EpisodePage(model: model, entry: entry, episode: item.episode)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(entry.item.title).font(.headline)
                                Text("S\(item.season) E\(item.episode.remote.number) · \(item.episode.remote.title)")
                                    .font(.subheadline).foregroundStyle(.secondary)
                                if watched.contains(target(item)) {
                                    Label("已看", systemImage: "checkmark.circle.fill")
                                        .font(.caption).foregroundStyle(.tint)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func target(_ item: Broadcast) -> Target {
        Target(work: item.work, episode: item.episode.id)
    }
}
#endif
