import SwiftUI

struct GameShelf: View {
    let entries: [Session]
    let record: (Session) -> Void
    let open: (Session) -> Void
    @State private var search = ""
    @State private var account = ""
    @State private var platform = "全部"
    var body: some View {
        let aliases = Set(entries.filter { platform == "全部" || $0.platform == platform }
            .compactMap(\.account).filter { !$0.isEmpty }).sorted()
        let groups = Dictionary(grouping:entries.filter {
            (platform == "全部" || $0.platform == platform) &&
            (account.isEmpty || !aliases.contains(account) || $0.account == account) &&
            (search.isEmpty || $0.title.localizedCaseInsensitiveContains(search))
        },by: \.title)
        ScrollView {
            ScrollView(.horizontal,showsIndicators:false) {
                HStack {
                    ForEach(["全部"]+Set(entries.map(\.platform)).sorted(),id:\.self) { name in
                        Button(name) { platform = name; account = "" }
                            .font(.subheadline.bold()).padding(.horizontal,15).padding(.vertical,9)
                            .background(platform == name ? Color.indigo : Color(.secondarySystemGroupedBackground),in:Capsule())
                            .foregroundStyle(platform == name ? Color.white : Color.primary)
                    }
                }.padding(.horizontal)
            }
            if !aliases.isEmpty {
                Picker("游戏账号",selection:$account) {
                    Text("全部账号").tag("")
                    ForEach(aliases,id:\.self) { alias in Text(alias).tag(alias) }
                }.pickerStyle(.menu)
            }
            if groups.isEmpty {
                ContentUnavailableView("没有匹配的游戏",systemImage:"square.grid.2x2",description:Text("在「我的」登录游戏平台，或到「今天」添加记录。"))
            }
            LazyVGrid(columns:[GridItem(.adaptive(minimum:145),spacing:14)],spacing:20) {
                ForEach(groups.keys.sorted(),id:\.self) { name in
                    let games = groups[name] ?? []
                    let sessions = games.filter { $0.kind != "library" }
                    let cover = games.compactMap(\.cover).first { $0.hasPrefix("https://") }
                    NavigationLink {
                        List {
                            Section {
                                let versions = games.filter { $0.kind == "library" }
                                if versions.count > 1 {
                                    Menu("记录游玩") {
                                        ForEach(versions) { game in
                                            Button(game.platform+" · "+(game.account ?? "")) { record(game) }
                                        }
                                    }
                                } else if let game = versions.first ?? games.first {
                                    Button { record(game) } label: { Label("记录游玩",systemImage:"plus.circle.fill") }
                                }
                            }
                            Section("PlayLog 记录") {
                                LabeledContent("累计游玩",value:duration(sessions))
                                LabeledContent("场次",value:String(sessions.count))
                            }
                            Section("平台累计 · 单独统计") {
                                ForEach(games.filter{$0.kind == "library"}) { game in
                                    LabeledContent(game.platform+" · "+(game.account ?? ""),value:game.minutes.map { "\($0/60) 小时 \($0%60) 分" } ?? "未提供")
                                }
                            }
                            Section("游玩记录") {
                                ForEach(sessions) { row in
                                    Button { open(row) } label: {
                                        LabeledContent(row.date.formatted(),value:duration([row]))
                                    }
                                }
                            }
                        }.navigationTitle(name)
                    } label: {
                        VStack(alignment:.leading,spacing:6) {
                            Rectangle().fill(.clear).aspectRatio(0.8,contentMode:.fit)
                                .overlay {
                                    AsyncImage(url:cover.flatMap { URL(string:$0) }) { image in
                                        image.resizable().scaledToFill()
                                    } placeholder: {
                                        ZStack {
                                            LinearGradient(colors:[.indigo,.purple],startPoint:.topLeading,endPoint:.bottomTrailing)
                                            Text(String(name.prefix(1))).font(.system(size:54,weight:.heavy)).foregroundStyle(.white)
                                        }
                                    }
                                }.clipShape(RoundedRectangle(cornerRadius:17))
                            Text(name).font(.headline).lineLimit(1)
                            Text(sessions.isEmpty ? "已入库" : duration(sessions)).font(.caption).foregroundStyle(.secondary)
                        }
                    }.buttonStyle(.plain)
                }
            }.padding()
        }.background(Color(.systemGroupedBackground)).navigationTitle("游戏库").searchable(text:$search,prompt:"搜索游戏")
    }
}
