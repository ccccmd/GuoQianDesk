// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GuoQianDesk",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "GuoQianDesk", targets: ["GuoQianDesk"]),
        .executable(name: "GuoQianDeskTestRunner", targets: ["GuoQianDeskTestRunner"]),
        .library(name: "GuoQianDeskCore", targets: ["GuoQianDeskCore"])
    ],
    targets: [
        .target(
            name: "GuoQianDeskCore",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .executableTarget(
            name: "GuoQianDesk",
            dependencies: ["GuoQianDeskCore"],
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .executableTarget(
            name: "GuoQianDeskTestRunner",
            dependencies: ["GuoQianDeskCore"],
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
