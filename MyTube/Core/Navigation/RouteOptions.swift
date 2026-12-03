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
    static func load(from origin: CLLocationCoordinate2D, to place: SavedPlace, vehicle: VehicleKind) async -> [RouteOption] {
        async let usual = directions(from: origin, to: place, avoidTolls: false)
        async let tollFree = directions(from: origin, to: place, avoidTolls: true)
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

    private static func directions(from origin: CLLocationCoordinate2D, to place: SavedPlace, avoidTolls: Bool) async -> [MKRoute] {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: origin))
        request.destination = place.mapItem
        request.transportType = .automobile
        request.requestsAlternateRoutes = !avoidTolls
        if avoidTolls { request.tollPreference = .avoid }
        return (try? await MKDirections(request: request).calculate().routes) ?? []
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
