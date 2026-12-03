import CoreLocation
import Foundation

/// Clima actual y pronóstico de 3 días (Open-Meteo, sin cuenta ni clave).
/// Se envían solo coordenadas redondeadas (~1 km), nunca datos del usuario.
struct WeatherReport: Equatable {
    struct Day: Equatable {
        let date: Date
        let code: Int
        let max: Double
        let min: Double
        let rainChance: Int?
    }

    let place: String
    let temperature: Double
    let feelsLike: Double
    let humidity: Int
    let wind: Double
    let code: Int
    let days: [Day]

    static func description(_ code: Int, _ lang: GameLanguage) -> String {
        switch code {
        case 0: lang.t("despejado", "clear skies")
        case 1, 2: lang.t("parcialmente nublado", "partly cloudy")
        case 3: lang.t("nublado", "cloudy")
        case 45, 48: lang.t("con niebla", "foggy")
        case 51...57: lang.t("con llovizna", "drizzling")
        case 61...67: lang.t("con lluvia", "rainy")
        case 71...77, 85, 86: lang.t("con nieve", "snowy")
        case 80...82: lang.t("con chubascos", "with showers")
        case 95...99: lang.t("con tormenta eléctrica", "stormy")
        default: lang.t("variable", "changeable")
        }
    }

    /// Fuerza de la lluvia (0…1); nil = no llueve.
    static func rain(_ code: Int) -> Double? {
        switch code {
        case 51, 53, 56, 61, 80: 0.35
        case 55, 57, 63, 66, 81: 0.65
        case 65, 67, 82, 95...99: 1
        default: nil
        }
    }

    static func symbol(_ code: Int) -> String {
        switch code {
        case 0: "sun.max.fill"
        case 1, 2: "cloud.sun.fill"
        case 3: "cloud.fill"
        case 45, 48: "cloud.fog.fill"
        case 51...57: "cloud.drizzle.fill"
        case 61...67, 80...82: "cloud.rain.fill"
        case 71...77, 85, 86: "cloud.snow.fill"
        case 95...99: "cloud.bolt.rain.fill"
        default: "cloud.sun.fill"
        }
    }

    /// Frase para leer en voz alta. `day`: 0 hoy, 1 mañana.
    func spoken(day: Int, _ lang: GameLanguage) -> String {
        let t = { (v: Double) in Int(v.rounded()) }
        if day == 0 || days.count <= day {
            var text = lang.t("En \(place) hay \(t(temperature)) grados, \(Self.description(code, lang)). Sensación térmica de \(t(feelsLike)).",
                              "In \(place) it's \(t(temperature)) degrees and \(Self.description(code, lang)). Feels like \(t(feelsLike)).")
            if let today = days.first {
                text += lang.t(" Hoy, máxima de \(t(today.max)) y mínima de \(t(today.min))", " Today, a high of \(t(today.max)) and a low of \(t(today.min))")
                if let rain = today.rainChance, rain >= 20 {
                    text += lang.t(", con \(rain) % de probabilidad de lluvia.", ", with a \(rain)% chance of rain.")
                } else {
                    text += "."
                }
            }
            return text
        }
        let d = days[day]
        var text = lang.t("Mañana en \(place): \(Self.description(d.code, lang)), máxima de \(t(d.max)) y mínima de \(t(d.min)) grados",
                          "Tomorrow in \(place): \(Self.description(d.code, lang)), a high of \(t(d.max)) and a low of \(t(d.min)) degrees")
        if let rain = d.rainChance { text += lang.t(", \(rain) % de probabilidad de lluvia.", ", \(rain)% chance of rain.") } else { text += "." }
        return text
    }
}

enum WeatherService {
    static func url(for coordinate: CLLocationCoordinate2D) -> URL {
        // Coordenadas redondeadas a 2 decimales (~1 km).
        let lat = (coordinate.latitude * 100).rounded() / 100
        let lon = (coordinate.longitude * 100).rounded() / 100
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        components.queryItems = [
            .init(name: "latitude", value: String(lat)),
            .init(name: "longitude", value: String(lon)),
            .init(name: "current", value: "temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,wind_speed_10m"),
            .init(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max"),
            .init(name: "timezone", value: "auto"),
            .init(name: "forecast_days", value: "3"),
        ]
        return components.url!
    }

    static func fetch(at coordinate: CLLocationCoordinate2D, place: String) async -> WeatherReport? {
        var request = URLRequest(url: url(for: coordinate))
        request.timeoutInterval = 10
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return parse(data, place: place)
    }

    static func parse(_ data: Data, place: String) -> WeatherReport? {
        struct Payload: Decodable {
            struct Current: Decodable {
                let temperature_2m: Double
                let apparent_temperature: Double?
                let relative_humidity_2m: Double?
                let weather_code: Int
                let wind_speed_10m: Double?
            }
            struct Daily: Decodable {
                let time: [String]
                let weather_code: [Int]
                let temperature_2m_max: [Double]
                let temperature_2m_min: [Double]
                let precipitation_probability_max: [Int?]?
            }
            let current: Current
            let daily: Daily?
        }
        guard let payload = try? JSONDecoder().decode(Payload.self, from: data) else { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        var days: [WeatherReport.Day] = []
        if let daily = payload.daily {
            let count = min(daily.time.count, daily.weather_code.count, daily.temperature_2m_max.count, daily.temperature_2m_min.count)
            for i in 0..<count {
                days.append(.init(date: formatter.date(from: daily.time[i]) ?? Date(), code: daily.weather_code[i],
                                  max: daily.temperature_2m_max[i], min: daily.temperature_2m_min[i],
                                  rainChance: daily.precipitation_probability_max?[safe: i] ?? nil))
            }
        }
        let c = payload.current
        return WeatherReport(place: place, temperature: c.temperature_2m, feelsLike: c.apparent_temperature ?? c.temperature_2m,
                             humidity: Int(c.relative_humidity_2m ?? 0), wind: c.wind_speed_10m ?? 0, code: c.weather_code, days: days)
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
