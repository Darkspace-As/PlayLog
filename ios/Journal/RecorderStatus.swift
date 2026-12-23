import SwiftUI

struct RecorderSession: Decodable, Identifiable {
    let id, title, platform, cover: String
    let start, end: Int
    var duration: String {
        let minutes = max(0,end-start)/60
        return minutes >= 60 ? "\(minutes/60) 小时 \(minutes%60) 分" : "\(minutes) 分钟"
    }
}
struct RecorderDevice: Decodable, Identifiable {
    let id, name, state: String
    let lastSeen: Int
    let sessions: [RecorderSession]
}
struct RecorderSnapshot: Decodable {
    let serverTime, expiresAfter: Int
    let devices: [RecorderDevice]
    func state(_ device: RecorderDevice,elapsed: TimeInterval,failed: Bool) -> String {
        if device.state == "stopped" { return "stopped" }
        if failed || elapsed < 0 || Double(max(0,serverTime-device.lastSeen))+elapsed > Double(expiresAfter) { return "unknown" }
        return device.state
    }
}
struct RecorderStatusPanel: View {
    private struct LiveCard: Identifiable {
        let device: String
        let game: RecorderSession
        var id: String { game.id }
    }
    let snapshot: RecorderSnapshot?
    let received: Date
    let failed: Bool
    let confirmed: Set<String>
    var body: some View {
        TimelineView(.periodic(from:.now,by:5)) { timeline in
            if let snapshot,!snapshot.devices.isEmpty {
                let elapsed = timeline.date.timeIntervalSince(received)
                let playing = snapshot.devices.filter { snapshot.state($0,elapsed:elapsed,failed:failed) == "playing" }
                let lives = playing.flatMap { device in device.sessions.filter { !confirmed.contains($0.id) }.map { LiveCard(device:device.name,game:$0) } }
                VStack(alignment:.leading,spacing:12) {
                    HStack {
                        Label(lives.isEmpty ? "电脑记录器" : "正在游玩",systemImage:"waveform.path")
                            .font(.headline)
                        Spacer()
                        if !lives.isEmpty { Text("实时").font(.caption.bold()).foregroundStyle(.green) }
                    }
                    if lives.isEmpty {
                        Text(failed || snapshot.devices.contains(where:{snapshot.state($0,elapsed:elapsed,failed:failed) == "unknown"}) ? "部分设备状态未知" : "暂无正在游玩的游戏")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    ForEach(Array(lives.prefix(3))) { item in
                        HStack(spacing:12) {
                            AsyncImage(url:item.game.cover.hasPrefix("https://") ? URL(string:item.game.cover) : nil) { image in
                                image.resizable().scaledToFill()
                            } placeholder: { Image(systemName:"gamecontroller").foregroundStyle(.secondary) }
                                .frame(width:67,height:40).background(.secondary.opacity(0.1)).clipShape(.rect(cornerRadius:8))
                            VStack(alignment:.leading,spacing:4) {
                                Text(item.game.title).font(.subheadline.bold()).lineLimit(2)
                                Text(item.game.platform+" · "+item.device).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(item.game.duration).font(.caption.monospacedDigit()).foregroundStyle(.green)
                        }
                    }
                    if !lives.isEmpty { Text("显示最近一次采集的时长，结束后才加入足迹。").font(.caption2).foregroundStyle(.secondary) }
                    PlayLogRootLink {
                        RecorderDeviceStatus(snapshot:snapshot,received:received,failed:failed)
                    } label: { Label("设备状态",systemImage:"desktopcomputer").font(.subheadline) }
                }
            } else if failed {
                Label("电脑状态暂不可读取",systemImage:"wifi.slash").font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
}

private struct RecorderDeviceStatus: View {
    let snapshot: RecorderSnapshot
    let received: Date
    let failed: Bool
    var body: some View {
        TimelineView(.periodic(from:.now,by:5)) { timeline in
            List {
                ForEach(snapshot.devices) { device in
                    let state = snapshot.state(device,elapsed:timeline.date.timeIntervalSince(received),failed:failed)
                    VStack(alignment:.leading,spacing:7) {
                        HStack {
                            Label(device.name,systemImage:"desktopcomputer").font(.headline)
                            Spacer()
                            Text(state == "playing" ? "正在游玩" : state == "idle" ? "等待游戏" : state == "stopped" ? "上次已停止" : "状态未知")
                                .font(.caption).foregroundStyle(state == "playing" || state == "idle" ? Color.green : Color.secondary)
                        }
                        Text("最后连接 "+Date(timeIntervalSince1970:Double(device.lastSeen)).formatted()).font(.caption).foregroundStyle(.secondary)
                        if state == "playing" {
                            ForEach(device.sessions) { game in LabeledContent(game.title,value:game.duration) }
                        }
                    }.padding(.vertical,5)
                }
            }
        }.navigationTitle("设备状态").navigationBarTitleDisplayMode(.inline).toolbar(.hidden,for:.tabBar)
    }
}
