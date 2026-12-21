import SwiftUI

struct PendingWrites: View {
    let rows: [Session]
    let problems: [String:String]
    let busy: Bool
    let message: String
    let retry: () async -> Void
    let resolve: (Session,Bool) async -> Void
    let edit: (Session) -> Void
    @State private var discard: Session?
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
                            if problem == "其他设备已修改",row.deleted != true {
                                Button("另存为独立记录") { Task { await resolve(row,true) } }.disabled(busy)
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
    }
}
