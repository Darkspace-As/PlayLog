// swift-tools-version: 5.9
import PackageDescription

// The manifest runs on macOS even when building for the simulator or iPhone.
// The module maps link the destination SDK's sqlite3 and z. Homebrew's
// pkg-config paths instead point the iOS linker at macOS dylibs.
#if os(macOS)
let sqlite: Target = .systemLibrary(name: "BookLogSQLite")
let zlib: Target = .systemLibrary(name: "CZlib")
#else
let sqlite: Target = .systemLibrary(name: "BookLogSQLite", pkgConfig: "sqlite3", providers: [.apt(["libsqlite3-dev"]), .brew(["sqlite3"])])
let zlib: Target = .systemLibrary(name: "CZlib", pkgConfig: "zlib", providers: [.apt(["zlib1g-dev"])])
#endif

let package = Package(name: "BookLog", platforms: [.iOS(.v17), .macOS(.v13)], products: [.library(name: "BookLogCore", targets: ["BookLogCore"]), .library(name: "BookLogUI", targets: ["BookLogUI"]), .executable(name: "booklog-demo", targets: ["BookLogDemo"]), .executable(name: "booklog-reeden-check", targets: ["ReedenCheck"])], targets: [sqlite, zlib, .target(name: "BookLogCore", dependencies: ["BookLogSQLite", "CZlib"], resources: [.process("PrivacyInfo.xcprivacy")]), .target(name: "BookLogUI", dependencies: ["BookLogCore"], resources: [.process("PrivacyInfo.xcprivacy")]), .executableTarget(name: "BookLogDemo", dependencies: ["BookLogCore"]), .executableTarget(name: "ReedenCheck", dependencies: ["BookLogCore"]), .testTarget(name: "BookLogUITests", dependencies: ["BookLogUI","BookLogCore"]), .testTarget(name: "BookLogCoreTests", dependencies: ["BookLogCore","BookLogSQLite"])])
