import Foundation
import HerdrCore
import Testing

@testable import Pavonis

/// The spaces of Pavonis, kept in its own core: nothing of Herdr is read.
extension AppModelTests {
    private func names(_ model: AppModel) -> [String] { model.spaces.map(\.name) }
    private func sessions(of model: AppModel, in name: String?) -> [String]? {
        model.sections.first { $0.space?.name == name }?.sessions
    }
    private func id(of name: String, in model: AppModel) throws -> String {
        try #require(model.spaces.first { $0.name == name }).id
    }

    @Test func spacesAreCreatedChangedMovedAndDeletedInPavonisAndKept() async throws {
        try await TestCore.with { core in
            let program = try await core.run("sleep 60", kept: true)
            try await withModel(of: core) { model in
                try await eventually("online") { isOnline(model) }
                for name in ["One", "Two", "Three"] {
                    let space = Space(name: name, folder: "/tmp")
                    try await model.editSpaces { $0.add(space) }
                }
                let (one, two, three) = (
                    try id(of: "One", in: model), try id(of: "Two", in: model), try id(of: "Three", in: model)
                )
                try await core.place(program, in: three)
                try await model.editSpaces { $0.rename(one, to: "First") }
                try await model.editSpaces { $0.setFolder(of: two, to: "/usr") }
                try await model.editSpaces { $0.move(three, before: two) }
                try await model.editSpaces { $0.remove(two) }
                #expect(model.sections.map(\.space?.name) == ["First", "Three"])
                try await eventually("the session of the moved space") { sessions(of: model, in: "Three") == [program] }
            }
            @MainActor func check(_ model: AppModel) async throws {
                try await eventually("the spaces") { names(model) == ["First", "Three"] }
                #expect(model.spaces.map(\.folder) == ["/tmp", "/tmp"])
                #expect(model.sections.map(\.space?.name) == ["First", "Three"])
                try await eventually("its session") { sessions(of: model, in: "Three") == [program] }
            }
            try await withModel(of: core) { try await check($0) }
            try await core.stop()
            try await core.start()
            try await withModel(of: core) { try await check($0) }
        }
    }

    @Test func changesOfTheFolderAndTheNameAreKeptApart() async throws {
        try await TestCore.with { core in
            try await withModel(of: core) { first in
                try await withModel(of: core) { second in
                    try await eventually("online") { isOnline(first) && isOnline(second) }
                    let space = Space(name: "Work", folder: "/tmp")
                    try await first.editSpaces { $0.add(space) }
                    try await eventually("the other window") { second.spaces == [space] }
                    try await first.editSpaces { $0.rename(space.id, to: "Play") }
                    try await second.editSpaces { $0.setFolder(of: space.id, to: "/usr") }
                    try await eventually("both changes") {
                        first.spaces == [Space(id: space.id, name: "Play", folder: "/usr")]
                            && first.spaces == second.spaces
                    }
                }
            }
        }
    }

    @Test func twoWindowsEditingAtOnceLoseNothing() async throws {
        try await TestCore.with { core in
            try await withModel(of: core) { first in
                try await withModel(of: core) { second in
                    try await eventually("online") { isOnline(first) && isOnline(second) }
                    var edits: [Task<Void, any Error>] = []
                    for (window, model) in [first, second, first, second].enumerated() {
                        for n in 0..<10 {
                            let space = Space(name: "\(window)-\(n)", folder: "/tmp")
                            edits.append(Task { try await model.editSpaces { $0.add(space) } })
                        }
                    }
                    for edit in edits { try await edit.value }
                    try await eventually("the same 40 spaces in both") {
                        first.spaces.count == 40 && first.spaces == second.spaces
                    }
                    #expect(Set(first.spaces.map(\.name)).count == 40)
                }
            }
        }
    }

    @Test func deletingASpaceKeepsItsProgramAndMovesItOutside() async throws {
        try await TestCore.with { core in
            let program = try await core.run("sleep 60")
            let pid = try #require(try await core.pid(of: program))
            try await withModel(of: core) { model in
                try await eventually("online") { isOnline(model) }
                let space = Space(name: "Work", folder: "/tmp")
                try await model.editSpaces { $0.add(space) }
                try await core.place(program, in: space.id)
                try await eventually("the program in its space") { sessions(of: model, in: "Work") == [program] }

                try await model.editSpaces { $0.remove(space.id) }
                try await eventually("outside") {
                    model.sections.map(\.space) == [nil] && model.sections[0].sessions == [program]
                }
                #expect(model.items[program]?.isLive == true)
            }
            #expect(try await core.pid(of: program) == pid)
        }
    }

    @Test func aLabelMovesASessionBetweenSections() async throws {
        try await TestCore.with { core in
            let program = try await core.run("sleep 60")
            try await withModel(of: core) { model in
                try await eventually("online") { isOnline(model) }
                let (a, b) = (Space(name: "A", folder: "/tmp"), Space(name: "B", folder: "/tmp"))
                try await model.editSpaces {
                    $0.add(a); $0.add(b)
                }
                try await eventually("outside") { sessions(of: model, in: nil) == [program] }
                try await core.place(program, in: a.id)
                try await eventually("in A") {
                    sessions(of: model, in: "A") == [program] && sessions(of: model, in: nil) == nil
                }
                try await core.place(program, in: b.id)
                try await eventually("in B") {
                    sessions(of: model, in: "B") == [program] && sessions(of: model, in: "A") == []
                }
                try await core.place(program, in: nil)
                try await eventually("outside again") { sessions(of: model, in: nil) == [program] }
            }
        }
    }

    @Test func theLayoutOfHerdrIsIgnoredAndLeftAlone() async throws {
        struct Layout: Encodable {
            struct Space: Encodable { var id = "sp1", name = "Herdr space", tabs = [String]() }
            var spaces = [Space()]
        }
        try await TestCore.with { core in
            try await core.writeDocument("herdr-app", Layout())
            let before = try await core.documentVersion("herdr-app")
            try await withModel(of: core) { model in
                try await eventually("online") { isOnline(model) }
                try await model.editSpaces { $0.add(Space(name: "Mine", folder: "/tmp")) }
                #expect(names(model) == ["Mine"])
            }
            #expect(try await core.documentVersion("herdr-app") == before)
        }
    }

    @Test func editingWithoutACoreSaysSo() async throws {
        let model = AppModel(endpoint: .named("pavonis-missing"), metal: false)
        await #expect(throws: CoreError.disconnected) { try await model.editSpaces { $0.remove("x") } }
    }
}
