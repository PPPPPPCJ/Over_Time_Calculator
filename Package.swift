// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "OvertimeBar",
    platforms: [
        .macOS(.v14),
        .iOS(.v17)
    ],
    products: [
        .library(name: "OvertimeCore", targets: ["OvertimeCore"]),
        .executable(name: "OvertimeBar", targets: ["OvertimeBar"]),
        .executable(name: "OvertimeCoreTestsRunner", targets: ["OvertimeCoreTestsRunner"])
    ],
    targets: [
        .target(
            name: "OvertimeCore",
            path: "Sources/OvertimeCore"
        ),
        .executableTarget(
            name: "OvertimeBar",
            dependencies: ["OvertimeCore"],
            path: "Sources/OvertimeBar"
        ),
        .executableTarget(
            name: "OvertimeCoreTestsRunner",
            dependencies: ["OvertimeCore"],
            path: "Tests/OvertimeCoreTestsRunner"
        )
    ]
)
