import CoreLocation
import MapKit

/// Peaje con su tarifa oficial (datos.gov.co: INVÍAS CC BY-SA 4.0 y ANI). Se administra en el portal.
struct Toll: Equatable {
    let name: String
    let latitude: Double
    let longitude: Double
    /// Tarifas en pesos colombianos; 0 = sin dato.
    let cars: Int
    let buses: Int
    let semiTrucks: Int
    let source: String
    let date: String

    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }

    /// nil = tarifa desconocida. Motos, bicicletas y vehículos de emergencia no pagan en Colombia.
    func price(for vehicle: VehicleKind) -> Int? {
        let value: Int
        switch vehicle {
        case .motorcycle, .scooter, .bicycle, .police, .ambulance, .fireTruck: return 0
        case .bus, .truck, .tractor: value = buses
        case .semiTruck: value = semiTrucks
        default: value = cars
        }
        return value > 0 ? value : nil
    }
}

/// Peaje sobre la ruta actual.
struct RouteToll: Identifiable, Equatable {
    let id = UUID()
    let toll: Toll
    let price: Int?

    static func == (a: RouteToll, b: RouteToll) -> Bool { a.id == b.id }
}

enum TollBook {
    /// Distancia máxima entre el peaje y la línea de la ruta.
    static let reach: CLLocationDistance = 120
    /// Casetas en pareja (una por sentido) a menos de esta distancia cuentan como un solo peaje.
    static let pairDistance: CLLocationDistance = 1_500

    /// Peajes en orden de paso.
    static func tolls(along points: [MKMapPoint], in book: [Toll]) -> [Toll] {
        guard points.count > 1, let first = points.first else { return [] }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for point in points {
            minX = min(minX, point.x); maxX = max(maxX, point.x)
            minY = min(minY, point.y); maxY = max(maxY, point.y)
        }
        let margin = reach * MKMapPointsPerMeterAtLatitude(first.coordinate.latitude) * 1.2

        var found: [(toll: Toll, along: CLLocationDistance, away: CLLocationDistance)] = []
        for toll in book {
            let target = MKMapPoint(toll.coordinate)
            guard target.x > minX - margin, target.x < maxX + margin, target.y > minY - margin, target.y < maxY + margin else { continue }
            var best = CLLocationDistance.greatestFiniteMagnitude
            var bestAlong: CLLocationDistance = 0
            var travelled: CLLocationDistance = 0
            for i in 1..<points.count {
                let away = NavigationEngine.distance(from: target, toSegment: points[i - 1], points[i])
                if away < best {
                    best = away
                    bestAlong = travelled
                }
                travelled += points[i - 1].distance(to: points[i])
            }
            if best <= reach { found.append((toll, bestAlong, best)) }
        }
        found.sort { $0.along < $1.along }

        var result: [(toll: Toll, along: CLLocationDistance, away: CLLocationDistance)] = []
        for item in found {
            if let last = result.last, abs(item.along - last.along) < pairDistance {
                if item.away < last.away { result[result.count - 1] = item }
            } else {
                result.append(item)
            }
        }
        return result.map { $0.toll }
    }

    static func points(of polyline: MKPolyline) -> [MKMapPoint] {
        Array(UnsafeBufferPointer(start: polyline.points(), count: polyline.pointCount))
    }

    /// "$ 16.100" (las tarifas están en pesos colombianos).
    static func format(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "es_CO")
        formatter.numberStyle = .decimal
        return "$" + (formatter.string(from: NSNumber(value: value)) ?? "\(value)")
    }

    /// Frase para la voz: cantidad, costo de cada uno y total.
    static func spoken(_ tolls: [RouteToll], unknown: Bool, _ lang: GameLanguage) -> String {
        guard !tolls.isEmpty else {
            return unknown ? lang.t("La ruta tiene peajes, pero no conozco su tarifa.", "The route has tolls, but I don't know their price.")
                           : lang.t("No encontré peajes en la ruta.", "I found no tolls on the route.")
        }
        let count = tolls.count == 1 ? lang.t("Hay un peaje en la ruta", "There is one toll on the route")
                                     : lang.t("Hay \(tolls.count) peajes en la ruta", "There are \(tolls.count) tolls on the route")
        let known = tolls.compactMap(\.price)
        if !known.isEmpty, known.allSatisfy({ $0 == 0 }) {
            return count + lang.t("; tu vehículo no paga.", "; your vehicle is exempt.")
        }
        let each = tolls.map { item -> String in
            if let price = item.price { return lang.t("\(item.toll.name), \(price) pesos", "\(item.toll.name), \(price) pesos") }
            return lang.t("\(item.toll.name), sin tarifa", "\(item.toll.name), price unknown")
        }.joined(separator: "; ")
        var text = "\(count): \(each)."
        if known.count > 1 { text += lang.t(" Total: \(known.reduce(0, +)) pesos.", " Total: \(known.reduce(0, +)) pesos.") }
        return text
    }
}
