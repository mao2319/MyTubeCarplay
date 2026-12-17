import Foundation

/// Lo que se puede abrir por voz ("Let's Go, abre YouTube"), Siri o Atajos.
enum LaunchTarget: Equatable, Hashable {
    case app(UUID)
    case radio
    case karaoke
    case game(GameKind)
    /// Let's Go Maps (navegación).
    case map
    /// Radioteléfono / Walkie-Talkie.
    case radioPhone
    /// Oraciones (Religión). `id` opcional abre y reza una oración concreta.
    case prayers(id: String?)
    /// Celebraciones (villancicos y cumpleaños). `id`: "villancicos"/"cumpleanos" (pestaña) o una canción.
    case celebrations(id: String?)
    /// "Un día como hoy" (efemérides).
    case onThisDay
    /// Carreras (cronómetro de ¼ de milla por GPS y retos).
    case race
    /// Buscar un servicio cerca en el mapa ("busca un montallantas").
    case service(ServiceKind)
    /// Calculadora, calendario, tiempo o brújula.
    case utility(UtilityKind)
    /// Ayuda SOS (pedir ayuda y, si quiere, un servicio) sin abrir el mapa.
    case sos

    @MainActor
    var title: String {
        switch self {
        case .app(let id): AppCatalogStore.shared.apps.first { $0.id == id }?.displayName ?? "App"
        case .radio: String(localized: "Emisoras")
        case .karaoke: GameKind.karaoke.title
        case .game(let kind): kind.title
        case .map: String(localized: "Let's Go Maps")
        case .radioPhone: String(localized: "Radio de conductores")
        case .prayers: String(localized: "Oraciones")
        case .celebrations: String(localized: "Celebraciones")
        case .onThisDay: String(localized: "Un día como hoy")
        case .race: String(localized: "Carreras")
        case .service(let service): service.title
        case .utility(let kind): kind.title
        case .sos: String(localized: "Ayuda SOS")
        }
    }

    /// Identificador estable para Siri / Atajos.
    var identifier: String {
        switch self {
        case .app(let id): "app:\(id.uuidString)"
        case .radio: "radio"
        case .karaoke: "karaoke"
        case .game(let kind): "game:\(kind.rawValue)"
        case .map: "map"
        case .radioPhone: "radiophone"
        case .prayers(let id): id.map { "prayers:\($0)" } ?? "prayers"
        case .celebrations(let id): id.map { "celebrations:\($0)" } ?? "celebrations"
        case .onThisDay: "onthisday"
        case .race: "race"
        case .service(let service): "service:\(service.rawValue)"
        case .utility(let kind): "utility:\(kind.rawValue)"
        case .sos: "sos"
        }
    }

    init?(identifier: String) {
        if identifier == "radio" { self = .radio; return }
        if identifier == "karaoke" { self = .karaoke; return }
        if identifier == "map" { self = .map; return }
        if identifier == "radiophone" { self = .radioPhone; return }
        if identifier == "prayers" { self = .prayers(id: nil); return }
        if identifier.hasPrefix("prayers:") { self = .prayers(id: String(identifier.dropFirst(8))); return }
        if identifier == "celebrations" { self = .celebrations(id: nil); return }
        if identifier.hasPrefix("celebrations:") { self = .celebrations(id: String(identifier.dropFirst(13))); return }
        if identifier == "onthisday" { self = .onThisDay; return }
        if identifier == "race" { self = .race; return }
        if identifier == "sos" { self = .sos; return }
        if identifier.hasPrefix("service:"), let service = ServiceKind(rawValue: String(identifier.dropFirst(8))) { self = .service(service); return }
        if identifier.hasPrefix("utility:"), let kind = UtilityKind(rawValue: String(identifier.dropFirst(8))) { self = .utility(kind); return }
        if identifier.hasPrefix("app:"), let id = UUID(uuidString: String(identifier.dropFirst(4))) { self = .app(id); return }
        if identifier.hasPrefix("game:"), let kind = GameKind(rawValue: String(identifier.dropFirst(5))) { self = .game(kind); return }
        return nil
    }

    /// Todos los destinos disponibles (apps activas, radio, karaoke y juegos).
    @MainActor
    static var all: [LaunchTarget] {
        AppCatalogStore.shared.visibleApps.map { .app($0.id) } + [.map, .radioPhone, .sos, .prayers(id: nil), .celebrations(id: nil), .onThisDay, .race, .radio, .karaoke] + UtilityKind.allCases.map { .utility($0) } + GameKind.games.map { .game($0) }
    }
}

/// Envía el destino a la pantalla correcta: CarPlay si está conectado (o si se pidió desde el auto), si no el iPhone.
@MainActor
final class LaunchRouter: ObservableObject {
    static let shared = LaunchRouter()

    /// Destino pendiente para el iPhone (lo abre el Home).
    @Published var pendingPhone: LaunchTarget?
    /// Pedido del asistente a Celebraciones ya abierta: "villancicos", "cumpleanos" o el id de una canción.
    @Published var celebrationRequest: String?

    func route(_ target: LaunchTarget, origin: KaraokePick.Origin? = nil) {
        let car = CarPlayCoordinator.shared
        let toCar = origin == .car || (origin == nil && car.isConnected)
        if toCar && car.isConnected {
            car.launch(target)
        } else {
            pendingPhone = target
        }
    }
}

/// Interpreta órdenes de voz en español o inglés.
enum LaunchCommand {
    static let fillers: [String] = [
        "lets go", "let s go", "hey go", "go", "lets", "oye", "hey", "por favor", "please",
        "abre el juego", "abrir el juego", "abre la app", "abrir la app", "abreme", "abre", "abrir", "pon", "poner", "ponme",
        "quiero jugar", "quiero escuchar", "quiero ver", "quiero", "jugar al", "jugar a", "jugar", "juega", "juego de", "juego",
        "reza conmigo", "recemos", "rezemos", "oremos", "reza", "rezar", "orar", "pray with me", "let s pray", "pray",
        "open the game", "open the app", "open", "play the game", "play", "start", "launch", "i want to", "game", "the", "el", "la", "al", "a",
    ]

    /// Normaliza y quita muletillas ("abre", "el", "play"…).
    static func strip(_ raw: String) -> String {
        var text = " " + GameText.normalize(raw) + " "
        for filler in fillers.sorted(by: { $0.count > $1.count }) {
            while text.contains(" \(filler) ") {
                text = text.replacingOccurrences(of: " \(filler) ", with: " ")
            }
        }
        return text.trimmingCharacters(in: .whitespaces)
    }

    static func parse(_ raw: String, apps: [LinkedApp]) -> LaunchTarget? {
        let normalized = GameText.normalize(raw)
        let paddedNorm = " \(normalized) "

        // Oraciones: "reza el padre nuestro" abre y reza esa oración; "abre/quiero oraciones" abre la sección.
        if let prayer = PrayerLibrary.match(normalized) {
            return .prayers(id: prayer.key)
        }
        if PrayerLibrary.sectionAliases.contains(where: { normalized == $0 || paddedNorm.contains(" \($0) ") || ($0.count >= 5 && normalized.contains($0)) }) {
            return .prayers(id: nil)
        }

        // Celebraciones: villancicos y cumpleaños. Las frases genéricas abren la pestaña;
        // un título concreto ("las mañanitas", "noche de paz") abre y lo pone.
        func hasCelebAlias(_ aliases: [String]) -> Bool {
            aliases.contains { normalized == $0 || paddedNorm.contains(" \($0) ") || ($0.count >= 5 && normalized.contains($0)) }
        }
        if hasCelebAlias(CelebrationLibrary.villancicoAliases) { return .celebrations(id: "villancicos") }
        if hasCelebAlias(CelebrationLibrary.birthdayAliases) { return .celebrations(id: "cumpleanos") }
        if let celebration = CelebrationLibrary.match(normalized) { return .celebrations(id: celebration.id) }
        if hasCelebAlias(CelebrationLibrary.sectionAliases) { return .celebrations(id: nil) }

        // "Un día como hoy" (efemérides).
        if EphemeridesLibrary.sectionAliases.contains(where: { normalized == $0 || paddedNorm.contains(" \($0) ") || ($0.count >= 6 && normalized.contains($0)) }) {
            return .onThisDay
        }

        // Carreras.
        if ["carreras", "carrera", "modo carrera", "cuarto de milla", "drag race", "piques", "pique", "racing", "race"].contains(where: {
            normalized == $0 || paddedNorm.contains(" \($0) ")
        }) {
            return .race
        }

        let query = strip(raw)
        guard !query.isEmpty else { return nil }
        // "busca un montallantas", "hotel cerca", "find a mechanic"
        if ["busca", "buscar", "buscame", "cerca", "find", "search", "nearest", "donde hay"].contains(where: { normalized.contains($0) }),
           let service = ServiceKind.match(normalized) {
            return .service(service)
        }

        var candidates: [(LaunchTarget, [String])] = []
        for app in apps {
            let host = app.host.replacingOccurrences(of: "www.", with: "").replacingOccurrences(of: "m.", with: "")
            let base = host.split(separator: ".").first.map(String.init) ?? host
            candidates.append((.app(app.id), [app.displayName, base] + Array(app.names.values)))
        }
        candidates.append((.radio, ["radio", "radio en vivo", "emisoras", "emisora", "estaciones", "live radio", "stations"]))
        candidates.append((.karaoke, GameKind.karaoke.aliases + [GameKind.karaoke.title]))
        candidates.append((.map, ["mapa", "mapas", "lets go map", "lets go maps", "navegacion", "navegar", "navegador", "gps", "map", "maps", "navigation"]))
        candidates.append((.radioPhone, ["radiotelefono", "radio telefono", "walkie talkie", "walkie", "walki", "radio de conductores", "radio conductores", "drivers radio", "driver radio", "drivers walkie talkie",
                                         "hablar con conductores", "radio de la ciudad", "push to talk"]))
        candidates.append((.sos, ["sos", "ayuda sos", "el sos", "activa el sos", "auxilio", "emergencia", "necesito ayuda", "pide ayuda",
                                  "pedir ayuda", "help me", "emergency", "i need help"]))
        for kind in UtilityKind.allCases {
            candidates.append((.utility(kind), kind.aliases))
        }
        for kind in GameKind.games {
            candidates.append((.game(kind), kind.aliases + [kind.title]))
        }

        // Coincidencia exacta primero, luego la más larga contenida en la frase.
        var best: (LaunchTarget, Int)?
        for (target, names) in candidates {
            for name in names.map(strip) where !name.isEmpty {
                if query == name { return target }
                if (" " + query + " ").contains(" " + name + " ") || (name.count >= 4 && query.contains(name)) {
                    if name.count > (best?.1 ?? 0) { best = (target, name.count) }
                }
            }
        }
        return best?.0
    }
}
