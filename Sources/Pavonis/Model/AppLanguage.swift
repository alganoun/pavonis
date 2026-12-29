import Foundation

/// The language of every text that the app shows. It is chosen when the app opens and stays the same until it quits.
enum AppLanguage: String {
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

    /// Zero is one in French, and many in English.
    fileprivate func isOne(_ count: Int) -> Bool { count == 1 || self == .french && count == 0 }
}

/// A text of the app, in the language of the app. `scripts/texts.py` checks that both have the same values.
/// The English words for the terms of Pavonis are in `docs/words.md`.
func tr(fr: @autoclosure () -> String, en: @autoclosure () -> String) -> String {
    AppLanguage.current == .french ? fr() : en()
}

/// A text that changes with a count.
func tr(_ count: Int, fr: (one: String, many: String), en: (one: String, many: String)) -> String {
    let language = AppLanguage.current
    let words = language == .french ? fr : en
    return language.isOne(count) ? words.one : words.many
}

extension [String] {
    /// "a, b et c", or "a, b, and c".
    func listed(_ type: ListFormatStyle<StringStyle, [String]>.ListType) -> String {
        formatted(.list(type: type).locale(AppLanguage.current.locale))
    }
}
