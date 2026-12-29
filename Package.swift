// swift-tools-version: 6.2
import PackageDescription

/// A warning stops the pipeline, but not work in progress on a Mac.
let checked: [SwiftSetting] = Context.environment["CI"] == nil ? [] : [.treatAllWarnings(as: .error)]

let package = Package(
    name: "Pavonis",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(url: "https://github.com/migueldeicaza/SwiftTerm.git", exact: "1.99.6"),
        // Finds, checks and installs the updates of the app. A framework that is already built, checked by its checksum.
        .package(url: "https://github.com/sparkle-project/Sparkle.git", exact: "2.11.1"),
    ],
    targets: [
        // Runs another program and keeps what it says.
        .target(name: "Programs", swiftSettings: checked),
        // Speaks to Herdr Core. No UI, no terminal engine.
        .target(name: "HerdrCore", dependencies: ["Programs"], swiftSettings: checked),
        // Follows the branch of a folder, and makes and removes worktrees. No UI.
        .target(name: "Git", dependencies: ["Programs"], swiftSettings: checked),
        // Reads folders and text files, follows their changes and colors code. No UI.
        .target(name: "Files", swiftSettings: checked),
        // Reads the tickets of a GitLab project, keeps them on this Mac and changes them when asked. No UI.
        .target(name: "GitLab", swiftSettings: checked),
        // Talks to cloud agents, through labels on a forge or the API of a vendor. No UI.
        .target(name: "CloudAgents", dependencies: ["GitLab"], swiftSettings: checked),
        // Follows the conversation of an agent, through what its program gives. No UI.
        .target(
            name: "AgentConversation",
            // They are given to Codex and OpenCode, and are in the binary so that a build of `swift run` has them too.
            resources: [.embedInCode("Codex/codex"), .embedInCode("OpenCode/tui.js")], swiftSettings: checked),
        .executableTarget(
            name: "Pavonis",
            dependencies: [
                "AgentConversation",
                "CloudAgents",
                "Files",
                "Git",
                "GitLab",
                "HerdrCore",
                .product(name: "Sparkle", package: "Sparkle"),
                .product(name: "SwiftTerm", package: "SwiftTerm"),
            ],
            // Files, and not in the binary: the fonts took 110 s to compile there, and scripts/release.sh takes the logos out.
            // `ResourceFolder` finds them.
            resources: [.copy("Fonts"), .copy("Logos")],
            swiftSettings: checked
        ),
        .executableTarget(
            name: "pavonis-probe", dependencies: ["CloudAgents", "GitLab", "HerdrCore"], swiftSettings: checked),

        // Unit tests: no Herdr Core needed.
        .testTarget(name: "HerdrCoreTests", dependencies: ["HerdrCore"], swiftSettings: checked),
        .testTarget(name: "AgentConversationTests", dependencies: ["AgentConversation"], swiftSettings: checked),
        .testTarget(name: "FilesTests", dependencies: ["Files"], swiftSettings: checked),
        .testTarget(name: "GitTests", dependencies: ["Git", "Programs"], swiftSettings: checked),
        // The HTTP server of the tests, in the process.
        .target(name: "FakeServer", path: "Tests/FakeServer", swiftSettings: checked),
        // A made-up project and the server that gives it, for every test that needs a GitLab.
        .target(
            name: "FakeGitLab", dependencies: ["FakeServer", "GitLab"], path: "Tests/FakeGitLab",
            resources: [.copy("Project")],
            swiftSettings: checked),
        .testTarget(name: "GitLabTests", dependencies: ["FakeGitLab", "GitLab"], swiftSettings: checked),
        .testTarget(
            name: "CloudAgentsTests", dependencies: ["CloudAgents", "FakeGitLab", "FakeServer", "GitLab"],
            swiftSettings: checked),
        .testTarget(
            name: "PavonisTests",
            dependencies: [
                "AgentConversation", "CloudAgents", "FakeGitLab", "FakeServer", "Files", "Git", "GitLab", "HerdrCore",
                "Pavonis",
                .product(name: "SwiftTerm", package: "SwiftTerm"),
            ],
            swiftSettings: checked
        ),
        // Every test starts a Herdr Core of its own.
        .testTarget(
            name: "IntegrationTests",
            dependencies: [
                "AgentConversation", "CloudAgents", "FakeGitLab", "Files", "Git", "GitLab", "HerdrCore", "Pavonis",
                "Programs",
                .product(name: "SwiftTerm", package: "SwiftTerm"),
            ],
            swiftSettings: checked
        ),
    ]
)
