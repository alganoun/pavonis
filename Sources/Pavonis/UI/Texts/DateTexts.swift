import Foundation

extension String {
    /// "18 déc." or "Dec 18" of `2026-12-18`, with the year when it is another one. GitLab gives a day without a time zone.
    func writtenDay(_ month: Date.FormatStyle.Symbol.Month, seenAt now: Date = .now) -> String {
        let parts = split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
            let date = Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        else { return self }
        let day = Date.FormatStyle(locale: AppLanguage.current.locale).day().month(month)
        let isThisYear = Calendar.current.isDate(date, equalTo: now, toGranularity: .year)
        return date.formatted(isThisYear ? day : day.year())
    }
}

extension Date {
    /// "4 déc." or "Dec 4", and "déc. 2025" or "Dec 2025" for another year.
    func ticketDay(seenAt now: Date = .now) -> String {
        let style = Date.FormatStyle(locale: AppLanguage.current.locale)
        let isThisYear = Calendar.current.isDate(self, equalTo: now, toGranularity: .year)
        return formatted(isThisYear ? style.day().month(.abbreviated) : style.month(.abbreviated).year())
    }

    /// The whole date and the time.
    var longDayAndTime: String {
        let day = formatted(.dateTime.day().month(.wide).year().locale(AppLanguage.current.locale))
        return translated(french: "\(day) à \(clockTime)", english: "\(day) at \(clockTime)")
    }

    /// "14 h 32" or "2:32 PM".
    var clockTime: String {
        guard AppLanguage.current == .french else {
            return formatted(.dateTime.hour().minute().locale(AppLanguage.current.locale))
        }
        let clock = Calendar.current.dateComponents([.hour, .minute], from: self)
        let minutes = String(format: "%02d", clock.minute ?? 0)
        return "\(clock.hour ?? 0) h \(minutes)"
    }

    /// The time, with the day unless it is today.
    var dayAndTime: String {
        if Calendar.current.isDateInToday(self) { return clockTime }
        return translated(french: "\(shortDay) à \(clockTime)", english: "\(shortDay) at \(clockTime)")
    }

    /// "2 déc." or "Dec 2".
    var shortDay: String {
        formatted(.dateTime.day().month(.abbreviated).locale(AppLanguage.current.locale))
    }
}

extension Double {
    /// "44 s", "12 min 16 s" and "1 h 4 min", for a number of seconds.
    var writtenDuration: String {
        let seconds = Int(rounded(.down))
        let (hours, minutes) = (seconds / 3600, seconds / 60 % 60)
        if hours > 0 {
            return minutes == 0
                ? translated(french: "\(hours) h", english: "\(hours) h")
                : translated(french: "\(hours) h \(minutes) min", english: "\(hours) h \(minutes) min")
        }
        guard minutes > 0 else { return translated(french: "\(seconds) s", english: "\(seconds) s") }
        return seconds % 60 == 0
            ? translated(french: "\(minutes) min", english: "\(minutes) min")
            : translated(
                french: "\(minutes) min \(seconds % 60) s", english: "\(minutes) min \(seconds % 60) s")
    }
}
