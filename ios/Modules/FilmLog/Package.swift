// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "FilmLog", platforms: [.iOS(.v17), .macOS(.v13)], products: [.library(name: "FilmLogCore", targets: ["FilmLogCore"])], targets: [.systemLibrary(name: "CSQLite", pkgConfig: "sqlite3"), .target(name: "FilmLogCore", dependencies: ["CSQLite"]), .testTarget(name: "FilmLogCoreTests", dependencies: ["FilmLogCore"])])
