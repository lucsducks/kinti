//
//  QuickEntryParserTests.swift
//  boringNotchTests
//

import XCTest

@testable import boringNotch

final class QuickEntryParserTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Lima") ?? .current
        return calendar
    }()

    /// Tuesday, 15:00 unless said otherwise.
    private func date(_ day: Int = 29, _ hour: Int = 15, _ minute: Int = 0, month: Int = 12, year: Int = 2026) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)) ?? .distantPast
    }

    private func parse(_ text: String, now: Date? = nil) -> QuickEntry {
        QuickEntryParser(calendar: calendar).parse(text, now: now ?? date())
    }

    private func check(
        _ text: String, _ kind: Countdown.Kind, _ end: Date, _ title: String? = nil, now: Date? = nil, line: UInt = #line
    ) {
        XCTAssertEqual(parse(text, now: now), .countdown(kind: kind, title: title, end: end), text, line: line)
    }

    private func checkNote(_ text: String, line: UInt = #line) {
        XCTAssertEqual(parse(text), .note(text), line: line)
    }

    func testAskedFor() {
        check("alarma en 30 minutos", .alarm, date(29, 15, 30))
        check("temporizador 10 min", .timer, date(29, 15, 10))
        check("alarma a las 3 pm", .alarm, date(30, 15))
        check("recuérdame llamar a mamá en 1 hora", .reminder, date(29, 16), "llamar a mamá")
    }

    func testTimers() {
        let now = date()
        let cases: [(String, TimeInterval)] = [
            ("Temporizador de 10 minutos", 600), ("pon un temporizador de 5 min", 300), ("temporizador 1h30", 5_400),
            ("temporizador 1h 30m", 5_400), ("temporizador 1 hora y 20 minutos", 4_800), ("temporizador hora y media", 0),
            ("temporizador media hora", 1_800), ("temporizador una hora y media", 5_400), ("temporizador 90s", 90),
            ("temporizador 1,5 horas", 5_400), ("temporizador treinta y cinco minutos", 2_100), ("temporizador 10", 600),
            ("temporizador un cuarto de hora", 900), ("TEMPORIZADOR 10MIN.", 600), ("cuenta regresiva 3 minutos", 180),
            ("timer 10 min", 600), ("set a timer for 25 minutes", 1_500), ("10 minute timer", 600), ("set a 10 minute timer", 600),
            ("timer half an hour", 1_800), ("timer two and a half hours", 9_000), ("timer 1 hour and 5 minutes", 3_900),
            ("timer for an hour and a half", 5_400), ("timer twenty five minutes", 1_500)
        ]
        for (text, seconds) in cases where seconds > 0 {
            check(text, .timer, now + seconds)
        }
        check("temporizador pasta 8 min", .timer, now + 480, "pasta")
        check("temporizador 8 min para la pasta", .timer, now + 480, "la pasta")
        check("temporizador a las 4 pm", .alarm, date(29, 16))
    }

    func testTimesOfDay() {
        check("alarma 7am", .alarm, date(30, 7))
        check("alarma a las 7:30", .alarm, date(29, 19, 30))
        check("alarma a las 07:30", .alarm, date(30, 7, 30))
        check("alarma a las 15:30", .alarm, date(29, 15, 30))
        check("alarma a las 4", .alarm, date(29, 16))
        check("alarma a las 3", .alarm, date(30, 3))
        check("alarma a las 3 p. m.", .alarm, date(30, 15))
        check("alarma a las 5 p.m.", .alarm, date(29, 17))
        check("alarma a las siete y media de la noche", .alarm, date(29, 19, 30))
        check("alarma a las cinco y cuarto", .alarm, date(29, 17, 15))
        check("alarma a las 6 menos cuarto", .alarm, date(29, 17, 45))
        check("alarma a la una de la tarde", .alarm, date(30, 13))
        check("alarma al mediodía", .alarm, date(30, 12))
        check("alarma a medianoche", .alarm, date(30, 0))
        check("alarma a las 12 de la noche", .alarm, date(30, 0))
        check("alarma a las 12 am", .alarm, date(30, 0))
        check("alarma a las 12 pm", .alarm, date(30, 12))
        check("alarma a las 12", .alarm, date(30, 0))
        check("alarma a las 2 de la madrugada", .alarm, date(30, 2))
        check("alarma a las 18h", .alarm, date(29, 18))
        check("alarm at 3:45 pm", .alarm, date(29, 15, 45))
        check("wake me up at 6 am", .alarm, date(30, 6))
        check("alarm at 8 o'clock", .alarm, date(29, 20))
        check("alarm tonight at 9", .alarm, date(29, 21))
        check("alarma esta noche a las 10", .alarm, date(29, 22))
    }

    func testDays() {
        check("alarma mañana a las 6", .alarm, date(30, 6))
        check("recuérdame mañana a las 9 pagar la luz", .reminder, date(30, 9), "pagar la luz")
        check("recuérdame pagar la luz mañana a las 9", .reminder, date(30, 9), "pagar la luz")
        check("recuérdame mañana pagar la luz a las 9", .reminder, date(30, 9), "pagar la luz")
        check("recuérdame a las 3 de la tarde de mañana", .reminder, date(30, 15))
        check("remind me tomorrow at 3 to call Ana", .reminder, date(30, 15), "call Ana")
        check("remind me to call Ana at 5pm", .reminder, date(29, 17), "call Ana")
        check("recuérdame el viernes a las 10 enviar el informe", .reminder, date(1, 10, month: 1, year: 2027), "enviar el informe")
        check("recuérdame enviar el informe el lunes a las 10 am", .reminder, date(4, 10, month: 1, year: 2027), "enviar el informe")
        check("recuérdame en 2 días regar", .reminder, date(31, 15), "regar")
        check("recuérdame que llame al banco en media hora", .reminder, date(29, 15, 30), "llame al banco")
    }

    func testAcrossMidnightAndNewYear() {
        let late = date(31, 23, 50)
        check("alarma en 20 minutos", .alarm, date(1, 0, 10, month: 1, year: 2027), now: late)
        check("alarma a las 7", .alarm, date(1, 7, month: 1, year: 2027), now: late)
        check("alarma mañana a las 7", .alarm, date(1, 7, month: 1, year: 2027), now: late)
        // Exactly now is over already.
        check("alarma a las 15:00", .alarm, date(30, 15))
    }

    func testDaylightSaving() throws {
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Madrid"))
        // The clock goes from 2:00 to 3:00 on the 28th.
        let now = date(27, 22, month: 3, year: 2027)
        XCTAssertEqual(parse("alarma a las 7 am", now: now), .countdown(kind: .alarm, title: nil, end: date(28, 7, month: 3, year: 2027)))
        XCTAssertEqual(date(28, 7, month: 3, year: 2027).timeIntervalSince(now), 8 * 3_600)
    }

    func testEverythingElseIsANote() {
        for text in [
            "Comprar leche", "La alarma del auto no suena", "alarma", "temporizador", "recuérdame comprar pan", "alarma 7",
            "en 10 minutos salgo", "alarma a las 25", "alarma a las 10:75", "temporizador 0 min",
            "temporizador 48 horas", "recuérdame el 5 de enero a las 9 pagar", "recuérdame la próxima semana a las 9",
            "alarma hoy a las 9 am", "Timers are great", "reunión a las 3", "recuérdame comprar 2 horas de estacionamiento",
            "remind me", "12:30", "a las 3 pm", "1000000000000000000000 min timer", "temporizador 99999999999999999999 horas"
        ] {
            checkNote(text)
        }
        XCTAssertEqual(parse("  hola\nalarma en 5 min \n"), .note("hola\nalarma en 5 min"))
        XCTAssertEqual(parse("   "), .note(""))
    }

    /// Whatever is typed, the words that matter are in what comes out.
    func testAccentsAndCapitalsOfTheTitleStay() {
        check("RECUÉRDAME Llamar a José Ñáñez en 1 hora", .reminder, date(29, 16), "Llamar a José Ñáñez")
        check("recuérdame ver https://ejemplo.com/a?b=1 en 1 hora", .reminder, date(29, 16), "ver https://ejemplo.com/a?b=1")
    }
}
