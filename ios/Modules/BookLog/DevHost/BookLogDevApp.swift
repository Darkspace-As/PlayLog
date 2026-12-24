import Foundation
import SwiftUI
import BookLogUI
import BookLogCore

@main struct BookLogDevApp: App {
    private let rootURL:URL?
    private let testMode:Bool
    private let seedFixture:Bool
    private let testDefaults:UserDefaults?
    private let testAutomation:Bool
    private let testHeld:Bool
    @State private var requestedSwitch = false
    init() {
        let testing=ProcessInfo.processInfo.arguments.contains("--booklog-ui-test")
        testMode=testing
        testHeld=testing && ProcessInfo.processInfo.arguments.contains("--booklog-ui-held")
        testAutomation=testing && ProcessInfo.processInfo.arguments.contains("--booklog-ui-automation")
        seedFixture=testing && ProcessInfo.processInfo.arguments.contains("--booklog-ui-seeded")
        testDefaults=testing ? UserDefaults(suiteName:"BookLogUITest-"+UUID().uuidString) : nil
        if testing {
            // Every UI test has a fresh disposable archive; never reads Keychain connections.
            rootURL=FileManager.default.temporaryDirectory.appendingPathComponent("BookLogUITest-"+UUID().uuidString,isDirectory:true).appendingPathComponent("BookLog.sqlite")
        } else if let support=try? FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true) {
            rootURL=support.appendingPathComponent("BookLog/Database/reeden-staging.sqlite")
        } else { rootURL=nil }
    }
    private func channel(_ root:URL)->ReadingDigestChannel? {
        if testMode {
            guard testAutomation else{return nil}
            return ReadingDigestChannel(directory:root.deletingLastPathComponent().appendingPathComponent("TestAutomation",isDirectory:true))
        }
        return try? DevReadingDigest.channel()
    }
    var body:some Scene {
        WindowGroup {
            Group {
                if let rootURL {
                    if seedFixture { SeededBookLogHost(databaseURL:rootURL,channel:channel(rootURL),held:testHeld) }
                    else if testMode && ProcessInfo.processInfo.arguments.contains("--booklog-ui-switch") {
                        BookLogRoot(databaseURL: rootURL, allowExternalConnections: false, presentSwitcher: {
                            requestedSwitch = true
                        })
                        .sheet(isPresented: $requestedSwitch) {
                            Button("关闭测试切换器") { requestedSwitch = false }
                        }
                    } else { BookLogRoot(databaseURL:rootURL,allowExternalConnections:!testMode,readingDigestChannel:channel(rootURL)) }
                } else { ContentUnavailableView("无法打开本地存储",systemImage:"exclamationmark.triangle") }
            }.defaultAppStorage(testDefaults ?? .standard)
            .environment(\.bookLogAutomaticRefreshAllowed,
                         !(testMode && ProcessInfo.processInfo.arguments.contains("--booklog-ui-paused")))
        }
    }
}

// Only enabled by two explicit UI-test launch arguments; never imports into the normal archive.
@MainActor private struct SeededBookLogHost: View {
    let databaseURL: URL
    let channel: ReadingDigestChannel?
    let held: Bool
    @State private var ready = false
    @State private var failed = false
    var body: some View {
        Group {
            if ready { BookLogRoot(databaseURL:databaseURL,allowExternalConnections:false,readingDigestChannel:channel) }
            else if failed { ContentUnavailableView("测试夹具导入失败",systemImage:"exclamationmark.triangle") }
            else { ProgressView() }
        }.task {
            guard !ready, !failed else { return }
            do {
                guard let url = Bundle.main.url(forResource:"synthetic-ui",withExtension:"red") else { failed=true; return }
                try FileManager.default.createDirectory(at:databaseURL.deletingLastPathComponent(),withIntermediateDirectories:true)
                let preview = try ReedenBackup.read(Data(contentsOf:url))
                let store = try ReedenStore(path:databaseURL.path)
                _ = try await store.apply(preview,account:"reeden.local-import")
                if ProcessInfo.processInfo.arguments.contains("--booklog-ui-reading") {
                    let account = "reeden.local-import"
                    let day = ReadingDigest.dayKey(Date(), zone: .current)
                    let work = try await store.createWork(account: account, title: "Synthetic Reread")
                    let edition = try await store.createEdition(account: account, workID: work.id, label: "Print")
                    let first = try await store.startRound(account: account, editionID: edition.id, day: day)
                    try await store.closeRound(account: account, runID: first.id, day: day, state: .finished)
                    let next = try await store.startRound(account: account, editionID: edition.id, day: day)
                    try await store.addManualEntry(account: account, entry: .init(runID: next.id, day: day,
                        zone: TimeZone.current.identifier, seconds: 900, progress: 2050))
                    try await store.closeRound(account: account, runID: next.id, day: day, state: .finished)
                }
                if ProcessInfo.processInfo.arguments.contains("--booklog-ui-sent") {
                    let account = "reeden.local-import"
                    let draft = try await store.prepareExchangeExport(account: account)
                    try await store.confirmExchangeExport(draft, account: account)
                }
                if ProcessInfo.processInfo.arguments.contains("--booklog-ui-interrupted-save") {
                    let account = "reeden.local-import"
                    let draft = try await store.prepareExchangeExport(account: account)
                    _ = try await store.stageExchangeExport(draft, file: draft.data, account: account)
                }
                if held {try await store.recordFailure(account:"reeden.local-import",code:"IMPORT_PRIVACY_UNSUPPORTED")}
                try Task.checkCancellation(); ready=true
            } catch { if !Task.isCancelled { failed=true } }
        }
    }
}
