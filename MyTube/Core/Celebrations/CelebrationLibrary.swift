import Foundation

enum CelebrationKind: String, Sendable { case villancico, cumpleanos }

/// Una canción festiva que el conductor puede escuchar: un villancico de diciembre
/// o el «feliz cumpleaños» de un país. Se reproduce en el reproductor (como el karaoke);
/// la app no guarda audio ni letras con derechos.
struct Celebration: Identifiable, Equatable, Sendable {
    let id: String
    let kind: CelebrationKind
    let title: String
    /// País (solo cumpleaños), para el filtro.
    let country: String?
    let flag: String?
    let countryCode: String?
    /// Enlace directo configurado por el admin; si falta, se busca por el título.
    let url: URL?

    /// Lo que se busca en el reproductor cuando no hay enlace directo.
    var searchQuery: String {
        switch kind {
        case .villancico: return "\(title) villancico navidad"
        case .cumpleanos: return "\(title) cumpleaños feliz \(country ?? "")".trimmingCharacters(in: .whitespaces)
        }
    }
}

enum CelebrationLibrary {
    /// Nombres con los que el conductor abre la sección entera.
    static let sectionAliases: [String] = [
        "celebracion", "celebraciones", "fiesta", "fiestas", "festejo", "festejos",
        "celebrations", "celebration", "party",
    ]

    /// Abre directo los villancicos / los cumpleaños.
    static let villancicoAliases: [String] = ["villancico", "villancicos", "navidad", "cancion de navidad",
                                              "canciones de navidad", "christmas", "christmas carols", "carols"]
    // GameText.normalize conserva la ñ, así que se incluyen variantes con ñ y sin ñ
    // (el dictado puede devolver cualquiera de las dos).
    static let birthdayAliases: [String] = ["cumpleaños", "feliz cumpleaños", "cancion de cumpleaños",
                                            "cumpleaños feliz", "cumpleanos", "feliz cumpleanos",
                                            "cancion de cumpleanos", "cumpleanos feliz", "happy birthday"]

    // MARK: - Contenido por defecto (funciona sin tocar el portal)

    private static func slug(_ text: String) -> String {
        let base = GameText.normalize(text).replacingOccurrences(of: " ", with: "-")
        return base.filter { $0.isLetter || $0.isNumber || $0 == "-" }
    }

    static let villancicos: [Celebration] = [
        "Noche de Paz", "Los Peces en el Río", "Campana sobre Campana", "Mi Burrito Sabanero",
        "Tutaina", "Feliz Navidad", "Navidad Navidad", "A la Nanita Nana", "Vamos Pastorcitos", "Blanca Navidad",
    ].map { Celebration(id: "vil-\(slug($0))", kind: .villancico, title: $0, country: nil, flag: nil, countryCode: nil, url: nil) }

    /// Cumpleaños por país (el conductor filtra por el suyo).
    static let birthdays: [Celebration] = [
        birthday("Cumpleaños feliz", "Internacional", "🎂", "INT"),
        birthday("Cumpleaños feliz", "Colombia", "🇨🇴", "CO"),
        birthday("Ay, qué noche tan preciosa", "Venezuela", "🇻🇪", "VE"),
        birthday("Las Mañanitas", "México", "🇲🇽", "MX"),
        birthday("Parabéns pra você", "Brasil", "🇧🇷", "BR"),
        birthday("Cumpleaños feliz", "España", "🇪🇸", "ES"),
        birthday("Que los cumplas feliz", "Argentina", "🇦🇷", "AR"),
        birthday("Happy Birthday to You", "Estados Unidos", "🇺🇸", "US"),
        birthday("Cumpleaños feliz", "Perú", "🇵🇪", "PE"),
        birthday("Cumpleaños feliz", "Chile", "🇨🇱", "CL"),
        birthday("Cumpleaños feliz", "Ecuador", "🇪🇨", "EC"),
    ]

    private static func birthday(_ title: String, _ country: String, _ flag: String, _ code: String) -> Celebration {
        Celebration(id: "cum-\(code.lowercased())", kind: .cumpleanos, title: title,
                    country: country, flag: flag, countryCode: code, url: nil)
    }

    // MARK: - Resolución (usa la lista del portal si existe)

    static func items(from config: LetsGoConfig) -> [Celebration] {
        guard !config.celebrations.isEmpty else { return villancicos + birthdays }
        return config.celebrations.enumerated().map { index, item in
            let kind = CelebrationKind(rawValue: item.kind) ?? .cumpleanos
            let prefix = kind == .villancico ? "vil" : "cum"
            return Celebration(id: "\(prefix)-cfg-\(index)-\(slug(item.title))",
                               kind: kind, title: item.title, country: item.country,
                               flag: item.flag, countryCode: item.countryCode,
                               url: item.url.flatMap(URL.init(string:)))
        }
    }

    static func villancicos(from config: LetsGoConfig) -> [Celebration] {
        items(from: config).filter { $0.kind == .villancico }
    }

    static func birthdays(from config: LetsGoConfig) -> [Celebration] {
        items(from: config).filter { $0.kind == .cumpleanos }
    }

    /// Países disponibles para el filtro de cumpleaños, en orden de aparición.
    static func countries(from config: LetsGoConfig) -> [String] {
        var seen = Set<String>()
        return birthdays(from: config).compactMap { $0.country }.filter { seen.insert($0).inserted }
    }

    // MARK: - Voz

    /// Encuentra una celebración por su nombre dicho ("las mañanitas", "noche de paz").
    static func match(_ normalized: String) -> Celebration? {
        let padded = " \(normalized) "
        var best: (Celebration, Int)?
        for item in villancicos + birthdays {
            let names = [GameText.normalize(item.title)] + (item.country.map { [GameText.normalize($0)] } ?? [])
            for name in names where name.count >= 4 {
                if normalized == name { return item }
                if padded.contains(" \(name) ") || normalized.contains(name) {
                    if name.count > (best?.1 ?? 0) { best = (item, name.count) }
                }
            }
        }
        return best?.0
    }
}
