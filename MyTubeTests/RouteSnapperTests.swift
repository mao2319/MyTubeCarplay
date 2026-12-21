import CoreLocation
import MapKit
import XCTest
@testable import MyTube

final class RouteSnapperTests: XCTestCase {
    /// Ruta recta hacia el norte, de ~1,1 km.
    private let route: [MKMapPoint] = [
        MKMapPoint(CLLocationCoordinate2D(latitude: 4.600, longitude: -74.080)),
        MKMapPoint(CLLocationCoordinate2D(latitude: 4.610, longitude: -74.080)),
    ]

    func testSnapsGPSOntoRouteLine() throws {
        // GPS ~11 m al este de la vía.
        let gps = CLLocationCoordinate2D(latitude: 4.605, longitude: -74.0799)
        let snap = try XCTUnwrap(RouteSnapper.snap(gps, to: route))
        XCTAssertEqual(snap.coordinate.longitude, -74.080, accuracy: 0.000_01)
        XCTAssertEqual(snap.coordinate.latitude, 4.605, accuracy: 0.000_05)
        XCTAssertEqual(snap.distance, 11, accuracy: 2)
        XCTAssertEqual(snap.bearing, 0, accuracy: 1)
    }

    func testAdvancesAlongRoute() throws {
        let snap = try XCTUnwrap(RouteSnapper.snap(CLLocationCoordinate2D(latitude: 4.605, longitude: -74.080), to: route))
        // 15 m/s durante 1 s: ~15 m más al norte, sobre la vía.
        let ahead = RouteSnapper.advance(snap, by: 15, along: route)
        let moved = CLLocation(latitude: ahead.coordinate.latitude, longitude: ahead.coordinate.longitude)
            .distance(from: CLLocation(latitude: 4.605, longitude: -74.080))
        XCTAssertEqual(moved, 15, accuracy: 1)
        XCTAssertGreaterThan(ahead.coordinate.latitude, 4.605)
        // Al final de la ruta se queda en el último punto.
        let end = RouteSnapper.advance(snap, by: 5_000, along: route)
        XCTAssertEqual(end.coordinate.latitude, 4.610, accuracy: 0.000_01)
    }

    func testProjectsStraightWithoutRoute() {
        let start = CLLocationCoordinate2D(latitude: 4.6, longitude: -74.08)
        let east = RouteSnapper.project(start, bearing: 90, meters: 100)
        let distance = CLLocation(latitude: east.latitude, longitude: east.longitude).distance(from: CLLocation(latitude: 4.6, longitude: -74.08))
        XCTAssertEqual(distance, 100, accuracy: 1)
        XCTAssertGreaterThan(east.longitude, start.longitude)
    }

    func testSpeedLimitParsing() {
        XCTAssertEqual(SpeedLimitStore.parse("60"), 60)
        XCTAssertEqual(SpeedLimitStore.parse("30 mph") ?? 0, 48.27, accuracy: 0.1)
        XCTAssertNil(SpeedLimitStore.parse("CO:urban"))
        XCTAssertNil(SpeedLimitStore.parse("none"))
    }
}
