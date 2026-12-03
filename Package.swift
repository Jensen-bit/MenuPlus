// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MenuPlus",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "MenuPlus",
            path: "Sources/MenuPlus",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement"),
            ]
        )
    ]
)
