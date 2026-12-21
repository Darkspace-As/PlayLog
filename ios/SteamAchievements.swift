import SwiftUI

private struct SteamAchievement: Decodable, Identifiable {
    let id, name, description, icon: String
    let unlocked: Bool
    let unlockTime: Int?
    let rarity: Double?
}

private struct AchievementSnapshot: Decodable {
    let entries: [SteamAchievement]
    let updated: Int
    let stale: Bool
}

struct SteamAchievements: View {
    @Environment(\.playlogArchive) private var archive
    @Environment(\.playlogProof) private var proof
    let base: URL
    let key: String
    let versions: [Session]
    @State private var chosen = ""
    @State private var mode = "全部"
    @State private var snapshot: AchievementSnapshot?
    @State private var failure = ""
    @State private var loading = false
    @State private var ticket = UUID()

    private var version: Session? { versions.first { $0.id == chosen } ?? versions.first }

    @MainActor private func load() async {
        let current = UUID()
        ticket = current
        guard let version, let account = version.account, let app = version.appId,
              account.range(of:"^[0-9]{17}$",options:.regularExpression) != nil,
              let number = UInt32(app),number > 0 else { return }
        loading = true
        failure = ""
        defer { if ticket == current { loading = false } }
        do {
            var request = URLRequest(url:base.appending(path:"steam/\(account)/achievements/\(number)"),timeoutInterval:48)
            request.setValue("Bearer "+key,forHTTPHeaderField:"Authorization")
            try Archive.protectVerified(&request,archive,proof)
            let (data,response) = try await URLSession.shared.data(for:request)
            guard ticket == current,!Task.isCancelled else { return }
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw SyncProblem.rejected }
            snapshot = try JSONDecoder().decode(AchievementSnapshot.self,from:data)
        } catch {
            guard ticket == current,!Task.isCancelled else { return }
            failure = "成就暂不可读取。请检查 Steam 游戏详情隐私，或稍后重试。"
        }
    }

    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            if versions.count > 1 {
                Picker("Steam 账号",selection:$chosen) {
                    ForEach(versions) { row in Text("Steam · "+String((row.account ?? "").suffix(6))).tag(row.id) }
                }
            }
            HStack {
                Text("Steam 成就").font(.headline)
                Spacer()
                Button { Task { await load() } } label: { Image(systemName:"arrow.clockwise") }
                    .accessibilityLabel("刷新 Steam 成就").disabled(loading)
            }
            if let snapshot {
                let count = snapshot.entries.count
                let unlocked = snapshot.entries.filter(\.unlocked).count
                HStack(alignment:.firstTextBaseline) {
                    Text("\(unlocked)/\(count)").font(.title2.bold()).monospacedDigit()
                    Spacer()
                    if count > 0 { Text((Double(unlocked)/Double(count)).formatted(.percent.precision(.fractionLength(1)))).font(.headline).foregroundStyle(.teal) }
                }
                if count > 0 { ProgressView(value:Double(unlocked)/Double(count)).tint(.teal) }
                Text((snapshot.stale || !failure.isEmpty ? "上次成功 · " : "同步于 ")+Date(timeIntervalSince1970:Double(snapshot.updated)).formatted(date:.abbreviated,time:.shortened))
                    .font(.caption).foregroundStyle(.secondary)
                Picker("成就筛选",selection:$mode) {
                    ForEach(["全部","已解锁","未解锁"],id:\.self) { Text($0).tag($0) }
                }.pickerStyle(.segmented)
                let items = snapshot.entries.filter { mode == "全部" || ($0.unlocked == (mode == "已解锁")) }
                if items.isEmpty { Text("暂无此类成就").foregroundStyle(.secondary) }
                LazyVStack(alignment:.leading,spacing:12) {
                    ForEach(items) { row in
                        HStack(alignment:.top,spacing:12) {
                            AsyncImage(url:row.icon.hasPrefix("https://") ? URL(string:row.icon) : nil) { image in
                                image.resizable().scaledToFill()
                            } placeholder: {
                                Image(systemName:row.unlocked ? "trophy.fill" : "lock.fill")
                                    .foregroundStyle(row.unlocked ? Color.orange : Color.secondary)
                            }.frame(width:48,height:48)
                                .background(Color.secondary.opacity(0.12),in:.rect(cornerRadius:8))
                                .clipShape(.rect(cornerRadius:8))
                            VStack(alignment:.leading,spacing:4) {
                                Text(row.name).font(.subheadline.bold())
                                if !row.description.isEmpty { Text(row.description).font(.caption).foregroundStyle(.secondary) }
                                if let time = row.unlockTime {
                                    Text(Date(timeIntervalSince1970:Double(time)),style:.date).font(.caption2).foregroundStyle(.secondary)
                                } else if !row.unlocked { Text("未解锁").font(.caption2).foregroundStyle(.secondary) }
                            }
                            Spacer()
                            if let rare = row.rarity {
                                VStack(alignment:.trailing,spacing:4) {
                                    Text(String(format:"%.1f%%",rare)).font(.caption.bold()).monospacedDigit()
                                    Text("全球解锁率").font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }
                        Divider()
                    }
                }
            }
            if loading { ProgressView().frame(maxWidth:.infinity) }
            if !failure.isEmpty { Text(failure).font(.caption).foregroundStyle(.secondary) }
        }.task(id:version?.id) {
            snapshot = nil
            if chosen.isEmpty { chosen = versions.first?.id ?? "" }
            await load()
        }
    }
}
