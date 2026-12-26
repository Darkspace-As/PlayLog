// swift-tools-version: 5.9
import PackageDescription

// Optional Linux interoperability run using a local apple/swift-crypto checkout.
// No network fetch and no change to the iOS app dependencies.
let crypto = Context.environment["PLAYLOG_SWIFT_CRYPTO"]
let lockInputs: [Target.Dependency] = crypto == nil ? [] : [
    "TestKDF", .product(name: "Crypto", package: "swift-crypto")
]

let package = Package(
    name: "ModuleCheck", platforms: [.macOS(.v13), .iOS(.v17)],
    dependencies: [
        .package(path: "../../../ios/Modules/BookLog"),
        .package(path: "../../../ios/Modules/FilmLog")
    ] + (crypto.map { [.package(name: "swift-crypto", path: $0)] } ?? []),
    targets: [
        .executableTarget(name: "ModuleCheck", dependencies: [
            .product(name: "BookLogUI", package: "BookLog"),
            .product(name: "FilmLogUI", package: "FilmLog"),
            .product(name: "BookLogCore", package: "BookLog"),
            .product(name: "FilmLogCore", package: "FilmLog")
        ] + lockInputs, swiftSettings: crypto == nil ? [] : [.define("CHECK_BACKUP_LOCK")])
    ] + (crypto == nil ? [] : [.systemLibrary(name: "TestKDF")])
)
