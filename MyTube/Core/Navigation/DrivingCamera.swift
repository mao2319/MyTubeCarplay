import CoreLocation
import MapKit
import SwiftUI

/// Cámara de conducción de Let's Go Maps: en 3D va detrás del vehículo, inclinada, y se aleja con la velocidad.
enum DrivingCamera {
    static let pitch3D: Double = 60

    /// Altura de la cámara en metros según la velocidad (m/s): cerca en ciudad, lejos en carretera.
    static func distance(speed: Double, is3D: Bool) -> Double {
        let progress = min(1, max(0, speed / 28)) // 28 m/s ≈ 100 km/h
        return is3D ? 380 + progress * 820 : 800 + progress * 1_700
    }

    /// Punto que mira la cámara: un poco adelante del vehículo, para ver más vía.
    static func center(_ coordinate: CLLocationCoordinate2D, heading: Double, meters: Double) -> CLLocationCoordinate2D {
        guard meters > 0 else { return coordinate }
        let angle = heading * .pi / 180
        let metersPerDegree = 111_320.0
        let latitude = coordinate.latitude + meters * cos(angle) / metersPerDegree
        let longitude = coordinate.longitude + meters * sin(angle) / (metersPerDegree * max(0.1, cos(coordinate.latitude * .pi / 180)))
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    static func camera(at coordinate: CLLocationCoordinate2D, heading: Double, speed: Double, is3D: Bool) -> MapCamera {
        let height = distance(speed: speed, is3D: is3D)
        return MapCamera(centerCoordinate: center(coordinate, heading: heading, meters: is3D ? height * 0.12 : 0),
                         distance: height, heading: heading, pitch: is3D ? pitch3D : 0)
    }
}
