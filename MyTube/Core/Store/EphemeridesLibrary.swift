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

    /// Las efemérides de una fecha (hoy por defecto), más recientes/ordenadas por año.
    static func items(on date: Date = Date(), config: LetsGoConfig) -> [Ephemeris] {
        let cal = Calendar.current
        let m = cal.component(.month, from: date), d = cal.component(.day, from: date)
        return all(from: config).filter { $0.month == m && $0.day == d }
            .sorted { ($0.year ?? 0) < ($1.year ?? 0) }
    }

    /// Texto largo del día ("Hoy, 9 de diciembre: …") para leer en voz alta.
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
