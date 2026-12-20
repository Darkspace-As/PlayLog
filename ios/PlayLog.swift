import SwiftUI

struct Session: Codable, Identifiable {
    var id, title, platform, device: String
    var start, end, rev: Int
    var deleted: Bool?
    var note, account, achievement, cover, status: String?
    var date: Date { Date(timeIntervalSince1970: Double(start)) }
}

func duration(_ rows: [Session], since: Int = 0) -> String {
    var boundary = since
    var seconds = 0
    for row in rows.sorted(by: { $0.start < $1.start }) {
        seconds += max(0, row.end - max(row.start, boundary))
        boundary = max(row.end, boundary)
    }
    return "\(seconds / 3600) 小时 \(seconds % 3600 / 60) 分"
}

@main struct PlayLog: App {
    var body: some Scene { WindowGroup { Home() } }
}

struct Home: View {
    @State private var selected = Date.now
    @State private var remember = false
    @State private var editing: Session?

    @MainActor func submit(_ value: Session) async throws {
        guard connected, let base = URL(string: host), base.scheme == "https" else { throw SyncProblem.rejected }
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

    func createEntry() {
        let end = Int(Date.now.timeIntervalSince1970)
        editing = Session(id:UUID().uuidString,title:"",platform:"Epic",device:"iPhone",start:end-1800,end:end,rev:0)
    }

    @AppStorage("host") var host = ""
    @State private var key = ""
    @State private var rows = [Session]()
    @State private var message = "请输入服务器地址与密钥"
    @State private var busy = false
    @State private var query = ""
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
            rows = data.values.sorted { $0.start > $1.start }
            if remember {
                if !connected { try Archive.remember(host,key) }
                try Archive.write(host,rows)
            }
            connected = true
            message = "已同步 · " + Date.now.formatted(date:.omitted,time:.shortened)
        } catch { message = error.localizedDescription }
    }

    var visible: [Session] { rows.filter { $0.deleted != true } }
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
                        .listRowBackground(LinearGradient(colors:[Color(red:0.20,green:0.17,blue:0.56),.indigo,Color(red:0.41,green:0.33,blue:0.91)],startPoint:.topLeading,endPoint:.bottomTrailing))
                    if visible.isEmpty {
                        ContentUnavailableView(connected ? "还没有游玩记录" : "连接个人服务器",systemImage:"gamecontroller",description:Text(connected ? "点右上角加号记录第一次游玩" : "在「我的」填写服务器地址和密钥"))
                    }
                    Section("最近游玩") { history(Array(visible.prefix(8))) }
                }.navigationTitle("今天")
                .toolbar {
                    Button { createEntry() } label: { Label("记录游玩",systemImage:"plus.circle.fill") }
                        .disabled(!connected || busy)
                }.refreshable { await refresh() }
            }.tabItem { Label("今天",systemImage:"sun.max") }
            NavigationStack {
                List {
                    ForEach(Set(visible.map(\.title)).sorted().filter { query.isEmpty || $0.localizedCaseInsensitiveContains(query) },id:\.self) { title in
                        let group = visible.filter { $0.title == title }
                        NavigationLink { List { history(group) }.navigationTitle(title) } label: {
                            LabeledContent(title,value:duration(group))
                        }
                    }
                }.navigationTitle("游戏库").searchable(text:$query)
            }.tabItem { Label("游戏库",systemImage:"square.grid.2x2") }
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
            }.tabItem { Label("足迹",systemImage:"clock") }
            NavigationStack {
                Form {
                    Section("个人服务器") {
                        TextField("https://",text:$host).textInputAutocapitalization(.never).autocorrectionDisabled()
                        SecureField("同步密钥",text:$key)
                        Toggle("记住连接并缓存档案",isOn:$remember)
                    }.disabled(connected || busy)
                    Text(message)
                    Button(connected ? "刷新" : "连接") { Task { await refresh() } }.disabled(busy)
                    Button("断开",role:.destructive) { Archive.clear(); connected=false; rows=[]; key=""; message="已断开" }.disabled(busy)
                    Section("设备与平台") {
                        ForEach(Set(visible.map(\.device)).sorted(),id:\.self) { name in
                            LabeledContent(name,value:duration(visible.filter{$0.device == name}))
                        }
                        ForEach(Set(visible.map(\.platform)).sorted(),id:\.self) { name in
                            LabeledContent(name,value:duration(visible.filter{$0.platform == name}))
                        }
                    }
                }.navigationTitle("我的")
            }.tabItem { Label("我的",systemImage:"person") }
        }.tint(.indigo)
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
            }
            while !Task.isCancelled {
                do { try await Task.sleep(for:.seconds(25)) } catch { break }
                if connected { await refresh() }
            }
        }
    }
}
