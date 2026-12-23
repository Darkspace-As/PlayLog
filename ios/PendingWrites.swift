import SwiftUI

struct PendingWrites: View {
    let rows: [Session]
    let confirmed: [Session]
    let problems: [String:String]
    let busy: Bool
    let message: String
    let retry: () async -> Void
    let resolve: (Session,Bool) async -> Void
    let edit: (Session) -> Void
    @State private var discard: Session?
    @State private var copy: Session?
    var body: some View {
        List {
            Section {
                Text(message).font(.subheadline)
                Button("立即同步") { Task { await retry() } }.disabled(busy)
            } footer: {
                Text("待同步记录已保存在本机。网络恢复后会自动上传；有冲突的记录不覆盖其他设备。")
            }
            Section("待同步") {
                if rows.isEmpty { Text("没有待同步记录").foregroundStyle(.secondary) }
                ForEach(rows) { row in
                    VStack(alignment:.leading,spacing:8) {
                        Text(row.title).bold()
                        Text(row.platform+" · "+row.date.formatted()).font(.caption).foregroundStyle(.secondary)
                        Text(problems[row.id] ?? (row.deleted == true ? "待删除" : "等待同步"))
                            .font(.caption).foregroundStyle(problems[row.id] == nil ? Color.secondary : Color.orange)
                        if let problem = problems[row.id] {
                            if problem == "其他设备已修改" {
                                if let remote=confirmed.first(where:{$0.id==row.id && $0.rev>row.rev}) {
                                    NavigationLink { PendingComparison(local:row,remote:remote) } label:{Label("比较本机与服务器",systemImage:"rectangle.split.2x1")}
                                } else {
                                    Text("暂无已验证的服务器版本，请先同步。").font(.caption).foregroundStyle(.secondary)
                                }
                                if row.deleted != true {Button("另存为独立记录") {copy=row}.disabled(busy)}
                            } else if row.deleted != true {
                                Button("修正记录") { edit(row) }.disabled(busy)
                            }
                        }
                        Button("放弃本次修改",role:.destructive) { discard = row }.font(.caption).disabled(busy)
                    }
                }
            }
        }.navigationTitle("同步记录").navigationBarTitleDisplayMode(.inline)
         .toolbar(.hidden,for:.tabBar)
         .alert("放弃未同步修改？",isPresented:Binding(get:{discard != nil},set:{if !$0 {discard=nil}}),presenting:discard) { row in
            Button("放弃修改",role:.destructive) { Task { await resolve(row,false) } }
            Button("取消",role:.cancel) {}
         } message: { _ in Text("仅移除此设备尚未提交的修改，服务器已有的记录不会删除。") }
         .alert("另存为独立场次？",isPresented:Binding(get:{copy != nil},set:{if !$0 {copy=nil}}),presenting:copy) {row in
             Button("另存场次"){Task {await resolve(row,true)}}
             Button("取消",role:.cancel){}
         } message:{_ in Text("保留服务器原记录。两条独立记录可能影响场次数等统计。")}
    }
}


struct PendingDifference: Identifiable, Equatable {
    let id,local,remote:String
    static func between(_ a:Session,_ b:Session)->[Self] {
        let fields:[(String,String,String)]=[
            ("游戏",a.title,b.title),("平台",a.platform,b.platform),("商品",a.appId ?? "",b.appId ?? ""),
            ("设备",a.device,b.device),("账号",a.account ?? "",b.account ?? ""),
            ("开始",a.date.formatted(date:.abbreviated,time:.standard),b.date.formatted(date:.abbreviated,time:.standard)),
            ("结束",Date(timeIntervalSince1970:Double(a.end)).formatted(date:.abbreviated,time:.standard),Date(timeIntervalSince1970:Double(b.end)).formatted(date:.abbreviated,time:.standard)),
            ("笔记",a.note ?? "",b.note ?? ""),("成就",a.achievement ?? "",b.achievement ?? ""),
            ("进度",a.status ?? "",b.status ?? ""),("封面",a.cover ?? "",b.cover ?? ""),
            ("删除",a.deleted == true ? "是":"否",b.deleted == true ? "是":"否")
        ]
        return fields.filter{$0.1 != $0.2}.map{Self(id:$0.0,local:$0.1,remote:$0.2)}
    }
}
struct PendingComparison:View {
    let local,remote:Session
    var body:some View {
        let differences=PendingDifference.between(local,remote)
        List {
            Section {
                LabeledContent("已验证的服务器版本",value:String(remote.rev))
                LabeledContent("本机修改的基础版本",value:String(local.rev))
            } footer:{Text("仅用于比较最近一次已验证的服务器记录，不会覆盖或提交任何内容。")}
            Section("字段差异") {
                if differences.isEmpty {Text("字段内容相同，记录版本不同。")}
                ForEach(differences){item in
                    VStack(alignment:.leading,spacing:6){
                        Text(item.id).font(.headline)
                        LabeledContent("本机",value:item.local.isEmpty ? "未填写":item.local)
                        LabeledContent("服务器",value:item.remote.isEmpty ? "未填写":item.remote)
                    }
                }
            }
        }.navigationTitle("同步冲突").navigationBarTitleDisplayMode(.inline).toolbar(.hidden,for:.tabBar)
    }
}
