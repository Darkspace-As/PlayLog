import SwiftUI

struct Session: Codable, Identifiable {
    var id, title, platform, device: String
    var start, end, rev: Int
    var deleted: Bool?
    var note, account, achievement, cover, status: String?
    var kind: String?
    var appId: String?
    var minutes: Int?
    var date: Date { Date(timeIntervalSince1970: Double(start)) }
}

func playedSeconds(_ rows: [Session], since: Int = 0) -> Int {
    var boundary = since
    var seconds = 0
    for row in rows.sorted(by: { $0.start < $1.start }) {
        seconds += max(0, row.end - max(row.start, boundary))
        boundary = max(row.end, boundary)
    }
    return seconds
}

func duration(_ rows: [Session], since: Int = 0) -> String {
    let seconds = playedSeconds(rows,since:since)
    return "\(seconds / 3600) 小时 \(seconds % 3600 / 60) 分"
}

@main struct PlayLog: App {
    var body: some Scene { WindowGroup { Home() } }
}

struct Home: View {
    @State private var selected = Date.now
    @State private var remember = true
    @State private var editing: Session?

    @MainActor func submit(_ value: Session) async throws {
        if !connected {
            rows = try LocalJournal.save([value])
            return
        }
        guard let base = URL(string: host), base.scheme == "https" else { throw SyncProblem.rejected }
        var request = URLRequest(url: base.appending(path:"events"))
        request.httpMethod = "POST"
        request.setValue("Bearer " + key, forHTTPHeaderField:"Authorization")
        request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        request.httpBody = try JSONEncoder().encode(value)
        let (_,response) = try await URLSession.shared.data(for:request)
        let status = (response as? HTTPURLResponse)?.statusCode
        if status == 409 { throw SyncProblem.conflict }
        guard status == 200 else { throw SyncProblem.rejected }
        await refresh()
    }

    func createEntry(_ game: Session? = nil) {
        let end = Int(Date.now.timeIntervalSince1970)
        editing = Session(id:UUID().uuidString,title:game?.title ?? "",platform:game?.platform ?? "本地",device:"iPhone",start:end-1800,end:end,rev:0,account:game?.account,cover:game?.cover,appId:game?.appId)
    }

    @AppStorage("host") var host = ""
    @State private var key = ""
    @State private var rows = [Session]()
    @State private var message = "本机档案"
    @State private var busy = false
    func loadLocal() {
        do { rows = try LocalJournal.read(); message = "本机档案" }
        catch { rows = []; message = "本机档案暂时无法读取，请稍后重试" }
    }
    @State private var connected = false

    @MainActor func refresh() async {
        guard !busy, let base = URL(string: host), base.scheme == "https",
              base.host != nil, !key.isEmpty else { return }
        busy = true
        defer { busy = false }
        do {
            var data = Dictionary(uniqueKeysWithValues: rows.map { ($0.id,$0) })
            var cursor = connected ? rows.map(\.rev).max() ?? 0 : 0
            if !connected { data.removeAll() }
            repeat {
                let url = base.appending(path: "events").appending(queryItems: [URLQueryItem(name:"after",value:String(cursor))])
                var request = URLRequest(url: url)
                request.setValue("Bearer " + key, forHTTPHeaderField:"Authorization")
                let (body,response) = try await URLSession.shared.data(for:request)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.userAuthenticationRequired) }
                let page = try JSONDecoder().decode([Session].self,from:body)
                for row in page { data[row.id] = row; cursor = row.rev }
                if page.count < 500 { break }
            } while true
            let updated = data.values.sorted { $0.start > $1.start }
            if remember {
                if !connected { try Archive.remember(host,key) }
                try Archive.write(host,updated)
            }
            rows = updated
            connected = true
            message = "已同步 · " + Date.now.formatted(date:.omitted,time:.shortened)
        } catch { message = error.localizedDescription }
    }

    var visible: [Session] { rows.filter { $0.deleted != true && $0.kind != "library" } }
    func history(_ items: [Session]) -> some View {
        ForEach(items) { item in
            Button { editing = item } label: {
                HStack {
                    AsyncImage(url: item.cover.flatMap { $0.hasPrefix("https://") ? URL(string:$0) : nil }) { image in
                        image.resizable().scaledToFill()
                    } placeholder: { Image(systemName:"gamecontroller.fill").foregroundStyle(.white) }
                    .frame(width:46,height:58).background(.indigo.gradient).clipShape(RoundedRectangle(cornerRadius:12))
                    VStack(alignment:.leading) {
                        Text(item.title).bold().foregroundStyle(.primary)
                        Text(duration([item])).font(.subheadline.bold())
                        Text(item.platform + " · " + item.date.formatted()).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    var body: some View {
        TabView {
            NavigationStack {
                List {
                    WeeklySummary(rows:visible,message:message)
                        .listRowBackground(LinearGradient(colors:[Color(red:0.07,green:0.15,blue:0.25),Color(red:0.09,green:0.27,blue:0.33),Color(red:0.08,green:0.37,blue:0.39)],startPoint:.topLeading,endPoint:.bottomTrailing))
                    NavigationLink {
                        PlayReport(rows:visible)
                    } label: { Label("游玩统计",systemImage:"chart.bar.fill") }
                    if visible.isEmpty {
                        ContentUnavailableView("还没有游玩记录",systemImage:"gamecontroller",description:Text("点右上角加号，或从游戏库选择游戏开始记录。"))
                    }
                    Section("最近游玩") { history(Array(visible.prefix(8))) }
                }.navigationTitle("今天")
                .toolbar {
                    Button { createEntry() } label: { Label("记录游玩",systemImage:"plus.circle.fill") }
                        .disabled(busy && !connected)
                }.refreshable { await refresh() }
            }.tabItem { NavigationGlyph.today.label }
            Discover(entries:rows.filter { $0.deleted != true },base:connected ? URL(string:host) : nil,key:key).tabItem { NavigationGlyph.discover.label }
            NavigationStack {
                GameShelf(entries:rows.filter { $0.deleted != true },base:connected ? URL(string:host) : nil,key:key,record:{ createEntry($0) }) { editing = $0 }
            }.tabItem { NavigationGlyph.library.label }
            NavigationStack {
                List {
                    ActivityCalendar(rows:visible,selected:$selected)
                    let span = Calendar.current.dateInterval(of:.day,for:selected)!
                    let matches = visible.filter { $0.date < span.end && Double($0.end) > span.start.timeIntervalSince1970 }
                    Section("当天涉及的完整场次") {
                        if matches.isEmpty { Text("当天没有游玩").foregroundStyle(.secondary) }
                        history(matches)
                    }
                }.navigationTitle("足迹")
            }.tabItem { NavigationGlyph.footprint.label }
            NavigationStack {
                Form {
                    Section {
                        NavigationLink {
                            Accounts(base:connected ? URL(string:host) : nil,key:key,reload:{
                                if connected { await refresh() } else { loadLocal() }
                            })
                        } label: { Label("游戏账号",systemImage:"person.2.fill") }
                        LabeledContent("当前档案",value:connected ? "多端同步" : "本机")
                    }
                    Section {
                        NavigationLink {
                            Form {
                                Section {
                                    TextField("https://",text:$host).textInputAutocapitalization(.never).autocorrectionDisabled()
                                    SecureField("同步密钥",text:$key)
                                    Toggle("记住连接并缓存档案",isOn:$remember)
                                } header: { Text("多端同步") } footer: {
                                    Text("连接后显示服务器档案。本机记录单独保留，不自动上传。断开即可切回。")
                                }.disabled(connected || busy)
                                Text(message)
                                Button(connected ? "刷新" : "连接") { Task { await refresh() } }
                                    .disabled(busy || key.isEmpty || URL(string:host)?.scheme != "https" || URL(string:host)?.host == nil)
                                if connected {
                                    Button("切回本机",role:.destructive) {
                                        Archive.clear(); connected=false; key=""; loadLocal()
                                    }.disabled(busy)
                                }
                            }.navigationTitle("高级设置")
                        } label: { Label("高级设置",systemImage:"gearshape") }
                    }
                    Section("设备与平台") {
                        ForEach(Set(visible.map(\.device)).sorted(),id:\.self) { name in
                            LabeledContent(name,value:duration(visible.filter{$0.device == name}))
                        }
                        ForEach(Set(visible.map(\.platform)).sorted(),id:\.self) { name in
                            LabeledContent(name,value:duration(visible.filter{$0.platform == name}))
                        }
                    }
                }.navigationTitle("我的")
            }.tabItem { NavigationGlyph.profile.label }
        }.tint(.teal)
        .sheet(item:$editing,onDismiss:{ Task { await refresh() } }) { item in
            EntryEditor(entry:item,submit:submit)
        }
        .task {
            if let saved = Archive.credentials(host) {
                remember = true
                key = saved
                rows = Archive.read(host)
                connected = true
                await refresh()
            } else { loadLocal() }
            while !Task.isCancelled {
                do { try await Task.sleep(for:.seconds(25)) } catch { break }
                if connected { await refresh() }
            }
        }
    }
}
