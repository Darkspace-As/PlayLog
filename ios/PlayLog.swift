import SwiftUI

struct Session: Codable, Identifiable {
    let id, title, platform, device: String
    let start, end, rev: Int
    let deleted: Bool?
    let note, account, achievement, cover: String?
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
            connected = true
            message = "已同步 · " + Date.now.formatted(date:.omitted,time:.shortened)
        } catch { message = error.localizedDescription }
    }

    var visible: [Session] { rows.filter { $0.deleted != true } }
    func history(_ items: [Session]) -> some View {
        ForEach(items) { item in
            NavigationLink {
                List {
                    LabeledContent("平台",value:item.platform)
                    LabeledContent("设备",value:item.device)
                    LabeledContent("开始",value:item.date.formatted())
                    LabeledContent("结束",value:Date(timeIntervalSince1970:Double(item.end)).formatted())
                    Text(duration([item]))
                    if let value = item.achievement, !value.isEmpty { Text(value) }
                    if let value = item.note, !value.isEmpty { Text(value) }
                }.navigationTitle(item.title)
            } label: {
                HStack {
                    Image(systemName:"gamecontroller.fill").foregroundStyle(.white).frame(width:46,height:52).background(.indigo.gradient,in:.rect(cornerRadius:12))
                    VStack(alignment:.leading) {
                        Text(item.title).bold()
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
                    VStack(alignment:.leading,spacing:14) {
                        Text("今日游玩")
                        Text(duration(visible,since:Int(Calendar.current.startOfDay(for:.now).timeIntervalSince1970))).font(.largeTitle.bold())
                        Text(message).font(.caption)
                    }.foregroundStyle(.white).frame(maxWidth:.infinity,alignment:.leading).padding()
                    .listRowBackground(LinearGradient(colors:[.indigo,.purple,.blue],startPoint:.topLeading,endPoint:.bottomTrailing))
                    Section("最近游玩") { history(Array(visible.prefix(8))) }
                }.navigationTitle("今天").refreshable { await refresh() }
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
                List { history(visible) }.navigationTitle("足迹")
            }.tabItem { Label("足迹",systemImage:"clock") }
            NavigationStack {
                Form {
                    Section("个人服务器") {
                        TextField("https://",text:$host).textInputAutocapitalization(.never).autocorrectionDisabled()
                        SecureField("同步密钥",text:$key)
                    }.disabled(connected || busy)
                    Text(message)
                    Button(connected ? "刷新" : "连接") { Task { await refresh() } }.disabled(busy)
                    Button("断开",role:.destructive) { connected=false; rows=[]; key=""; message="已断开" }.disabled(busy)
                }.navigationTitle("我的")
            }.tabItem { Label("我的",systemImage:"person") }
        }.tint(.indigo).task {
            while !Task.isCancelled {
                do { try await Task.sleep(for:.seconds(25)) } catch { break }
                if connected { await refresh() }
            }
        }
    }
}
