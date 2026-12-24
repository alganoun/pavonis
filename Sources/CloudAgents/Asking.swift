import GitLab

/// The results in the order of the items. Only a few at once: there can be hundreds of agents.
func fewAtOnce<Item: Sendable, Value: Sendable>(
    _ items: [Item], _ work: @escaping @Sendable (Item) async throws -> Value
) async throws -> [Value] {
    try await withThrowingTaskGroup(of: (Int, Value).self) { group in
        var values: [(Int, Value)] = []
        for (index, item) in items.enumerated() {
            if index >= 6, let value = try await group.next() { values.append(value) }
            group.addTask { try await (index, work(item)) }
        }
        for try await value in group { values.append(value) }
        return values.sorted { $0.0 < $1.0 }.map(\.1)
    }
}

extension CloudAgentError {
    /// What it means that a server could not be read or changed.
    init(reading error: any Error) {
        if let known = error as? CloudAgentError {
            self = known
            return
        }
        guard let problem = error as? GitLabProblem else {
            self =
                error is CancellationError ? .unreachable("cancelled") : .badAnswer(error.localizedDescription)
            return
        }
        self =
            switch problem {
            case .noToken, .tokenRefused, .notAllowed: .notAllowed
            case .projectNotFound: .notFound
            case .noNetwork: .unreachable("no network")
            case .unreachable: .unreachable("the server does not answer")
            case .notTrusted: .unreachable("the certificate of the server is not trusted")
            case .tooManyRequests(let until): .tooManyRequests(until: until)
            case .serverFailed(let status): .badAnswer("HTTP \(status)")
            case .moved: .badAnswer("the server sends to another address")
            case .notUnderstood: .badAnswer("not what this server should answer")
            case .keychain(let status): .badAnswer("Keychain error \(status)")
            }
    }
}
