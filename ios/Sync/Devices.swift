import SwiftUI
import UIKit

private struct DeviceRow: Decodable, Identifiable {
    let id,name: String
    let created,seen,revoked: Int
}
private struct DeviceRole: Decodable { let owner: Bool; let id: String }
private struct DeviceToken: Decodable, Identifiable { let id,name,token: String }

struct Devices: View {
    @Environment(\.playlogArchive) private var archive
    @Environment(\.playlogProof) private var proof
    let base: URL
    let key: String
    @State private var role: DeviceRole?
    @State private var devices = [DeviceRow]()
    @State private var name = ""
    @State private var issued: DeviceToken?
    @State private var removal: DeviceRow?
    @State private var busy = false
    @State private var failure = ""
    @State private var copied = false

    @MainActor private func request<T: Decodable>(_ path:String,body:[String:String]? = nil) async throws -> T {
        guard base.scheme == "https" else { throw SyncProblem.rejected }
        var req = URLRequest(url:base.appending(path:path),timeoutInterval:20)
        req.setValue("Bearer "+key,forHTTPHeaderField:"Authorization")
        if let body {
            req.httpMethod = "POST"
            req.setValue("application/json",forHTTPHeaderField:"Content-Type")
            req.httpBody = try JSONEncoder().encode(body)
        }
        try Archive.protectVerified(&req,archive,proof)
        let (data,response) = try await URLSession.shared.data(for:req)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw SyncProblem.rejected }
        return try JSONDecoder().decode(T.self,from:data)
    }

    @MainActor private func load() async {
        guard !busy else { return }
        busy = true;failure = ""
        defer { busy = false }
        do {
            let current:DeviceRole = try await request("devices/me")
            role = current
            if current.owner { devices = try await request("devices") }
        } catch { failure = "设备连接状态暂不可读取。" }
    }

    @MainActor private func issue() async {
        guard !busy,role?.owner == true else { return }
        busy = true;failure = ""
        defer { busy = false }
        do {
            let token:DeviceToken = try await request("devices/issue",body:["name":name.trimmingCharacters(in:.whitespacesAndNewlines)])
            issued = token;name = "";copied = false
            devices = try await request("devices")
        } catch { failure = "无法创建连接码，请稍后重试。" }
    }

    @MainActor private func revoke(_ device:DeviceRow) async {
        guard !busy,role?.owner == true else { return }
        busy = true;failure = ""
        defer { busy = false }
        do {
            let _: [String:String] = try await request("devices/revoke",body:["id":device.id])
            devices = try await request("devices")
        } catch { failure = "无法确认撤销结果，请下拉刷新。" }
    }

    private func deviceRow(_ device: DeviceRow) -> some View {
        VStack(alignment:.leading,spacing:6) {
            HStack {
                Text(device.name).bold()
                Spacer()
                Text(device.revoked == 1 ? "已撤销" : "有效").font(.caption).foregroundStyle(device.revoked == 1 ? Color.secondary : Color.teal)
            }
            let seen = Date(timeIntervalSince1970: Double(device.seen)).formatted(date: .abbreviated, time: .shortened)
            Text(device.seen > 0 ? "最近连接 " + seen : "从未连接")
                .font(.caption).foregroundStyle(.secondary)
            if device.revoked == 0 {
                Button("撤销连接",role:.destructive) { removal = device }.font(.caption)
            }
        }.padding(.vertical,4)
    }

    var body: some View {
        List {
            if let role {
                Section("当前连接") {
                    LabeledContent("权限",value:role.owner ? "档案所有者" : "授权设备")
                    if !role.owner { Text("此连接只能由档案所有者撤销。").font(.caption).foregroundStyle(.secondary) }
                }
                if role.owner {
                    Section {
                        TextField("设备名称",text:$name)
                        Button("生成新设备连接码") { Task { await issue() } }.disabled(busy || name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || name.count>80)
                    } footer: {
                        Text("在新设备的多端同步设置中填写同一服务器地址与此连接码。它可以读取和编辑整个个人档案，但不能签发其他连接码。")
                    }
                    Section("已授权设备") {
                        if devices.isEmpty { Text("暂无独立授权设备").foregroundStyle(.secondary) }
                        ForEach(devices) { device in
                            deviceRow(device)
                        }
                    }
                }
            }
            if busy { ProgressView() }
            if !failure.isEmpty { Button(failure+" 重试") { Task { await load() } } }
        }.navigationTitle("设备授权").navigationBarTitleDisplayMode(.inline).toolbar(.hidden,for:.tabBar)
         .task { await load() }.refreshable { await load() }
         .sheet(item:$issued) { token in
            NavigationStack {
                Form {
                    Section {
                        Text(token.name).bold()
                        Text(token.token).font(.system(.callout,design:.monospaced)).textSelection(.enabled)
                        Button(copied ? "已复制" : "复制连接码") {
                            UIPasteboard.general.setItems([["public.utf8-plain-text":token.token]],options:[.localOnly:true,.expirationDate:Date.now.addingTimeInterval(300)])
                            copied = true
                        }
                    } header: { Text("新设备连接码") } footer: { Text("只显示一次，请妥善保管。若不慎泄漏，请撤销设备授权并生成新码。") }
                }.navigationTitle("连接新设备").toolbar { Button("完成") { issued = nil } }
            }.presentationDetents([.medium,.large])
         }
         .alert("撤销此设备？",isPresented:Binding(get:{removal != nil},set:{if !$0 { removal = nil }}),presenting:removal) { device in
            Button("撤销",role:.destructive) { Task { await revoke(device) } }
            Button("取消",role:.cancel) {}
         } message: { device in Text("将阻止 "+device.name+" 的后续同步请求，已同步的数据不会删除。") }
    }
}

// Library ownership counts and actual journal intervals are separate metrics.
// In particular an imported library's "导入" device is never a hardware device.
struct RecordedPlatformStatistics {
    struct Bucket: Identifiable {
        let id:String
        let libraryCount,playCount,seconds:Int
    }
    let platforms,devices:[Bucket]
    let libraryCount,playCount,seconds:Int
    init(_ rows:[Session]) {
        let live=rows.filter{$0.deleted != true}
        let library=live.filter{$0.kind=="library"}
        let plays=live.filter(\.countsAsPlay)
        let identity=GameIdentity(live)
        func count(_ library:[Session])->Int {
            Set(library.map{[identity.key($0),$0.account ?? ""]}).count
        }
        func label(_ value:String)->String {
            let clean=value.trimmingCharacters(in:.whitespacesAndNewlines)
            return clean.isEmpty || clean=="导入" ? "未记录" : clean
        }
        platforms=Dictionary(grouping:library+plays){label($0.platform)}.map{ entry in
            Bucket(id:entry.key,libraryCount:count(entry.value.filter{$0.kind=="library"}),playCount:entry.value.filter(\.countsAsPlay).count,seconds:playedSeconds(entry.value))
        }.sorted{$0.seconds == $1.seconds ? $0.id<$1.id : $0.seconds>$1.seconds}
        devices=Dictionary(grouping:plays){label($0.device)}.map{entry in
            Bucket(id:entry.key,libraryCount:0,playCount:entry.value.count,seconds:playedSeconds(entry.value))
        }.sorted{$0.seconds == $1.seconds ? $0.id<$1.id : $0.seconds>$1.seconds}
        libraryCount=count(library);playCount=plays.count;seconds=playedSeconds(plays)
    }
}
struct DevicePlatformStatistics: View {
    let rows:[Session]
    private func time(_ seconds:Int)->String {"\(seconds/3600) 小时 \(seconds%3600/60) 分"}
    var body:some View {
        let stats=RecordedPlatformStatistics(rows)
        List {
            Section {
                PlayLogDetailMetrics(values:[(String(stats.libraryCount),"入库账号版本"),(time(stats.seconds),"记录时长"),(String(stats.playCount),"游玩场次")])
                    .modifier(PlayLogModuleRow())
            }
            Section("按平台") {
                if stats.platforms.isEmpty {Text("暂无入库或游玩记录").foregroundStyle(.secondary)}
                ForEach(stats.platforms) {item in
                    VStack(alignment:.leading,spacing:6) {
                        Text(item.id).font(.headline)
                        Text("\(item.libraryCount) 个入库版本 · \(item.playCount) 场").font(.caption).foregroundStyle(.secondary)
                        if stats.seconds>0 {ProgressView(value:Double(item.seconds),total:Double(stats.seconds))}
                        Text(time(item.seconds)).font(.subheadline.monospacedDigit())
                    }.padding(.vertical,4)
                }
            }
            Section("按设备") {
                if stats.devices.isEmpty {Text("尚无设备游玩场次").foregroundStyle(.secondary)}
                ForEach(stats.devices) {item in
                    LabeledContent {Text(time(item.seconds)).monospacedDigit()} label:{
                        VStack(alignment:.leading,spacing:4) {
                            Text(item.id).font(.subheadline.bold())
                            Text("\(item.playCount) 场").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:"设备与平台统计"))
    }
}
