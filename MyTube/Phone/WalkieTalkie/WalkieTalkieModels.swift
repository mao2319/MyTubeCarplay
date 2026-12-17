import CoreLocation
import SwiftUI

// MARK: - Paleta del módulo

/// Colores propios del Radioteléfono (alto contraste, pensado para el carro).
enum RadioPalette {
    static let graphite = Color(hex: "#111820")
    static let slate = Color(hex: "#1C2833")
    static let card = Color(hex: "#22313F")
    static let green = Color(hex: "#20B879")
    static let orange = Color(hex: "#E99A35")
    static let red = Color(hex: "#E34D59")
    static let muted = Color.white.opacity(0.62)
}

// MARK: - Ciudades

struct RadioCity: Identifiable, Hashable {
    let id: String
    let name: String
    let latitude: Double
    let longitude: Double
    /// Radio aproximado del área metropolitana (km).
    let radiusKm: Double

    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }

    /// Ciudades con sala. En la Fase 5 se administran desde el portal.
    static let all: [RadioCity] = [
        .init(id: "bogota", name: "Bogotá", latitude: 4.6533, longitude: -74.0836, radiusKm: 35),
        .init(id: "medellin", name: "Medellín", latitude: 6.2442, longitude: -75.5812, radiusKm: 25),
        .init(id: "cali", name: "Cali", latitude: 3.4516, longitude: -76.5320, radiusKm: 22),
        .init(id: "barranquilla", name: "Barranquilla", latitude: 10.9685, longitude: -74.7813, radiusKm: 20),
        .init(id: "cartagena", name: "Cartagena", latitude: 10.3910, longitude: -75.4794, radiusKm: 18),
        .init(id: "bucaramanga", name: "Bucaramanga", latitude: 7.1193, longitude: -73.1227, radiusKm: 18),
        .init(id: "pereira", name: "Pereira", latitude: 4.8133, longitude: -75.6961, radiusKm: 15),
        .init(id: "manizales", name: "Manizales", latitude: 5.0703, longitude: -75.5138, radiusKm: 12),
        .init(id: "santamarta", name: "Santa Marta", latitude: 11.2408, longitude: -74.1990, radiusKm: 15),
        .init(id: "villavicencio", name: "Villavicencio", latitude: 4.1420, longitude: -73.6266, radiusKm: 15),
    ]

    /// Ciudad que contiene el punto (la más cercana dentro de su radio).
    static func containing(_ coordinate: CLLocationCoordinate2D) -> RadioCity? {
        let here = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        return all
            .map { ($0, CLLocation(latitude: $0.latitude, longitude: $0.longitude).distance(from: here)) }
            .filter { $0.1 <= $0.0.radiusKm * 1000 }
            .min { $0.1 < $1.1 }?.0
    }
}

// MARK: - Estados

enum RadioConnection: Equatable {
    case connecting, connected, reconnecting, offline

    var title: String {
        switch self {
        case .connecting: String(localized: "Conectando…")
        case .connected: String(localized: "Conectado")
        case .reconnecting: String(localized: "Reconectando…")
        case .offline: String(localized: "Sin conexión")
        }
    }

    var color: Color {
        switch self {
        case .connected: RadioPalette.green
        case .connecting, .reconnecting: RadioPalette.orange
        case .offline: RadioPalette.red
        }
    }
}

/// Estados del botón Push-to-Talk.
enum PTTState: Equatable {
    /// Libre para hablar.
    case idle
    /// Dedo puesto, esperando el tiempo mínimo para no activar por accidente.
    case pressing
    /// Hablando (el micrófono estaría abierto).
    case transmitting
    /// Otro conductor está hablando.
    case busy
    /// Pidió turno mientras otro hablaba.
    case queued
    case connecting
    case error
}

// MARK: - Conductores

struct RadioDriver: Identifiable, Hashable {
    let id: UUID
    var alias: String
    var avatar: String
    var vehicle: String
    var sharesLocation: Bool
    var coordinate: CLLocationCoordinate2D?
    var heading: Double = 0
    var isMe = false

    static func == (a: RadioDriver, b: RadioDriver) -> Bool {
        a.id == b.id && a.sharesLocation == b.sharesLocation && a.coordinate?.latitude == b.coordinate?.latitude
            && a.coordinate?.longitude == b.coordinate?.longitude && a.alias == b.alias
    }

    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

// MARK: - Reportes de voz

enum VoiceReportCategory: String, CaseIterable, Identifiable {
    case traffic, accident, hazard, blocked, closure, info

    var id: String { rawValue }

    var title: String {
        switch self {
        case .traffic: String(localized: "Tráfico")
        case .accident: String(localized: "Accidente")
        case .hazard: String(localized: "Peligro en la vía")
        case .blocked: String(localized: "Vía bloqueada")
        case .closure: String(localized: "Cierre vial")
        case .info: String(localized: "Información")
        }
    }

    /// Icono 3D: se reutilizan los de los reportes de Let's Go Maps.
    var imageName: String {
        switch self {
        case .traffic: "sub-traffic-heavy"
        case .accident: "report-accident"
        case .hazard: "report-hazard"
        case .blocked: "report-closure"
        case .closure: "sub-closure-works"
        case .info: "radio-info"
        }
    }

    /// Categoría a partir de lo dicho ("trancón en la 80" → tráfico). nil si no se reconoce.
    static func infer(from text: String) -> VoiceReportCategory? {
        let t = " " + GameText.normalize(text) + " "
        let table: [(VoiceReportCategory, [String])] = [
            (.accident, ["choque", "accidente", "estrellad", "volcad", "atropell", "crash", "accident"]),
            (.blocked, ["bloquead", "bloqueo", "manifestacion", "protesta", "paro", "blocked"]),
            (.closure, ["cierre", "cerrad", "obra", "desvio", "closed", "closure", "roadwork"]),
            (.hazard, ["hueco", "peligro", "derrumbe", "aceite", "inundad", "animal", "objeto", "hazard", "pothole"]),
            (.traffic, ["trancon", "tranco", "trafico", "congest", "lento", "pesado", "detenido", "traffic", "jam"]),
        ]
        return table.first { entry in entry.1.contains { t.contains($0) } }?.0
    }

    var color: Color {
        switch self {
        case .traffic: RadioPalette.orange
        case .accident, .blocked: RadioPalette.red
        case .hazard: Color(hex: "#F5B400")
        case .closure: Color(hex: "#FF7A1A")
        case .info: Color(hex: "#3D8BFF")
        }
    }
}

enum ReportVerification: Equatable {
    case unverified
    case confirmed(Int)

    var title: String {
        switch self {
        case .unverified: String(localized: "Sin confirmar")
        case .confirmed(let n): n == 1 ? String(localized: "Confirmado por 1 conductor") : String(localized: "Confirmado por \(n) conductores")
        }
    }
}

struct VoiceReport: Identifiable, Hashable {
    /// Id de la transmisión: uno por cada vez que se habla (evita duplicados al reconectar).
    let id: UUID
    let driverId: UUID
    let alias: String
    let avatar: String
    let city: String
    let date: Date
    /// Dónde se habló. Fijo: no se mueve aunque el conductor siga.
    let coordinate: CLLocationCoordinate2D?
    var category: VoiceReportCategory
    var transcript: String?
    var verification: ReportVerification = .unverified
    var confirmedByMe = false
    var duration: TimeInterval = 6
    /// Mi propio mensaje grabado en este iPhone (para escucharlo). Nunca se sube.
    var localAudio: URL? = nil

    static func == (a: VoiceReport, b: VoiceReport) -> Bool {
        a.id == b.id && a.category == b.category && a.verification == b.verification && a.confirmedByMe == b.confirmedByMe
    }

    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

extension Date {
    /// "hace 3 min", "hace 1 h".
    var radioAgo: String {
        let minutes = max(0, Int(Date().timeIntervalSince(self) / 60))
        if minutes < 1 { return String(localized: "ahora") }
        if minutes < 60 { return String(localized: "hace \(minutes) min") }
        return String(localized: "hace \(minutes / 60) h")
    }
}
