import CoreLocation
import MapKit
import SwiftUI
import XCTest
@testable import MyTube

@MainActor
final class DrivingCameraTests: XCTestCase {
    func testCameraFollowsFromBehind() {
        let here = CLLocationCoordinate2D(latitude: 4.6, longitude: -74.08)
        let city = DrivingCamera.camera(at: here, heading: 0, speed: 8, is3D: true)
        let highway = DrivingCamera.camera(at: here, heading: 0, speed: 28, is3D: true)
        XCTAssertEqual(city.pitch, 60)
        XCTAssertGreaterThan(highway.distance, city.distance, "Más lejos en carretera")
        XCTAssertGreaterThan(city.centerCoordinate.latitude, here.latitude, "Mira hacia adelante")
        let flat = DrivingCamera.camera(at: here, heading: 90, speed: 0, is3D: false)
        XCTAssertEqual(flat.pitch, 0)
        XCTAssertEqual(flat.centerCoordinate.longitude, here.longitude, accuracy: 0.000001)
        XCTAssertEqual(DrivingCamera.distance(speed: -1, is3D: true), 380)
    }

    func test3DIsDefaultAndPersists() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("map-\(UUID().uuidString)")
        let store = MapStore(directory: dir)
        XCTAssertTrue(store.map3D)
        store.map3D = false
        XCTAssertFalse(MapStore(directory: dir).map3D)
    }
}
