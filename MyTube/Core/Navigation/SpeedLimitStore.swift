import CoreLocation
import Foundation

/// Límite de velocidad de la vía por la que va el vehículo (OpenStreetMap, etiqueta `maxspeed`), para el
/// velocímetro tipo Waze. Se consulta cada ~200 m o 25 s en movimiento; si la vía no tiene el dato, no se muestra.
@MainActor
final class SpeedLimitStore: ObservableObject {
    static let shared = SpeedLimitStore()

    /// Límite en km/h (nil = desconocido).
    @Published private(set) var limitKmh: Double?

    private var lastQuery: (coordinate: CLLocationCoordinate2D, at: Date)?
    private var inFlight = false
    private var lastWarning = Date.distantPast

    func update(_ location: CLLocation) {
        guard location.speed > 2, !inFlight else { return }
        if let last = lastQuery {
            let moved = CLLocation(latitude: last.coordinate.latitude, longitude: last.coordinate.longitude).distance(from: location)
            guard moved > 200 || Date().timeIntervalSince(last.at) > 25 else { return }
        }
        lastQuery = (location.coordinate, Date())
        inFlight = true
        Task {
            let found = await Self.fetch(around: location.coordinate)
            inFlight = false
            // Sin respuesta del servidor se conserva el último; si la vía no tiene límite, se quita.
            if let found { limitKmh = found.limit }
        }
    }

    /// Aviso de voz al pasarse más de 5 km/h (una vez por minuto como máximo).
    func checkOverspeed(speedKmh: Double, unit: DistanceUnit, language: GameLanguage) {
        guard let limit = limitKmh, speedKmh > limit + 5, Date().timeIntervalSince(lastWarning) > 60 else { return }
        lastWarning = Date()
        let shown = unit.speed(speedKmh / 3.6), cap = unit.speed(limit / 3.6)
        NavigationEngine.shared.say(language.t("Vas a \(shown), el límite es \(cap).", "You're going \(shown), the limit is \(cap)."), .alert)
    }

    /// «50», «50 mph», «CO:urban» (sin número = desconocido).
    nonisolated static func parse(_ value: String) -> Double? {
        let digits = value.prefix { $0.isNumber }
        guard let number = Double(digits), number > 0, number < 200 else { return nil }
        return value.lowercased().contains("mph") ? number * 1.609 : number
    }

    private struct Response: Decodable {
        struct Element: Decodable { let tags: [String: String]? }
        let elements: [Element]
    }

    /// nil si el servidor no respondió; `limit` nil si la vía no tiene `maxspeed`.
    private struct Lookup { let limit: Double? }

    private static func fetch(around coordinate: CLLocationCoordinate2D) async -> Lookup? {
        let lat = String(format: "%.5f", coordinate.latitude), lng = String(format: "%.5f", coordinate.longitude)
        let query = "[out:json][timeout:10];way(around:25,\(lat),\(lng))[highway][maxspeed];out tags 3;"
        for host in ["https://overpass-api.de/api/interpreter", "https://maps.mail.ru/osm/tools/overpass/api/interpreter"] {
            guard let url = URL(string: host) else { continue }
            var request = URLRequest(url: url, timeoutInterval: 12)
            request.httpMethod = "POST"
            request.setValue("LetsGoMyCar/1.0 (iOS)", forHTTPHeaderField: "User-Agent")
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data(("data=" + (query.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")).utf8)
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let decoded = try? JSONDecoder().decode(Response.self, from: data) else { continue }
            let limit = decoded.elements.compactMap { $0.tags?["maxspeed"] }.compactMap(parse).first
            return Lookup(limit: limit)
        }
        return nil
    }
}
