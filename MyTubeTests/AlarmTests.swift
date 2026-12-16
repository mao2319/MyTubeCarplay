import XCTest
@testable import MyTube

final class AlarmTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Bogota")!
        return c
    }()

    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: hour, minute: minute))!
    }

    private func parse(_ phrase: String, now hour: Int = 14) -> AlarmCommand? {
        AlarmCommand.parse(phrase, now: at(hour), calendar: calendar)
    }

    func testSetAlarmByVoice() {
        XCTAssertEqual(parse("Pon una alarma a las 6 y media de la mañana"), .set(hour: 6, minute: 30, weekdays: [], label: ""))
        XCTAssertEqual(parse("Despiértame a las 5 de la tarde todos los días"), .set(hour: 17, minute: 0, weekdays: Set(1...7), label: ""))
        XCTAssertEqual(parse("despiértame a las 6 entre semana"), .set(hour: 6, minute: 0, weekdays: [2, 3, 4, 5, 6], label: ""))
        XCTAssertEqual(parse("set an alarm for 7 am"), .set(hour: 7, minute: 0, weekdays: [], label: ""))
        XCTAssertEqual(parse("pon una alarma a las 8 para ir al gimnasio", now: 5),
                       .set(hour: 8, minute: 0, weekdays: [], label: "Ir al gimnasio"))
    }

    func testHourWithoutPeriodIsTheNextOne() {
        // «a las 6» a las 2 p. m. es esta tarde; a las 10 p. m. es mañana temprano.
        XCTAssertEqual(parse("pon una alarma a las 6", now: 14), .set(hour: 18, minute: 0, weekdays: [], label: ""))
        XCTAssertEqual(parse("pon una alarma a las 6", now: 22), .set(hour: 6, minute: 0, weekdays: [], label: ""))
        XCTAssertEqual(parse("pon una alarma a las 7 menos cuarto", now: 5), .set(hour: 6, minute: 45, weekdays: [], label: ""))
    }

    func testRelativeAlarm() {
        XCTAssertEqual(parse("alarma en 20 minutos"), .setIn(minutes: 20))
        XCTAssertEqual(parse("pon una alarma en una hora"), .setIn(minutes: 60))
    }

    func testDeleteAndList() {
        XCTAssertEqual(parse("quita la alarma de las 6 de la mañana"), .delete(hour: 6, minute: 0))
        XCTAssertEqual(parse("borra todas las alarmas"), .deleteAll)
        XCTAssertEqual(parse("¿Qué alarmas tengo?"), .list)
    }

    func testNotClaimedByAlarm() {
        XCTAssertEqual(parse("pon una alarma"), .missingTime)
        // Abrir la pantalla o «apagar la alarma» no borran nada.
        XCTAssertNil(parse("abre las alarmas"))
        XCTAssertNil(parse("apaga la alarma"))
        XCTAssertNil(parse("pon la radio"))
    }

    func testRepeatText() {
        XCTAssertEqual(Alarm(hour: 6, minute: 0, weekdays: Set(1...7)).repeatText(.es), "Todos los días")
        XCTAssertEqual(Alarm(hour: 6, minute: 0, weekdays: [2, 3, 4, 5, 6]).repeatText(.es), "Entre semana")
        XCTAssertEqual(Alarm(hour: 6, minute: 0).repeatText(.es), "Una vez")
    }

    @MainActor
    func testOnThisDayCleanup() {
        XCTAssertEqual(OnThisDayFeed.clean("Muere Wilhelm Grimm (en la imagen, él junto a su hermano Jacob), escritor alemán."),
                       "Muere Wilhelm Grimm, escritor alemán.")
        XCTAssertEqual(OnThisDayFeed.clean("Nace X (1931) en Rusia."), "Nace X (1931) en Rusia.")
    }
}
