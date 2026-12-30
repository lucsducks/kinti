//
//  QuickEntryParser.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  Reads short phrases in Spanish and English: "alarma en 30 minutos",
//  "timer 10 min", "recuérdame llamar a Ana mañana a las 9". No interface and
//  no clock of its own in here. Whatever it is not sure about is a note.
//

import Foundation

enum QuickEntry: Equatable {
    case note(String)
    case countdown(kind: Countdown.Kind, title: String?, end: Date)
}

struct QuickEntryParser {
    var calendar = Calendar.current

    static let longestTimer: TimeInterval = 24 * 3_600
    static let furthestAlarm: TimeInterval = 31 * 24 * 3_600

    func parse(_ text: String, now: Date) -> QuickEntry {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return countdown(in: trimmed, now: now) ?? .note(trimmed)
    }

    // MARK: - Phrase

    private func countdown(in text: String, now: Date) -> QuickEntry? {
        guard !text.contains(where: \.isNewline) else { return nil }
        var words = PhraseWord.split(text)
        guard var kind = Self.takeCommand(&words), !words.isEmpty else { return nil }

        guard var (moment, title) = moment(in: words, kind: kind) else { return nil }
        // "recuérdame mañana llamar a las 9": the day is on its own.
        if case .clock(var time) = moment, time.day == nil, let day = Self.takeDay(&title) {
            time.day = day
            moment = .clock(time)
        }
        Self.trimConnectors(&title)
        // A date it does not understand. Better a note than an alarm on the wrong day.
        guard !title.contains(where: { Vocabulary.dates.contains($0.plain) }) else { return nil }

        let end: Date
        switch moment {
        case .after(let duration):
            let limit = kind == .timer ? Self.longestTimer : Self.furthestAlarm
            guard duration >= 1, duration <= limit else { return nil }
            end = now.addingTimeInterval(duration)
        case .clock(let time):
            guard let date = time.date(after: now, kind: kind, calendar: calendar) else { return nil }
            // A timer for a time of day is an alarm.
            if kind == .timer { kind = .alarm }
            end = date
        }
        let name = title.map(\.original).joined(separator: " ")
        return .countdown(kind: kind, title: name.isEmpty ? nil : name, end: end)
    }

    /// Takes "pon una alarma", "remind me to", … off the beginning, or "10
    /// minute timer" apart.
    private static func takeCommand(_ words: inout [PhraseWord]) -> Countdown.Kind? {
        var rest = words[...]
        while let first = rest.first, Vocabulary.fillers.contains(first.plain) { rest = rest.dropFirst() }
        for (phrase, kind) in Vocabulary.commands where rest.map(\.plain).starts(with: phrase) {
            words = Array(rest.dropFirst(phrase.count))
            return kind
        }
        if let last = rest.last, Vocabulary.timerNouns.contains(last.plain) {
            let before = Array(rest.dropLast())
            var reader = PhraseReader(before)
            if reader.duration() != nil, reader.isAtEnd {
                words = before
                return .timer
            }
        }
        return nil
    }

    /// Looks for the time at the end first, then at the beginning. In the
    /// middle of a sentence it may mean anything.
    private func moment(in words: [PhraseWord], kind: Countdown.Kind) -> (PhraseMoment, [PhraseWord])? {
        var words = words
        while let last = words.last, Vocabulary.politeness.contains(last.plain) { words.removeLast() }
        for start in words.indices {
            var reader = PhraseReader(Array(words[start...]))
            if let moment = reader.moment(kind: kind, isAlone: start == 0), reader.isAtEnd {
                return (moment, Array(words[..<start]))
            }
        }
        var reader = PhraseReader(words)
        guard let moment = reader.moment(kind: kind, isAlone: true), let count = reader.wordsRead else { return nil }
        return (moment, Array(words[count...]))
    }

    private static func takeDay(_ title: inout [PhraseWord]) -> PhraseDay? {
        var reader = PhraseReader(title)
        if let day = reader.day(), let count = reader.wordsRead {
            title.removeFirst(count)
            return day
        }
        for length in [3, 2, 1] where title.count >= length {
            var reader = PhraseReader(Array(title.suffix(length)))
            if let day = reader.day(), reader.isAtEnd {
                title.removeLast(length)
                return day
            }
        }
        return nil
    }

    private static func trimConnectors(_ title: inout [PhraseWord]) {
        while let first = title.first, Vocabulary.connectors.contains(first.plain) { title.removeFirst() }
        while let last = title.last, Vocabulary.trailingConnectors.contains(last.plain) { title.removeLast() }
    }
}

// MARK: - Words

/// A word as it was typed, and in lower case without accents.
struct PhraseWord: Equatable {
    let original: String
    let plain: String

    static func split(_ text: String) -> [PhraseWord] {
        text.split(whereSeparator: \.isWhitespace).compactMap { part in
            let edges = CharacterSet(charactersIn: ",.;:!¡¿?\"“”«»()")
            let original = String(part).trimmingCharacters(in: edges)
            guard !original.isEmpty else { return nil }
            let plain = original.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
                .replacingOccurrences(of: "p.m", with: "pm")
                .replacingOccurrences(of: "a.m", with: "am")
                .replacingOccurrences(of: "’", with: "'")
            return PhraseWord(original: original, plain: plain)
        }
    }
}

private enum Vocabulary {
    static let fillers: Set<String> = [
        "pon", "ponme", "poner", "crea", "creame", "inicia", "iniciar", "programa", "agrega", "un", "una", "el", "la", "nuevo", "nueva",
        "set", "start", "create", "add", "a", "an", "the", "new", "please"
    ]
    static let politeness: Set<String> = ["porfa", "please", "gracias", "thanks"]
    /// Longer ones first.
    static let commands: [([String], Countdown.Kind)] = [
        (["cuenta", "regresiva"], .timer), (["wake", "me", "up"], .alarm), (["wake", "me"], .alarm), (["remind", "me"], .reminder),
        (["temporizador"], .timer), (["timer"], .timer), (["countdown"], .timer),
        (["alarma"], .alarm), (["alarm"], .alarm), (["despertador"], .alarm), (["despiertame"], .alarm),
        (["recuerdame"], .reminder), (["recordarme"], .reminder), (["recordatorio"], .reminder), (["avisame"], .reminder),
        (["reminder"], .reminder)
    ]
    static let timerNouns: Set<String> = ["timer", "temporizador", "countdown"]
    static let connectors: Set<String> = ["que", "de", "para", "del", "to", "for", "about", "that", "called", "llamada", "llamado", "y", "and"]
    static let trailingConnectors: Set<String> = ["de", "del", "para", "el", "on", "for", "y", "and", "at", "a"]
    /// Hints of a date that was not understood.
    static let dates: Set<String> = Set(weekdays.keys).union([
        "manana", "tomorrow", "enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "setiembre",
        "octubre", "noviembre", "diciembre", "january", "february", "march", "april", "june", "july", "august", "september",
        "october", "november", "december", "semana", "week", "mes", "month"
    ])
    static let weekdays: [String: Int] = [
        "domingo": 1, "lunes": 2, "martes": 3, "miercoles": 4, "jueves": 5, "viernes": 6, "sabado": 7,
        "sunday": 1, "monday": 2, "tuesday": 3, "wednesday": 4, "thursday": 5, "friday": 6, "saturday": 7
    ]
    static let numbers: [String: Double] = [
        "un": 1, "una": 1, "uno": 1, "dos": 2, "tres": 3, "cuatro": 4, "cinco": 5, "seis": 6, "siete": 7, "ocho": 8, "nueve": 9,
        "diez": 10, "once": 11, "doce": 12, "quince": 15, "veinte": 20, "veinticinco": 25, "treinta": 30, "cuarenta": 40,
        "cincuenta": 50, "sesenta": 60, "noventa": 90,
        "a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9,
        "ten": 10, "eleven": 11, "twelve": 12, "fifteen": 15, "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "ninety": 90
    ]
    static let units: [String: TimeInterval] = {
        var units: [String: TimeInterval] = [:]
        for word in ["s", "seg", "segs", "segundo", "segundos", "sec", "secs", "second", "seconds"] { units[word] = 1 }
        for word in ["m", "min", "mins", "minuto", "minutos", "minute", "minutes"] { units[word] = 60 }
        for word in ["h", "hr", "hrs", "hora", "horas", "hour", "hours"] { units[word] = 3_600 }
        for word in ["dia", "dias", "day", "days"] { units[word] = 86_400 }
        return units
    }()
}

// MARK: - Time

enum PhraseDay: Equatable {
    case today
    /// Days from now.
    case later(Int)
    /// 1 is Sunday.
    case weekday(Int)
}

private enum DayPart {
    case morning, afternoon, night, smallHours
    case am, pm

    /// nil when it does not make sense, like "15 am".
    func hour(_ hour: Int) -> Int? {
        if hour > 12 { return self == .am || self == .smallHours || self == .morning ? nil : hour }
        guard hour >= 1 else { return hour == 0 && self != .pm && self != .afternoon ? 0 : nil }
        switch self {
        case .am, .smallHours: return hour % 12
        // Twelve in the morning is noon in Spanish.
        case .morning: return hour
        case .pm, .afternoon: return hour % 12 + 12
        // "12 de la noche" is midnight, "3 de la noche" is not three in the afternoon.
        case .night: return hour == 12 ? 0 : hour <= 4 ? hour : hour + 12
        }
    }
}

private struct ClockTime {
    var hour: Int
    var minute = 0
    var part: DayPart?
    var day: PhraseDay?
    /// Written like 07:30, or noon.
    var isExact = false

    /// The next time it is that late. Without "am" or "pm" the nearer one of both.
    func date(after now: Date, kind: Countdown.Kind, calendar: Calendar) -> Date? {
        guard (0...59).contains(minute), let hours = hours(kind: kind), hours.allSatisfy((0...23).contains) else { return nil }
        let start = calendar.startOfDay(for: now)
        func dates(daysAhead: Int) -> [Date] {
            hours.compactMap { hour in
                calendar.date(byAdding: .day, value: daysAhead, to: start)
                    .flatMap { calendar.date(bySettingHour: hour, minute: minute, second: 0, of: $0) }
            }
        }
        // "12 de la noche" belongs to the night before the day it begins.
        let isMidnight = part == .night && hours == [0]
        let candidates: [Date]
        switch day {
        case nil: candidates = dates(daysAhead: 0) + dates(daysAhead: 1)
        case .today: candidates = dates(daysAhead: isMidnight ? 1 : 0)
        case .later(let days): candidates = dates(daysAhead: days + (isMidnight ? 1 : 0))
        case .weekday(let weekday):
            let ahead = (weekday - calendar.component(.weekday, from: now) + 7) % 7
            candidates = dates(daysAhead: ahead) + dates(daysAhead: ahead + 7)
        }
        return candidates.filter { $0 > now }.min()
    }

    private func hours(kind: Countdown.Kind) -> [Int]? {
        if let part { return part.hour(hour).map { [$0] } }
        guard !isExact, (1...12).contains(hour) else { return [hour] }
        switch day {
        case nil, .today:
            return [hour % 12, hour % 12 + 12]
        case .later, .weekday:
            // Tomorrow at 9 is in the morning, at 3 in the afternoon. Unless it is for getting up.
            if hour <= 6, kind != .alarm { return [hour + 12] }
            return [hour]
        }
    }
}

private enum PhraseMoment {
    case after(TimeInterval)
    case clock(ClockTime)
}

/// Reads from the beginning of a phrase. Each function either takes what it
/// was looking for or leaves everything as it was.
private struct PhraseReader {
    private struct Token {
        let text: String
        let word: Int
        let endsWord: Bool
    }

    private let tokens: [Token]
    private var position = 0

    init(_ words: [PhraseWord]) {
        tokens = words.enumerated().flatMap { index, word -> [Token] in
            let parts = Self.parts(word.plain)
            return parts.enumerated().map { Token(text: $1, word: index, endsWord: $0 == parts.count - 1) }
        }
    }

    /// "3pm" and "1h30" are two and three.
    private static func parts(_ word: String) -> [String] {
        guard word.first?.isNumber == true else { return [word] }
        var parts: [String] = []
        for character in word {
            let isNumber = character.isNumber || ":.,".contains(character)
            if let last = parts.last?.first, last.isNumber == isNumber {
                parts[parts.count - 1].append(character)
            } else {
                parts.append(String(character))
            }
        }
        return parts
    }

    var isAtEnd: Bool { position == tokens.count }

    /// nil in the middle of a word.
    var wordsRead: Int? {
        guard position > 0 else { return 0 }
        let last = tokens[position - 1]
        return last.endsWord ? last.word + 1 : nil
    }

    private var next: String? { position < tokens.count ? tokens[position].text : nil }

    private mutating func take(_ phrases: String...) -> Bool {
        for phrase in phrases {
            let words = phrase.split(separator: " ")
            if tokens[position...].prefix(words.count).map(\.text).elementsEqual(words.map(String.init)) {
                position += words.count
                return true
            }
        }
        return false
    }

    private mutating func attempt<T>(_ read: (inout PhraseReader) -> T?) -> T? {
        var copy = self
        guard let result = read(&copy) else { return nil }
        self = copy
        return result
    }

    // MARK: Either

    /// - Parameter isAlone: Right after the command, where "10 min" needs no "in".
    mutating func moment(kind: Countdown.Kind, isAlone: Bool) -> PhraseMoment? {
        let duration = attempt { reader -> TimeInterval? in
            let isIntroduced = reader.take("en", "in", "dentro de", "within") || (kind != .reminder && reader.take("de", "por", "for"))
            guard isIntroduced || kind == .timer || (kind == .alarm && isAlone) else { return nil }
            if let duration = reader.duration() { return duration }
            // "timer 10"
            guard kind == .timer, isAlone, let minutes = reader.number(), reader.isAtEnd else { return nil }
            return minutes * 60
        }
        if let duration { return .after(duration) }
        return clock().map(PhraseMoment.clock)
    }

    // MARK: Length

    private mutating func number() -> Double? {
        guard let next else { return nil }
        if let first = next.first, first.isNumber {
            guard !next.contains(":"), let value = Double(next.replacingOccurrences(of: ",", with: ".")) else { return nil }
            position += 1
            return value
        }
        guard var value = Vocabulary.numbers[next] else { return nil }
        position += 1
        // "treinta y cinco", "forty five"
        if value >= 20, value.truncatingRemainder(dividingBy: 10) == 0 {
            let ones = attempt { reader -> Double? in
                _ = reader.take("y")
                guard let word = reader.next, let ones = Vocabulary.numbers[word], ones < 10 else { return nil }
                reader.position += 1
                // "veinte y un minutos", but not "treinta minutos y una hora".
                return ones
            }
            value += ones ?? 0
        }
        return value
    }

    mutating func duration() -> TimeInterval? {
        guard var total = durationPart() else { return nil }
        while true {
            let more = attempt { reader -> TimeInterval? in
                _ = reader.take("y", "and", "con")
                return reader.durationPart()
            }
            guard let more else { break }
            total += more
        }
        return total
    }

    private mutating func durationPart() -> TimeInterval? {
        if take("media hora", "half an hour", "half hour", "a half hour") { return 1_800 }
        if take("un cuarto de hora", "cuarto de hora", "a quarter of an hour", "quarter of an hour") { return 900 }
        if take("tres cuartos de hora") { return 2_700 }
        return attempt { reader in
            guard let amount = reader.number() else { return nil }
            // "two and a half hours"
            let half = reader.take("and a half") ? 0.5 : 0
            guard let word = reader.next, let unit = Vocabulary.units[word] else { return nil }
            reader.position += 1
            var total = (amount + half) * unit
            if reader.take("y media", "y medio", "and a half") {
                total += unit / 2
            } else if reader.take("y cuarto") {
                total += unit / 4
            } else if unit == 3_600, word == "h", let minutes = reader.attempt({ reader -> Double? in
                // "1h30"
                guard let minutes = reader.number(), minutes < 60, reader.next.flatMap({ Vocabulary.units[$0] }) == nil else { return nil }
                return minutes
            }) {
                total += minutes * 60
            }
            return total
        }
    }

    // MARK: Time of day

    mutating func day() -> PhraseDay? {
        if take("pasado manana", "day after tomorrow", "the day after tomorrow") { return .later(2) }
        if take("manana", "tomorrow") { return .later(1) }
        if take("hoy", "today") { return .today }
        return attempt { reader in
            _ = reader.take("el proximo", "el", "este", "on", "next", "this")
            guard let word = reader.next, let weekday = Vocabulary.weekdays[word] else { return nil }
            reader.position += 1
            return .weekday(weekday)
        }
    }

    private mutating func dayPart() -> DayPart? {
        if take("am", "a m") { return .am }
        if take("pm", "p m") { return .pm }
        if take("de la manana", "por la manana", "in the morning") { return .morning }
        if take("de la tarde", "por la tarde", "in the afternoon", "in the evening") { return .afternoon }
        if take("de la noche", "por la noche", "en la noche", "at night") { return .night }
        if take("de la madrugada") { return .smallHours }
        return nil
    }

    private mutating func clock() -> ClockTime? {
        attempt { reader in
            var day: PhraseDay?
            var part: DayPart?
            if reader.take("esta noche", "tonight") {
                (day, part) = (.today, .night)
            } else if reader.take("esta tarde", "this afternoon", "this evening") {
                (day, part) = (.today, .afternoon)
            } else {
                day = reader.day()
                if day != nil { part = reader.dayPart() }
            }
            guard var time = reader.timeOfDay(needsIntroduction: day == nil && part == nil) else { return nil }
            time.part = time.part ?? part
            if day == nil {
                if reader.take("esta noche", "tonight") {
                    day = .today
                    time.part = time.part ?? .night
                } else {
                    day = reader.day()
                    if day != nil, time.part == nil { time.part = reader.dayPart() }
                }
            }
            time.day = day
            return time
        }
    }

    private mutating func timeOfDay(needsIntroduction: Bool) -> ClockTime? {
        if take("al mediodia", "a mediodia", "a medio dia", "al medio dia", "at noon", "noon") { return ClockTime(hour: 12, isExact: true) }
        if take("a medianoche", "a la medianoche", "at midnight", "midnight") { return ClockTime(hour: 0, isExact: true) }
        return attempt { reader in
            let isIntroduced = reader.take("a las", "a la", "para las", "para la", "at", "for", "las", "@")
            guard let word = reader.next else { return nil }
            var time: ClockTime
            var isWritten = false
            if word.first?.isNumber == true {
                // 15:30, and 15.30 where a time is expected.
                let pieces = word.split(separator: isIntroduced && !word.contains(":") ? "." : ":", omittingEmptySubsequences: false)
                guard let hour = Int(pieces[0]) else { return nil }
                time = ClockTime(hour: hour)
                if pieces.count > 1 {
                    guard pieces.count == 2, pieces[1].count == 2, let minute = Int(pieces[1]) else { return nil }
                    time.minute = minute
                    isWritten = true
                }
                time.isExact = hour == 0 || hour > 12 || pieces[0].hasPrefix("0")
                reader.position += 1
            } else {
                guard isIntroduced, let hour = Vocabulary.numbers[word], hour <= 12 else { return nil }
                time = ClockTime(hour: Int(hour))
                reader.position += 1
            }
            if !isWritten {
                if reader.take("y media") {
                    time.minute = 30
                } else if reader.take("y cuarto") {
                    time.minute = 15
                } else if reader.take("menos cuarto") {
                    time.minute = 45
                    time.hour = time.hour == 1 ? 12 : time.hour - 1
                } else if let minute = reader.attempt({ reader in reader.take("y") ? reader.number() : nil }) {
                    time.minute = Int(minute)
                }
            }
            let isNamed = reader.take("h", "hrs", "horas", "en punto", "o'clock")
            time.part = reader.dayPart()
            guard isIntroduced || isWritten || isNamed || time.part != nil || !needsIntroduction else { return nil }
            // "a las 10 minutos" is not a time.
            if !isNamed, time.part == nil, let word = reader.next, Vocabulary.units[word] != nil { return nil }
            return time
        }
    }
}
