import CoreLocation
import Foundation
import MapKit

// MARK: - Vehículos

/// Vehículos que el conductor puede elegir para su marcador 3D en Let's Go Maps.
enum VehicleKind: String, CaseIterable, Identifiable, Codable, Sendable {
    // Autos
    case car, sportsCar, taxi, suv, jeep, pickup, van
    // Carga y pasajeros
    case bus, truck, semiTruck, tractor
    // Emergencia
    case police, ambulance, fireTruck
    // Dos ruedas
    case motorcycle, scooter, bicycle
    // Aire y espacio
    case airplane, helicopter, rocket, spaceship, ufo

    var id: String { rawValue }

    enum Group: String, CaseIterable {
        case cars, cargo, emergency, twoWheels, sky
        var title: String {
            switch self {
            case .cars: String(localized: "Autos")
            case .cargo: String(localized: "Carga y pasajeros")
            case .emergency: String(localized: "Emergencia")
            case .twoWheels: String(localized: "Dos ruedas")
            case .sky: String(localized: "Aire y espacio")
            }
        }
    }

    var group: Group {
        switch self {
        case .car, .sportsCar, .taxi, .suv, .jeep, .pickup, .van: .cars
        case .bus, .truck, .semiTruck, .tractor: .cargo
        case .police, .ambulance, .fireTruck: .emergency
        case .motorcycle, .scooter, .bicycle: .twoWheels
        case .airplane, .helicopter, .rocket, .spaceship, .ufo: .sky
        }
    }

    var title: String {
        switch self {
        case .car: String(localized: "Auto")
        case .sportsCar: String(localized: "Deportivo")
        case .taxi: String(localized: "Taxi")
        case .suv: String(localized: "Camioneta")
        case .jeep: String(localized: "Campero")
        case .pickup: String(localized: "Pickup")
        case .van: String(localized: "Van")
        case .bus: String(localized: "Bus")
        case .truck: String(localized: "Camión")
        case .semiTruck: String(localized: "Tractomula")
        case .tractor: String(localized: "Tractor")
        case .police: String(localized: "Patrulla")
        case .ambulance: String(localized: "Ambulancia")
        case .fireTruck: String(localized: "Bomberos")
        case .motorcycle: String(localized: "Moto")
        case .scooter: String(localized: "Scooter")
        case .bicycle: String(localized: "Bicicleta")
        case .airplane: String(localized: "Avión")
        case .helicopter: String(localized: "Helicóptero")
        case .rocket: String(localized: "Cohete")
        case .spaceship: String(localized: "Nave espacial")
        case .ufo: String(localized: "Ovni")
        }
    }

    /// Color de carrocería por defecto.
    var defaultColor: String {
        switch self {
        case .taxi: "#FFD60A"
        case .police: "#1C3FAA"
        case .ambulance: "#FFFFFF"
        case .fireTruck: "#D7261E"
        case .tractor: "#2E9E44"
        case .bus: "#FF9F0A"
        case .rocket: "#F2F2F7"
        case .spaceship: "#8E8E93"
        case .ufo: "#A2D9FF"
        case .airplane: "#F2F2F7"
        default: "#F23D5C"
        }
    }
}

/// Perfil del conductor: apodo, avatar y vehículo (anónimo, sin cuenta).
struct DriverProfile: Codable, Equatable {
    var nickname: String
    var avatar: String
    var vehicle: VehicleKind
    var colorHex: String
    /// Placa y marca: solo se guardan en este iPhone (pico y placa), no se comparten.
    var plate: String?
    var brand: String?

    /// Avatares 3D de conductor ("f:man"); los emojis siguen sirviendo.
    /// Avatares 3D (Microsoft Fluent Emoji, MIT), por grupos para el selector del garaje.
    static let avatarPeople = ["man", "woman", "person", "beard", "curly", "red", "curlyman", "blonde", "white", "bald", "older", "turban",
                               "man-ml", "man-m", "man-md", "man-d", "woman-ml", "woman-m", "woman-md", "woman-d",
                               "beard-md", "curly-d", "curlyman-d", "redman", "whitewoman", "baldwoman", "oldman", "oldwoman", "headscarf", "tuxedo"]
    static let avatarJobs = ["mechanic-m", "mechanic-w", "pilot-m", "pilot-w", "firefighter", "health-w", "health-m", "builder-m", "builder-w",
                             "farmer-m", "farmer-w", "cook-m", "cook-w", "tech-m", "tech-w", "office-m", "office-w", "teacher-w",
                             "student-m", "student-w", "scientist-m", "scientist-w", "artist-m", "artist-w", "singer-m", "singer-w",
                             "astronaut-m", "astronaut-w", "detective-m", "detective-w"]
    static let avatarFun = ["hero-m", "hero-w", "mage-m", "mage-w", "ninja", "prince", "princess", "santa", "cool", "cowboy", "starstruck",
                            "fox", "tiger", "lion", "panda", "dog", "cat", "monkey", "koala", "frog", "owl", "unicorn", "robot", "alien", "ghost"]
    static let driverAvatars = avatarPeople + avatarJobs + avatarFun

    static let avatars = ["😎", "🤠", "😀", "🧑‍🚀", "👩‍✈️", "🧑‍✈️", "🦸", "🦸‍♀️", "🧙", "🥷", "👨‍🔧", "👩‍🔧",
                          "🐶", "🐱", "🦊", "🐼", "🐯", "🦁", "🐸", "🐵", "🤖", "👽", "👻", "🎃"]
    static let colors = ["#F23D5C", "#FF9F0A", "#FFD60A", "#34C759", "#0A84FF", "#5E5CE6", "#BF5AF2",
                         "#FF375F", "#1C1C1E", "#8E8E93", "#F2F2F7", "#1C3FAA"]

    static var random: DriverProfile {
        let adjectives = ["Veloz", "Feliz", "Rayo", "Cóndor", "Puma", "Turbo", "Nube", "Lince", "Cometa", "Trueno"]
        return DriverProfile(nickname: "\(adjectives.randomElement()!)\(Int.random(in: 10...99))",
                             avatar: "f:" + driverAvatars.randomElement()!, vehicle: .car, colorHex: VehicleKind.car.defaultColor)
    }
}

// MARK: - Unidades

enum DistanceUnit: String, CaseIterable, Identifiable, Codable {
    /// Metros y kilómetros.
    case metric
    /// Pies y millas.
    case imperial

    var id: String { rawValue }

    var title: String {
        switch self {
        case .metric: String(localized: "Kilómetros y metros")
        case .imperial: String(localized: "Millas y pies")
        }
    }

    /// Texto corto para pantalla: "350 m", "2,4 km", "0,3 mi", "800 ft".
    func short(_ meters: CLLocationDistance) -> String {
        switch self {
        case .metric:
            if meters < 1000 { return "\(Int((meters / 10).rounded()) * 10) m" }
            return String(format: "%.1f km", meters / 1000).replacingOccurrences(of: ".", with: Locale.current.decimalSeparator ?? ",")
        case .imperial:
            let feet = meters * 3.28084
            if feet < 1000 { return "\(Int((feet / 10).rounded()) * 10) ft" }
            return String(format: "%.1f mi", meters / 1609.34).replacingOccurrences(of: ".", with: Locale.current.decimalSeparator ?? ",")
        }
    }

    /// Texto para la voz del asistente: "a 400 metros", "a 2,5 kilómetros", "a media milla".
    func spoken(_ meters: CLLocationDistance, language: GameLanguage) -> String {
        switch self {
        case .metric:
            if meters < 1000 {
                let rounded = max(50, Int((meters / 50).rounded()) * 50)
                return language.t("\(rounded) metros", "\(rounded) meters")
            }
            let km = (meters / 100).rounded() / 10
            let text = km == km.rounded() ? "\(Int(km))" : String(format: "%.1f", km)
            return language.t("\(text.replacingOccurrences(of: ".", with: ",")) kilómetros", "\(text) kilometers")
        case .imperial:
            let miles = meters / 1609.34
            if miles < 0.2 {
                let feet = max(100, Int((meters * 3.28084 / 100).rounded()) * 100)
                return language.t("\(feet) pies", "\(feet) feet")
            }
            let rounded = (miles * 10).rounded() / 10
            let text = rounded == rounded.rounded() ? "\(Int(rounded))" : String(format: "%.1f", rounded)
            return language.t("\(text.replacingOccurrences(of: ".", with: ",")) millas", "\(text) miles")
        }
    }

    /// Velocidad: km/h o mph desde m/s.
    func speed(_ metersPerSecond: CLLocationSpeed) -> Int {
        let value = max(0, metersPerSecond) * (self == .metric ? 3.6 : 2.23694)
        return Int(value.rounded())
    }

    var speedLabel: String { self == .metric ? "km/h" : "mph" }
}

// MARK: - Lugares, viajes y recompensas

struct SavedPlace: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var address: String
    var latitude: Double
    var longitude: Double
    var isHome = false

    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }

    init(name: String, address: String, coordinate: CLLocationCoordinate2D, isHome: Bool = false) {
        self.name = name
        self.address = address
        latitude = coordinate.latitude
        longitude = coordinate.longitude
        self.isHome = isHome
    }

    init(item: MKMapItem) {
        self.init(name: item.name ?? String(localized: "Lugar"), address: item.placemark.title ?? "", coordinate: item.placemark.coordinate)
    }

    var mapItem: MKMapItem {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        item.name = name
        return item
    }
}

struct TripRecord: Codable, Identifiable, Equatable {
    var id = UUID()
    var startedAt: Date
    var endedAt: Date?
    var startName: String
    var endName: String?
    var startLatitude: Double
    var startLongitude: Double
    var endLatitude: Double?
    var endLongitude: Double?
    var distanceMeters: Double = 0
    var maxSpeed: Double = 0
    var coins = 0
    var diamonds = 0
    var vehicle: VehicleKind = .car
    /// Destino que se buscaba (aunque el viaje termine antes de llegar).
    var plannedName: String?
    var plannedLatitude: Double?
    var plannedLongitude: Double?
    /// Llegó al destino.
    var arrived: Bool?

    var plannedPlace: SavedPlace? {
        guard let plannedLatitude, let plannedLongitude else { return nil }
        return SavedPlace(name: plannedName ?? String(localized: "Destino"), address: "", coordinate: .init(latitude: plannedLatitude, longitude: plannedLongitude))
    }

    var duration: TimeInterval { (endedAt ?? Date()).timeIntervalSince(startedAt) }

    var averageSpeed: Double {
        let seconds = duration
        return seconds > 0 ? distanceMeters / seconds : 0
    }
}

/// Moneda o diamante para recoger en el camino.
struct Collectible: Identifiable, Equatable {
    enum Kind: String { case coin, diamond }
    let id = UUID()
    let kind: Kind
    let coordinate: CLLocationCoordinate2D

    static func == (a: Collectible, b: Collectible) -> Bool { a.id == b.id }
}

struct Wallet: Codable, Equatable {
    var coins = 0
    var diamonds = 0
}

// MARK: - Reportes en la vía (inspirados en las categorías habituales de apps de tráfico)

/// Servicio que se puede pedir con una solicitud de ayuda. Lo atienden proveedores registrados.
enum HelpService: String, CaseIterable, Identifiable, Codable, Sendable {
    case tow, ambulance, police, mechanicCar, mechanicMoto

    var id: String { rawValue }

    var title: String {
        switch self {
        case .tow: String(localized: "Grúa")
        case .ambulance: String(localized: "Ambulancia")
        case .police: String(localized: "Policía")
        case .mechanicCar: String(localized: "Taller de carro")
        case .mechanicMoto: String(localized: "Taller de moto")
        }
    }

    /// Ícono Fluent 3D (HelpIcons).
    var imageName: String { "help-svc-\(rawValue)" }

    /// Ambulancia y policía: la app no reemplaza a la línea de emergencias.
    var isEmergency: Bool { self == .ambulance || self == .police }

    /// Servicio sugerido según lo que pasó y el vehículo.
    static func suggested(for subtype: String?, vehicle: VehicleKind) -> HelpService? {
        let mechanic: HelpService = [.motorcycle, .scooter].contains(vehicle) ? .mechanicMoto : .mechanicCar
        switch subtype {
        case "accident", "medical": return .ambulance
        case "suspicious": return .police
        case "noStart", "stranded", "overheated": return .tow
        case "battery", "flatTire": return mechanic
        default: return nil
        }
    }

    /// "pide una grúa", "necesito una ambulancia", "llama a la policía", "un mecánico de moto".
    /// Qué pasó, dicho con palabras («me pinché», «tuve un choque», «no prende»): el subtipo de ayuda.
    static func situation(in text: String) -> String? {
        let padded = " \(text) "
        func has(_ words: [String]) -> Bool { words.contains { padded.contains($0) } }
        if has(["herido", "herida", "heridos", "medic", "infarto", "desmay", "sangr", "injured", "medical"]) { return "medical" }
        if has(["sospechos", "me siguen", "me estan siguiendo", "me quieren robar", "asalto", "atraco", "suspicious", "following me"]) {
            return "suspicious"
        }
        if has(["accidente", "choque", "chocamos", "me chocaron", "estrell", "crash", "accident"]) { return "accident" }
        if has(["pinch", "llanta", "neumatico", "flat tire"]) { return "flatTire" }
        if has(["bateria", "battery"]) { return "battery" }
        if has(["no prende", "no arranca", "no enciende", "won t start"]) { return "noStart" }
        if has(["gasolina", "combustible", "sin gas", "fuel", "gas"]) { return "noFuel" }
        if has(["recalent", "temperatura", "overheat"]) { return "overheated" }
        if has(["varado", "varada", "vare", "stranded", "stuck"]) { return "stranded" }
        return nil
    }

    static func requested(in text: String) -> HelpService? {
        if ["grua", "remolque", "tow truck"].contains(where: { text.contains($0) }) { return .tow }
        if ["ambulancia", "ambulance"].contains(where: { text.contains($0) }) { return .ambulance }
        if ["policia", "patrulla", "police"].contains(where: { text.contains($0) }) { return .police }
        let mechanic = ["mecanico", "taller", "mechanic"].contains(where: { text.contains($0) })
        if mechanic, ["moto", "motorcycle"].contains(where: { text.contains($0) }) { return .mechanicMoto }
        if mechanic { return .mechanicCar }
        return nil
    }
}

enum IncidentKind: String, CaseIterable, Identifiable, Codable {
    case traffic, police, accident, hazard, weather, camera, closure, roadside, help, suspicious, trafficLight
    var id: String { rawValue }

    var title: String {
        switch self {
        case .traffic: String(localized: "Tráfico")
        case .police: String(localized: "Policía")
        case .accident: String(localized: "Accidente")
        case .hazard: String(localized: "Peligro")
        case .weather: String(localized: "Clima")
        case .camera: String(localized: "Cámara")
        case .closure: String(localized: "Vía cerrada")
        case .roadside: String(localized: "Ayuda en la vía")
        case .help: String(localized: "Necesita ayuda")
        case .suspicious: String(localized: "Riesgo de seguridad")
        case .trafficLight: String(localized: "Semáforo")
        }
    }

    var symbol: String {
        switch self {
        case .traffic: "car.2.fill"
        case .police: "shield.lefthalf.filled"
        case .accident: "car.side.rear.and.collision.and.car.side.front"
        case .hazard: "exclamationmark.triangle.fill"
        case .weather: "cloud.heavyrain.fill"
        case .camera: "camera.fill"
        case .closure: "xmark.octagon.fill"
        case .roadside: "wrench.and.screwdriver.fill"
        case .help: "sos"
        case .suspicious: "shield.lefthalf.filled.trianglebadge.exclamationmark"
        case .trafficLight: "light.beacon.max.fill"
        }
    }

    var colorHex: String {
        switch self {
        case .traffic: "#FF453A"
        case .police: "#0A84FF"
        case .accident: "#FF9F0A"
        case .hazard: "#FFD60A"
        case .weather: "#64D2FF"
        case .camera: "#8E8E93"
        case .closure: "#D7261E"
        case .roadside: "#34C759"
        case .help: "#FF3B30"
        case .suspicious: "#8E44AD"
        case .trafficLight: "#FF9F0A"
        }
    }

    /// Subtipos (como en las apps de tráfico más usadas).
    var subtypes: [(id: String, title: String)] {
        switch self {
        case .traffic: [("normal", String(localized: "Normal")), ("moderate", String(localized: "Moderado")), ("heavy", String(localized: "Pesado")), ("standstill", String(localized: "Detenido"))]
        case .police: [("visible", String(localized: "Visible")), ("hidden", String(localized: "Escondida")), ("checkpoint", String(localized: "Retén"))]
        case .accident: [("minor", String(localized: "Leve")), ("major", String(localized: "Grave")), ("otherSide", String(localized: "Al otro lado"))]
        case .hazard: [("pothole", String(localized: "Hueco")), ("object", String(localized: "Objeto en la vía")), ("construction", String(localized: "Obras")),
                       ("stoppedVehicle", String(localized: "Vehículo detenido")), ("animal", String(localized: "Animal en la vía")), ("brokenLight", String(localized: "Semáforo dañado"))]
        case .weather: [("flood", String(localized: "Inundación")), ("fog", String(localized: "Niebla")), ("heavyRain", String(localized: "Lluvia fuerte")),
                        ("hail", String(localized: "Granizo")), ("ice", String(localized: "Hielo"))]
        case .camera: [("speed", String(localized: "De velocidad")), ("redLight", String(localized: "De semáforo")), ("fotomulta", String(localized: "Fotomulta"))]
        case .closure: [("works", String(localized: "Por obras")), ("accident", String(localized: "Por accidente")), ("event", String(localized: "Por evento"))]
        case .roadside: [("flatTire", String(localized: "Llanta pinchada")), ("noStart", String(localized: "No prende")),
                         ("stranded", String(localized: "Vehículo varado")), ("battery", String(localized: "Batería descargada")),
                         ("overheated", String(localized: "Se recalentó")), ("noFuel", String(localized: "Sin gasolina")),
                         ("medical", String(localized: "Emergencia médica")), ("other", String(localized: "Otra ayuda"))]
        case .help: [("flatTire", String(localized: "Estoy pinchado")), ("stranded", String(localized: "Estoy varado")), ("battery", String(localized: "Sin batería")),
                     ("noStart", String(localized: "No prende")), ("noFuel", String(localized: "Sin gasolina")), ("overheated", String(localized: "Recalentado")),
                     ("accident", String(localized: "Accidente")), ("medical", String(localized: "Emergencia médica")),
                     ("suspicious", String(localized: "Actividad sospechosa")),
                     ("other", String(localized: "Otra ayuda"))]
        // Sin describir personas (evita señalamientos): solo el riesgo y el lugar.
        case .suspicious: [("person", String(localized: "Zona insegura")), ("robbery", String(localized: "Robo reciente")),
                           ("trafficLightRobbery", String(localized: "Atracos en semáforo"))]
        case .trafficLight: [("off", String(localized: "Apagado")), ("blinking", String(localized: "Intermitente")), ("broken", String(localized: "Dañado"))]
        }
    }

    func subtypeTitle(_ id: String?) -> String? {
        subtypes.first { $0.id == id }?.title
    }

    /// Frase para la voz: "policía", "un hueco"…
    func spokenName(_ subtype: String?, language: GameLanguage) -> String {
        if let title = subtypeTitle(subtype) { return "\(self.title.lowercased()): \(title.lowercased())" }
        return self.title.lowercased()
    }
}

/// Lo que se fija en el mapa por 1 hora: reportes, mensajes y notas de voz.
struct MapPin: Codable, Identifiable, Equatable {
    enum Kind: String, Codable { case incident, chat, audio }

    let id: UUID
    let authorId: UUID
    let authorName: String
    let authorAvatar: String
    let kind: Kind
    let incident: IncidentKind?
    let subtype: String?
    let body: String?
    let audioPath: String?
    let latitude: Double
    let longitude: Double
    let createdAt: Date
    let expiresAt: Date
    var confirmations: Int
    var dismissals: Int
    /// Solicitud de ayuda urgente.
    var urgent: Bool?
    /// Radio de una zona poco segura (metros).
    var radiusMeters: Int?
    /// Servicio pedido con la solicitud de ayuda (texto crudo: un valor nuevo del servidor no rompe la lectura).
    var serviceRaw: String?
    /// Proveedor que tomó el servicio.
    var providerId: UUID?

    var service: HelpService? { serviceRaw.flatMap(HelpService.init(rawValue:)) }

    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }

    /// Reporte de zona poco segura: se dibuja como círculo y las rutas la evitan.
    var isUnsafeZone: Bool { kind == .incident && incident == .suspicious }
    var zoneRadius: CLLocationDistance { CLLocationDistance(radiusMeters ?? 300) }

    /// Radio sugerido según el tipo de zona insegura.
    static func zoneRadius(for subtype: String?) -> Int {
        switch subtype {
        case "trafficLightRobbery": 150   // un semáforo
        case "robbery": 250
        default: 400                      // zona insegura en general
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, kind, incident, subtype, body, latitude, longitude, confirmations, dismissals, urgent
        case radiusMeters = "radius_m", serviceRaw = "service", providerId = "provider_id"
        case authorId = "author_id", authorName = "author_name", authorAvatar = "author_avatar"
        case audioPath = "audio_path", createdAt = "created_at", expiresAt = "expires_at"
    }

    /// Otros conductores pueden responder con texto o voz.
    var allowsReplies: Bool { true }

    var minutesLeft: Int { max(0, Int(expiresAt.timeIntervalSinceNow / 60)) }
}

/// Respuesta (texto o voz) a una solicitud de ayuda, mensaje o nota de voz.
struct HelpMessage: Codable, Identifiable, Equatable {
    let id: UUID
    let pinId: UUID
    let authorId: UUID
    let authorName: String
    let authorAvatar: String
    let body: String?
    var audioPath: String?
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, body
        case pinId = "pin_id", authorId = "author_id", authorName = "author_name", authorAvatar = "author_avatar", audioPath = "audio_path", createdAt = "created_at"
    }
}

/// Otro conductor cercano que comparte su posición.
struct NearbyDriver: Codable, Identifiable, Equatable {
    let id: UUID
    let nickname: String
    let avatar: String
    let vehicle: VehicleKind
    let colorHex: String
    let latitude: Double
    let longitude: Double
    let heading: Double
    let speed: Double
    /// SOS en vivo: este conductor pidió ayuda (datos opcionales que decidió compartir).
    var sos: Bool = false
    var sosMessage: String?
    var sosPlate: String?
    var sosHelpers: Int = 0

    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }

    enum CodingKeys: String, CodingKey {
        case id, nickname, avatar, vehicle, latitude, longitude, heading, speed, sos
        case colorHex = "color"
        case sosMessage = "sos_message", sosPlate = "sos_plate", sosHelpers = "sos_helpers"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        nickname = (try? c.decode(String.self, forKey: .nickname)) ?? "?"
        avatar = (try? c.decode(String.self, forKey: .avatar)) ?? "🙂"
        vehicle = (try? c.decode(VehicleKind.self, forKey: .vehicle)) ?? .car
        colorHex = (try? c.decode(String.self, forKey: .colorHex)) ?? "#F23D5C"
        latitude = try c.decode(Double.self, forKey: .latitude)
        longitude = try c.decode(Double.self, forKey: .longitude)
        heading = (try? c.decode(Double.self, forKey: .heading)) ?? 0
        speed = (try? c.decode(Double.self, forKey: .speed)) ?? 0
        sos = (try? c.decode(Bool.self, forKey: .sos)) ?? false
        sosMessage = try? c.decodeIfPresent(String.self, forKey: .sosMessage)
        sosPlate = try? c.decodeIfPresent(String.self, forKey: .sosPlate)
        sosHelpers = (try? c.decode(Int.self, forKey: .sosHelpers)) ?? 0
    }
}

/// Saludo recibido de otro conductor.
struct Greeting: Codable, Identifiable, Equatable {
    let id: UUID
    let fromId: UUID
    let fromName: String
    let fromAvatar: String
    let emoji: String
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, emoji
        case fromId = "from_id", fromName = "from_name", fromAvatar = "from_avatar", createdAt = "created_at"
    }

    static let options: [(emoji: String, es: String, en: String)] = [
        ("👋", "Hola", "Hi"), ("👍", "Buen viaje", "Safe trip"), ("🚗", "¡Cuidado en la vía!", "Careful on the road!"),
        ("😄", "¡Saludos!", "Greetings!"), ("❤️", "Un abrazo", "Hugs"), ("🙏", "Gracias", "Thanks"),
    ]
}

/// Servicios que se pueden buscar cerca.
enum ServiceKind: String, CaseIterable, Identifiable, Sendable {
    case gasStation, evCharger, restroom, tireRepair, mechanic, carWash, parking, tow,
         restaurant, fastFood, pizza, cafe, bakery, bar, supermarket, mall, hotel, motel,
         bank, atm, airport, busStation, cinema, hospital, pharmacy, police,
         amusementPark, university, school, stadium, hardwareStore, butcher, produce,
         empanadas, gym, sports, iceCream, donuts, cakes

    var id: String { rawValue }

    /// Todos los servicios ordenados alfabéticamente por su nombre (para la lista del mapa).
    static var sortedByTitle: [ServiceKind] {
        allCases.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    var title: String {
        switch self {
        case .restroom: String(localized: "Baño")
        case .tireRepair: String(localized: "Montallantas")
        case .mechanic: String(localized: "Taller mecánico")
        case .gasStation: String(localized: "Gasolinera")
        case .evCharger: String(localized: "Cargador eléctrico")
        case .hotel: String(localized: "Hotel")
        case .motel: String(localized: "Motel")
        case .restaurant: String(localized: "Restaurante")
        case .parking: String(localized: "Parqueadero")
        case .carWash: String(localized: "Lavadero")
        case .hospital: String(localized: "Hospital")
        case .pharmacy: String(localized: "Farmacia")
        case .atm: String(localized: "Cajero")
        case .tow: String(localized: "Grúa")
        case .police: String(localized: "Policía")
        case .fastFood: String(localized: "Comida rápida")
        case .pizza: String(localized: "Pizza")
        case .cafe: String(localized: "Cafetería")
        case .bakery: String(localized: "Panadería")
        case .bar: String(localized: "Bares")
        case .supermarket: String(localized: "Supermercado")
        case .mall: String(localized: "Centro comercial")
        case .bank: String(localized: "Banco")
        case .airport: String(localized: "Aeropuerto")
        case .busStation: String(localized: "Terminal de buses")
        case .cinema: String(localized: "Cine")
        case .amusementPark: String(localized: "Parque de diversiones")
        case .university: String(localized: "Universidad")
        case .school: String(localized: "Colegio")
        case .stadium: String(localized: "Estadio")
        case .hardwareStore: String(localized: "Ferretería")
        case .butcher: String(localized: "Carnicería")
        case .produce: String(localized: "Frutas y verduras")
        case .empanadas: String(localized: "Empanadas")
        case .gym: String(localized: "Gimnasio")
        case .sports: String(localized: "Deportes")
        case .iceCream: String(localized: "Heladería")
        case .donuts: String(localized: "Donas")
        case .cakes: String(localized: "Tortas")
        }
    }

    var symbol: String {
        switch self {
        case .restroom: "toilet.fill"
        case .tireRepair: "circle.circle.fill"
        case .mechanic: "wrench.and.screwdriver.fill"
        case .gasStation: "fuelpump.fill"
        case .evCharger: "bolt.car.fill"
        case .hotel: "bed.double.fill"
        case .motel: "bed.double.circle.fill"
        case .restaurant: "fork.knife"
        case .parking: "parkingsign"
        case .carWash: "bubbles.and.sparkles.fill"
        case .hospital: "cross.case.fill"
        case .pharmacy: "pills.fill"
        case .atm: "banknote.fill"
        case .tow: "truck.box.fill"
        case .police: "shield.lefthalf.filled"
        case .fastFood: "takeoutbag.and.cup.and.straw.fill"
        case .pizza: "fork.knife"
        case .cafe: "cup.and.saucer.fill"
        case .bakery: "birthday.cake.fill"
        case .bar: "wineglass.fill"
        case .supermarket: "cart.fill"
        case .mall: "bag.fill"
        case .bank: "building.columns.fill"
        case .airport: "airplane.departure"
        case .busStation: "bus.fill"
        case .cinema: "film.fill"
        case .amusementPark: "ferriswheel"
        case .university: "graduationcap.fill"
        case .school: "building.2.fill"
        case .stadium: "sportscourt.fill"
        case .hardwareStore: "hammer.fill"
        case .butcher: "fork.knife"
        case .produce: "leaf.fill"
        case .empanadas: "takeoutbag.and.cup.and.straw.fill"
        case .gym: "figure.strengthtraining.traditional"
        case .sports: "soccerball"
        case .iceCream: "cup.and.saucer.fill"
        case .donuts: "cup.and.saucer.fill"
        case .cakes: "birthday.cake.fill"
        }
    }

    /// Texto que se busca en Mapas según el idioma.
    func query(_ language: GameLanguage) -> String {
        switch self {
        case .restroom: language.t("baño público", "public restroom")
        case .tireRepair: language.t("montallantas", "tire repair")
        case .mechanic: language.t("taller mecánico", "auto repair")
        case .gasStation: language.t("gasolinera", "gas station")
        case .evCharger: language.t("electrolinera cargador eléctrico", "EV charging station")
        case .hotel: language.t("hotel", "hotel")
        case .motel: language.t("motel", "motel")
        case .restaurant: language.t("restaurante", "restaurant")
        case .parking: language.t("parqueadero", "parking")
        case .carWash: language.t("lavadero de carros", "car wash")
        case .hospital: language.t("hospital", "hospital")
        case .pharmacy: language.t("farmacia", "pharmacy")
        case .atm: language.t("cajero automático", "ATM")
        case .tow: language.t("grúa", "tow truck")
        case .police: language.t("policía", "police")
        case .fastFood: language.t("comida rápida", "fast food")
        case .pizza: language.t("pizzería", "pizza")
        case .cafe: language.t("cafetería", "coffee shop")
        case .bakery: language.t("panadería", "bakery")
        case .bar: language.t("bar", "bar")
        case .supermarket: language.t("supermercado", "supermarket")
        case .mall: language.t("centro comercial", "shopping mall")
        case .bank: language.t("banco", "bank")
        case .airport: language.t("aeropuerto", "airport")
        case .busStation: language.t("terminal de transporte", "bus station")
        case .cinema: language.t("cine", "movie theater")
        case .amusementPark: language.t("parque de diversiones", "amusement park")
        case .university: language.t("universidad", "university")
        case .school: language.t("colegio", "school")
        case .stadium: language.t("estadio", "stadium")
        case .hardwareStore: language.t("ferretería", "hardware store")
        case .butcher: language.t("carnicería", "butcher shop")
        case .produce: language.t("frutería frutas y verduras", "fruit and vegetable market")
        case .empanadas: language.t("empanadas", "empanadas")
        case .gym: language.t("gimnasio", "gym")
        case .sports: language.t("cancha de fútbol polideportivo", "sports field")
        case .iceCream: language.t("heladería", "ice cream shop")
        case .donuts: language.t("donas donuts", "donut shop")
        case .cakes: language.t("pastelería tortas", "cake shop")
        }
    }

    /// Radio de búsqueda en metros. Los destinos grandes y escasos (aeropuerto, terminal,
    /// centro comercial) necesitan un radio amplio: en Bogotá El Dorado queda lejos del centro
    /// y con 15 km no aparecía.
    var searchRadiusMeters: CLLocationDistance {
        switch self {
        case .airport: 250_000
        case .busStation: 80_000
        case .mall: 40_000
        default: 15_000
        }
    }

    /// Categoría de Apple Maps cuando existe (búsqueda más precisa).
    var poiCategory: MKPointOfInterestCategory? {
        switch self {
        case .restroom: .restroom
        case .gasStation: .gasStation
        case .evCharger: .evCharger
        case .hotel: .hotel
        case .restaurant: .restaurant
        case .parking: .parking
        case .hospital: .hospital
        case .pharmacy: .pharmacy
        case .atm: .atm
        case .police: .police
        case .cafe: .cafe
        case .bakery: .bakery
        case .bar: .nightlife
        case .supermarket: .foodMarket
        case .bank: .bank
        case .airport: .airport
        case .busStation: .publicTransport
        case .cinema: .movieTheater
        case .amusementPark: .amusementPark
        case .university: .university
        case .school: .school
        case .stadium: .stadium
        case .gym: .fitnessCenter
        default: nil
        }
    }

    /// Interpreta "busca un montallantas", "hotel cerca", "find a mechanic"…
    static func match(_ text: String) -> ServiceKind? {
        // Con espacios a los lados para buscar palabras completas (" cine " no coincide con "medicine").
        let t = " " + GameText.normalize(text) + " "
        let table: [(ServiceKind, [String])] = [
            (.fastFood, ["comida rapida", "hamburgues", "perro caliente", "fast food", "burger"]),
            (.pizza, ["pizza"]),
            (.cafe, ["cafeteria", " cafe ", " tinto", "coffee"]),
            (.bakery, ["panaderia", "bakery"]),
            (.bar, [" bar ", " bares", "cerveza", " pub ", "discoteca", "rumba", "beer", "nightlife"]),
            (.supermarket, ["supermercado", "mercado", "grocery", "supermarket"]),
            (.mall, ["centro comercial", " mall", "shopping"]),
            (.airport, ["aeropuerto", "airport"]),
            (.busStation, ["terminal", "bus station"]),
            (.cinema, [" cine ", " cines", "cinema", "pelicula", "movie"]),
            (.amusementPark, ["parque de diversiones", "parque de atracciones", "atracciones", "amusement park", "theme park", "mundo aventura", "salitre magico"]),
            (.university, ["universidad", "university", "campus", "college"]),
            (.school, ["colegio", "escuela", "school"]),
            (.stadium, ["estadio", "stadium", "coliseo"]),
            (.hardwareStore, ["ferreteria", "hardware"]),
            (.butcher, ["carniceria", "carnes", "butcher"]),
            (.produce, ["frutas y verduras", "fruteria", "verduras", "verduleria", "greengrocer", "produce"]),
            (.empanadas, ["empanada"]),
            (.gym, ["gimnasio", "gym", "crossfit", "fitness"]),
            (.sports, ["cancha", "canchas", "futbol", "tenis", "polideportivo", "deporte", "sports field", "soccer field", "tennis court"]),
            (.iceCream, ["heladeria", "helado", "ice cream"]),
            (.donuts, ["dona", "donas", "donut", "dunkin"]),
            (.cakes, ["torta", "pasteleria", "pastel", "cake"]),
            (.bank, ["banco", " bank"]),
            (.restroom, ["baño", "bano", "sanitario", "restroom", "toilet", "bathroom"]),
            (.tireRepair, ["montallanta", "vulcaniz", "llanta", "tire"]),
            (.mechanic, ["taller", "mecanic", "mechanic", "repair"]),
            (.evCharger, ["electrolinera", "cargador", "estacion de carga", "punto de carga", "carga electrica", "cargar el carro", "cargar el auto", "recargar", "ev charg", "charging", "charger", "supercharger"]),
            (.gasStation, ["gasolin", "estacion de servicio", "bomba", "combustible", "gas", "fuel"]),
            (.motel, ["motel", "auto hotel", "autohotel", "amoblado", "pague por horas"]),
            (.hotel, ["hotel", "hospedaje", "hostal"]),
            (.restaurant, ["restaurante", "comida", "comer", "restaurant", "food"]),
            (.parking, ["parqueadero", "parking", "estacionamiento"]),
            (.carWash, ["lavadero", "lavar", "car wash"]),
            (.hospital, ["hospital", "clinica", "urgencias", "emergency"]),
            (.pharmacy, ["farmacia", "drogueria", "pharmacy"]),
            (.atm, ["cajero", " atm "]),
            (.tow, ["grua", "tow"]),
            (.police, ["policia", "police", "cai"]),
        ]
        return table.first { entry in entry.1.contains { t.contains($0) } }?.0
    }
}

/// Avatar del conductor: 3D ("f:man") o emoji.
enum DriverAvatar {
    static func isImage(_ avatar: String) -> Bool { avatar.hasPrefix("f:") }

    /// Para textos ("👨 Puma22"): los avatares 3D se muestran con un emoji parecido.
    static func emoji(_ avatar: String) -> String {
        guard isImage(avatar) else { return avatar }
        let key = String(avatar.dropFirst(2))
        let table: [String: String] = [
            "woman": "👩", "curly": "👩", "red": "👩", "blonde": "👩", "woman-ml": "👩", "woman-m": "👩", "woman-md": "👩", "woman-d": "👩",
            "curly-d": "👩", "whitewoman": "👩", "baldwoman": "👩", "older": "🧓", "oldman": "👴", "oldwoman": "👵", "turban": "👳‍♀️",
            "headscarf": "🧕", "beard": "🧔", "beard-md": "🧔", "person": "🧑", "tuxedo": "🤵",
            "mechanic-m": "👨‍🔧", "mechanic-w": "👩‍🔧", "pilot-m": "👨‍✈️", "pilot-w": "👩‍✈️", "firefighter": "👨‍🚒", "health-w": "👩‍⚕️",
            "health-m": "👨‍⚕️", "builder-m": "👷‍♂️", "builder-w": "👷‍♀️", "farmer-m": "👨‍🌾", "farmer-w": "👩‍🌾", "cook-m": "👨‍🍳",
            "cook-w": "👩‍🍳", "tech-m": "👨‍💻", "tech-w": "👩‍💻", "office-m": "👨‍💼", "office-w": "👩‍💼", "teacher-w": "👩‍🏫",
            "student-m": "👨‍🎓", "student-w": "👩‍🎓", "scientist-m": "👨‍🔬", "scientist-w": "👩‍🔬", "artist-m": "👨‍🎨", "artist-w": "👩‍🎨",
            "singer-m": "👨‍🎤", "singer-w": "👩‍🎤", "astronaut-m": "👨‍🚀", "astronaut-w": "👩‍🚀", "detective-m": "🕵️‍♂️", "detective-w": "🕵️‍♀️",
            "hero-m": "🦸‍♂️", "hero-w": "🦸‍♀️", "mage-m": "🧙‍♂️", "mage-w": "🧙‍♀️", "ninja": "🥷", "prince": "🤴", "princess": "👸",
            "santa": "🎅", "cool": "😎", "cowboy": "🤠", "starstruck": "🤩", "fox": "🦊", "tiger": "🐯", "lion": "🦁", "panda": "🐼",
            "dog": "🐶", "cat": "🐱", "monkey": "🐵", "koala": "🐨", "frog": "🐸", "owl": "🦉", "unicorn": "🦄", "robot": "🤖",
            "alien": "👽", "ghost": "👻",
        ]
        return table[key] ?? "👨"
    }
}
