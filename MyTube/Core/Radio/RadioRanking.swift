import Foundation
import CoreLocation

/// Combina las fuentes de estaciones como lo hace "Local Radio" de TuneIn:
/// 1) cercanas por coordenadas, 2) de la misma región, 3) las más escuchadas del país.
enum RadioRanking {
    static let nearbyRadiusMeters: CLLocationDistance = 120_000

    struct Ranked: Hashable, Sendable {
        let station: RadioStation
        let distance: CLLocationDistance?
    }

    static func merge(origin: CLLocation?,
                      geo: [RadioStation],
                      regional: [RadioStation],
                      national: [RadioStation],
                      limit: Int = 150) -> [Ranked] {
        var result: [Ranked] = []
        var seenIDs = Set<String>()
        var seenNames = Set<String>()

        func add(_ station: RadioStation, distance: CLLocationDistance?) {
            let nameKey = station.name.lowercased().filter { $0.isLetter || $0.isNumber }
            guard !seenIDs.contains(station.id), !seenNames.contains(nameKey) else { return }
            seenIDs.insert(station.id)
            seenNames.insert(nameKey)
            result.append(Ranked(station: station, distance: distance))
        }

        if let origin {
            let nearby = geo.compactMap { station -> (RadioStation, CLLocationDistance)? in
                guard let location = station.location else { return nil }
                let distance = origin.distance(from: location)
                return distance <= nearbyRadiusMeters ? (station, distance) : nil
            }
            // Cerca primero; a igual cercanía (misma ciudad, ±5 km) gana la más popular.
            for (station, distance) in nearby.sorted(by: { lhs, rhs in
                let lb = Int(lhs.1 / 5_000), rb = Int(rhs.1 / 5_000)
                return lb == rb ? (lhs.0.clickCount ?? 0) > (rhs.0.clickCount ?? 0) : lb < rb
            }) {
                add(station, distance: distance)
            }
        }
        for station in regional { add(station, distance: origin.flatMap { o in station.location.map { o.distance(from: $0) } }) }
        for station in national { add(station, distance: nil) }
        return Array(result.prefix(limit))
    }
}
