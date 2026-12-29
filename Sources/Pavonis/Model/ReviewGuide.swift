import CryptoKit
import Foundation
import Git

/// What an agent wrote of one version of a changed file.
struct ReviewGuide: Codable, Equatable, Sendable {
    /// A line of the diff, by its number in the file after the change, or before it for a line that is gone.
    struct Line: Codable, Hashable, Sendable {
        let number: Int
        var isRemoved = false
    }

    struct Point: Codable, Equatable, Sendable {
        let line: Line
        let text: String
    }

    /// A part of a calculation: « - Frais 12 € ». The first one has no sign.
    struct Term: Codable, Equatable, Sendable {
        let sign: String
        let label: String
        let value: String
    }

    /// How the whole change compares with the ticket, which other files and the ticket itself can make old.
    struct Balance: Codable, Equatable, Sendable {
        let text: String
        let ticket: Int
        /// `GuideRequest.compared` when it was written.
        let compared: String
    }

    /// The fingerprint of the file that it speaks of.
    let version: String
    /// The one it is written in.
    let language: AppLanguage
    let agent: AgentProgram
    let title: String
    let why: String
    let changes: String
    /// Empty when a calculation would explain nothing.
    let example: [Term]
    let points: [Point]
    /// How many points gave a line that the diff does not have.
    let lostPoints: Int
    let balance: Balance?
}

extension ReviewGuide {
    /// A guide saved before it had a language is in French. A failure would lose every guide of its folder.
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        version = try values.decode(String.self, forKey: .version)
        language = try values.decodeIfPresent(AppLanguage.self, forKey: .language) ?? .french
        agent = try values.decode(AgentProgram.self, forKey: .agent)
        title = try values.decode(String.self, forKey: .title)
        why = try values.decode(String.self, forKey: .why)
        changes = try values.decode(String.self, forKey: .changes)
        example = try values.decode([Term].self, forKey: .example)
        points = try values.decode([Point].self, forKey: .points)
        lostPoints = try values.decode(Int.self, forKey: .lostPoints)
        balance = try values.decodeIfPresent(Balance.self, forKey: .balance)
    }
}

extension ReviewGuide.Line {
    /// As the agent is given it, and gives it back: « L9 », or « A8 » for a line that is gone.
    var written: String { "\(isRemoved ? "A" : "L")\(number)" }

    /// Takes the first line of a range too.
    init?(written: String) {
        guard let match = written.trimmingCharacters(in: .whitespaces).prefixMatch(of: /([LA])([0-9]+)/),
            let number = Int(match.2)
        else { return nil }
        self.init(number: number, isRemoved: match.1 == "A")
    }
}

extension DiffText.Row {
    /// Nil for what is not a line of code.
    var line: ReviewGuide.Line? {
        switch kind {
        case .removed: old.map { ReviewGuide.Line(number: $0, isRemoved: true) }
        case .added, .context: new.map { ReviewGuide.Line(number: $0) }
        case .file, .hunk, .note: nil
        }
    }
}

/// All that an agent is given to write a guide. It gets the text and not the folder, so that a guide can only speak of
/// this version of the code.
struct GuideRequest: Equatable, Sendable {
    struct Ticket: Equatable, Sendable {
        let iid: Int
        let title: String
        let description: String
    }

    let file: ChangedFile
    /// Those of the whole change, with this one.
    let files: [ChangedFile]
    /// The subjects of the commits.
    let commits: [String]
    let ticket: Ticket?
    /// The one of the message, and so of the guide.
    let language: AppLanguage

    init(
        file: ChangedFile, files: [ChangedFile], commits: [String], ticket: Ticket?,
        language: AppLanguage = .current
    ) {
        (self.file, self.files, self.commits, self.ticket, self.language) = (file, files, commits, ticket, language)
    }

    /// The bytes of diff that are given: of the file, which is refused above it, and of all the others together.
    static let fileLimit = 200_000
    static let othersLimit = 200_000

    /// Names what the comparison with the ticket was made of. Nil without a ticket.
    var compared: String? {
        ticket.map { ticket in
            var hash = SHA256()
            for part in ["\(ticket.iid)", ticket.title, ticket.description]
                + files.flatMap({ [$0.path, $0.fingerprint] })
            {
                hash.update(data: Data(part.utf8))
                hash.update(data: Data([0]))
            }
            return hash.finalize().hex
        }
    }

    /// The message to the agent.
    var prompt: String { AppLanguage.$current.withValue(language) { message } }

    private var message: String {
        var parts = [GuideRequestTexts.instructions]
        if let ticket {
            parts.append(GuideRequestTexts.ticket(ticket.iid, ticket.title, ticket.description))
        } else {
            parts.append(GuideRequestTexts.noTicket)
        }
        if !commits.isEmpty {
            parts.append(GuideRequestTexts.commits(commits.map { "- \($0)" }.joined(separator: "\n")))
        }
        parts.append(GuideRequestTexts.fileToExplain(Self.name(file), Self.lines(of: file, named: true)))

        let others = files.filter { $0.path != file.path }
        var left = Self.othersLimit
        var (given, named): ([String], [String]) = ([], [])
        for other in others {
            guard other.patchSize <= left else {
                named.append("- \(Self.name(other))")
                continue
            }
            left -= other.patchSize
            given.append("## \(Self.name(other))\n\n" + Self.lines(of: other, named: false))
        }
        if !given.isEmpty { parts.append(GuideRequestTexts.otherFiles(given.joined(separator: "\n\n"))) }
        if !named.isEmpty { parts.append(GuideRequestTexts.otherFilesTooLong(named.joined(separator: "\n"))) }
        return parts.joined(separator: "\n\n")
    }

    private static func name(_ file: ChangedFile) -> String {
        let status =
            switch file.status {
            case .added: GuideRequestTexts.newFile
            case .deleted: GuideRequestTexts.deletedFile
            default: ""
            }
        return file.shownPath + status
    }

    /// Each line of code after its sign, and after its name in the file to explain: a point must not take a line of
    /// another one.
    private static func lines(of file: ChangedFile, named: Bool) -> String {
        let diff = DiffText([file], coloredLimit: 0)
        let text = diff.string as NSString
        return diff.rows.enumerated().map { index, row in
            let start = diff.starts[index]
            let line = text.substring(with: NSRange(location: start, length: diff.starts[index + 1] - start - 1))
            let sign = row.kind == .added ? "+" : row.kind == .removed ? "-" : " "
            return row.line.map { (named ? "\($0.written) " : "") + "\(sign) \(line)" } ?? line
        }
        .joined(separator: "\n")
    }
}

/// What the agent answers, as `schema` asks for it.
struct GuideAnswer: Decodable, Equatable, Sendable {
    struct Point: Decodable, Equatable, Sendable {
        let line: String
        let text: String
    }

    let title: String
    let why: String
    let changes: String
    let example: [ReviewGuide.Term]?
    let points: [Point]
    let ticket: String?

    /// Both agents ask for every property, and for no other.
    static let schema = """
        {"type":"object","additionalProperties":false,\
        "required":["title","why","changes","example","points","ticket"],"properties":{\
        "title":{"type":"string"},"why":{"type":"string"},"changes":{"type":"string"},\
        "example":{"type":["array","null"],"items":{"type":"object","additionalProperties":false,\
        "required":["sign","label","value"],"properties":{\
        "sign":{"type":"string"},"label":{"type":"string"},"value":{"type":"string"}}}},\
        "points":{"type":"array","items":{"type":"object","additionalProperties":false,\
        "required":["line","text"],"properties":{"line":{"type":"string"},"text":{"type":"string"}}}},\
        "ticket":{"type":["string","null"]}}}
        """
}

extension ReviewGuide {
    /// Nil when the answer does not say what a guide must. A point keeps its place only on a line of the diff.
    init?(_ answer: GuideAnswer, to request: GuideRequest, by agent: AgentProgram) {
        func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
        let (title, why, changes) = (trimmed(answer.title), trimmed(answer.why), trimmed(answer.changes))
        guard !title.isEmpty, !why.isEmpty, !changes.isEmpty else { return nil }
        let lines = Set(DiffText([request.file], coloredLimit: 0).rows.compactMap(\.line))
        let points = answer.points.compactMap { point in
            Line(written: point.line).flatMap { line in
                lines.contains(line) ? Point(line: line, text: trimmed(point.text)) : nil
            }
        }
        let example = answer.example ?? []
        var balance: Balance?
        if let ticket = request.ticket, let compared = request.compared, let text = answer.ticket.map(trimmed),
            !text.isEmpty
        {
            balance = Balance(text: text, ticket: ticket.iid, compared: compared)
        }
        self.init(
            version: request.file.fingerprint, language: request.language, agent: agent, title: title, why: why,
            changes: changes, example: (2...5).contains(example.count) ? example : [], points: points,
            lostPoints: answer.points.count - points.count, balance: balance)
    }
}
