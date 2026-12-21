import CoreLocation
import Foundation

/// Nombre de la vía por la que va el vehículo («Calle 80», «Autopista Norte»), para la etiqueta bajo el carro
/// (como Waze). Se consulta cada ~80 m o 10 s, para no saturar el servicio de Apple.
@MainActor
final class StreetNameStore: ObservableObject {
    static let shared = StreetNameStore()

    @Published private(set) var street: String?
    @Published private(set) var lastMoved = Date.distantPast

    private let geocoder = CLGeocoder()
    private var lastQuery: (coordinate: CLLocationCoordinate2D, at: Date)?

    func update(_ location: CLLocation) {
        if location.speed > 1.5 { lastMoved = Date() }
        if let last = lastQuery {
            let moved = CLLocation(latitude: last.coordinate.latitude, longitude: last.coordinate.longitude).distance(from: location)
            guard moved > 80 || (moved > 15 && Date().timeIntervalSince(last.at) > 10) else { return }
        }
        guard !geocoder.isGeocoding else { return }
        lastQuery = (location.coordinate, Date())
        geocoder.reverseGeocodeLocation(location) { [weak self] placemarks, _ in
            let name = placemarks?.first.flatMap { Self.streetName($0) }
            Task { @MainActor in
                guard let self, let name else { return }
                self.street = name
            }
        }
    }

    /// La vía sin el número de casa; si no hay, el barrio.
    nonisolated static func streetName(_ placemark: CLPlacemark) -> String? {
        if let road = placemark.thoroughfare, !road.isEmpty { return road }
        if let area = placemark.subLocality, !area.isEmpty { return area }
        return nil
    }
}
