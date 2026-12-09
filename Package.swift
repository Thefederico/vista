// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Vista",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "VistaCore", targets: ["VistaCore"]),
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
        .executableTarget(
            name: "VistaApp",
            dependencies: ["VistaCore"],
            path: "Sources/VistaApp"
        ),
        .executableTarget(
            name: "VistaTests",
            dependencies: ["VistaCore"],
            path: "Tests/VistaCoreTests"
        )
    ]
)
