#if os(iOS)
import Foundation
import SwiftUI
import UIKit
import WidgetKit
import BookLogCore

// Template ONLY. Controller must explicitly register the widget extension,
// supply the same authorized app-group directory to BookLogRoot and this reader,
// and configure entitlements. No invented default group, DB access, or networking.
private enum WidgetChannel {
    static func resolve() -> ReadingDigestChannel? {
        guard let group=Bundle.main.object(forInfoDictionaryKey:"BookLogDigestAppGroup") as? String,
              !group.isEmpty,let root=FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:group) else{return nil}
        return ReadingDigestChannel(directory:root.appendingPathComponent("BookLog/Automation",isDirectory:true))
    }
}
private struct BookLogTodayEntry:TimelineEntry {
    let date:Date
    let digest:ReadingDigest?
}
private struct BookLogTodayProvider:TimelineProvider {
    func placeholder(in context:Context)->BookLogTodayEntry {.init(date:Date(),digest:nil)}
    func getSnapshot(in context:Context,completion:@escaping(BookLogTodayEntry)->Void){completion(context.isPreview ? placeholder(in:context):entry())}
    private func entry()->BookLogTodayEntry {
        let now=Date()
        if case .available(let digest)=WidgetChannel.resolve()?.status(now:now) ?? .disabled{return .init(date:now,digest:digest)}
        return .init(date:now,digest:nil)
    }
    func getTimeline(in context:Context,completion:@escaping(Timeline<BookLogTodayEntry>)->Void){
        let current=entry()
        if let digest=current.digest {
            let expired=BookLogTodayEntry(date:digest.expiresAt,digest:nil)
            completion(Timeline(entries:[current,expired],policy:.after(digest.expiresAt)))
        }else{completion(Timeline(entries:[current],policy:.after(current.date.addingTimeInterval(60*60))))}
    }
}
private struct BookLogTodayWidgetView:View {
    let entry:BookLogTodayEntry
    var body:some View {
        VStack(alignment:.leading,spacing:6){
            Label("BookLog",systemImage:"book.open").font(.headline)
            if let digest=entry.digest {
                Text("今日 · 已导入").font(.caption).foregroundStyle(.secondary)
                Text(digest.sourceSeconds.map{"\($0/60) 分钟"} ?? "暂无记录").font(.title2.bold()).monospacedDigit()
                if let manual=digest.manualSeconds{Text("补录 \(manual/60) 分钟").font(.caption2)}
                HStack(spacing:2){Text("生成于");Text(digest.generatedAt,style:.time)}.font(.caption2).foregroundStyle(.secondary)
            }else{Text("摘要未启用或需刷新").font(.subheadline).foregroundStyle(.secondary)}
        }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading)
        .privacySensitive().containerBackground(for:.widget){Color(uiColor:.secondarySystemBackground)}
    }
}
// No @main here. The authorized extension host owns its sole entry point.
struct BookLogTodayWidget:Widget {
    let kind="booklog.today.digest.v1"
    var body:some WidgetConfiguration {
        StaticConfiguration(kind:kind,provider:BookLogTodayProvider()){BookLogTodayWidgetView(entry:$0)}
            .configurationDisplayName("BookLog 今日阅读").description("显示最近生成的授权阅读汇总。").supportedFamilies([.systemSmall,.systemMedium])
    }
}
#endif
