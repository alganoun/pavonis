import Foundation
import GitLab
import Testing

@testable import Pavonis

@Suite struct AppLanguageTests {
    private func inEnglish<Value>(_ read: () -> Value) -> Value {
        AppLanguage.$current.withValue(.english, operation: read)
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, at hour: Int = 0, _ minute: Int = 0) throws -> Date {
        try #require(
            Calendar.current.date(
                from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)))
    }

    /// macOS puts a narrow space before "PM".
    private func plain(_ text: String) -> String { text.replacing("\u{202f}", with: " ") }

    @Test(arguments: [[], ["--language"], ["--language", "de"], ["--image", "en"], ["--language", "fr"]])
    func isFrenchUnlessAskedOtherwise(_ options: [String]) {
        #expect(AppLanguage(arguments: ["Pavonis"] + options) == .french)
        #expect(AppLanguage.current == .french)
    }

    @Test func theOptionOfDevelopersGivesEnglish() {
        #expect(AppLanguage(arguments: ["Pavonis", "--language", "en"]) == .english)
    }

    @Test func aTextFollowsTheLanguage() {
        #expect(SpaceDraft.first.name == "Personnel")
        #expect(inEnglish { SpaceDraft.first.name } == "Personal")
        #expect(SpaceDraft.Problem.notAFolder.localizedDescription == "Ce dossier n’existe pas.")
        #expect(inEnglish { SpaceDraft.Problem.notAFolder.localizedDescription } == "This folder does not exist.")
    }

    @Test(arguments: [(0, "0 lu", "0 notes"), (1, "1 lu", "1 note"), (2, "2 lus", "2 notes")])
    func aCountHasThePluralOfItsLanguage(_ count: Int, _ french: String, _ english: String) {
        func words() -> String {
            translatedPlural(
                count: count,
                french: (singular: "\(count) lu", plural: "\(count) lus"),
                english: (singular: "\(count) note", plural: "\(count) notes"))
        }
        #expect(words() == french)
        #expect(inEnglish(words) == english)
    }

    /// The list of the groups is made once, and must not keep the language of its first reader.
    @Test func theGroupsOfTheActivityFollowTheLanguage() {
        let titles = { Activity.Kind.all.map(\.title) }
        #expect(titles() == ["Erreurs", "En cours", "Terminés", "Inactifs", "Sans statut", "Sessions terminées"])
        #expect(inEnglish(titles) == ["Errors", "Working", "Done", "Idle", "No status", "Ended sessions"])
        #expect(titles().first == "Erreurs")
    }

    @Test func theMeaningsOfTheLabelsFollowTheLanguage() {
        let titles = { LabelMeaning.groups.map(\.title) }
        #expect(titles() == ["Statut", "Priorité", "Type", "Autre"])
        #expect(inEnglish(titles) == ["Status", "Priority", "Type", "Other"])
    }

    @Test func aDurationIsWrittenAsInItsLanguage() {
        let ago = { (minutes: Double) in
            Elapsed(since: Date(timeIntervalSince1970: 0), at: Date(timeIntervalSince1970: minutes * 60)).ago
        }
        #expect([0, 5, 120, 2880].map(ago) == ["à l’instant", "il y a 5 min", "il y a 2 h", "il y a 2 j"])
        #expect(inEnglish { [0, 5, 120, 2880].map(ago) } == ["just now", "5 min ago", "2 h ago", "2 d ago"])
    }

    @Test func aLongListOfResultsHasTheNumbersOfItsLanguage() {
        #expect(SearchTexts.shown(8, of: 12_345) == "8 sur 12\u{202f}345")
        #expect(inEnglish { SearchTexts.shown(8, of: 12_345) } == "8 of 12,345")
        #expect(SearchTexts.shown(8, of: 8) == "8")
    }

    @Test func aListHasTheWordsOfItsLanguage() {
        let names = ["Ada", "Jules", "Zoé"]
        #expect(names.joinedAsList(.and) == "Ada, Jules et Zoé")
        #expect(names.joinedAsList(.or) == "Ada, Jules ou Zoé")
        #expect(inEnglish { names.joinedAsList(.and) } == "Ada, Jules, and Zoé")
        #expect(inEnglish { names.joinedAsList(.or) } == "Ada, Jules, or Zoé")
    }

    @Test func aSizeHasTheUnitsOfItsLanguage() {
        #expect(1_500_000.formattedFileSize == "1,5\u{202f}Mo")
        #expect(inEnglish { 1_500_000.formattedFileSize } == "1.5 MB")
    }

    @Test func aTimeIsWrittenAsInItsLanguage() throws {
        let (morning, afternoon) = (try date(2025, 12, 4, at: 0, 5), try date(2025, 12, 4, at: 14, 32))
        #expect(morning.clockTime == "0 h 05" && afternoon.clockTime == "14 h 32")
        #expect(afternoon.dayAndTime == "4 déc. à 14 h 32")
        #expect(afternoon.longDayAndTime == "4 décembre 2025 à 14 h 32")
        inEnglish {
            #expect(plain(morning.clockTime) == "12:05 AM" && plain(afternoon.clockTime) == "2:32 PM")
            #expect(plain(afternoon.dayAndTime) == "Dec 4 at 2:32 PM")
            #expect(plain(afternoon.longDayAndTime) == "December 4, 2025 at 2:32 PM")
        }
    }

    @Test func aDayIsWrittenAsInItsLanguage() throws {
        let (now, lastYear) = (try date(2026, 12, 21), try date(2025, 12, 4))
        inEnglish {
            #expect("2026-12-18".writtenDay(.wide, seenAt: now) == "December 18")
            #expect("2027-01-29".writtenDay(.abbreviated, seenAt: now) == "Jan 29, 2027")
            #expect(now.ticketDay(seenAt: now) == "Dec 21")
            #expect(lastYear.ticketDay(seenAt: now) == "Dec 2025")
        }
    }
}
