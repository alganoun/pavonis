import SwiftUI

/// The language of every text that the app shows. It is chosen when the app opens and stays the same until it quits.
enum AppLanguage: String, Codable {
    case french = "fr", english = "en"

    /// French, whatever the language of the Mac, until every text has its English. `--language en` is for developers.
    /// Task local, so that a test can read both languages while others run.
    @TaskLocal static var current = AppLanguage(arguments: CommandLine.arguments)

    init(arguments: [String]) {
        let value = arguments.firstIndex(of: "--language").map { arguments[($0 + 1)...].first ?? "" }
        self = value.flatMap(AppLanguage.init) ?? .french
    }

    /// For dates, times, sizes and lists. Never the one of the Mac, whose language can be another one.
    var locale: Locale { Locale(identifier: self == .french ? "fr_FR" : "en_US") }

    /// Zero is singular in French, and plural in English.
    fileprivate func usesSingular(for count: Int) -> Bool { count == 1 || self == .french && count == 0 }
}

/// A text in the language of the app. Each screen has its texts, with their names, in a file of `UI/Texts`.
/// `scripts/texts.py` checks that both languages have the same values.
/// The English words for the terms of Pavonis are in `docs/words.md`.
func translated(french: @autoclosure () -> String, english: @autoclosure () -> String) -> String {
    AppLanguage.current == .french ? french() : english()
}

/// The same for a text that holds views, such as a label in the font of the code.
func translated(
    french: @autoclosure () -> LocalizedStringKey, english: @autoclosure () -> LocalizedStringKey
) -> LocalizedStringKey {
    AppLanguage.current == .french ? french() : english()
}

/// A text that changes with a count.
func translatedPlural(
    count: Int, french: (singular: String, plural: String), english: (singular: String, plural: String)
) -> String {
    let language = AppLanguage.current
    let forms = language == .french ? french : english
    return language.usesSingular(for: count) ? forms.singular : forms.plural
}

extension [String] {
    /// "a, b et c", or "a, b, and c".
    func joinedAsList(_ type: ListFormatStyle<StringStyle, [String]>.ListType) -> String {
        formatted(.list(type: type).locale(AppLanguage.current.locale))
    }
}
