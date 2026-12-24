#if os(iOS)
import SwiftUI
import FilmLogCore
import UserNotifications

@MainActor struct FilmCreditsPage: View {
    let item: CatalogItem
    @State private var credits: FilmCredits?
    @State private var message: String?
    var body: some View {
        List {
            if let credits {
                Section("演员") { ForEach(Array(credits.cast.enumerated()),id:\.offset) { _, person in personRow(person) } }
                Section("导演与制作") { ForEach(Array(credits.crew.enumerated()),id:\.offset) { _, person in personRow(person) } }
            } else if let message { Text(message) } else { ProgressView() }
        }.filmSurface().navigationTitle("演职员").toolbar(.hidden,for:.tabBar)
        .task {
            do { guard let token = try FilmCredential.read() else { throw TMDBError.missingToken }; credits = try await FilmDetails.credits(item:item,token:token) }
            catch { if !Task.isCancelled { message = "暂时无法读取演职员，请检查 TMDB 连接。" } }
        }
    }
    private func personRow(_ person: FilmCredit) -> some View {
        NavigationLink {
            PersonPage(credit: person)
        } label: { VStack(alignment:.leading) { Text(person.name); if let role = person.character ?? person.job { Text(role).font(.caption).foregroundStyle(.secondary) } } }
    }
}
@MainActor private struct PersonPage: View {
    let credit: FilmCredit
    @State private var person: FilmPerson?
    @State private var failed = false
    @State private var revision = UUID()
    var body: some View {
        List {
            if let role = credit.character ?? credit.job, !role.isEmpty {
                LabeledContent("本作角色或职务", value: role)
            }
            if let person {
                if let department = person.known_for_department { LabeledContent("主要领域", value: department) }
                if let names = person.also_known_as, !names.isEmpty {
                    Section("别名") { Text(names.prefix(12).joined(separator: " · ")).textSelection(.enabled) }
                }
                Section("简介") {
                    Text(person.biography.flatMap { $0.isEmpty ? nil : $0 } ?? "暂无人物简介")
                }
            } else if failed {
                Button("人物资料读取失败，重试") { revision = UUID() }
            } else { ProgressView() }
            LabeledContent("资料来源", value: "TMDB")
        }.navigationTitle(person?.name ?? credit.name).toolbar(.hidden, for: .tabBar)
            .task(id: revision) {
                failed = false
                do {
                    guard let token = try FilmCredential.read() else { throw TMDBError.missingToken }
                    let value = try await FilmPerson.fetch(id: credit.id, token: token)
                    if !Task.isCancelled { person = value }
                } catch { if !Task.isCancelled { failed = true } }
            }
    }
}

@MainActor struct FilmRecommendationsPage: View {
    @ObservedObject var model: LibraryModel
    var body: some View {
        List {
            let rows = LocalRecommendations.rank(entries:model.entries,archive:model.personal,profile:model.profile)
            if rows.isEmpty { ContentUnavailableView("暂无匹配推荐",systemImage:"sparkles") }
            ForEach(rows) { entry in NavigationLink { WorkPage(model:model,item:entry.item) } label:{ HStack { FilmPoster(item:entry.item).frame(width:48,height:72); Text(entry.item.title) } } }
        }.filmSurface().navigationTitle("为你推荐").toolbar(.hidden,for:.tabBar)
    }
}
@MainActor struct FilmReminderPage: View {
    let entry: LibraryEntry
    @State private var date = Date().addingTimeInterval(3600)
    @State private var message: String?
    var body: some View {
        Form {
            DatePicker("提醒时间",selection:$date,in:Date()...)
            Button("设置提醒") { Task { await schedule() } }
            Button("取消此作品提醒",role:.destructive) { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers:[identifier]); message = "已取消提醒。" }
            if let message { Text(message) }
        }.navigationTitle("观看提醒").toolbar(.hidden,for:.tabBar)
    }
    private var identifier: String { "FilmLog.watch." + entry.id.uuidString }
    private func schedule() async {
        do {
            let center = UNUserNotificationCenter.current()
            guard date.timeIntervalSinceNow >= 1, try await center.requestAuthorization(options:[.alert,.sound]) else { message = "时间无效或通知未授权。"; return }
            let content = UNMutableNotificationContent(); content.title = "FilmLog"; content.body = "你有一条观看提醒。"; content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval:max(1,date.timeIntervalSinceNow),repeats:false)
            try await center.add(UNNotificationRequest(identifier:identifier,content:content,trigger:trigger)); message = "提醒已设置。"
        } catch { message = "提醒设置失败。" }
    }
}
#endif
