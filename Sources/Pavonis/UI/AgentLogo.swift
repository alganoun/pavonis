import AgentConversation
import AppKit
import HerdrCore
import SwiftUI

/// The agent programs that Pavonis knows by name and logo.
enum AgentProgram: String, CaseIterable, Codable {
    case claudeCode, codex, openCode, copilot

    /// How a program takes its first message, so that it starts working on it.
    private enum Takes {
        case afterDashes
        case option(String)
    }

    private struct Facts {
        let name: String
        /// What starts it, in a folder of the PATH.
        let command: String
        /// What the program calls itself in its status, and the name it runs under.
        let names: Set<String>
        let takes: Takes
        let ink: Color
    }

    private static let table: [AgentProgram: Facts] = [
        .claudeCode: Facts(
            name: "Claude Code", command: "claude", names: ["claude-code", "claude"], takes: .afterDashes,
            ink: Theme.claudeInk),
        .codex: Facts(
            name: "Codex", command: "codex", names: ["codex"], takes: .afterDashes, ink: Theme.codexInk),
        .openCode: Facts(
            name: "OpenCode", command: "opencode", names: ["opencode"], takes: .option("--prompt"),
            ink: Theme.openCodeInk),
        .copilot: Facts(
            name: "Copilot", command: "copilot", names: ["copilot"], takes: .option("--interactive"),
            ink: Theme.copilotInk),
    ]

    /// What the program says it is, then the program that runs, then the one that was started.
    init?(_ record: TerminalRecord) {
        let names = [
            record.status?.app, record.foreground?.name, record.argv.first.map { ($0 as NSString).lastPathComponent },
        ]
        for case let name? in names {
            if let found = Self.allCases.first(where: { Self.table[$0]?.names.contains(name) == true }) {
                self = found
                return
            }
        }
        return nil
    }

    init(_ program: ConversationProgram) {
        switch program {
        case .claudeCode: self = .claudeCode
        case .codex: self = .codex
        case .openCode: self = .openCode
        }
    }

    /// The arguments that give a program its first message. One that we do not know gets it as its last argument.
    static func arguments(giving message: String, to program: String) -> [String] {
        switch table.values.first(where: { $0.names.contains(program) })?.takes {
        case .afterDashes: ["--", message]
        case .option(let option): ["\(option)=\(message)"]
        case nil: [message]
        }
    }

    var name: String { Self.table[self]?.name ?? "" }
    var command: String { Self.table[self]?.command ?? "" }

    /// The programs that a PATH leads to.
    static func installed(in path: String) -> [AgentProgram] {
        allCases.filter { $0.path(in: path) != nil }
    }

    /// The file of the program, in the first folder of a PATH that has it.
    func path(in path: String) -> String? {
        path.split(separator: ":").map { "\($0)/\(command)" }
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    var ink: Color { Self.table[self]?.ink ?? Theme.muted }

    /// A template image, made once: the ink is chosen where it is drawn. Nil when its file is not there: an app made to be
    /// shared comes without the logos that their owners have not allowed.
    @MainActor var logo: NSImage? { Self.logos[self] }

    @MainActor private static let logos = logos(in: ResourceFolder.named("Logos"))

    /// Each file has the name of the command.
    static func logos(in folder: URL?) -> [AgentProgram: NSImage] {
        guard let folder else { return [:] }
        return Dictionary(
            uniqueKeysWithValues: allCases.compactMap { program in
                guard let image = NSImage(contentsOf: folder.appending(path: "\(program.command).svg")) else {
                    return nil
                }
                image.isTemplate = true
                return (program, image)
            })
    }
}

/// The logo of an agent in its tile.
struct AgentLogo: View {
    let program: AgentProgram?
    let isSelected: Bool

    var body: some View {
        let ink = program?.ink ?? Theme.muted
        RoundedRectangle(cornerRadius: Theme.Row.tileRadius)
            .fill(ink.opacity(0.1))
            .frame(width: Theme.Row.tile, height: Theme.Row.tile)
            .overlay {
                AgentGlyph(program: program, size: Theme.Row.glyph).foregroundStyle(isSelected ? Theme.text : ink)
            }
            .accessibilityHidden(true)
    }
}

/// The logo of an agent, in the ink around it. A small robot for a program that we do not know or whose logo is not there.
struct AgentGlyph: View {
    let program: AgentProgram?
    let size: CGFloat

    var body: some View {
        if let logo = program?.logo {
            Image(nsImage: logo)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
        } else {
            BotIcon(size: size)
        }
    }
}

/// A small robot, in the ink around it.
struct BotIcon: View {
    let size: CGFloat

    var body: some View {
        BotShape()
            .stroke(style: StrokeStyle(lineWidth: 1.55 * size / 16, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
    }
}

/// The first icon of the navigation icons of board 02, on the same 16 x 16 grid as `StatusShape`.
private struct BotShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addRoundedRect(in: CGRect(x: 2, y: 4.5, width: 12, height: 10), cornerSize: CGSize(width: 3, height: 3))
        for (from, to) in [
            ((8.0, 2.0), (8.0, 4.5)), ((6.0, 8.5), (6.01, 8.5)), ((10.0, 8.5), (10.01, 8.5)),
            ((6.0, 11.5), (10.0, 11.5)),
        ] {
            path.move(to: CGPoint(x: from.0, y: from.1))
            path.addLine(to: CGPoint(x: to.0, y: to.1))
        }
        return path.applying(CGAffineTransform(scaleX: rect.width / 16, y: rect.height / 16))
    }
}
