// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Vista",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "VistaCore", targets: ["VistaCore"]),
        .library(name: "VistaUpdater", targets: ["VistaUpdater"]),
        .executable(name: "VistaApp", targets: ["VistaApp"])
    ],
    targets: [
        .target(
            name: "VistaCore",
            path: "Sources/VistaCore",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .target(
            name: "VistaUpdater",
            path: "Sources/VistaUpdater"
        ),
        .executableTarget(
            name: "VistaApp",
            dependencies: ["VistaCore", "VistaUpdater"],
            path: "Sources/VistaApp"
        ),
        .executableTarget(
            name: "VistaTests",
            dependencies: ["VistaCore", "VistaUpdater"],
            path: "Tests/VistaCoreTests"
        )
    ]
)
