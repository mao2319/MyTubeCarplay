import CoreLocation
import Foundation

/// Cámaras de velocidad y semáforos cercanos.
/// - Fuente: OpenStreetMap (Overpass API: `highway=speed_camera` y `highway=traffic_signals`),
///   © colaboradores de OpenStreetMap, licencia ODbL.
/// - También usa las cámaras reportadas por la comunidad de Lets Go Map.
/// Avisa por voz solo lo que está delante del vehículo y una vez por elemento.
@MainActor
final class RoadFeatures: ObservableObject {
    static let shared = RoadFeatures()

    struct Feature: Identifiable, Equatable {
        enum Kind { case speedCamera, trafficLight }
        let id: Int64
        let kind: Kind
        let coordinate: CLLocationCoordinate2D
        /// Límite de velocidad de la cámara, si OpenStreetMap lo tiene ("60").
        let maxSpeed: String?

        static func == (a: Feature, b: Feature) -> Bool { a.id == b.id }
    }

    @Published private(set) var features: [Feature] = []

    private var loop: Task<Void, Never>?
    private var lastFetch: (date: Date, location: CLLocation)?
    private var announced = Set<String>()
    private let radius: CLLocationDistance = 4_000
    /// Cámaras incluidas en la app: se ven sin conexión y aunque OpenStreetMap no responda.
    private lazy var bundled: [Feature] = KnowledgeBase.cameras
    private var live: [Feature] = []
    private let cameraRange: CLLocationDistance = 30_000
    private var fetching = false

    func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.tick()
                try? await Task.sleep(for: .seconds(4))
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
    }

    private func tick() async {
        let store = MapStore.shared
        guard store.cameraAlerts || store.trafficLightAlerts, let location = NavigationEngine.shared.location else { return }
        if let lastFetch, Date().timeIntervalSince(lastFetch.date) < 600, location.distance(from: lastFetch.location) < radius / 2 {
            // datos aún vigentes
        } else {
            lastFetch = (Date(), location)
            refreshVisible(location)
            startFetch(location)
        }
        if let shownAt, location.distance(from: shownAt) > 2_000 { refreshVisible(location) }
        announceAhead(from: location)
    }

    private var shownAt: CLLocation?

    private func refreshVisible(_ location: CLLocation) {
        shownAt = location
        features = Self.merge(bundled: bundled, live: live, around: location, range: cameraRange)
    }

    /// En segundo plano, para no frenar los avisos si el servidor tarda.
    private func startFetch(_ location: CLLocation) {
        guard !fetching else { return }
        fetching = true
        Task { [weak self] in
            let loaded = await Self.fetch(around: location.coordinate, radius: 4_000)
            guard let self else { return }
            self.fetching = false
            if let loaded {
                self.live = loaded
                self.refreshVisible(NavigationEngine.shared.location ?? location)
            }
        }
    }

    /// Cámaras de la app dentro del rango, más lo reciente de OpenStreetMap, sin repetir.
    static func merge(bundled: [Feature], live: [Feature], around location: CLLocation, range: CLLocationDistance) -> [Feature] {
        let known = Set(live.map(\.id))
        let near = bundled.filter { !known.contains($0.id) && distance($0.coordinate, location) < range }
        return near + live
    }

    private func announceAhead(from location: CLLocation) {
        let store = MapStore.shared
        let engine = NavigationEngine.shared
        let lang = GameLanguage.current
        guard engine.speed > 3 else { return } // solo en marcha

        var candidates: [(key: String, distance: CLLocationDistance, text: String)] = []
        if store.cameraAlerts {
            for camera in features where camera.kind == .speedCamera {
                let distance = Self.distance(camera.coordinate, location)
                guard distance < 600, Self.isAhead(camera.coordinate, of: location, heading: engine.heading) else { continue }
                let limit = camera.maxSpeed.map { lang.t(", límite \($0)", ", limit \($0)") } ?? ""
                candidates.append(("osm-\(camera.id)", distance,
                                   lang.t("Cámara de velocidad a \(store.unit.spoken(distance, language: lang))\(limit).",
                                          "Speed camera \(store.unit.spoken(distance, language: lang)) ahead\(limit).")))
            }
            for pin in LetsGoCloud.shared.pins where pin.kind == .incident && pin.incident == .camera {
                let distance = Self.distance(pin.coordinate, location)
                guard distance < 600, Self.isAhead(pin.coordinate, of: location, heading: engine.heading) else { continue }
                let type = IncidentKind.camera.subtypeTitle(pin.subtype)?.lowercased() ?? ""
                candidates.append(("pin-\(pin.id)", distance,
                                   lang.t("Cámara \(type) reportada a \(store.unit.spoken(distance, language: lang)).",
                                          "\(type.capitalizedFirst) camera reported \(store.unit.spoken(distance, language: lang)) ahead.")))
            }
        }
        if store.trafficLightAlerts {
            for light in features where light.kind == .trafficLight {
                let distance = Self.distance(light.coordinate, location)
                guard distance < 220, Self.isAhead(light.coordinate, of: location, heading: engine.heading) else { continue }
                candidates.append(("osm-\(light.id)", distance,
                                   lang.t("Semáforo a \(store.unit.spoken(distance, language: lang)).",
                                          "Traffic light \(store.unit.spoken(distance, language: lang)) ahead.")))
            }
        }
        guard let nearest = candidates.filter({ !announced.contains($0.key) }).min(by: { $0.distance < $1.distance }) else { return }
        announced.insert(nearest.key)
        engine.say(nearest.text)
    }

    // MARK: - Geometría

    static func distance(_ coordinate: CLLocationCoordinate2D, _ location: CLLocation) -> CLLocationDistance {
        CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude).distance(from: location)
    }

    /// Delante del vehículo: dentro de ±45° del rumbo.
    static func isAhead(_ coordinate: CLLocationCoordinate2D, of location: CLLocation, heading: CLLocationDirection) -> Bool {
        let bearing = NavigationEngine.bearing(from: location.coordinate, to: coordinate)
        let diff = abs(((bearing - heading) + 540).truncatingRemainder(dividingBy: 360) - 180)
        return diff < 45
    }

    // MARK: - OpenStreetMap (Overpass)

    private struct OverpassResponse: Decodable {
        struct Element: Decodable {
            let id: Int64
            let lat: Double?
            let lon: Double?
            let tags: [String: String]?
        }
        let elements: [Element]
    }

    static func query(around coordinate: CLLocationCoordinate2D, radius: CLLocationDistance) -> String {
        let lat = String(format: "%.5f", coordinate.latitude)
        let lng = String(format: "%.5f", coordinate.longitude)
        let r = Int(radius)
        return """
        [out:json][timeout:15];
        (node["highway"="speed_camera"](around:\(r),\(lat),\(lng));
         node["enforcement"="maxspeed"](around:\(r),\(lat),\(lng));
         node["highway"="traffic_signals"](around:\(min(r, 2500)),\(lat),\(lng)););
        out body 600;
        """
    }

    static func parse(_ data: Data) -> [Feature]? {
        guard let response = try? JSONDecoder().decode(OverpassResponse.self, from: data) else { return nil }
        return response.elements.compactMap { element in
            guard let lat = element.lat, let lon = element.lon else { return nil }
            let tags = element.tags ?? [:]
            let isCamera = tags["highway"] == "speed_camera" || tags["enforcement"] == "maxspeed"
            return Feature(id: element.id, kind: isCamera ? .speedCamera : .trafficLight,
                           coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon), maxSpeed: tags["maxspeed"])
        }
    }

    static func fetch(around coordinate: CLLocationCoordinate2D, radius: CLLocationDistance) async -> [Feature]? {
        // El servidor principal se satura a menudo: se prueba otro.
        for host in ["https://overpass-api.de/api/interpreter", "https://maps.mail.ru/osm/tools/overpass/api/interpreter"] {
            guard let url = URL(string: host) else { continue }
            var request = URLRequest(url: url, timeoutInterval: 20)
            request.httpMethod = "POST"
            request.setValue("LetsGoMyCar/1.0 (iOS)", forHTTPHeaderField: "User-Agent")
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            let body = "data=" + (query(around: coordinate, radius: radius).addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")
            request.httpBody = Data(body.utf8)
            guard let response = try? await URLSession.shared.data(for: request),
                  (response.1 as? HTTPURLResponse)?.statusCode == 200,
                  let parsed = parse(response.0) else { continue }
            return parsed
        }
        return nil
    }
}
