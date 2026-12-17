import CoreLocation
import Foundation

/// Un recorrido grabado desde la brújula: ruta, distancia, duración y lugares de inicio y fin.
struct CompassTrack: Codable, Identifiable, Equatable {
    var id = UUID()
    var startedAt: Date
    var endedAt: Date
    var distance: Double
    var startPlace: String
    var endPlace: String
    /// [latitud, longitud] de cada punto (reducidos para no guardar miles).
    var points: [[Double]]

    var duration: TimeInterval { endedAt.timeIntervalSince(startedAt) }
    var coordinates: [CLLocationCoordinate2D] { points.compactMap { $0.count == 2 ? .init(latitude: $0[0], longitude: $0[1]) : nil } }
    /// Velocidad promedio en m/s.
    var averageSpeed: Double { duration > 0 ? distance / duration : 0 }
}

/// Historial de recorridos (solo en este iPhone).
@MainActor
final class CompassTrackStore: ObservableObject {
    static let shared = CompassTrackStore()
    private static let key = "compass.tracks"
    @Published private(set) var tracks: [CompassTrack]

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode([CompassTrack].self, from: data) {
            tracks = saved
        } else {
            tracks = []
        }
    }

    func add(_ track: CompassTrack) {
        tracks.insert(track, at: 0)
        if tracks.count > 100 { tracks.removeLast(tracks.count - 100) }
        save()
    }

    func delete(_ id: UUID) {
        tracks.removeAll { $0.id == id }
        save()
    }

    func clear() {
        tracks = []
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(tracks) { UserDefaults.standard.set(data, forKey: Self.key) }
    }

    /// Reduce la ruta a lo sumo `limit` puntos (conserva el primero y el último).
    static func simplified(_ coordinates: [CLLocationCoordinate2D], limit: Int = 600) -> [[Double]] {
        guard coordinates.count > limit else { return coordinates.map { [$0.latitude, $0.longitude] } }
        let step = Double(coordinates.count - 1) / Double(limit - 1)
        return (0..<limit).map { i in
            let c = coordinates[min(coordinates.count - 1, Int((Double(i) * step).rounded()))]
            return [c.latitude, c.longitude]
        }
    }
}
