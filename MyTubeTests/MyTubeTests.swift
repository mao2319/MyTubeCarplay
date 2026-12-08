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

final class SessionVaultTests: XCTestCase {
    func testCookieRoundTripKeepsAttributes() throws {
        let cookie = try XCTUnwrap(HTTPCookie(properties: [
            .name: "SID", .value: "abc", .domain: ".youtube.com", .path: "/",
            .expires: Date().addingTimeInterval(3600), .secure: "TRUE",
        ]))
        let stored = try XCTUnwrap(StoredCookie(cookie: cookie))
        let data = try JSONEncoder().encode([stored])
        let decoded = try JSONDecoder().decode([StoredCookie].self, from: data)
        let restored = try XCTUnwrap(decoded.first?.httpCookie)
        XCTAssertEqual(restored.name, "SID")
        XCTAssertEqual(restored.value, "abc")
        XCTAssertEqual(restored.domain, ".youtube.com")
        XCTAssertTrue(restored.isSecure)
    }

    func testSessionCookieGetsExpiry() throws {
        let cookie = try XCTUnwrap(HTTPCookie(properties: [.name: "s", .value: "1", .domain: "x.com", .path: "/"]))
        XCTAssertNil(cookie.expiresDate)
        XCTAssertNotNil(StoredCookie(cookie: cookie)?.expires)
    }

    func testExpiredCookieIsSkipped() throws {
        let cookie = try XCTUnwrap(HTTPCookie(properties: [
            .name: "old", .value: "1", .domain: "x.com", .path: "/", .expires: Date().addingTimeInterval(-60),
        ]))
        XCTAssertNil(StoredCookie(cookie: cookie))
    }

    func testKnownLoginURLs() {
        let yt = LinkedApp(url: URL(string: "https://m.youtube.com")!, names: [:], symbolName: "x", tintHex: "#000000")
        XCTAssertEqual(yt.effectiveLoginURL.host, "accounts.google.com")
        let other = LinkedApp(url: URL(string: "https://example.org")!, names: [:], symbolName: "x", tintHex: "#000000")
        XCTAssertEqual(other.effectiveLoginURL, other.url)
    }
}

final class CarPlayDiagnosticsTests: XCTestCase {
    func testReadsEntitlementsFromSignedProfile() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>Entitlements</key><dict>\
        <key>com.apple.developer.carplay-maps</key><true/><key>get-task-allow</key><true/></dict></dict></plist>
        """
        var data = Data([0x30, 0x82, 0x01, 0x00]) // cabecera CMS simulada
        data.append(Data(xml.utf8))
        data.append(Data([0x00, 0xA0]))
        let entitlements = try XCTUnwrap(CarPlayDiagnostics.entitlements(fromProvisioningProfile: data))
        XCTAssertEqual(entitlements["com.apple.developer.carplay-maps"] as? Bool, true)
    }
}

final class CarLayoutTests: XCTestCase {
    func testVerticalIsCenteredPortraitColumn() {
        let screen = CGRect(x: 0, y: 0, width: 800, height: 480)
        let frame = CarLayout.vertical.webFrame(in: screen)
        XCTAssertEqual(frame.height, 480)
        XCTAssertEqual(frame.width, 320) // 480·9/16 = 270 → mínimo 320 para la web móvil
        XCTAssertEqual(frame.midX, screen.midX)
    }

    func testHorizontalFillsScreen() {
        let screen = CGRect(x: 0, y: 0, width: 1280, height: 720)
        XCTAssertEqual(CarLayout.horizontal.webFrame(in: screen), screen)
        XCTAssertEqual(CarLayout.vertical.webFrame(in: screen).width, 405)
    }

    func testRotatedPortraitScreen() {
        let screen = CGRect(x: 0, y: 0, width: 720, height: 1280)
        XCTAssertEqual(CarLayout.vertical.webFrame(in: screen), screen)
        XCTAssertEqual(CarLayout.automatic.webFrame(in: screen), screen)
        let band = CarLayout.horizontal.webFrame(in: screen)
        XCTAssertEqual(band.width, 720)
        XCTAssertEqual(band.height, 405)
        XCTAssertEqual(band.midY, screen.midY)
    }
}

@MainActor
final class CatalogManagementTests: XCTestCase {
    private func makeStore() -> AppCatalogStore {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("catalog-\(UUID().uuidString).json")
        return AppCatalogStore(fileURL: url)
    }

    func testMoveSkipsHiddenApps() {
        let store = makeStore()
        let ids = store.apps.map(\.id)
        store.setEnabled(true, for: ids[2])          // YouTube, TikTok(oculta), Instagram
        store.move(id: ids[2], .earlier)            // salta la oculta y pasa antes de YouTube
        XCTAssertEqual(store.enabledApps.first?.id, ids[2])
        XCTAssertFalse(store.canMove(id: ids[2], .earlier))
    }

    func testDeleteAndHidden() {
        let store = makeStore()
        let first = store.apps[0].id
        store.delete(id: first)
        XCTAssertFalse(store.apps.contains { $0.id == first })
        XCTAssertEqual(store.hiddenApps.count, store.apps.filter { !$0.isEnabled }.count)
    }
}

@MainActor
final class CatalogReorderTests: XCTestCase {
    func testReorderVisibleKeepsHiddenSlots() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("catalog-\(UUID().uuidString).json")
        let store = AppCatalogStore(fileURL: url)
        let ids = store.apps.map(\.id)          // [YouTube ✓, TikTok ✗, Instagram ✗, X ✗]
        store.setEnabled(true, for: ids[3])      // X visible
        let visible = store.enabledApps.map(\.id)      // YouTube, X y las apps de música/video
        let dragged = [ids[3]] + visible.filter { $0 != ids[3] }
        store.reorderVisible(dragged)            // arrastrar X al primer lugar
        XCTAssertEqual(store.enabledApps.map(\.id), dragged)
        XCTAssertEqual(store.apps[1].id, ids[1]) // TikTok (oculta) no se movió
    }
}

final class GameTextTests: XCTestCase {
    func testNormalizeKeepsEnye() {
        XCTAssertEqual(GameText.normalize("¡Piña, Camión!"), "piña camion")
    }

    func testSpanishLetters() {
        XCTAssertEqual(GameText.letter(from: "La letra A", language: .es), "a")
        XCTAssertEqual(GameText.letter(from: "be larga", language: .es), "b")
        XCTAssertEqual(GameText.letter(from: "eme de mamá", language: .es), "m")
        XCTAssertEqual(GameText.letter(from: "eñe", language: .es), "ñ")
        XCTAssertEqual(GameText.letter(from: "doble ve", language: .es), "w")
        XCTAssertNil(GameText.letter(from: "elefante", language: .es))
    }

    func testEnglishLetters() {
        XCTAssertEqual(GameText.letter(from: "the letter C", language: .en), "c")
        XCTAssertEqual(GameText.letter(from: "bee", language: .en), "b")
        XCTAssertEqual(GameText.letter(from: "why", language: .en), "y")
    }

    func testOptions() {
        let options = ["Brasil", "Japón", "Francia"]
        XCTAssertEqual(GameText.option(from: "la b", language: .es, options: options), 1)
        XCTAssertEqual(GameText.option(from: "opción C", language: .es, options: options), 2)
        XCTAssertEqual(GameText.option(from: "creo que es Japón", language: .es, options: options), 1)
        XCTAssertEqual(GameText.option(from: "the first one", language: .en, options: options), nil)
        XCTAssertEqual(GameText.option(from: "first", language: .en, options: options), 0)
        XCTAssertNil(GameText.option(from: "Alemania", language: .es, options: options))
    }

    func testNumbers() {
        XCTAssertEqual(GameText.number(from: "somos tres", language: .es), 3)
        XCTAssertEqual(GameText.number(from: "2", language: .en), 2)
        XCTAssertEqual(GameText.number(from: "four", language: .en), 4)
    }

    func testCleanTitle() {
        XCTAssertEqual(GameText.clean("Song Name (feat. Someone) - Remix"), "Song Name")
    }
}

private extension GameText {
    static func option(from raw: String, language: GameLanguage, options: [String]) -> Int? {
        option(from: raw, options: options, language: language)
    }
}

final class WordChainTests: XCTestCase {
    func testSpanishLastSyllable() {
        XCTAssertEqual(WordChain.lastSyllable("casa"), "sa")
        XCTAssertEqual(WordChain.lastSyllable("perro"), "ro")
        XCTAssertEqual(WordChain.lastSyllable("camión"), "mion")
        XCTAssertEqual(WordChain.lastSyllable("árbol"), "bol")
        XCTAssertEqual(WordChain.lastSyllable("leche"), "che")
        XCTAssertEqual(WordChain.lastSyllable("parque"), "que")
        XCTAssertEqual(WordChain.lastSyllable("tren"), "tren")
        XCTAssertEqual(WordChain.lastSyllable("poeta"), "ta")
    }

    func testEnglishLinkIsLastLetter() {
        XCTAssertEqual(WordChain.link(of: "Apple", language: .en), "e")
    }

    func testBanksAreNotEmpty() {
        XCTAssertGreaterThan(WordChain.spanish.count, 100)
        XCTAssertGreaterThan(WordChain.english.count, 100)
        XCTAssertGreaterThanOrEqual(TriviaBank.questions.count, 30)
        for question in TriviaBank.questions {
            XCTAssertEqual(question.optionsES.count, question.optionsEN.count, question.es)
            XCTAssertTrue(question.optionsES.indices.contains(question.answer), question.es)
        }
    }
}

final class MusicPreviewTests: XCTestCase {
    func testParsesLookupAndSkipsItemsWithoutPreview() {
        let json = """
        {"resultCount":3,"results":[
          {"wrapperType":"track","kind":"song","trackId":1,"trackName":"Uno","artistName":"A","previewUrl":"https://audio.example/1.m4a"},
          {"wrapperType":"track","kind":"song","trackId":2,"trackName":"Dos","artistName":"B"},
          {"wrapperType":"track","kind":"song","trackId":1,"trackName":"Uno","artistName":"A","previewUrl":"https://audio.example/1.m4a"}
        ]}
        """
        let songs = MusicPreviewClient.parse(Data(json.utf8))
        XCTAssertEqual(songs.map(\.title), ["Uno"])
    }
}

final class KaraokeTests: XCTestCase {
    func testExtractsFirstVideoID() {
        let html = #"...{"thumbnail":{}},"videoId":"dQw4w9WgXcQ","title":{"runs":[]}...,"videoId":"zzzzzzzzzzz""#
        XCTAssertEqual(KaraokeVideoFinder.videoID(inSearchHTML: html), "dQw4w9WgXcQ")
        XCTAssertNil(KaraokeVideoFinder.videoID(inSearchHTML: "<html></html>"))
    }

    func testResultsURLFallback() {
        let url = KaraokeVideoFinder.resultsURL(query: "Vivir mi vida karaoke")
        XCTAssertEqual(url.host, "m.youtube.com")
        XCTAssertTrue(url.absoluteString.contains("search_query=Vivir%20mi%20vida%20karaoke"))
    }

    func testParsesAppleMusicLink() {
        let json = #"{"results":[{"kind":"song","trackId":7,"trackName":"Vivir Mi Vida","artistName":"Marc Anthony","previewUrl":"https://a.example/p.m4a","trackViewUrl":"https://music.apple.com/co/album/x?i=7"}]}"#
        let song = MusicPreviewClient.parse(Data(json.utf8)).first
        XCTAssertEqual(song?.appleMusicURL?.host, "music.apple.com")
    }

    func testKaraokeIsNotListedAsGame() {
        XCTAssertFalse(GameKind.games.contains(.karaoke))
        XCTAssertFalse(GameKind.games.contains(.assistant))
        XCTAssertEqual(GameKind.games.count, 14)
    }
}


@MainActor
final class DefaultAppsTests: XCTestCase {
    func testMusicAndVideoAppsIncludedByDefault() {
        let hosts = Set(LinkedApp.defaults.map(\.host))
        for host in ["open.spotify.com", "www.deezer.com", "music.apple.com", "music.amazon.com", "www.primevideo.com", "music.youtube.com"] {
            XCTAssertTrue(hosts.contains(host), host)
        }
        let ytMusic = LinkedApp.defaults.first { $0.host == "music.youtube.com" }!
        XCTAssertTrue(ytMusic.effectiveLoginURL.absoluteString.contains("music.youtube.com"))
    }

    func testExistingCatalogGetsNewDefaultsOnce() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("catalog-\(UUID().uuidString).json")
        let old = Array(LinkedApp.defaults.prefix(4))
        try JSONEncoder().encode(old).write(to: url)
        let store = AppCatalogStore(fileURL: url)
        XCTAssertEqual(store.apps.count, LinkedApp.defaults.count)
        let spotify = try XCTUnwrap(store.apps.first { $0.host == "open.spotify.com" })
        store.delete(id: spotify.id)
        let reopened = AppCatalogStore(fileURL: url)
        XCTAssertFalse(reopened.apps.contains { $0.host == "open.spotify.com" }, "No debe volver a agregar una app eliminada")
    }

    /// Quien ya tenía el catálogo de la versión 2 recibe Netflix una sola vez.
    func testVersionTwoCatalogGetsNetflix() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("catalog-\(UUID().uuidString).json")
        try JSONEncoder().encode(Array(LinkedApp.defaults.prefix(10))).write(to: url)
        UserDefaults.standard.set(2, forKey: "catalog.defaultsVersion.\(url.lastPathComponent)")
        let store = AppCatalogStore(fileURL: url)
        let netflix = try XCTUnwrap(store.apps.first { $0.host == "www.netflix.com" })
        XCTAssertTrue(netflix.isEnabled)
        XCTAssertEqual(store.apps.count, 11)
        XCTAssertEqual(netflix.effectiveLoginURL.absoluteString, "https://www.netflix.com/login")
        XCTAssertEqual(LaunchCommand.parse("Lets Go, abre Netflix", apps: store.visibleApps), .app(netflix.id))
    }
}
