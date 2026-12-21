import CoreLocation
import Foundation
import MapKit

/// Datos locales de Let's Go Maps (en este iPhone): perfil, ajustes, Hogar, favoritos, historial y billetera.
@MainActor
final class MapStore: ObservableObject {
    static let shared = MapStore()

    @Published var profile: DriverProfile { didSet { save(profile, "profile") } }
    @Published var unit: DistanceUnit { didSet { save(unit, "unit") } }
    /// Compartir mi posición con otros conductores (desactivado por defecto).
    @Published var shareLocation: Bool { didSet { save(shareLocation, "shareLocation") } }
    /// Leer en voz alta reportes, mensajes y saludos cercanos.
    @Published var readCommunity: Bool { didSet { save(readCommunity, "readCommunity") } }
    /// Reproducir notas de voz de otros conductores al acercarse.
    @Published var autoPlayAudio: Bool { didSet { save(autoPlayAudio, "autoPlayAudio") } }
    /// Aceptó las normas de la comunidad (requisito para publicar).
    @Published var acceptedRules: Bool { didSet { save(acceptedRules, "acceptedRules") } }
    /// Manos libres: con el mapa abierto se escucha "Let's Go…" para dar órdenes por voz.
    @Published var handsFree: Bool { didSet { save(handsFree, "handsFree") } }
    /// Avisos de cámaras de velocidad (OpenStreetMap + comunidad).
    @Published var cameraAlerts: Bool { didSet { save(cameraAlerts, "cameraAlerts") } }
    /// Avisos de semáforos cercanos.
    @Published var trafficLightAlerts: Bool { didSet { save(trafficLightAlerts, "trafficLightAlerts") } }
    /// Vista inclinada detrás del vehículo (3D) o desde arriba (2D).
    @Published var map3D: Bool { didSet { save(map3D, "map3D") } }
    /// Qué dice la voz del mapa (como Waze).
    @Published var voiceMode: VoiceMode { didSet { save(voiceMode, "voiceMode") } }
    /// Día, noche o según la hora.
    @Published var appearance: MapAppearance { didSet { save(appearance, "appearance") } }
    /// Carro, moto, a pie, bicicleta o transporte público.
    @Published var travelMode: TravelMode { didSet { save(travelMode, "travelMode") } }
    /// Estándar, híbrido o satélite.
    @Published var mapType: MapType { didSet { save(mapType, "mapType") } }
    /// Gotas sutiles en el mapa cuando llueve.
    @Published var rainEffect: Bool { didSet { save(rainEffect, "rainEffect") } }
    /// Tráfico en vivo de Apple Maps sobre las vías.
    @Published var showTraffic: Bool { didSet { save(showTraffic, "showTraffic") } }
    /// Ya se le avisó que otros conductores lo ven (compartir viene activado).
    @Published var sharingNoticeShown: Bool { didSet { save(sharingNoticeShown, "sharingNoticeShown") } }

    @Published private(set) var home: SavedPlace?
    @Published private(set) var favorites: [SavedPlace] = []
    @Published private(set) var trips: [TripRecord] = []
    @Published private(set) var wallet = Wallet()
    @Published private(set) var blockedDrivers: Set<UUID> = []

    private let directory: URL

    init(directory: URL? = nil) {
        let base = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("letsgo-map", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        self.directory = base
        profile = Self.read(DriverProfile.self, "profile", in: base) ?? .random
        unit = Self.read(DistanceUnit.self, "unit", in: base) ?? (Locale.current.measurementSystem == .us ? .imperial : .metric)
        // Mostrarse a otros conductores: desactivado por defecto (consentimiento). Una sola vez se apaga para
        // quienes lo tenían activado de fábrica, y el mapa vuelve a preguntar.
        let consentAsked = Self.read(Bool.self, "shareConsentV2", in: base) ?? false
        shareLocation = consentAsked ? (Self.read(Bool.self, "shareLocation", in: base) ?? false) : false
        readCommunity = Self.read(Bool.self, "readCommunity", in: base) ?? true
        autoPlayAudio = Self.read(Bool.self, "autoPlayAudio", in: base) ?? true
        acceptedRules = Self.read(Bool.self, "acceptedRules", in: base) ?? false
        sharingNoticeShown = consentAsked ? (Self.read(Bool.self, "sharingNoticeShown", in: base) ?? false) : false
        if !consentAsked {
            Self.write(true, "shareConsentV2", in: base)
            Self.write(false, "shareLocation", in: base)
            Self.write(false, "sharingNoticeShown", in: base)
        }
        handsFree = Self.read(Bool.self, "handsFree", in: base) ?? true
        cameraAlerts = Self.read(Bool.self, "cameraAlerts", in: base) ?? true
        trafficLightAlerts = Self.read(Bool.self, "trafficLightAlerts", in: base) ?? false
        voiceMode = Self.read(VoiceMode.self, "voiceMode", in: base) ?? .all
        appearance = Self.read(MapAppearance.self, "appearance", in: base) ?? .automatic
        travelMode = Self.read(TravelMode.self, "travelMode", in: base) ?? .car
        mapType = Self.read(MapType.self, "mapType", in: base) ?? .standard
        rainEffect = Self.read(Bool.self, "rainEffect", in: base) ?? true
        // 2D por defecto. A quien ya tenía la app se le pasa a 2D una sola vez; si luego elige 3D, se respeta.
        let flatDefaultApplied = Self.read(Bool.self, "map2DDefault", in: base) ?? false
        map3D = flatDefaultApplied ? (Self.read(Bool.self, "map3D", in: base) ?? false) : false
        if !flatDefaultApplied {
            Self.write(true, "map2DDefault", in: base)
            Self.write(false, "map3D", in: base)
        }
        showTraffic = Self.read(Bool.self, "showTraffic", in: base) ?? true
        home = Self.read(SavedPlace.self, "home", in: base)
        favorites = Self.read([SavedPlace].self, "favorites", in: base) ?? []
        trips = Self.read([TripRecord].self, "trips", in: base) ?? []
        wallet = Self.read(Wallet.self, "wallet", in: base) ?? Wallet()
        blockedDrivers = Set(Self.read([UUID].self, "blocked", in: base) ?? [])
    }

    // MARK: - Lugares

    func setHome(_ place: SavedPlace) {
        var copy = place
        copy.isHome = true
        copy.name = String(localized: "Hogar")
        home = copy
        save(home, "home")
    }

    func addFavorite(_ place: SavedPlace) {
        guard !favorites.contains(where: { abs($0.latitude - place.latitude) < 0.0002 && abs($0.longitude - place.longitude) < 0.0002 }) else { return }
        favorites.insert(place, at: 0)
        save(favorites, "favorites")
    }

    func removeFavorite(_ id: UUID) {
        favorites.removeAll { $0.id == id }
        save(favorites, "favorites")
    }

    func isFavorite(_ coordinate: CLLocationCoordinate2D) -> Bool {
        favorites.contains { abs($0.latitude - coordinate.latitude) < 0.0002 && abs($0.longitude - coordinate.longitude) < 0.0002 }
    }

    // MARK: - Viajes y recompensas

    func saveTrip(_ trip: TripRecord) {
        trips.removeAll { $0.id == trip.id }
        trips.insert(trip, at: 0)
        if trips.count > 300 { trips.removeLast(trips.count - 300) }
        save(trips, "trips")
    }

    /// Borra todo el historial de viajes (pedido por el conductor).
    func clearTrips() {
        trips = []
        save(trips, "trips")
    }

    func deleteTrip(_ id: UUID) {
        trips.removeAll { $0.id == id }
        save(trips, "trips")
    }

    func collect(_ kind: Collectible.Kind) {
        switch kind {
        case .coin: wallet.coins += 1
        case .diamond: wallet.diamonds += 1
        }
        save(wallet, "wallet")
    }

    // MARK: - Viaje en curso (se conserva al cerrar el mapa o la app)

    struct ActiveTrip: Codable {
        var trip: TripRecord
        var destination: SavedPlace?
        /// Formato anterior (una sola parada).
        var stop: SavedPlace?
        var stops: [SavedPlace]?
    }

    var activeTrip: ActiveTrip? { Self.read(ActiveTrip.self, "activeTrip", in: directory) }

    func saveActive(_ active: ActiveTrip?) { save(active, "activeTrip") }

    // MARK: - Comunidad

    func block(_ driver: UUID) {
        blockedDrivers.insert(driver)
        save(Array(blockedDrivers), "blocked")
    }

    func unblockAll() {
        blockedDrivers = []
        save([UUID](), "blocked")
    }

    // MARK: - Archivos

    private func save<T: Encodable>(_ value: T?, _ name: String) {
        let url = directory.appendingPathComponent("\(name).json")
        if let value, let data = try? JSONEncoder().encode(value) {
            try? data.write(to: url, options: .atomic)
        } else {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private static func write<T: Encodable>(_ value: T, _ name: String, in directory: URL) {
        if let data = try? JSONEncoder().encode(value) {
            try? data.write(to: directory.appendingPathComponent("\(name).json"), options: .atomic)
        }
    }

    private static func read<T: Decodable>(_ type: T.Type, _ name: String, in directory: URL) -> T? {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent("\(name).json")) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}

enum MapType: String, Codable, CaseIterable, Identifiable {
    case standard, muted, hybrid, satellite
    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: String(localized: "Estándar")
        case .muted: String(localized: "Discreto")
        case .hybrid: String(localized: "Híbrido")
        case .satellite: String(localized: "Satélite")
        }
    }

    var symbol: String {
        switch self {
        case .standard: "map"
        case .muted: "map.fill"
        case .hybrid: "globe.americas"
        case .satellite: "globe.americas.fill"
        }
    }
}

enum VoiceMode: String, Codable, CaseIterable, Identifiable {
    /// Indicaciones, alertas, comunidad y respuestas.
    case all
    /// Indicaciones de la ruta y alertas de la vía (cámaras, reportes, ayuda).
    case alerts
    /// Silencio: solo responde cuando le hablas.
    case off
    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: String(localized: "Todo")
        case .alerts: String(localized: "Solo alertas")
        case .off: String(localized: "Silencio")
        }
    }

    var symbol: String {
        switch self {
        case .all: "speaker.wave.3.fill"
        case .alerts: "speaker.wave.1.fill"
        case .off: "speaker.slash.fill"
        }
    }

    func allows(_ kind: SpeechKind) -> Bool {
        switch self {
        case .all: true
        case .alerts: kind != .social && kind != .info
        case .off: kind == .requested
        }
    }
}

/// Para qué habla la voz.
enum SpeechKind {
    /// Indicaciones de la ruta.
    case navigation
    /// Cámaras, reportes y ayuda cerca.
    case alert
    /// Mensajes, notas de voz, saludos y estrellas.
    case social
    /// Resúmenes y novedades.
    case info
    /// Respuesta a algo que el conductor pidió.
    case requested
}

enum MapAppearance: String, Codable, CaseIterable, Identifiable {
    case automatic, day, night
    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic: String(localized: "Automático (según la hora)")
        case .day: String(localized: "Día")
        case .night: String(localized: "Noche")
        }
    }

    /// Automático: noche de 6 p. m. a 6 a. m.
    func isNight(at date: Date = Date()) -> Bool {
        switch self {
        case .day: return false
        case .night: return true
        case .automatic:
            let hour = Calendar.current.component(.hour, from: date)
            return hour >= 18 || hour < 6
        }
    }
}

enum TravelMode: String, Codable, CaseIterable, Identifiable {
    case car, moto, walk, bike, transit
    var id: String { rawValue }

    var title: String {
        switch self {
        case .car: String(localized: "Carro")
        case .moto: String(localized: "Moto")
        case .walk: String(localized: "A pie")
        case .bike: String(localized: "Bicicleta")
        case .transit: String(localized: "Transporte público")
        }
    }

    var symbol: String {
        switch self {
        case .car: "car.fill"
        case .moto: "motorcycle"
        case .walk: "figure.walk"
        case .bike: "bicycle"
        case .transit: "bus.fill"
        }
    }

    /// Apple calcula la ruta dentro de la app para carro, moto y a pie.
    var routesInApp: Bool { self == .car || self == .moto || self == .walk }

    var transportType: MKDirectionsTransportType {
        switch self {
        case .walk: .walking
        case .transit: .transit
        default: .automobile
        }
    }

    /// Bicicleta y transporte público (TransMilenio, SITP, metro…) se abren en Apple Maps.
    var appleMapsMode: String {
        switch self {
        case .bike: MKLaunchOptionsDirectionsModeCycling
        case .transit: MKLaunchOptionsDirectionsModeTransit
        case .walk: MKLaunchOptionsDirectionsModeWalking
        default: MKLaunchOptionsDirectionsModeDriving
        }
    }
}
