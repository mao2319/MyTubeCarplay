import CoreLocation
import MapKit

/// Alternativa de ruta para comparar (como en Waze): tiempo, distancia y peajes.
struct RouteOption: Identifiable {
    let id = UUID()
    let route: MKRoute
    /// Se pidió sin peajes: al recalcular se conserva esa preferencia.
    let avoidsTolls: Bool
    let tolls: [RouteToll]
    let hasUnknownTolls: Bool

    var time: TimeInterval { route.expectedTravelTime }
    var distance: CLLocationDistance { route.distance }
    var tollTotal: Int { tolls.compactMap(\.price).reduce(0, +) }
    var isTollFree: Bool { tolls.isEmpty && !hasUnknownTolls }
}

enum RouteOptions {
    static let limit = 4

    /// Rutas casi iguales (menos de 1 minuto y 300 m de diferencia) cuentan como una.
    static func isSame(time a: TimeInterval, distance d1: CLLocationDistance, as b: TimeInterval, distance d2: CLLocationDistance) -> Bool {
        abs(a - b) < 60 && abs(d1 - d2) < 300
    }

    /// Principal, alternativas y sin peajes, de la más rápida a la más lenta.
    static func load(from origin: CLLocationCoordinate2D, to place: SavedPlace, vehicle: VehicleKind, mode: TravelMode = .car) async -> [RouteOption] {
        async let usual = directions(from: origin, to: place, avoidTolls: false, mode: mode)
        async let tollFree = mode == .walk ? [] : directions(from: origin, to: place, avoidTolls: true, mode: mode)
        let candidates: [(MKRoute, Bool)] = await usual.map { ($0, false) } + tollFree.map { ($0, true) }
        let book = KnowledgeBase.tolls
        var result: [RouteOption] = []
        for (route, avoids) in candidates {
            let repeated = result.contains {
                isSame(time: $0.time, distance: $0.distance, as: route.expectedTravelTime, distance: route.distance)
            }
            if repeated { continue }
            let tolls = TollBook.tolls(along: TollBook.points(of: route.polyline), in: book)
                .map { RouteToll(toll: $0, price: $0.price(for: vehicle)) }
            // "Sin peajes" solo sirve si de verdad los evita.
            if avoids, !tolls.isEmpty || route.hasTolls { continue }
            result.append(RouteOption(route: route, avoidsTolls: avoids, tolls: tolls, hasUnknownTolls: tolls.isEmpty && route.hasTolls))
        }
        return Array(result.sorted { $0.time < $1.time }.prefix(limit))
    }

    private static func directions(from origin: CLLocationCoordinate2D, to place: SavedPlace, avoidTolls: Bool, mode: TravelMode) async -> [MKRoute] {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: origin))
        request.destination = place.mapItem
        request.transportType = mode == .walk ? .walking : .automobile
        request.requestsAlternateRoutes = !avoidTolls
        if avoidTolls { request.tollPreference = .avoid }
        return (try? await MKDirections(request: request).calculate().routes) ?? []
    }

    /// Tiempo estimado en bicicleta o transporte público (la ruta se ve en Apple Maps).
    static func estimate(from origin: CLLocationCoordinate2D, to place: SavedPlace, mode: TravelMode) async -> TimeInterval? {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: origin))
        request.destination = place.mapItem
        // Apple no da tiempos de bicicleta a otras apps: se estima con la ruta a pie (unas 3,5 veces más rápida).
        request.transportType = mode == .transit ? .transit : .walking
        guard let response = try? await MKDirections(request: request).calculateETA() else { return nil }
        return mode == .bike ? response.expectedTravelTime / 3.5 : response.expectedTravelTime
    }

    /// Abre la ruta en Apple Maps (bicicleta, TransMilenio, SITP, metro…).
    @MainActor
    static func openInMaps(_ place: SavedPlace, mode: TravelMode) {
        place.mapItem.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: mode.appleMapsMode])
    }

    /// Enlace para compartir un destino (abre Apple Maps en iPhone y Google Maps en otros teléfonos por web).
    static func shareURL(_ place: SavedPlace) -> URL {
        var components = URLComponents(string: "https://maps.apple.com/")!
        components.queryItems = [
            URLQueryItem(name: "daddr", value: String(format: "%.6f,%.6f", locale: Locale(identifier: "en_US_POSIX"), place.latitude, place.longitude)),
            URLQueryItem(name: "q", value: place.name),
        ]
        return components.url!
    }

    /// "1 h 25 min"
    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = max(1, Int((seconds / 60).rounded()))
        guard minutes >= 60 else { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60) min"
    }

    /// "ruta dos", "la más rápida", "sin peajes".
    static func choice(in spoken: String, options: [RouteOption]) -> Int? {
        let text = GameText.normalize(spoken)
        if text.contains("sin peaje") || text.contains("no toll") || text.contains("without toll") { return options.firstIndex { $0.isTollFree } }
        if text.contains("mas rapida") || text.contains("fastest") { return options.isEmpty ? nil : 0 }
        guard text.contains("ruta") || text.contains("route") else { return nil }
        return VoiceChoice.index(in: spoken, names: options.map { _ in "" })
    }
}
