import CoreLocation
import Foundation

/// Ciudades guardadas en «Tiempo» (además de la ubicación actual), con su clima.
struct WeatherCity: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var latitude: Double
    var longitude: Double
    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
}

@MainActor
final class WeatherCities: ObservableObject {
    static let shared = WeatherCities()
    private static let key = "weather.cities"

    @Published private(set) var cities: [WeatherCity]
    @Published private(set) var reports: [UUID: WeatherReport] = [:]
    private var loadedAt = Date.distantPast

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode([WeatherCity].self, from: data) {
            cities = saved
        } else {
            cities = []
        }
    }

    /// Busca la ciudad por nombre y la guarda (si no estaba). Devuelve la ciudad o nil si no la encontró.
    @discardableResult
    func add(named name: String) async -> WeatherCity? {
        let query = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, let placemark = try? await CLGeocoder().geocodeAddressString(query).first,
              let location = placemark.location else { return nil }
        let title = placemark.locality ?? placemark.administrativeArea ?? query.capitalized
        if let existing = cities.first(where: { GameText.normalize($0.name) == GameText.normalize(title) }) { return existing }
        let city = WeatherCity(name: title, latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
        cities.append(city)
        save()
        reports[city.id] = await WeatherService.fetch(at: city.coordinate, place: city.name)
        return city
    }

    func remove(_ id: UUID) {
        cities.removeAll { $0.id == id }
        reports[id] = nil
        save()
    }

    /// Quita por nombre («quita Cali del clima»). Devuelve el nombre quitado.
    func remove(named name: String) -> String? {
        let wanted = GameText.normalize(name)
        guard let city = cities.first(where: { GameText.normalize($0.name).contains(wanted) || wanted.contains(GameText.normalize($0.name)) })
        else { return nil }
        remove(city.id)
        return city.name
    }

    /// Clima de todas (a lo sumo cada 10 minutos, salvo `force`).
    func refresh(force: Bool = false) async {
        guard force || Date().timeIntervalSince(loadedAt) > 600 || reports.count < cities.count else { return }
        loadedAt = Date()
        for city in cities {
            if let report = await WeatherService.fetch(at: city.coordinate, place: city.name) { reports[city.id] = report }
        }
    }

    /// «En tus ciudades: Medellín, 24 grados y despejado; Cali, 29 grados y con lluvia.»
    func spokenSummary(_ lang: GameLanguage) async -> String? {
        guard !cities.isEmpty else { return nil }
        await refresh()
        let parts = cities.prefix(4).compactMap { city -> String? in
            guard let report = reports[city.id] else { return nil }
            return lang.t("\(city.name), \(Int(report.temperature.rounded())) grados y \(WeatherReport.description(report.code, lang))",
                          "\(city.name), \(Int(report.temperature.rounded())) degrees and \(WeatherReport.description(report.code, lang))")
        }
        guard !parts.isEmpty else { return nil }
        return lang.t("En tus ciudades: ", "In your cities: ") + parts.joined(separator: "; ") + "."
    }

    private func save() {
        if let data = try? JSONEncoder().encode(cities) { UserDefaults.standard.set(data, forKey: Self.key) }
    }
}

/// «Agrega Medellín al clima», «añade Bogotá a mis ciudades del tiempo», «quita Cali del clima».
@MainActor
enum WeatherVoice {
    enum Command: Equatable { case add(String), remove(String) }

    static func command(in text: String) -> Command? {
        let padded = " \(text) "
        let mentions = [" clima", " tiempo", " mis ciudades", " weather", " my cities"].contains { padded.contains($0) }
        guard mentions else { return nil }
        for (verbs, make) in [(["agrega ", "agregar ", "anade ", "añade ", "adiciona ", "guarda ", "add "], Command.add),
                              (["quita ", "quitar ", "borra ", "elimina ", "remove ", "delete "], Command.remove)] {
            guard let verb = verbs.first(where: { text.hasPrefix($0) }) else { continue }
            var rest = String(text.dropFirst(verb.count))
            for tail in [" a mis ciudades del clima", " a mis ciudades del tiempo", " a mis ciudades", " al clima", " al tiempo", " del clima",
                         " del tiempo", " de mis ciudades", " to the weather", " to my cities", " from the weather", " from my cities"] {
                if let range = rest.range(of: tail) { rest = String(rest[..<range.lowerBound]) }
            }
            for lead in ["la ciudad de ", "la ciudad ", "the city of ", "the city "] where rest.hasPrefix(lead) {
                rest = String(rest.dropFirst(lead.count))
            }
            let name = rest.trimmingCharacters(in: .whitespaces)
            return name.isEmpty ? nil : make(name)
        }
        return nil
    }

    static func respond(to spoken: String, _ lang: GameLanguage) async -> String? {
        guard let command = command(in: GameText.normalize(spoken)) else { return nil }
        switch command {
        case .add(let name):
            guard let city = await WeatherCities.shared.add(named: name) else {
                return lang.t("No encontré «\(name)».", "I couldn't find “\(name)”.")
            }
            if let report = WeatherCities.shared.reports[city.id] {
                return lang.t("Agregué \(city.name) a tus ciudades. Ahora: \(Int(report.temperature.rounded())) grados y \(WeatherReport.description(report.code, lang)).",
                              "Added \(city.name) to your cities. Now: \(Int(report.temperature.rounded())) degrees and \(WeatherReport.description(report.code, lang)).")
            }
            return lang.t("Agregué \(city.name) a tus ciudades.", "Added \(city.name) to your cities.")
        case .remove(let name):
            guard let removed = WeatherCities.shared.remove(named: name) else {
                return lang.t("No tienes «\(name)» en tus ciudades.", "“\(name)” isn't in your cities.")
            }
            return lang.t("Quité \(removed) de tus ciudades.", "Removed \(removed) from your cities.")
        }
    }
}
