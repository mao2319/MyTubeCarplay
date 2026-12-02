import Foundation
import CoreLocation

enum LocationError: LocalizedError {
    case denied, unavailable

    var errorDescription: String? {
        switch self {
        case .denied: return String(localized: "Permiso de ubicación denegado")
        case .unavailable: return String(localized: "No se pudo obtener la ubicación")
        }
    }
}

/// Ubicación puntual + geocodificación (ciudad, región, país).
@MainActor
final class LocationProvider: NSObject, CLLocationManagerDelegate {
    static let shared = LocationProvider()

    private let manager = CLLocationManager()
    private let geocoder = CLGeocoder()
    private var locationContinuation: CheckedContinuation<CLLocation, Error>?
    private var authContinuation: CheckedContinuation<CLAuthorizationStatus, Never>?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    /// Lugar actual del usuario. Si no hay permiso, se usa la región del dispositivo
    /// (equivalente a la geolocalización por IP que usa TuneIn como respaldo).
    func currentPlace() async -> RadioPlace {
        do {
            let location = try await currentLocation()
            if let place = try? await reverseGeocode(location) { return place }
            return RadioPlace(city: nil, state: nil, countryCode: Self.deviceRegion,
                              latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
        } catch {
            return Self.devicePlace
        }
    }

    nonisolated static var deviceRegion: String { Locale.current.region?.identifier ?? "US" }

    nonisolated static var devicePlace: RadioPlace {
        RadioPlace(city: nil, state: nil, countryCode: deviceRegion,
                   countryName: Locale.current.localizedString(forRegionCode: deviceRegion))
    }

    func currentLocation() async throws -> CLLocation {
        var status = manager.authorizationStatus
        if status == .notDetermined {
            status = await withCheckedContinuation { continuation in
                authContinuation = continuation
                manager.requestWhenInUseAuthorization()
            }
        }
        guard status == .authorizedWhenInUse || status == .authorizedAlways else { throw LocationError.denied }
        if let recent = manager.location, recent.timestamp.timeIntervalSinceNow > -600 { return recent }
        return try await withCheckedThrowingContinuation { continuation in
            locationContinuation?.resume(throwing: LocationError.unavailable)
            locationContinuation = continuation
            manager.requestLocation()
        }
    }

    func reverseGeocode(_ location: CLLocation) async throws -> RadioPlace {
        let placemark = try await geocoder.reverseGeocodeLocation(location).first
        return RadioPlace(placemark: placemark, location: location)
    }

    /// Búsqueda de ciudades para "cambiar de ciudad".
    func searchPlaces(_ query: String) async -> [RadioPlace] {
        guard query.trimmingCharacters(in: .whitespaces).count >= 2 else { return [] }
        geocoder.cancelGeocode()
        let placemarks = (try? await geocoder.geocodeAddressString(query)) ?? []
        return placemarks.compactMap { pm in
            guard pm.isoCountryCode != nil else { return nil }
            return RadioPlace(placemark: pm, location: pm.location)
        }
    }

    // MARK: CLLocationManagerDelegate

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            guard status != .notDetermined else { return }
            self.authContinuation?.resume(returning: status)
            self.authContinuation = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        Task { @MainActor in
            self.locationContinuation?.resume(returning: location)
            self.locationContinuation = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            self.locationContinuation?.resume(throwing: error)
            self.locationContinuation = nil
        }
    }
}

extension RadioPlace {
    init(placemark: CLPlacemark?, location: CLLocation?) {
        self.init(
            city: placemark?.locality ?? placemark?.subAdministrativeArea,
            state: placemark?.administrativeArea,
            countryCode: placemark?.isoCountryCode ?? LocationProvider.deviceRegion,
            countryName: placemark?.country,
            latitude: location?.coordinate.latitude,
            longitude: location?.coordinate.longitude
        )
    }
}
