import Foundation

/// Una efeméride resuelta para mostrar ("un día como hoy").
struct Ephemeris: Identifiable, Equatable, Sendable {
    enum Kind: String { case evento, celebracion, efemeride }
    let id = UUID()
    let month: Int
    let day: Int
    let year: Int?
    let title: String
    let kind: Kind
    let country: String?

    var emoji: String {
        switch kind {
        case .celebracion: "🎉"
        case .evento: "📰"
        case .efemeride: "📜"
        }
    }

    static func == (a: Ephemeris, b: Ephemeris) -> Bool { a.id == b.id }
}

enum EphemeridesLibrary {
    static let sectionAliases: [String] = [
        "un dia como hoy", "dia como hoy", "efemerides", "efemeride", "que paso hoy", "que paso un dia como hoy",
        "on this day", "today in history", "this day in history",
    ]

    /// Semilla por defecto (el portal puede reemplazarla con muchos más datos).
    static let seed: [Ephemeris] = [
        e(1, 1, nil, "Año Nuevo", .celebracion),
        e(2, 14, nil, "Día de San Valentín", .celebracion),
        e(3, 8, nil, "Día Internacional de la Mujer", .celebracion),
        e(4, 22, 1970, "Primer Día de la Tierra", .efemeride),
        e(5, 1, nil, "Día del Trabajo", .celebracion),
        e(6, 5, nil, "Día Mundial del Medio Ambiente", .celebracion),
        e(7, 20, 1969, "El ser humano llega a la Luna (Apolo 11)", .evento),
        e(7, 20, 1810, "Grito de Independencia de Colombia", .efemeride, "Colombia"),
        e(8, 7, 1819, "Batalla de Boyacá", .efemeride, "Colombia"),
        e(9, 21, nil, "Día Internacional de la Paz", .celebracion),
        e(10, 12, 1492, "Encuentro de dos mundos", .efemeride),
        e(11, 20, nil, "Día Universal del Niño", .celebracion),
        e(12, 9, nil, "Día contra la Corrupción", .celebracion),
        e(12, 10, 1948, "Declaración Universal de los Derechos Humanos", .efemeride),
        e(12, 24, nil, "Nochebuena", .celebracion),
        e(12, 25, nil, "Navidad", .celebracion),
        e(12, 31, nil, "Fin de Año", .celebracion),
    ]

    private static func e(_ m: Int, _ d: Int, _ y: Int?, _ title: String, _ kind: Ephemeris.Kind, _ country: String? = nil) -> Ephemeris {
        Ephemeris(month: m, day: d, year: y, title: title, kind: kind, country: country)
    }

    static func all(from config: LetsGoConfig) -> [Ephemeris] {
        guard !config.ephemerides.isEmpty else { return seed }
        return config.ephemerides.map {
            Ephemeris(month: $0.month, day: $0.day, year: $0.year, title: $0.title,
                      kind: Ephemeris.Kind(rawValue: $0.kind ?? "efemeride") ?? .efemeride, country: $0.country)
        }
    }

    /// Las efemérides de una fecha (hoy por defecto): primero las del portal (o la semilla) y luego los hechos
    /// históricos del día de Wikipedia, para que ningún día quede vacío.
    @MainActor
    static func items(on date: Date = Date(), config: LetsGoConfig) -> [Ephemeris] {
        let cal = Calendar.current
        let m = cal.component(.month, from: date), d = cal.component(.day, from: date)
        let own = all(from: config).filter { $0.month == m && $0.day == d }
            .sorted { ($0.year ?? 0) < ($1.year ?? 0) }
        let known = Set(own.map { GameText.normalize($0.title) })
        let history = OnThisDayFeed.shared.cached(month: m, day: d).filter { !known.contains(GameText.normalize($0.title)) }
        return own + history
    }

    /// Texto largo del día ("Hoy, 9 de diciembre: …") para leer en voz alta.
    @MainActor
    static func spokenSummary(on date: Date = Date(), config: LetsGoConfig, lang: GameLanguage) -> String {
        let items = items(on: date, config: config)
        let dateText = date.formatted(.dateTime.day().month(.wide).locale(lang.locale))
        guard !items.isEmpty else {
            return lang.t("No tengo efemérides para hoy, \(dateText).", "I have no events for today, \(dateText).")
        }
        let list = items.map { item -> String in
            if let year = item.year { return "\(year): \(item.title)" }
            return item.title
        }.joined(separator: ". ")
        return lang.t("Un día como hoy, \(dateText): \(list).", "On this day, \(dateText): \(list).")
    }
}

/// Hechos del día de Wikipedia («Un día como hoy», contenido libre CC BY-SA) en el idioma de la app.
/// Se guardan por fecha para que el día funcione sin conexión una vez cargado.
@MainActor
final class OnThisDayFeed: ObservableObject {
    static let shared = OnThisDayFeed()
    @Published private(set) var items: [String: [Ephemeris]] = [:]
    @Published private(set) var failed = false

    private struct Payload: Decodable {
        struct Event: Decodable { let text: String?; let year: Int? }
        let selected: [Event]?
        let events: [Event]?
    }
    private struct Cached: Codable { let year: Int?; let title: String }

    private static func key(_ lang: GameLanguage, _ m: Int, _ d: Int) -> String { "\(lang == .es ? "es" : "en")-\(m)-\(d)" }

    func cached(month: Int, day: Int) -> [Ephemeris] {
        let key = Self.key(.current, month, day)
        if let found = items[key] { return found }
        if let data = try? Data(contentsOf: Self.file(key)),
           let saved = try? JSONDecoder().decode([Cached].self, from: data) {
            let list = saved.map { Ephemeris(month: month, day: day, year: $0.year, title: $0.title, kind: .evento, country: nil) }
            items[key] = list
            return list
        }
        return []
    }

    /// Descarga los hechos del día (si no están ya guardados).
    func load(on date: Date = Date()) async {
        let cal = Calendar.current
        let m = cal.component(.month, from: date), d = cal.component(.day, from: date)
        let lang = GameLanguage.current
        let key = Self.key(lang, m, d)
        guard cached(month: m, day: d).isEmpty else { return }
        let code = lang == .es ? "es" : "en"
        let path = String(format: "%02d/%02d", m, d)
        var events: [Payload.Event] = []
        for kind in ["selected", "events"] where events.count < 4 {
            guard let url = URL(string: "https://\(code).wikipedia.org/api/rest_v1/feed/onthisday/\(kind)/\(path)") else { continue }
            var request = URLRequest(url: url, timeoutInterval: 12)
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let payload = try? JSONDecoder().decode(Payload.self, from: data) else { continue }
            let found = (kind == "selected" ? payload.selected : payload.events) ?? []
            // De «events» (cientos) se toman los más recientes.
            events += kind == "selected" ? found : Array(found.sorted { ($0.year ?? 0) > ($1.year ?? 0) }.prefix(8))
        }
        failed = events.isEmpty
        guard !events.isEmpty else { return }
        var seen = Set<String>()
        let list: [Cached] = events.compactMap { event in
            guard let raw = event.text else { return nil }
            let title = Self.clean(raw)
            guard !title.isEmpty, seen.insert(title).inserted else { return nil }
            return Cached(year: event.year, title: title)
        }
        .sorted { ($0.year ?? 0) > ($1.year ?? 0) }
        .prefix(12)
        .map { $0 }
        if let data = try? JSONEncoder().encode(list) { try? data.write(to: Self.file(key), options: .atomic) }
        items[key] = list.map { Ephemeris(month: m, day: d, year: $0.year, title: $0.title, kind: .evento, country: nil) }
    }

    /// Quita «(en la imagen)», «(pictured)» y espacios de más.
    static func clean(_ text: String) -> String {
        var out = text.replacingOccurrences(of: #"\s*\((?:[^()]*(?:imagen|foto|pictured|fotografía)[^()]*)\)"#,
                                            with: "", options: [.regularExpression, .caseInsensitive])
        out = out.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func file(_ key: String) -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("onthisday-\(key).json")
    }
}
