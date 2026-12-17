// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "OneUI",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "OneUI",
            path: "Sources/OneUI",
            linkerSettings: [.linkedLibrary("sqlite3")]
        )
    ]
)
