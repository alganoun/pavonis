/// What each agent program has used of its quota, at the bottom of the sidebar.
enum QuotaTexts {
    static var fiveHours: String { translated(french: "Fenêtre de 5 h", english: "5-hour window") }
    static var fiveHoursShort: String { translated(french: "5 h", english: "5 h") }
    static var week: String { translated(french: "Hebdomadaire", english: "Weekly") }
    static var weekShort: String { translated(french: "Hebdo", english: "Weekly") }
    static func week(of model: String) -> String { translated(french: "Hebdo. \(model)", english: "Weekly \(model)") }
    static func window(of length: String) -> String {
        translated(french: "Fenêtre de \(length)", english: "\(length) window")
    }
    static var window: String { translated(french: "Fenêtre", english: "Window") }

    static func reset(_ moment: String) -> String {
        translated(french: "Retour \(moment)", english: "Resets \(moment)")
    }
    static func lastRead(_ moment: String) -> String { translated(french: "lu \(moment)", english: "read \(moment)") }
    /// A moment of today, after `reset` or `lastRead`.
    static func today(at time: String) -> String { translated(french: "à \(time)", english: "at \(time)") }
    static func anotherDay(_ dayAndTime: String) -> String {
        translated(french: "le \(dayAndTime)", english: "\(dayAndTime)")
    }

    /// What VoiceOver says of a window.
    static func spoken(program: String, window: String, percent: Int) -> String {
        translated(
            french: "\(program), \(window), \(percent) % utilisés", english: "\(program), \(window), \(percent)% used")
    }
    static func spoken(program: String, window: String, percent: Int, reset moment: String) -> String {
        translated(
            french: "\(program), \(window), \(percent) % utilisés, retour \(moment)",
            english: "\(program), \(window), \(percent)% used, resets \(moment)")
    }

    static var unreadable: String { translated(french: "Quota illisible", english: "Quota not readable") }
    static func noAnswer(from program: String) -> String {
        translated(french: "\(program) n’a pas répondu.", english: "\(program) did not answer.")
    }
}
