import Foundation
import MapKit

/// Un vuelo simulado sobre el mapa (sin API, datos aleatorios). Más adelante se puede
/// cambiar por datos ADS-B reales sin tocar la vista.
struct SimFlight: Identifiable, Equatable {
    enum Phase: String { case enroute, approaching, landing }

    let id = UUID()
    var callsign: String
    var airline: String
    var origin: String
    var destination: String
    var aircraft: String
    var coordinate: CLLocationCoordinate2D
    var heading: Double       // grados, 0 = norte
    var speedKt: Double
    var altitudeFt: Double
    var phase: Phase
    /// Aeropuerto al que va (si está aterrizando).
    var targetAirport: FlightSimulator.Airport?

    static func == (a: SimFlight, b: SimFlight) -> Bool { a.id == b.id }

    @MainActor var statusText: String {
        let lang = GameLanguage.current
        switch phase {
        case .enroute: return lang.t("En ruta", "En route")
        case .approaching: return lang.t("Aproximación", "Approaching")
        case .landing: return lang.t("Aterrizando", "Landing")
        }
    }
}

/// Genera y mueve aviones ficticios sobre la región visible, aterrizando en los
/// aeropuertos cercanos. Un temporizador avanza las posiciones cada segundo.
@MainActor
final class FlightSimulator: ObservableObject {
    struct Airport: Equatable, Sendable {
        var name: String
        var city: String
        var coordinate: CLLocationCoordinate2D
        static func == (a: Airport, b: Airport) -> Bool {
            a.name == b.name && abs(a.coordinate.latitude - b.coordinate.latitude) < 1e-5
        }
    }

    @Published private(set) var flights: [SimFlight] = []

    private var airports: [Airport] = []
    private var center = CLLocationCoordinate2D(latitude: 4.701, longitude: -74.146) // El Dorado por defecto
    private var spanDegrees = 0.6
    private var ticker: Task<Void, Never>?
    private var lastAirportFetch: CLLocationCoordinate2D?

    private static let airlines: [(String, String)] = [
        ("Avianca", "AV"), ("LATAM", "LA"), ("Wingo", "P5"), ("Satena", "9R"),
        ("Copa", "CM"), ("American", "AA"), ("Delta", "DL"), ("Iberia", "IB"),
        ("JetSmart", "JA"), ("Clic", "C7"),
    ]
    private static let aircraftTypes = ["A320", "A319", "A321neo", "B737-800", "B787-9", "ATR 72", "E190", "A330"]
    private static let cities = ["Bogotá", "Medellín", "Cali", "Cartagena", "Barranquilla", "Miami", "Madrid",
                                 "Panamá", "Lima", "Quito", "Ciudad de México", "Nueva York", "São Paulo"]

    func start(region: MKCoordinateRegion?) {
        apply(region: region)
        if flights.isEmpty { seed() }
        guard ticker == nil else { return }
        ticker = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self else { return }
                self.tick()
            }
        }
        Task { await fetchAirports() }
    }

    func update(region: MKCoordinateRegion?) {
        apply(region: region)
        if let last = lastAirportFetch,
           CLLocation(latitude: last.latitude, longitude: last.longitude)
            .distance(from: CLLocation(latitude: center.latitude, longitude: center.longitude)) > 20_000 {
            Task { await fetchAirports() }
        }
    }

    func stop() {
        ticker?.cancel()
        ticker = nil
        flights = []
    }

    private func apply(region: MKCoordinateRegion?) {
        guard let region, region.center.latitude != 0 || region.center.longitude != 0 else { return }
        center = region.center
        spanDegrees = max(0.08, min(2.0, max(region.span.latitudeDelta, region.span.longitudeDelta)))
    }

    // MARK: - Generación

    private func seed() {
        flights = (0..<Int.random(in: 6...9)).map { _ in makeFlight() }
    }

    private func makeFlight() -> SimFlight {
        let (airline, code) = Self.airlines.randomElement()!
        let callsign = "\(code)\(Int.random(in: 100...1999))"
        let landing = Bool.random()
        let airport = airports.randomElement()
        let origin = Self.cities.randomElement()!
        var destination = Self.cities.randomElement()!
        while destination == origin { destination = Self.cities.randomElement()! }

        let coordinate = randomCoordinate()
        if landing, let airport {
            let bearing = Self.bearing(from: coordinate, to: airport.coordinate)
            return SimFlight(callsign: callsign, airline: airline, origin: origin,
                             destination: airport.city, aircraft: Self.aircraftTypes.randomElement()!,
                             coordinate: coordinate, heading: bearing,
                             speedKt: Double.random(in: 170...260), altitudeFt: Double.random(in: 4_000...12_000),
                             phase: .approaching, targetAirport: airport)
        }
        return SimFlight(callsign: callsign, airline: airline, origin: origin, destination: destination,
                         aircraft: Self.aircraftTypes.randomElement()!, coordinate: coordinate,
                         heading: Double.random(in: 0..<360), speedKt: Double.random(in: 380...520),
                         altitudeFt: Double(Int.random(in: 24...40) * 1_000), phase: .enroute, targetAirport: nil)
    }

    /// Un vuelo nuevo que entra desde el borde a aterrizar en un aeropuerto cercano.
    /// Si aún no hay aeropuertos cargados, cae en un vuelo normal.
    private func makeArrival() -> SimFlight {
        guard let airport = airports.randomElement() else { return makeFlight() }
        let (airline, code) = Self.airlines.randomElement()!
        let coordinate = edgeCoordinate()
        return SimFlight(callsign: "\(code)\(Int.random(in: 100...1999))", airline: airline,
                         origin: Self.cities.randomElement()!, destination: airport.city,
                         aircraft: Self.aircraftTypes.randomElement()!, coordinate: coordinate,
                         heading: Self.bearing(from: coordinate, to: airport.coordinate),
                         speedKt: Double.random(in: 200...280), altitudeFt: Double.random(in: 7_000...13_000),
                         phase: .approaching, targetAirport: airport)
    }

    /// Una coordenada en el borde de la región visible (para que el avión "entre" a escena).
    private func edgeCoordinate() -> CLLocationCoordinate2D {
        let angle = Double.random(in: 0..<(2 * .pi))
        return CLLocationCoordinate2D(latitude: center.latitude + sin(angle) * spanDegrees * 1.4,
                                      longitude: center.longitude + cos(angle) * spanDegrees * 1.4)
    }

    private func randomCoordinate() -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: center.latitude + Double.random(in: -spanDegrees...spanDegrees),
                               longitude: center.longitude + Double.random(in: -spanDegrees...spanDegrees))
    }

    // MARK: - Movimiento (cada segundo)

    /// Cada cuánto aparece un vuelo nuevo que llega a aterrizar, y cuántos como máximo a la vez.
    private static let spawnInterval: TimeInterval = 120
    private static let maxFlights = 12
    private var lastSpawn = Date()

    private func tick() {
        guard !flights.isEmpty else { seed(); return }
        // Un avión nuevo entra a escena cada ciertos minutos (hasta el tope).
        if flights.count < Self.maxFlights, Date().timeIntervalSince(lastSpawn) >= Self.spawnInterval {
            lastSpawn = Date()
            flights.append(makeArrival())
        }
        var next: [SimFlight] = []
        for var flight in flights {
            if let airport = flight.targetAirport {
                let distance = CLLocation(latitude: flight.coordinate.latitude, longitude: flight.coordinate.longitude)
                    .distance(from: CLLocation(latitude: airport.coordinate.latitude, longitude: airport.coordinate.longitude))
                if distance < 400 {
                    // Aterrizó: nace otro vuelo para mantener el cielo vivo.
                    next.append(makeFlight())
                    continue
                }
                flight.heading = Self.bearing(from: flight.coordinate, to: airport.coordinate)
                flight.phase = distance < 9_000 ? .landing : .approaching
                // Desciende suave con la distancia.
                flight.altitudeFt = max(0, min(flight.altitudeFt, distance / 3.0))
                flight.speedKt = flight.phase == .landing ? 150 : 230
            } else if isFarOutside(flight.coordinate) {
                next.append(makeFlight())
                continue
            }
            flight.coordinate = Self.move(flight.coordinate, headingDegrees: flight.heading, speedKt: flight.speedKt, seconds: 1)
            next.append(flight)
        }
        flights = next
    }

    private func isFarOutside(_ c: CLLocationCoordinate2D) -> Bool {
        abs(c.latitude - center.latitude) > spanDegrees * 1.8 || abs(c.longitude - center.longitude) > spanDegrees * 1.8
    }

    // MARK: - Aeropuertos reales cercanos (para que aterricen donde corresponde)

    private func fetchAirports() async {
        lastAirportFetch = center
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = GameLanguage.current == .en ? "airport" : "aeropuerto"
        request.region = MKCoordinateRegion(center: center,
                                            span: MKCoordinateSpan(latitudeDelta: max(0.5, spanDegrees * 2),
                                                                   longitudeDelta: max(0.5, spanDegrees * 2)))
        request.pointOfInterestFilter = MKPointOfInterestFilter(including: [.airport])
        guard let response = try? await MKLocalSearch(request: request).start() else { return }
        let found = response.mapItems.prefix(6).map {
            Airport(name: $0.name ?? "Aeropuerto",
                    city: $0.placemark.locality ?? $0.name ?? "",
                    coordinate: $0.placemark.coordinate)
        }
        if !found.isEmpty { airports = Array(found) }
    }

    // MARK: - Geometría

    nonisolated static func move(_ c: CLLocationCoordinate2D, headingDegrees: Double, speedKt: Double, seconds: Double) -> CLLocationCoordinate2D {
        let meters = speedKt * 0.514444 * seconds
        let rad = headingDegrees * .pi / 180
        let dLat = (meters * cos(rad)) / 111_320
        let dLon = (meters * sin(rad)) / (111_320 * cos(c.latitude * .pi / 180))
        return CLLocationCoordinate2D(latitude: c.latitude + dLat, longitude: c.longitude + dLon)
    }

    nonisolated static func bearing(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D) -> Double {
        let lat1 = from.latitude * .pi / 180, lat2 = to.latitude * .pi / 180
        let dLon = (to.longitude - from.longitude) * .pi / 180
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        return (atan2(y, x) * 180 / .pi).truncatingRemainder(dividingBy: 360)
    }
}
