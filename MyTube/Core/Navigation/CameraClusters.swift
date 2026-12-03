import CoreLocation
import MapKit

/// Qué cámaras y semáforos se dibujan según el zoom, para no llenar el mapa:
/// - Cerca: icono con su límite.
/// - Medio: puntos pequeños.
/// - Lejos: grupos con el número de cámaras.
/// - Muy lejos: ninguna.
/// Con una ruta activa y el mapa alejado, solo las que están sobre la ruta. Los avisos de voz no cambian.
enum CameraClusters {
    struct Item: Identifiable, Equatable {
        enum Style: Equatable { case full, dot, cluster(Int) }
        let id: String
        let coordinate: CLLocationCoordinate2D
        let style: Style
        let feature: RoadFeatures.Feature

        static func == (a: Item, b: Item) -> Bool { a.id == b.id && a.style == b.style }
    }

    static let fullLimit: CLLocationDistance = 4_500
    static let dotLimit: CLLocationDistance = 14_000
    static let hideLimit: CLLocationDistance = 90_000
    static let routeReach: CLLocationDistance = 80

    /// `height`: distancia de la cámara del mapa. `region`: lo visible (nil = todo).
    static func items(_ features: [RoadFeatures.Feature], height: CLLocationDistance, region: MKCoordinateRegion?, routes: [[MKMapPoint]]) -> [Item] {
        guard height <= hideLimit else { return [] }
        var visible = features.filter { feature in
            if feature.kind == .trafficLight, height > 2_500 { return false }
            return region.map { contains($0, feature.coordinate) } ?? true
        }
        if height > fullLimit, !routes.isEmpty {
            visible = visible.filter { feature in routes.contains { isNear(feature.coordinate, $0) } }
        }
        if height <= fullLimit { return visible.map { Item(id: "f\($0.id)", coordinate: $0.coordinate, style: .full, feature: $0) } }
        if height <= dotLimit { return visible.map { Item(id: "d\($0.id)", coordinate: $0.coordinate, style: .dot, feature: $0) } }
        return clusters(visible, cell: height * 0.14 / 111_320)
    }

    /// Agrupa por cuadrícula (`cell` en grados).
    static func clusters(_ features: [RoadFeatures.Feature], cell: Double) -> [Item] {
        guard cell > 0 else { return [] }
        var groups: [String: [RoadFeatures.Feature]] = [:]
        for feature in features {
            let row = Int((feature.coordinate.latitude / cell).rounded(.down))
            let column = Int((feature.coordinate.longitude / cell).rounded(.down))
            groups["\(row):\(column)", default: []].append(feature)
        }
        var result: [Item] = []
        for (key, group) in groups {
            guard let first = group.first else { continue }
            if group.count == 1 {
                result.append(Item(id: "d\(first.id)", coordinate: first.coordinate, style: .dot, feature: first))
                continue
            }
            let count = Double(group.count)
            let latitude = group.reduce(0.0) { $0 + $1.coordinate.latitude } / count
            let longitude = group.reduce(0.0) { $0 + $1.coordinate.longitude } / count
            result.append(Item(id: "c\(key)-\(Int(cell * 1_000_000))", coordinate: .init(latitude: latitude, longitude: longitude),
                               style: .cluster(group.count), feature: first))
        }
        return result.sorted { $0.id < $1.id }
    }

    private static func contains(_ region: MKCoordinateRegion, _ coordinate: CLLocationCoordinate2D) -> Bool {
        abs(coordinate.latitude - region.center.latitude) <= region.span.latitudeDelta * 0.6
            && abs(coordinate.longitude - region.center.longitude) <= region.span.longitudeDelta * 0.6
    }

    private static func isNear(_ coordinate: CLLocationCoordinate2D, _ points: [MKMapPoint]) -> Bool {
        guard points.count > 1 else { return false }
        let target = MKMapPoint(coordinate)
        let margin = routeReach * MKMapPointsPerMeterAtLatitude(coordinate.latitude) * 1.1
        for i in 1..<points.count {
            let a = points[i - 1], b = points[i]
            // Descarte rápido antes del cálculo exacto (las rutas tienen miles de puntos).
            if target.x < min(a.x, b.x) - margin || target.x > max(a.x, b.x) + margin { continue }
            if target.y < min(a.y, b.y) - margin || target.y > max(a.y, b.y) + margin { continue }
            if NavigationEngine.distance(from: target, toSegment: a, b) <= routeReach { return true }
        }
        return false
    }
}
