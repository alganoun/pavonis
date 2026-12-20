// swift-tools-version: 6.2
import PackageDescription

/// A warning stops the pipeline, but not work in progress on a Mac.
let checked: [SwiftSetting] = Context.environment["CI"] == nil ? [] : [.treatAllWarnings(as: .error)]

let package = Package(
    name: "Pavonis",
    platforms: [.macOS(.v15)],
    dependencies: [
        // Both terminal engines are pinned: lot 1 compares them, then one goes away.
        .package(url: "https://github.com/migueldeicaza/SwiftTerm.git", exact: "1.99.6"),
        .package(url: "https://github.com/Lakr233/libghostty-spm.git", exact: "2.2.2026121401"),
    ],
    targets: [
        // Speaks to Herdr Core. No UI, no terminal engine.
        .target(name: "HerdrCore", swiftSettings: checked),
        .executableTarget(
            name: "Pavonis",
            dependencies: [
                "HerdrCore",
                .product(name: "SwiftTerm", package: "SwiftTerm"),
                .product(name: "GhosttyTerminal", package: "libghostty-spm"),
            ],
            swiftSettings: checked
        ),
        .executableTarget(name: "pavonis-probe", dependencies: ["HerdrCore"], swiftSettings: checked),

        // Unit tests: no Herdr Core needed.
        .testTarget(name: "HerdrCoreTests", dependencies: ["HerdrCore"], swiftSettings: checked),
        .testTarget(
            name: "PavonisTests",
            dependencies: ["HerdrCore", "Pavonis", .product(name: "SwiftTerm", package: "SwiftTerm")],
            swiftSettings: checked
        ),
        // Every test starts a Herdr Core of its own.
        .testTarget(
            name: "IntegrationTests",
            dependencies: ["HerdrCore", "Pavonis", .product(name: "SwiftTerm", package: "SwiftTerm")],
            swiftSettings: checked
        ),
    ]
)
