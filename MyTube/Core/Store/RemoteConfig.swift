import Foundation

/// Configuración que se administra en el portal (capitalgames.vercel.app/admin › Let's Go MyCar):
/// secciones visibles, apps activas e iconos de apps, navegación, radio, karaoke y juegos.
/// Llega a todos los iPhone sin publicar otra versión. Sin conexión se usa la última guardada.
struct LetsGoConfig: Codable, Equatable {
    struct Sections: Codable, Equatable {
        var apps = true
        var map = true
        var radio = true
        var karaoke = true
        var utilities = true
        var games = true
        var prayers = true
        var celebrations = true
        var onThisDay = true
        var race = true

        init() {}

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            apps = (try? c.decode(Bool.self, forKey: .apps)) ?? true
            map = (try? c.decode(Bool.self, forKey: .map)) ?? true
            radio = (try? c.decode(Bool.self, forKey: .radio)) ?? true
            karaoke = (try? c.decode(Bool.self, forKey: .karaoke)) ?? true
            utilities = (try? c.decode(Bool.self, forKey: .utilities)) ?? true
            games = (try? c.decode(Bool.self, forKey: .games)) ?? true
            prayers = (try? c.decode(Bool.self, forKey: .prayers)) ?? true
            celebrations = (try? c.decode(Bool.self, forKey: .celebrations)) ?? true
            onThisDay = (try? c.decode(Bool.self, forKey: .onThisDay)) ?? true
            race = (try? c.decode(Bool.self, forKey: .race)) ?? true
        }
    }

    struct AppRule: Codable, Equatable {
        var host: String
        var enabled: Bool
        /// URL del icono subido en el portal (opcional).
        var icon: String?
    }

    struct Icons: Codable, Equatable {
        var map: String?
        var radio: String?
        var karaoke: String?
    }

    /// Monedas y diamantes de Let's Go Maps (se administran en el portal).
    struct Rewards: Codable, Equatable {
        var enabled = false
        /// Metros entre recompensas.
        var spacing: Double = 300
        /// Una de cada N es un diamante.
        var diamondEvery = 5

        init() {}

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            enabled = (try? c.decode(Bool.self, forKey: .enabled)) ?? false
            spacing = min(10_000, max(100, (try? c.decode(Double.self, forKey: .spacing)) ?? 300))
            diamondEvery = min(100, max(1, (try? c.decode(Int.self, forKey: .diamondEvery)) ?? 5))
        }
    }

    /// Radioteléfono: minutos que duran los reportes de voz (30 por defecto; 5–240) y días que dura
    /// una sala privada antes de vencer (30 por defecto; 1–365; el servidor usa el mismo valor).
    struct Radio: Codable, Equatable {
        var reportMinutes = 30
        var roomDays = 30

        init() {}

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            reportMinutes = min(240, max(5, (try? c.decode(Int.self, forKey: .reportMinutes)) ?? 30))
            roomDays = min(365, max(1, (try? c.decode(Int.self, forKey: .roomDays)) ?? 30))
        }
    }

    /// Soporte: número de WhatsApp del botón de ayuda (administrable en el portal).
    struct Support: Codable, Equatable {
        static let defaultWhatsApp = "573016226348"
        static let defaultEmail = "mauricio.campos.oviedo@gmail.com"
        var whatsapp = Support.defaultWhatsApp
        /// Correo de «Soporte y sugerencias» (administrable en el portal).
        var email = Support.defaultEmail

        init() {}

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let digits = ((try? c.decode(String.self, forKey: .whatsapp)) ?? "").filter(\.isNumber)
            whatsapp = digits.count >= 8 ? digits : Support.defaultWhatsApp
            let mail = ((try? c.decode(String.self, forKey: .email)) ?? "").trimmingCharacters(in: .whitespaces)
            email = mail.contains("@") && mail.contains(".") ? mail : Support.defaultEmail
        }

        var emailURL: URL? { URL(string: "mailto:\(email)") }

        /// Chat de WhatsApp con un mensaje inicial.
        var chatURL: URL? {
            var components = URLComponents(string: "https://wa.me/\(whatsapp)")
            components?.queryItems = [URLQueryItem(name: "text", value: String(localized: "Hola, necesito ayuda con Let's Go MyCar."))]
            return components?.url
        }

        /// «+57 301 622 6348» para mostrar.
        var displayNumber: String {
            guard whatsapp.count == 12, whatsapp.hasPrefix("57") else { return "+" + whatsapp }
            let d = Array(whatsapp)
            return "+57 \(String(d[2..<5])) \(String(d[5..<8])) \(String(d[8..<12]))"
        }
    }

    /// Una canción festiva administrable (villancico o cumpleaños por país).
    /// Si `url` falta, la app abre una búsqueda por el título (como el karaoke). Así no se
    /// guarda ningún audio ni letra con derechos: el conductor la escucha desde el reproductor.
    struct CelebrationItem: Codable, Equatable {
        /// "villancico" o "cumpleanos".
        var kind: String
        var title: String
        /// País (para filtrar cumpleaños): nombre y, opcional, bandera emoji y código.
        var country: String?
        var flag: String?
        var countryCode: String?
        /// Enlace directo (opcional) que el admin puede configurar.
        var url: String?
    }

    /// Una efeméride administrable ("un día como hoy"): se muestra el día que coincide (mes/día).
    struct EphemerisItem: Codable, Equatable {
        var month: Int
        var day: Int
        var year: Int?
        var title: String
        /// "evento", "celebracion" o "efemeride".
        var kind: String?
        var country: String?
    }

    var version = 0
    var rewards = Rewards()
    var radio = Radio()
    var sections = Sections()
    var apps: [AppRule] = []
    var icons = Icons()
    /// Iconos por juego ("trivia" → URL).
    var games: [String: String] = [:]
    /// Lista administrable de villancicos y cumpleaños. Vacía = se usan las de la app.
    var celebrations: [CelebrationItem] = []
    /// Efemérides administrables. Vacía = se usan las de la app.
    var ephemerides: [EphemerisItem] = []
    var support = Support()

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = (try? c.decode(Int.self, forKey: .version)) ?? 0
        sections = (try? c.decode(Sections.self, forKey: .sections)) ?? Sections()
        apps = (try? c.decode([AppRule].self, forKey: .apps)) ?? []
        icons = (try? c.decode(Icons.self, forKey: .icons)) ?? Icons()
        games = (try? c.decode([String: String].self, forKey: .games)) ?? [:]
        rewards = (try? c.decode(Rewards.self, forKey: .rewards)) ?? Rewards()
        radio = (try? c.decode(Radio.self, forKey: .radio)) ?? Radio()
        celebrations = (try? c.decode([CelebrationItem].self, forKey: .celebrations)) ?? []
        ephemerides = (try? c.decode([EphemerisItem].self, forKey: .ephemerides)) ?? []
        support = (try? c.decode(Support.self, forKey: .support)) ?? Support()
    }
}

@MainActor
final class RemoteConfigStore: ObservableObject {
    static let shared = RemoteConfigStore()

    @Published private(set) var config: LetsGoConfig

    private let fileURL: URL

    private init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("letsgo-config.json")
        config = (try? Data(contentsOf: fileURL)).flatMap { try? JSONDecoder().decode(LetsGoConfig.self, from: $0) } ?? LetsGoConfig()
    }

    /// https://capitalgames.vercel.app/api/letsgo/config.json (junto a la API de contenido de juegos).
    nonisolated static var endpoint: URL {
        KnowledgeSync.baseURL.deletingLastPathComponent().appendingPathComponent("config.json")
    }

    func sync() async {
        guard let response = try? await URLSession.shared.data(from: Self.endpoint),
              (response.1 as? HTTPURLResponse)?.statusCode == 200,
              let loaded = try? JSONDecoder().decode(LetsGoConfig.self, from: response.0),
              loaded != config else { return }
        // Iconos cambiados: se borran los que ya no aplican para que se descarguen los nuevos.
        let changedIcons = loaded.apps.map(\.icon) != config.apps.map(\.icon) || loaded.icons != config.icons || loaded.games != config.games
        config = loaded
        try? response.0.write(to: fileURL, options: .atomic)
        if changedIcons { await prefetchIcons() }
    }

    /// Descarga los iconos configurados para que también estén listos en CarPlay.
    func prefetchIcons() async {
        let urls = config.apps.compactMap(\.icon) + [config.icons.map, config.icons.radio, config.icons.karaoke].compactMap { $0 } + Array(config.games.values)
        for url in urls.compactMap(URL.init(string:)) {
            _ = await IconProvider.shared.image(from: url)
        }
    }

    func reset() {
        config = LetsGoConfig()
        try? FileManager.default.removeItem(at: fileURL)
    }

    // MARK: - Reglas

    /// Regla del dominio: primero la exacta, luego la más específica (music.youtube.com antes que youtube.com).
    private func rule(for host: String) -> LetsGoConfig.AppRule? {
        let host = host.lowercased().replacingOccurrences(of: "www.", with: "")
        if let exact = config.apps.first(where: { $0.host.lowercased() == host }) { return exact }
        return config.apps
            .filter { host.hasSuffix("." + $0.host.lowercased()) }
            .max { $0.host.count < $1.host.count }
    }

    /// Una app desactivada en el portal no se muestra a ningún usuario.
    func isAllowed(_ app: LinkedApp) -> Bool {
        rule(for: app.host)?.enabled ?? true
    }

    func iconURL(forHost host: String) -> URL? {
        rule(for: host)?.icon.flatMap(URL.init(string:))
    }

    func sectionIconURL(_ section: HomeSection) -> URL? {
        let value: String? = switch section {
        case .map: config.icons.map
        case .radio: config.icons.radio
        case .karaoke: config.icons.karaoke
        }
        return value.flatMap(URL.init(string:))
    }

    func gameIconURL(_ kind: GameKind) -> URL? {
        config.games[kind.rawValue].flatMap(URL.init(string:))
    }
}

/// Secciones del inicio con icono propio.
enum HomeSection { case map, radio, karaoke }
