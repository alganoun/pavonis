import FakeGitLab
import Foundation
import GitLab
import Testing

@testable import Pavonis

@MainActor
@Suite struct GoalPageTests {
    private func groups(tickets: Int?) async throws -> [TicketList.Group] {
        var groups: [TicketList.Group] = []
        try await FakeGitLab.with(tickets: tickets) { server in
            let reader = try GitLabReader(project: server.project, token: server.token, session: server.session)
            let list = TicketList(try await reader.tickets(now: FakeGitLab.now), rules: FakeGitLab.rules)
            groups = try #require(list.goals.first).groups
        }
        return groups
    }

    @Test func theBarHasAPartForEachTicket() async throws {
        let parts = ProgressBar.parts(of: try await groups(tickets: nil), in: 802)
        #expect(parts.map(\.group) == [.inProgress, .inProgress, .inProgress, .backlog, .done, .done])
        #expect(parts.allSatisfy { abs($0.width - 131.17) < 0.01 })
    }

    @Test(arguments: [100, 802] as [CGFloat])
    func theBarOfManyTicketsHasAPartForEachStatusAndFillsItsWidth(_ width: CGFloat) async throws {
        let parts = ProgressBar.parts(of: try await groups(tickets: 1000), in: width)
        #expect(parts.map(\.group) == [.inProgress, .backlog, .done])
        #expect(abs(parts.reduce(0) { $0 + $1.width } + 2 * Theme.Goal.barGap - width) < 0.01)
        #expect(parts.allSatisfy { $0.width >= Theme.Goal.bar } && parts[0].width > parts[2].width)
    }

    @Test func aDayIsWrittenWithItsYearOnlyWhenItIsAnother() {
        #expect("2026-12-18".writtenDay(.wide, seenAt: FakeGitLab.now) == "18 décembre")
        #expect("2027-01-29".writtenDay(.abbreviated, seenAt: FakeGitLab.now) == "29 janv. 2027")
        #expect("soon".writtenDay(.wide) == "soon")
    }
}
