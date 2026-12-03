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
        XCTAssertEqual(ServiceKind.match("busca una electrolinera"), .evCharger)
        XCTAssertEqual(ServiceKind.match("necesito cargar el carro"), .evCharger)
        XCTAssertEqual(ServiceKind.match("find an EV charger"), .evCharger)
        XCTAssertEqual(ServiceKind.match("busca un baño"), .restroom)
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
        XCTAssertTrue(reopened.shareLocation, "Mostrarse a otros conductores viene activado")
        XCTAssertTrue(reopened.autoPlayAudio)
        XCTAssertTrue(reopened.readCommunity)
        XCTAssertTrue(reopened.handsFree)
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


@MainActor
final class MapAssistantTests: XCTestCase {
    func testWakeWord() {
        XCTAssertEqual(MapAssistant.wakeCommand("Lets Go, llévame a casa"), "llevame a casa")
        XCTAssertEqual(MapAssistant.wakeCommand("oye lets go"), "")
        XCTAssertNil(MapAssistant.wakeCommand("vamos a la casa"))
    }

    func testDestinationQuery() {
        XCTAssertEqual(MapAssistant.destinationQuery(from: "Llévame al aeropuerto"), "aeropuerto")
        XCTAssertEqual(MapAssistant.destinationQuery(from: "take me to Central Park"), "central park")
    }

    func testOverpassParsing() {
        let json = """
        {"elements":[{"type":"node","id":1,"lat":4.6,"lon":-74.08,"tags":{"highway":"speed_camera","maxspeed":"60"}},
                     {"type":"node","id":2,"lat":4.61,"lon":-74.08,"tags":{"highway":"traffic_signals"}}]}
        """
        let features = RoadFeatures.parse(Data(json.utf8)) ?? []
        XCTAssertEqual(features.count, 2)
        XCTAssertEqual(features.first { $0.kind == .speedCamera }?.maxSpeed, "60")
        XCTAssertTrue(RoadFeatures.query(around: .init(latitude: 4.6, longitude: -74.08), radius: 4000).contains("speed_camera"))
    }

    func testAheadDetection() {
        let here = CLLocation(latitude: 4.60, longitude: -74.08)
        XCTAssertTrue(RoadFeatures.isAhead(.init(latitude: 4.605, longitude: -74.08), of: here, heading: 0))
        XCTAssertFalse(RoadFeatures.isAhead(.init(latitude: 4.595, longitude: -74.08), of: here, heading: 0))
    }
}

@MainActor
final class RemoteConfigTests: XCTestCase {
    func testConfigDecodesWithDefaults() throws {
        let json = """
        {"version":3,"sections":{"karaoke":false},"apps":[{"host":"tiktok.com","enabled":false,"icon":null}],"icons":{"map":"https://x.supabase.co/m.png"},"games":{"trivia":"https://x/t.png"}}
        """
        let config = try JSONDecoder().decode(LetsGoConfig.self, from: Data(json.utf8))
        XCTAssertFalse(config.sections.karaoke)
        XCTAssertTrue(config.sections.map, "Lo que no viene, queda activado")
        XCTAssertEqual(config.apps.first?.enabled, false)
        XCTAssertEqual(config.games["trivia"], "https://x/t.png")
        XCTAssertNotNil(try? JSONDecoder().decode(LetsGoConfig.self, from: Data("{}".utf8)))
    }

    func testOfficialAppStoreIcons() {
        XCTAssertEqual(IconProvider.appStoreID(for: "m.youtube.com"), 544007664)
        XCTAssertEqual(IconProvider.appStoreID(for: "music.youtube.com"), 1017492454)
        XCTAssertEqual(IconProvider.appStoreID(for: "open.spotify.com"), 324684580)
        XCTAssertNil(IconProvider.appStoreID(for: "example.org"))
    }
}


@MainActor
final class HomeAssistantTests: XCTestCase {
    func testIntents() {
        XCTAssertEqual(HomeAssistant.intent(for: "Háblame del pronóstico del tiempo"), .weather(day: 0, city: nil))
        XCTAssertEqual(HomeAssistant.intent(for: "¿Va a llover mañana?"), .weather(day: 1, city: nil))
        XCTAssertEqual(HomeAssistant.intent(for: "¿Cómo está el clima en Medellín?"), .weather(day: 0, city: "Medellín"))
        XCTAssertEqual(HomeAssistant.intent(for: "clima en este momento"), .weather(day: 0, city: nil))
        XCTAssertEqual(HomeAssistant.intent(for: "Recomiéndame restaurantes cerca"), .places(.restaurant))
        XCTAssertEqual(HomeAssistant.intent(for: "Dame una gasolinera cerca"), .places(.gasStation))
        XCTAssertEqual(HomeAssistant.intent(for: "Llévame al aeropuerto"), .navigate("aeropuerto"))
        XCTAssertEqual(HomeAssistant.intent(for: "Pon Spotify"), .launch)
        XCTAssertEqual(HomeAssistant.intent(for: "¿Qué hora es?"), .time)
        XCTAssertEqual(HomeAssistant.intent(for: "What's the weather like?"), .weather(day: 0, city: nil))
        XCTAssertEqual(HomeAssistant.intent(for: "Find a gas station"), .places(.gasStation))
        XCTAssertEqual(HomeAssistant.intent(for: "¿Quién ganó el mundial de 2010?"), .open)
    }

    func testWeatherParsing() {
        let json = """
        {"current":{"temperature_2m":18.4,"apparent_temperature":17.2,"relative_humidity_2m":70,"weather_code":61,"wind_speed_10m":9.5},
         "daily":{"time":["2026-12-02","2026-12-03"],"weather_code":[61,2],"temperature_2m_max":[20.1,22],"temperature_2m_min":[9.8,10],"precipitation_probability_max":[80,null]}}
        """
        let report = WeatherService.parse(Data(json.utf8), place: "Bogotá")
        XCTAssertEqual(report?.days.count, 2)
        XCTAssertEqual(report?.days.first?.rainChance, 80)
        XCTAssertNil(report?.days.last?.rainChance)
        let spoken = report?.spoken(day: 0, .es) ?? ""
        XCTAssertTrue(spoken.contains("18 grados") && spoken.contains("lluvia"), spoken)
        XCTAssertTrue((report?.spoken(day: 1, .es) ?? "").hasPrefix("Mañana en Bogotá"))
        let url = WeatherService.url(for: .init(latitude: 4.60971, longitude: -74.08175)).absoluteString
        XCTAssertTrue(url.contains("latitude=4.61") && url.contains("longitude=-74.08"), url)
    }
}

@MainActor
final class VoiceUpdatesTests: XCTestCase {
    func testWakeWords() {
        XCTAssertEqual(MapAssistant.wakeCommand("Go"), "")
        XCTAssertEqual(MapAssistant.wakeCommand("Hey Go, busca un hotel"), "busca un hotel")
        XCTAssertEqual(MapAssistant.wakeCommand("Hey Lets Go"), "")
        XCTAssertEqual(MapAssistant.wakeCommand("Let's go, take me home"), "take me home")
        XCTAssertNil(MapAssistant.wakeCommand("we should go home"))
    }

    func testGreetingByHour() {
        XCTAssertEqual(MapAssistant.greeting(hour: 8, .es), "¡Buenos días!")
        XCTAssertEqual(MapAssistant.greeting(hour: 15, .es), "¡Buenas tardes!")
        XCTAssertEqual(MapAssistant.greeting(hour: 22, .es), "¡Buenas noches!")
        XCTAssertEqual(MapAssistant.greeting(hour: 2, .es), "¡Buenas noches!")
    }

    func testChooseResultByVoice() {
        let names = ["Hotel Tequendama", "Hotel Las Dos Palmas", "Hotel Dann"]
        XCTAssertEqual(VoiceChoice.index(in: "el segundo", names: names), 1)
        XCTAssertEqual(VoiceChoice.index(in: "el Tequendama por favor", names: names), 0)
        XCTAssertEqual(VoiceChoice.index(in: "Hotel Dann", names: names), 2)
        XCTAssertNil(VoiceChoice.index(in: "un hotel", names: names))
        XCTAssertNil(VoiceChoice.index(in: "el quinto", names: names))
    }

    func testRewardsConfig() throws {
        let json = #"{"rewards":{"enabled":false,"spacing":5,"diamondEvery":0}}"#
        let config = try JSONDecoder().decode(LetsGoConfig.self, from: Data(json.utf8))
        XCTAssertFalse(config.rewards.enabled)
        XCTAssertEqual(config.rewards.spacing, 100)
        XCTAssertEqual(config.rewards.diamondEvery, 1)
        XCTAssertTrue(LetsGoConfig().rewards.enabled)
    }

    func testJokesAndAudiobooks() {
        for language in GameLanguage.allCases {
            XCTAssertGreaterThan(KnowledgeBase.jokes(language).count, 15)
            XCTAssertGreaterThan(KnowledgeBase.audiobooks(language).count, 8)
        }
        XCTAssertTrue(JokesGame.matches("una abeja zumba nada más", "Zumba"))
        XCTAssertFalse(JokesGame.matches("no sé", "Porque tiene muchos problemas"))
        let books = KnowledgeBase.audiobooks(.es)
        XCTAssertEqual(AudiobookLibrary.find("quiero la isla del tesoro", in: books)?.id, "isladeltesoro_1509_librivox")
        XCTAssertNil(AudiobookLibrary.find("xyz", in: books))
        let json = #"{"result":[{"name":"b_64kb.mp3","format":"64Kbps MP3"},{"name":"a_64kb.mp3","format":"64Kbps MP3"},{"name":"a.ogg","format":"Ogg Vorbis"}]}"#
        XCTAssertEqual(AudiobookLibrary.parse(Data(json.utf8), id: "x").map(\.lastPathComponent), ["a_64kb.mp3", "b_64kb.mp3"])
        XCTAssertEqual(LaunchCommand.parse("juega chistes", apps: []), .game(.jokes))
        XCTAssertEqual(LaunchCommand.parse("pon audiolibros", apps: []), .game(.audiobooks))
    }

    func testGameAndServiceIconsExist() {
        for kind in GameKind.allCases { XCTAssertNotNil(UIImage(named: "game-\(kind.rawValue)"), kind.rawValue) }
        for service in ServiceKind.allCases { XCTAssertNotNil(UIImage(named: "service-\(service.rawValue)"), service.rawValue) }
    }

    func testDefaultSettings() {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        XCTAssertFalse(settings.iridescentBorder)
        XCTAssertTrue(settings.pauseWhileDriving)
        XCTAssertEqual(settings.voiceGender, .female)
    }
}

@MainActor
final class UtilitiesTests: XCTestCase {
    private func es(_ text: String, previous: Double? = nil) -> Double? { VoiceCalculator.evaluate(text, previous: previous, language: .es) }

    func testVoiceCalculatorSpanish() {
        XCTAssertEqual(es("25 por 4"), 100)
        XCTAssertEqual(es("¿Cuánto es 2 más 3 por 4?"), 14)
        XCTAssertEqual(es("20 por ciento de 150"), 30)
        XCTAssertEqual(es("20 % de 150"), 30)
        XCTAssertEqual(es("150 menos 10 por ciento"), 135)
        XCTAssertEqual(es("raíz cuadrada de 81"), 9)
        XCTAssertEqual(es("2 elevado a 10"), 1024)
        XCTAssertEqual(es("5 al cuadrado"), 25)
        XCTAssertEqual(es("1.500 más 0,5"), 1500.5)
        XCTAssertEqual(es("100 dividido entre 8"), 12.5)
        XCTAssertEqual(es("más 5", previous: 10), 15)
        XCTAssertEqual(es("dos por tres"), 6)
        XCTAssertEqual(es("( 2 + 3 ) × 4"), 20)
        XCTAssertNil(es("10 entre 0"))
        XCTAssertNil(es("hola"))
    }

    func testVoiceCalculatorEnglish() {
        XCTAssertEqual(VoiceCalculator.evaluate("what's 1,200 divided by 4", language: .en), 300)
        XCTAssertEqual(VoiceCalculator.evaluate("15 percent of 80", language: .en), 12)
        XCTAssertEqual(VoiceCalculator.evaluate("2.5 times 4", language: .en), 10)
    }

    func testCompassFormats() {
        XCTAssertEqual(CompassModel.degrees(4.6097, positive: "N", negative: "S"), "4°36'35\" N")
        XCTAssertEqual(CompassModel.degrees(-74.0817, positive: "E", negative: "O"), "74°4'54\" O")
        XCTAssertEqual(CompassModel.cardinal(0, .es), "N")
        XCTAssertEqual(CompassModel.cardinal(359, .es), "N")
        XCTAssertEqual(CompassModel.cardinal(270, .es), "O")
        XCTAssertEqual(CompassModel.cardinal(270, .en), "W")
    }

    func testCalendarGrid() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Bogota")!
        calendar.firstWeekday = 2
        let date = calendar.date(from: DateComponents(year: 2026, month: 12, day: 2))!
        let days = CalendarView.days(in: date, calendar: calendar)
        XCTAssertEqual(days.count, 32) // 1 de diciembre de 2026 es martes: un espacio + 31 días
        XCTAssertNil(days[0])
    }

    func testOpenUtilitiesByVoice() {
        XCTAssertEqual(LaunchCommand.parse("abre la calculadora", apps: []), .utility(.calculator))
        XCTAssertEqual(LaunchCommand.parse("abre la brújula", apps: []), .utility(.compass))
        XCTAssertEqual(LaunchTarget(identifier: "utility:calendar"), .utility(.calendar))
        XCTAssertTrue(LetsGoConfig().sections.utilities)
    }
}
