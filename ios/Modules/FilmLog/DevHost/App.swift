import SwiftUI
import FilmLogUI

@main struct FilmLogDevApp: App {
    // This source is compiled by FilmLogDev only. Never accept a test database
    // path from launch arguments or remove a previous development archive.
    private let session = UUID()
    private let arguments = ProcessInfo.processInfo.arguments
    var body: some Scene {
        WindowGroup {
            if arguments.contains("--film-ui-test") {
                let path = FileManager.default.temporaryDirectory
                    .appendingPathComponent("FilmLogUITests", isDirectory: true)
                    .appendingPathComponent(session.uuidString, isDirectory: true)
                if let defaults = UserDefaults(suiteName: "app.darkspace.filmlog.dev.tests." + session.uuidString) {
                    if arguments.contains("--film-ui-accessible") {
                        FilmLogRoot(directory: path)
                            .defaultAppStorage(defaults)
                            .environment(\.colorScheme, .dark)
                            .dynamicTypeSize(.accessibility2)
                    } else {
                        FilmLogRoot(directory: path).defaultAppStorage(defaults)
                            .environment(\.filmLogCloudSupported, true)
                            .environment(\.filmLogAutomaticRefreshAllowed, !arguments.contains("--film-ui-paused"))
                    }
                } else {
                    Text("无法创建隔离测试环境")
                }
            } else {
                FilmLogRoot()
            }
        }
    }
}
