import CoreLocation
import Foundation

/// Pico y placa por ciudad. Las reglas se administran en el portal (cambian cada semestre) y
/// el asistente lo recuerda al iniciar un viaje solo si aplica.
struct PicoYPlacaCity: Decodable, Equatable {
    let n: String
    let lat: Double
    let lng: Double
    /// Radio de la ciudad en km.
    let r: Double
    /// Horario en horas del día ("06:00", "21:00").
    let start: String
    let end: String
    /// "weekday": dígitos por día de la semana. "parity": días impares y pares del mes.
    let mode: String
    var mon: [Int]? = nil
    var tue: [Int]? = nil
    var wed: [Int]? = nil
    var thu: [Int]? = nil
    var fri: [Int]? = nil
    var odd: [Int]? = nil
    var even: [Int]? = nil
    /// "car", "moto".
    let veh: [String]
    /// Motos: "last" (último número) o "first" (primer número de la placa).
    var motoDigit: String? = nil
    var src: String? = nil
}

enum PicoYPlaca {
    struct Result: Equatable {
        let city: String
        let start: Date
        let end: Date
        /// Ya pasó el horario de hoy.
        var finished: Bool { Date() >= end }
    }

    static var cities: [PicoYPlacaCity] { KnowledgeBase.picoYPlaca }

    /// El tipo sale de la placa, no del vehículo elegido en el garaje:
    /// carros «ABC123» (3 letras y 3 números) y motos «ABC12D» o «ABC12» (3 letras y 2 números).
    static func category(plate: String) -> String? {
        let p = plate.uppercased().filter { $0.isLetter || $0.isNumber }
        let chars = Array(p)
        guard chars.count >= 5, chars.prefix(3).allSatisfy(\.isLetter) else { return nil }
        let rest = chars.dropFirst(3)
        if rest.count == 3, rest.allSatisfy(\.isNumber) { return "car" }
        if rest.count == 2, rest.allSatisfy(\.isNumber) { return "moto" }
        if rest.count == 3, rest.prefix(2).allSatisfy(\.isNumber), rest.last?.isLetter == true { return "moto" }
        return nil
    }

    /// Dígito que cuenta: último número de la placa (o el primero en motos donde así se aplica).
    static func digit(of plate: String, first: Bool) -> Int? {
        let digits = plate.compactMap { $0.wholeNumberValue }
        return first ? digits.first : digits.last
    }

    static func city(near coordinate: CLLocationCoordinate2D, in list: [PicoYPlacaCity] = cities) -> PicoYPlacaCity? {
        let here = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        return list
            .map { ($0, CLLocation(latitude: $0.lat, longitude: $0.lng).distance(from: here)) }
            .filter { $0.1 <= $0.0.r * 1_000 }
            .min { $0.1 < $1.1 }?.0
    }

    /// Restricción de hoy para esa placa en esa ciudad (nil = no aplica).
    static func check(plate: String, city: PicoYPlacaCity, on date: Date = Date(), calendar: Calendar = .current) -> Result? {
        guard let category = category(plate: plate), city.veh.contains(category) else { return nil }
        let weekday = calendar.component(.weekday, from: date) // 1 = domingo
        guard (2...6).contains(weekday), !ColombiaHolidays.isHoliday(date, calendar: calendar) else { return nil }
        guard let digit = digit(of: plate, first: category == "moto" && city.motoDigit == "first") else { return nil }
        let restricted: [Int]?
        if city.mode == "parity" {
            restricted = calendar.component(.day, from: date) % 2 == 0 ? city.even : city.odd
        } else {
            restricted = [city.mon, city.tue, city.wed, city.thu, city.fri][weekday - 2]
        }
        guard restricted?.contains(digit) == true, let start = time(city.start, on: date, calendar), let end = time(city.end, on: date, calendar) else { return nil }
        return Result(city: city.n, start: start, end: end)
    }

    private static func time(_ text: String, on date: Date, _ calendar: Calendar) -> Date? {
        let parts = text.split(separator: ":").compactMap { Int($0) }
        guard let hour = parts.first else { return nil }
        return calendar.date(bySettingHour: hour, minute: parts.count > 1 ? parts[1] : 0, second: 0, of: date)
    }

    /// Lo que dice el asistente al iniciar el viaje.
    static func reminder(_ result: Result, _ lang: GameLanguage) -> String {
        let style = Date.FormatStyle(date: .omitted, time: .shortened).locale(lang.locale)
        let from = result.start.formatted(style), to = result.end.formatted(style)
        if Date() < result.start {
            return lang.t("Recuerda: hoy tu vehículo tiene pico y placa en \(result.city) de \(from) a \(to).",
                          "Reminder: your vehicle has a pico y placa restriction in \(result.city) today from \(from) to \(to).")
        }
        return lang.t("Atención: hoy tu vehículo tiene pico y placa en \(result.city) hasta las \(to).",
                      "Heads up: your vehicle has a pico y placa restriction in \(result.city) today until \(to).")
    }
}

/// Festivos de Colombia (Ley Emiliani): fijos, trasladados al lunes y los que dependen de la Semana Santa.
enum ColombiaHolidays {
    static func isHoliday(_ date: Date, calendar: Calendar = .current) -> Bool {
        let year = calendar.component(.year, from: date)
        return dates(year, calendar: calendar).contains { calendar.isDate($0, inSameDayAs: date) }
    }

    static func dates(_ year: Int, calendar: Calendar = .current) -> [Date] {
        func day(_ month: Int, _ day: Int) -> Date { calendar.date(from: DateComponents(year: year, month: month, day: day))! }
        func monday(_ date: Date) -> Date {
            let weekday = calendar.component(.weekday, from: date)
            let shift = (9 - weekday) % 7 // días hasta el lunes siguiente (0 si ya es lunes)
            return calendar.date(byAdding: .day, value: shift, to: date)!
        }
        let easter = easterSunday(year, calendar: calendar)
        func fromEaster(_ days: Int) -> Date { calendar.date(byAdding: .day, value: days, to: easter)! }
        return [
            day(1, 1), day(5, 1), day(7, 20), day(8, 7), day(12, 8), day(12, 25),
            monday(day(1, 6)), monday(day(3, 19)), monday(day(6, 29)), monday(day(8, 15)),
            monday(day(10, 12)), monday(day(11, 1)), monday(day(11, 11)),
            fromEaster(-3), fromEaster(-2),
            monday(fromEaster(39)), monday(fromEaster(60)), monday(fromEaster(68)),
        ]
    }

    /// Domingo de Pascua (algoritmo de Meeus/Jones/Butcher).
    static func easterSunday(_ year: Int, calendar: Calendar = .current) -> Date {
        let a = year % 19, b = year / 100, c = year % 100, d = b / 4, e = b % 4
        let f = (b + 8) / 25, g = (b - f + 1) / 3, h = (19 * a + b - d - g + 15) % 30
        let i = c / 4, k = c % 4, l = (32 + 2 * e + 2 * i - h - k) % 7
        let m = (a + 11 * h + 22 * l) / 451
        let month = (h + l - 7 * m + 114) / 31, dayOfMonth = (h + l - 7 * m + 114) % 31 + 1
        return calendar.date(from: DateComponents(year: year, month: month, day: dayOfMonth))!
    }
}
