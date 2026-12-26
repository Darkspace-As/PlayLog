// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "FilmLog", platforms: [.iOS(.v17), .macOS(.v13)], products: [.library(name: "FilmLogCore", targets: ["FilmLogCore"]), .library(name: "FilmLogUI", targets: ["FilmLogUI"])], targets: [.systemLibrary(name: "CSQLite", pkgConfig: "sqlite3"), .target(name: "FilmLogCore", dependencies: ["CSQLite"]), .target(name: "FilmLogUI", dependencies: ["FilmLogCore"]), .testTarget(name: "FilmLogCoreTests", dependencies: ["FilmLogCore", "FilmLogUI"])])
