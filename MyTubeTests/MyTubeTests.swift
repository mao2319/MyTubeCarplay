import CoreLocation
import XCTest
@testable import MyTube

final class LocalizedNameTests: XCTestCase {
    func testUsesDeviceLanguage() {
        let names = ["es": "Videos", "en": "Videos EN"]
        XCTAssertEqual(LocalizedName.resolve(names, fallback: "x", preferredLanguages: ["es-CO"]), "Videos")
    }

    func testFallsBackToEnglishThenHost() {
        XCTAssertEqual(LocalizedName.resolve(["en": "Tube"], fallback: "x", preferredLanguages: ["fr-FR"]), "Tube")
        XCTAssertEqual(LocalizedName.resolve([:], fallback: "m.youtube.com", preferredLanguages: ["fr"]), "m.youtube.com")
    }
}

final class EqualizerTests: XCTestCase {
    func testPresetsHaveTenBands() {
        for preset in EqualizerPreset.all {
            XCTAssertEqual(preset.gains.count, EqualizerSettings.frequencies.count, preset.id)
        }
    }

    func testFlatEqualizerIsTransparent() {
        var settings = EqualizerSettings()
        settings.isEnabled = true
        let eq = BiquadEqualizer(settings: settings)
        var samples: [Float] = (0..<512).map { sinf(Float($0) * 0.05) }
        let original = samples
        eq.process(samples: &samples)
        for (a, b) in zip(samples, original) { XCTAssertEqual(a, b, accuracy: 1e-5) }
    }

    func testBassBoostRaisesLowFrequencyEnergy() {
        var settings = EqualizerSettings()
        settings.isEnabled = true
        settings.apply(.bass)
        let eq = BiquadEqualizer(settings: settings)
        eq.prepare(sampleRate: 44_100, channels: 1, isFloat: true, isNonInterleaved: true)
        // Seno de 60 Hz
        var samples: [Float] = (0..<44_100).map { sinf(2 * .pi * 60 * Float($0) / 44_100) * 0.1 }
        let inputRMS = rms(samples)
        eq.process(samples: &samples)
        XCTAssertGreaterThan(rms(Array(samples.suffix(22_050))), inputRMS * 1.2)
    }

    func testPeakingCoefficientsIdentityAtZeroGain() {
        let c = BiquadEqualizer.peaking(frequency: 1000, gainDB: 0, q: 1, sampleRate: 48_000)
        XCTAssertEqual(c, .identity)
    }

    private func rms(_ x: [Float]) -> Float {
        sqrtf(x.reduce(0) { $0 + $1 * $1 } / Float(x.count))
    }
}

final class RadioRankingTests: XCTestCase {
    private func station(_ id: String, _ name: String, lat: Double? = nil, lon: Double? = nil, clicks: Int = 0) -> RadioStation {
        RadioStation(stationUUID: id, name: name, url: "https://example.com/\(id)", geoLat: lat, geoLong: lon, clickCount: clicks)
    }

    func testNearbyFirstThenRegionalThenNationalWithoutDuplicates() {
        let medellin = CLLocation(latitude: 6.2442, longitude: -75.5812)
        let near = station("1", "Local FM", lat: 6.25, lon: -75.57)
        let far = station("2", "Bogotá FM", lat: 4.71, lon: -74.07)
        let regional = station("3", "Antioquia Radio")
        let national = station("4", "Nacional")
        let duplicateName = station("5", "local fm")

        let result = RadioRanking.merge(origin: medellin,
                                        geo: [far, near],
                                        regional: [regional, duplicateName],
                                        national: [national, near])
        // Bogotá queda fuera del radio de 120 km y "local fm" es duplicado por nombre.
        XCTAssertEqual(result.map(\.station.id), ["1", "3", "4"])
        XCTAssertNotNil(result.first?.distance)
    }

    func testWithoutLocationUsesRegionalAndNational() {
        let result = RadioRanking.merge(origin: nil, geo: [], regional: [station("a", "A")], national: [station("b", "B")])
        XCTAssertEqual(result.map(\.station.id), ["a", "b"])
    }
}
