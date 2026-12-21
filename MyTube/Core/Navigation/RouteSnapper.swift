import CoreLocation
import MapKit

/// Ajuste a la ruta («map matching») y predicción, como Apple Maps o Waze: el vehículo se dibuja sobre la
/// línea de la ruta (el GPS tiene metros de error) y avanza de forma continua entre lecturas (una por segundo).
enum RouteSnapper {
    struct Snap: Equatable {
        /// Punto sobre la ruta más cercano al GPS.
        var coordinate: CLLocationCoordinate2D
        /// Distancia del GPS a la ruta (m).
        var distance: Double
        /// Rumbo de la vía en ese punto (grados).
        var bearing: Double
        /// Tramo de la polilínea donde cae (para avanzar desde ahí).
        var segment: Int

        static func == (a: Snap, b: Snap) -> Bool {
            a.coordinate.latitude == b.coordinate.latitude && a.coordinate.longitude == b.coordinate.longitude
                && a.distance == b.distance && a.segment == b.segment
        }
    }

    /// El punto más cercano de la polilínea. nil si la ruta no tiene al menos dos puntos.
    static func snap(_ coordinate: CLLocationCoordinate2D, to points: [MKMapPoint]) -> Snap? {
        guard points.count >= 2 else { return nil }
        let p = MKMapPoint(coordinate)
        var best: (point: MKMapPoint, distance: Double, segment: Int)?
        for i in 0..<(points.count - 1) {
            let a = points[i], b = points[i + 1]
            let dx = b.x - a.x, dy = b.y - a.y
            let lengthSquared = dx * dx + dy * dy
            var t = lengthSquared > 0 ? ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared : 0
            t = min(1, max(0, t))
            let projected = MKMapPoint(x: a.x + t * dx, y: a.y + t * dy)
            let distance = projected.distance(to: p)
            if best == nil || distance < best!.distance { best = (projected, distance, i) }
        }
        guard let best else { return nil }
        let a = points[best.segment].coordinate, b = points[best.segment + 1].coordinate
        return Snap(coordinate: best.point.coordinate, distance: best.distance,
                    bearing: Self.bearing(from: a, to: b), segment: best.segment)
    }

    /// Avanza `meters` sobre la polilínea desde un punto ajustado (siguiendo las curvas).
    static func advance(_ snap: Snap, by meters: Double, along points: [MKMapPoint]) -> (coordinate: CLLocationCoordinate2D, bearing: Double) {
        var remaining = max(0, meters)
        var current = MKMapPoint(snap.coordinate)
        var segment = snap.segment
        var heading = snap.bearing
        while segment < points.count - 1 {
            let end = points[segment + 1]
            let length = current.distance(to: end)
            heading = Self.bearing(from: points[segment].coordinate, to: end.coordinate)
            if remaining <= length {
                let t = length > 0 ? remaining / length : 0
                let point = MKMapPoint(x: current.x + (end.x - current.x) * t, y: current.y + (end.y - current.y) * t)
                return (point.coordinate, heading)
            }
            remaining -= length
            current = end
            segment += 1
        }
        return (current.coordinate, heading)
    }

    /// Avance en línea recta (sin ruta), según el rumbo del GPS.
    static func project(_ coordinate: CLLocationCoordinate2D, bearing: Double, meters: Double) -> CLLocationCoordinate2D {
        let radius = 6_371_000.0
        let angular = meters / radius
        let heading = bearing * .pi / 180
        let lat1 = coordinate.latitude * .pi / 180, lon1 = coordinate.longitude * .pi / 180
        let lat2 = asin(sin(lat1) * cos(angular) + cos(lat1) * sin(angular) * cos(heading))
        let lon2 = lon1 + atan2(sin(heading) * sin(angular) * cos(lat1), cos(angular) - sin(lat1) * sin(lat2))
        return CLLocationCoordinate2D(latitude: lat2 * 180 / .pi, longitude: lon2 * 180 / .pi)
    }

    /// Rumbo de A a B en grados (0 = norte).
    static func bearing(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) -> Double {
        let lat1 = a.latitude * .pi / 180, lat2 = b.latitude * .pi / 180
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        return (atan2(y, x) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    }

    static func points(of polyline: MKPolyline) -> [MKMapPoint] {
        let count = polyline.pointCount
        guard count > 0 else { return [] }
        return Array(UnsafeBufferPointer(start: polyline.points(), count: count))
    }
}
