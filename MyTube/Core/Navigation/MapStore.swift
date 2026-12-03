import CoreLocation
import Foundation

/// Datos locales de Lets Go Map (en este iPhone): perfil, ajustes, Hogar, favoritos, historial y billetera.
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
    /// Manos libres: con el mapa abierto se escucha "Lets Go…" para dar órdenes por voz.
    @Published var handsFree: Bool { didSet { save(handsFree, "handsFree") } }
    /// Avisos de cámaras de velocidad (OpenStreetMap + comunidad).
    @Published var cameraAlerts: Bool { didSet { save(cameraAlerts, "cameraAlerts") } }
    /// Avisos de semáforos cercanos.
    @Published var trafficLightAlerts: Bool { didSet { save(trafficLightAlerts, "trafficLightAlerts") } }
    /// Vista inclinada detrás del vehículo (3D) o desde arriba (2D).
    @Published var map3D: Bool { didSet { save(map3D, "map3D") } }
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
        shareLocation = Self.read(Bool.self, "shareLocation", in: base) ?? true
        readCommunity = Self.read(Bool.self, "readCommunity", in: base) ?? true
        autoPlayAudio = Self.read(Bool.self, "autoPlayAudio", in: base) ?? true
        acceptedRules = Self.read(Bool.self, "acceptedRules", in: base) ?? false
        sharingNoticeShown = Self.read(Bool.self, "sharingNoticeShown", in: base) ?? false
        handsFree = Self.read(Bool.self, "handsFree", in: base) ?? true
        cameraAlerts = Self.read(Bool.self, "cameraAlerts", in: base) ?? true
        trafficLightAlerts = Self.read(Bool.self, "trafficLightAlerts", in: base) ?? false
        mapType = Self.read(MapType.self, "mapType", in: base) ?? .standard
        rainEffect = Self.read(Bool.self, "rainEffect", in: base) ?? true
        map3D = Self.read(Bool.self, "map3D", in: base) ?? true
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
