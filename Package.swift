// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MacMonitor",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "MacMonitor",
            path: "Sources/MacMonitor",
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("IOBluetooth")
            ]
        )
    ]
)
