import CoreLocation
import MapKit
import XCTest
@testable import MyTube

@MainActor
final class LetsGoMapTests: XCTestCase {
    func testDistanceUnitsForVoiceAndScreen() {
        XCTAssertEqual(DistanceUnit.metric.spoken(412, language: .es), "400 metros")
        XCTAssertEqual(DistanceUnit.metric.spoken(2_500, language: .es), "2,5 kilómetros")
        XCTAssertEqual(DistanceUnit.metric.spoken(3_000, language: .en), "3 kilometers")
        XCTAssertEqual(DistanceUnit.imperial.spoken(1_609.34, language: .en), "1 miles")
        XCTAssertEqual(DistanceUnit.imperial.spoken(100, language: .es), "300 pies")
        XCTAssertEqual(DistanceUnit.metric.short(355), "360 m")
        XCTAssertEqual(DistanceUnit.metric.speed(27.78), 100)
        XCTAssertEqual(DistanceUnit.imperial.speed(26.82), 60)
    }

    func testServiceMatching() {
        XCTAssertEqual(ServiceKind.match("busca un montallantas"), .tireRepair)
        XCTAssertEqual(ServiceKind.match("taller mecánico cerca"), .mechanic)
        XCTAssertEqual(ServiceKind.match("find a hotel"), .hotel)
        XCTAssertEqual(ServiceKind.match("dónde hay una gasolinera"), .gasStation)
        XCTAssertNil(ServiceKind.match("cuéntame un chiste"))
    }

    func testAssistantOpensMapAndServices() {
        XCTAssertEqual(LaunchCommand.parse("Lets Go, abre el mapa", apps: []), .map)
        XCTAssertEqual(LaunchCommand.parse("busca un montallantas", apps: []), .service(.tireRepair))
        XCTAssertEqual(LaunchTarget(identifier: LaunchTarget.service(.hotel).identifier), .service(.hotel))
    }

    func testEveryIncidentHasSubtypes() {
        for kind in IncidentKind.allCases {
            XCTAssertFalse(kind.subtypes.isEmpty, kind.rawValue)
            XCTAssertEqual(Set(kind.subtypes.map(\.id)).count, kind.subtypes.count, kind.rawValue)
        }
        XCTAssertEqual(IncidentKind.hazard.subtypeTitle("pothole"), String(localized: "Hueco"))
    }

    func testBearingAndSegmentDistance() {
        let a = CLLocationCoordinate2D(latitude: 4.60, longitude: -74.08)
        let north = CLLocationCoordinate2D(latitude: 4.70, longitude: -74.08)
        let east = CLLocationCoordinate2D(latitude: 4.60, longitude: -73.98)
        XCTAssertEqual(NavigationEngine.bearing(from: a, to: north), 0, accuracy: 1)
        XCTAssertEqual(NavigationEngine.bearing(from: a, to: east), 90, accuracy: 1)

        let start = MKMapPoint(a), end = MKMapPoint(north)
        let onLine = MKMapPoint(CLLocationCoordinate2D(latitude: 4.65, longitude: -74.08))
        XCTAssertLessThan(NavigationEngine.distance(from: onLine, toSegment: start, end), 1)
        let offLine = MKMapPoint(CLLocationCoordinate2D(latitude: 4.65, longitude: -74.079))
        XCTAssertEqual(NavigationEngine.distance(from: offLine, toSegment: start, end), 111, accuracy: 10)
    }

    func testStorePersistsPlacesTripsAndWallet() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("map-\(UUID().uuidString)")
        let store = MapStore(directory: dir)
        let place = SavedPlace(name: "Oficina", address: "Calle 1", coordinate: .init(latitude: 4.6, longitude: -74.1))
        store.addFavorite(place)
        store.addFavorite(place) // duplicado
        store.setHome(place)
        store.collect(.coin)
        store.collect(.diamond)
        var trip = TripRecord(startedAt: Date().addingTimeInterval(-600), startName: "A", startLatitude: 0, startLongitude: 0)
        trip.endedAt = Date()
        trip.distanceMeters = 5_000
        store.saveTrip(trip)

        let reopened = MapStore(directory: dir)
        XCTAssertEqual(reopened.favorites.count, 1)
        XCTAssertEqual(reopened.home?.name, String(localized: "Hogar"))
        XCTAssertEqual(reopened.wallet, Wallet(coins: 1, diamonds: 1))
        XCTAssertEqual(reopened.trips.first?.duration ?? 0, 600, accuracy: 2)
        XCTAssertFalse(reopened.shareLocation, "Compartir la posición debe estar apagado por defecto")
    }

    func testMapCellsCoverNeighbors() {
        let (row, col) = LetsGoCloud.cell(.init(latitude: 4.61, longitude: -74.07))
        XCTAssertEqual(row, 23)
        XCTAssertEqual(col, -371)
    }

    func testPinDecodingFromServer() throws {
        let json = """
        [{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","author_id":"6F9619FF-8B86-D011-B42D-00C04FC964F0","author_name":"Puma22","author_avatar":"🐯",
          "kind":"incident","incident":"police","subtype":"visible","body":null,"audio_path":null,"latitude":4.6,"longitude":-74.1,
          "created_at":"2026-12-02T15:00:00.123+00:00","expires_at":"2026-12-02T16:00:00+00:00","confirmations":2,"dismissals":0,"hidden":false}]
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { d in
            let text = try d.singleValueContainer().decode(String.self)
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return f.date(from: text) ?? ISO8601DateFormatter().date(from: text) ?? Date()
        }
        let pins = try decoder.decode([MapPin].self, from: Data(json.utf8))
        XCTAssertEqual(pins.first?.incident, .police)
        XCTAssertEqual(pins.first?.confirmations, 2)
    }
}
