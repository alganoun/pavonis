// swift-tools-version: 6.2
import PackageDescription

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
        .target(name: "HerdrCore"),
        .executableTarget(
            name: "Pavonis",
            dependencies: [
                "HerdrCore",
                .product(name: "SwiftTerm", package: "SwiftTerm"),
                .product(name: "GhosttyTerminal", package: "libghostty-spm"),
            ]
        ),
        .executableTarget(name: "pavonis-probe", dependencies: ["HerdrCore"]),
        .testTarget(name: "HerdrCoreTests", dependencies: ["HerdrCore"]),
    ]
)
