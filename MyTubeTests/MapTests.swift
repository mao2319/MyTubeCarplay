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
        XCTAssertEqual(ServiceKind.match("busca comida rápida"), .fastFood)
        XCTAssertEqual(ServiceKind.match("quiero comida"), .restaurant)
        XCTAssertEqual(ServiceKind.match("una pizza cerca"), .pizza)
        XCTAssertEqual(ServiceKind.match("busca una cafetería"), .cafe)
        XCTAssertEqual(ServiceKind.match("bares cerca"), .bar)
        XCTAssertEqual(ServiceKind.match("llévame al aeropuerto"), .airport)
        XCTAssertEqual(ServiceKind.match("busca un banco"), .bank)
        XCTAssertEqual(ServiceKind.match("un cajero"), .atm)
        XCTAssertEqual(ServiceKind.match("cine cerca"), .cinema)
        XCTAssertNotEqual(ServiceKind.match("medicine"), .cinema)
        XCTAssertEqual(ServiceKind.match("terminal de transporte"), .busStation)
        // Servicios nuevos.
        XCTAssertEqual(ServiceKind.match("busca un motel"), .motel)
        XCTAssertEqual(ServiceKind.match("find a hotel"), .hotel) // "motel" ya no secuestra "hotel"
        XCTAssertEqual(ServiceKind.match("un parque de diversiones"), .amusementPark)
        XCTAssertEqual(ServiceKind.match("universidad cerca"), .university)
        XCTAssertEqual(ServiceKind.match("un colegio"), .school)
        XCTAssertEqual(ServiceKind.match("una farmacia"), .pharmacy)
        XCTAssertEqual(ServiceKind.match("un estadio"), .stadium)
        XCTAssertEqual(ServiceKind.match("busca una ferretería"), .hardwareStore)
        XCTAssertEqual(ServiceKind.match("una heladería"), .iceCream)
        XCTAssertEqual(ServiceKind.match("cancha de futbol"), .sports)
        XCTAssertEqual(ServiceKind.match("empanadas cerca"), .empanadas)
        XCTAssertEqual(ServiceKind.match("un gimnasio"), .gym)
        // Aeropuerto busca con un radio amplio (en Bogotá El Dorado queda lejos).
        XCTAssertGreaterThan(ServiceKind.airport.searchRadiusMeters, 100_000)
        XCTAssertEqual(ServiceKind.gasStation.searchRadiusMeters, 15_000)
        for service in ServiceKind.allCases { XCTAssertNotNil(UIImage(named: "service-\(service.rawValue)"), service.rawValue) }
        // Orden alfabético por nombre.
        let titles = ServiceKind.sortedByTitle.map(\.title)
        XCTAssertEqual(titles, titles.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending })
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
        XCTAssertFalse(reopened.shareLocation, "Mostrarse a otros conductores viene desactivado (consentimiento)")
        reopened.shareLocation = true
        XCTAssertTrue(MapStore(directory: dir).shareLocation, "Si el conductor lo activa, se respeta")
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
        XCTAssertEqual(MapAssistant.wakeCommand("Lets Go, llévame a casa"), "llévame a casa")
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
        XCTAssertFalse(LetsGoConfig().rewards.enabled, "Monedas y diamantes vienen apagados")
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

@MainActor
final class TollsAndExpensesTests: XCTestCase {
    private func points(_ coordinates: [(Double, Double)]) -> [MKMapPoint] {
        coordinates.map { MKMapPoint(CLLocationCoordinate2D(latitude: $0.0, longitude: $0.1)) }
    }

    private func toll(_ name: String, _ lat: Double, _ lng: Double) -> Toll {
        Toll(name: name, latitude: lat, longitude: lng, cars: 16_100, buses: 17_900, semiTrucks: 0, source: "ANI", date: "2026-01-16")
    }

    func testOfficialTollsIncluded() {
        let book = KnowledgeBase.tolls
        XCTAssertGreaterThan(book.count, 150)
        XCTAssertEqual(book.first { $0.name == "Chinauta" }?.cars, 16_100)
        XCTAssertNotNil(book.first { $0.name == "Chusacá" })
    }

    func testTollsAlongRoute() {
        let route = points([(4.60, -74.10), (4.40, -74.30), (4.20, -74.50)])
        let book = [toll("B", 4.30, -74.40), toll("A", 4.50, -74.20), toll("A2", 4.5005, -74.2004), toll("Lejos", 4.50, -74.40)]
        let found = TollBook.tolls(along: route, in: book).map(\.name)
        XCTAssertEqual(found.count, 2, "A y A2 son una pareja: cuentan una vez")
        XCTAssertTrue(found[0].hasPrefix("A"))
        XCTAssertEqual(found[1], "B")
        XCTAssertEqual(TollBook.tolls(along: route.reversed(), in: book).map(\.name).first, "B")
        XCTAssertTrue(TollBook.tolls(along: [], in: book).isEmpty)
    }

    func testTollPriceByVehicle() {
        let item = toll("X", 0, 0)
        XCTAssertEqual(item.price(for: .car), 16_100)
        XCTAssertEqual(item.price(for: .bus), 17_900)
        XCTAssertEqual(item.price(for: .motorcycle), 0)
        XCTAssertNil(item.price(for: .semiTruck))
        let two = [RouteToll(toll: item, price: 16_100), RouteToll(toll: item, price: 16_100)]
        XCTAssertTrue(TollBook.spoken(two, unknown: false, .es).contains("2 peajes"))
        XCTAssertTrue(TollBook.spoken(two, unknown: false, .es).contains("32200"))
    }

    func testParseExpenses() {
        XCTAssertEqual(ExpenseCommand.parse("Registra el costo del peaje de Chinauta por 19.000 pesos", .es),
                       .add(concept: "Peaje de chinauta", category: .toll, amount: 19_000))
        XCTAssertEqual(ExpenseCommand.parse("registra tanqueada en Terpel de Espinal por 100.000 pesos", .es),
                       .add(concept: "Tanqueada en terpel de espinal", category: .fuel, amount: 100_000))
        XCTAssertEqual(ExpenseCommand.parse("gasté 25 mil en almuerzo", .es), .add(concept: "Almuerzo", category: .food, amount: 25_000))
        XCTAssertEqual(ExpenseCommand.parse("anota parqueadero por cien mil pesos", .es), .add(concept: "Parqueadero", category: .parking, amount: 100_000))
        XCTAssertEqual(ExpenseCommand.parse("registra hotel por $180,000", .es), .add(concept: "Hotel", category: .lodging, amount: 180_000))
        XCTAssertEqual(ExpenseCommand.parse("registra el peaje", .es), .missingAmount)
        XCTAssertEqual(ExpenseCommand.parse("¿cuánto llevo gastado?", .es), .summary)
        XCTAssertEqual(ExpenseCommand.parse("borra el último gasto", .es), .deleteLast)
        XCTAssertNil(ExpenseCommand.parse("agrega una parada en Melgar", .es))
        XCTAssertNil(ExpenseCommand.parse("llévame al aeropuerto", .es))
    }

    func testExpenseHistoryPersistsAndDeletes() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("expenses-\(UUID().uuidString).json")
        let trip = UUID()
        let store = ExpenseStore(fileURL: url)
        store.add(Expense(concept: "Peaje", category: .toll, amount: 16_100, tripId: trip))
        store.add(Expense(concept: "Almuerzo", category: .food, amount: 30_000))
        let reopened = ExpenseStore(fileURL: url)
        XCTAssertEqual(reopened.expenses.count, 2)
        XCTAssertEqual(reopened.ofTrip(trip).map(\.concept), ["Peaje"])
        reopened.delete(reopened.expenses[0].id)
        XCTAssertEqual(ExpenseStore(fileURL: url).expenses.map(\.concept), ["Peaje"])
    }

    func testActiveTripKeepsOldAndNewStops() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("map-\(UUID().uuidString)")
        let store = MapStore(directory: dir)
        let place = SavedPlace(name: "Melgar", address: "", coordinate: .init(latitude: 4.2, longitude: -74.64))
        let trip = TripRecord(startedAt: Date(), startName: "A", startLatitude: 0, startLongitude: 0)
        store.saveActive(.init(trip: trip, destination: place, stop: place, stops: nil))
        XCTAssertEqual(store.activeTrip?.stop?.name, "Melgar")
        store.saveActive(.init(trip: trip, destination: place, stop: nil, stops: [place, place]))
        XCTAssertEqual(store.activeTrip?.stops?.count, 2)
    }

    func testHelpPinDecodes() throws {
        let json = #"{"id":"11111111-1111-1111-1111-111111111111","pin_id":"22222222-2222-2222-2222-222222222222","author_id":"33333333-3333-3333-3333-333333333333","author_name":"Puma","author_avatar":"🐯","body":"Voy","created_at":0}"#
        XCTAssertEqual(try JSONDecoder().decode(HelpMessage.self, from: Data(json.utf8)).body, "Voy")
        XCTAssertEqual(IncidentKind.help.subtypeTitle("battery"), String(localized: "Sin batería"))
    }
}

@MainActor
final class RadioVoiceTests: XCTestCase {
    func testCommands() {
        XCTAssertEqual(RadioCommand.parse("Pon Blue Radio"), .station("blue radio"))
        XCTAssertEqual(RadioCommand.parse("Emisoras de México"), .place("mexico"))
        XCTAssertEqual(RadioCommand.parse("Cambia a Medellín"), .place("medellin"))
        XCTAssertEqual(RadioCommand.parse("Cambia la ciudad a Cali"), .place("cali"))
        XCTAssertEqual(RadioCommand.parse("Cambia el país a España"), .place("españa"))
        XCTAssertEqual(RadioCommand.parse("siguiente emisora"), .next)
        XCTAssertEqual(RadioCommand.parse("pausa la radio"), .pause)
        XCTAssertEqual(RadioCommand.parse("usa mi ubicación"), .myLocation)
        XCTAssertEqual(RadioCommand.parse("¿Qué suena?"), .whatsPlaying)
        XCTAssertEqual(RadioCommand.parse("stations from Spain"), .place("spain"))
        XCTAssertNil(RadioCommand.parse("pon Spotify", strict: true))
        XCTAssertNil(RadioCommand.parse("busca una estación de servicio", strict: true))
        XCTAssertEqual(RadioCommand.parse("pon emisoras de Argentina", strict: true), .place("argentina"))
    }

    func testStationMatch() {
        let stations = ["Caracol Radio", "Blu Radio Bogotá 89.9 FM", "La FM"].map { RadioStation(stationUUID: $0, name: $0, url: nil) }
        XCTAssertEqual(RadioAssistant.match("caracol radio", in: stations)?.name, "Caracol Radio")
        XCTAssertEqual(RadioAssistant.match("blu radio", in: stations)?.name, "Blu Radio Bogotá 89.9 FM")
        XCTAssertEqual(RadioAssistant.match("caracol", in: stations)?.name, "Caracol Radio")
        XCTAssertNil(RadioAssistant.match("olimpica", in: stations))
    }
}

@MainActor
final class KaraokeChoiceTests: XCTestCase {
    func testChooseSongByVoice() {
        let titles = ["Vivir Mi Vida", "Vivir Mi Vida", "La Vida Es Un Carnaval"]
        let artists = ["Marc Anthony", "Orquesta Sol", "Celia Cruz"]
        func choice(_ text: String) -> Int? { KaraokeGame.choice(in: text, titles: titles, artists: artists, language: .es) }
        XCTAssertEqual(choice("sí"), 0)
        XCTAssertEqual(choice("la dos"), 1)
        XCTAssertEqual(choice("quiero la tercera"), 2)
        XCTAssertEqual(choice("3"), 2)
        XCTAssertEqual(choice("la de Celia Cruz"), 2)
        XCTAssertEqual(choice("Vivir mi vida"), 0)
        XCTAssertEqual(choice("Vivir mi vida de Orquesta Sol"), 1)
        XCTAssertNil(choice("no sé qué decir"))
    }
}

@MainActor
final class SpeedCameraTests: XCTestCase {
    func testBundledCamerasNearBogota() {
        let bogota = CLLocation(latitude: 4.65, longitude: -74.1)
        let near = RoadFeatures.merge(bundled: KnowledgeBase.cameras, live: [], around: bogota, range: 30_000)
        XCTAssertGreaterThan(near.count, 50)
        XCTAssertTrue(near.allSatisfy { $0.kind == .speedCamera })
        let repeated = RoadFeatures.merge(bundled: near, live: [near[0]], around: bogota, range: 30_000)
        XCTAssertEqual(repeated.count, near.count, "Una cámara en ambas fuentes cuenta una vez")
    }
}

@MainActor
final class TrafficTests: XCTestCase {
    func testTrafficFactor() {
        XCTAssertEqual(NavigationEngine.trafficFactor(planned: 600, current: 900), 1.5)
        XCTAssertEqual(NavigationEngine.trafficFactor(planned: 600, current: 60_000), 5)
        XCTAssertEqual(NavigationEngine.trafficFactor(planned: 600, current: 1), 0.5)
        XCTAssertEqual(NavigationEngine.trafficFactor(planned: 0, current: 900), 1)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("map-\(UUID().uuidString)")
        XCTAssertTrue(MapStore(directory: dir).showTraffic, "El tráfico viene activado")
    }
}

@MainActor
final class HelpPinPersistenceTests: XCTestCase {
    func testFilterIncludesMineAndFarHelp() {
        let me = UUID()
        let filter = LetsGoCloud.pinFilter(around: .init(latitude: 4.6, longitude: -74.08), userId: me)
        XCTAssertTrue(filter.contains("author_id.eq.\(me.uuidString.lowercased())"))
        XCTAssertTrue(filter.contains("incident.eq.help"))
        XCTAssertTrue(filter.contains("latitude.gte.4.35000"))
    }

    func testNewTripRemovesOnlyMyPreviousHelp() throws {
        func pin(_ author: String, _ incident: String, _ created: String) -> String {
            #"{"id":"\#(UUID().uuidString)","author_id":"\#(author)","author_name":"P","author_avatar":"🐯","kind":"incident","incident":"\#(incident)","latitude":4.6,"longitude":-74.08,"created_at":"\#(created)","expires_at":"2099-12-03T06:06:10+00:00","confirmations":0,"dismissals":0}"#
        }
        let me = "33333333-3333-3333-3333-333333333333", other = "44444444-4444-4444-4444-444444444444"
        let json = [pin(me, "help", "2026-12-03T03:00:00+00:00"), pin(me, "help", "2026-12-03T05:00:00+00:00"),
                    pin(me, "hazard", "2026-12-03T03:00:00+00:00"), pin(other, "help", "2026-12-03T03:00:00+00:00")].joined(separator: ",")
        let pins = try LetsGoCloud.decodePins(Data("[\(json)]".utf8))
        let start = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-03T04:00:00Z"))
        let left = LetsGoCloud.withoutMyHelp(pins, userId: try XCTUnwrap(UUID(uuidString: me)), before: start)
        XCTAssertEqual(pins.count, 4)
        XCTAssertEqual(left.count, 3, "Solo se va mi ayuda anterior al viaje")
        XCTAssertFalse(left.contains { $0.id == pins[0].id })
    }

    func testOneBadPinDoesNotRemoveOthers() throws {
        let pin = """
        {"id":"11111111-1111-1111-1111-111111111111","author_id":"33333333-3333-3333-3333-333333333333","author_name":"Puma","author_avatar":"🐯","kind":"incident","incident":"help","subtype":"flatTire","body":null,"audio_path":null,"latitude":4.6,"longitude":-74.08,"created_at":"2026-12-03T03:06:10.123456+00:00","expires_at":"2099-12-03T06:06:10.123456+00:00","confirmations":0,"dismissals":0,"hidden":false,"urgent":true}
        """
        let pins = try LetsGoCloud.decodePins(Data("[\(pin),{\"id\":5}]".utf8))
        XCTAssertEqual(pins.count, 1)
        XCTAssertEqual(pins[0].urgent, true)
        XCTAssertGreaterThan(pins[0].expiresAt, Date())
        let copy = try JSONDecoder().decode([MapPin].self, from: JSONEncoder().encode(pins))
        XCTAssertEqual(copy.first?.incident, .help)
    }
}

@MainActor
final class CameraClusterTests: XCTestCase {
    private func camera(_ id: Int64, _ lat: Double, _ lng: Double) -> RoadFeatures.Feature {
        RoadFeatures.Feature(id: id, kind: .speedCamera, coordinate: .init(latitude: lat, longitude: lng), maxSpeed: nil)
    }

    func testZoomLevels() {
        let cameras = [camera(1, 4.6000, -74.1000), camera(2, 4.6010, -74.1010), camera(3, 4.6020, -74.1005), camera(4, 4.9, -74.4)]
        func items(_ height: Double) -> [CameraClusters.Item] { CameraClusters.items(cameras, height: height, region: nil, routes: []) }
        XCTAssertEqual(items(1_000).filter { $0.style == .full }.count, 4)
        XCTAssertEqual(items(10_000).filter { $0.style == .dot }.count, 4)
        XCTAssertLessThan(items(60_000).count, 4, "De lejos se agrupan")
        XCTAssertTrue(items(200_000).isEmpty)
        XCTAssertEqual(CameraClusters.clusters(cameras, cell: 1).count, 1)
        XCTAssertEqual(CameraClusters.clusters(cameras, cell: 1).first?.style, .cluster(4))
    }

    func testOnlyRouteCamerasWhenZoomedOut() {
        let route = [MKMapPoint(.init(latitude: 4.60, longitude: -74.10)), MKMapPoint(.init(latitude: 4.70, longitude: -74.10))]
        let cameras = [camera(1, 4.65, -74.1001), camera(2, 4.65, -74.15)]
        XCTAssertEqual(CameraClusters.items(cameras, height: 10_000, region: nil, routes: [route]).map(\.feature.id), [1])
        XCTAssertEqual(CameraClusters.items(cameras, height: 1_000, region: nil, routes: [route]).count, 2, "De cerca se ven todas")
    }

    func testWebItemMatchesSameAppAndLink() {
        let app = LinkedApp(url: URL(string: "https://m.youtube.com")!, names: ["es": "YouTube"], symbolName: "play", tintHex: "#FF0000")
        let item = WebPlayback.Item(app: app, startURL: nil, appleMusicURL: nil)
        XCTAssertTrue(item.matches(app, nil))
        XCTAssertFalse(item.matches(app, URL(string: "https://m.youtube.com/watch?v=1")))
    }
}

@MainActor
final class RouteOptionsTests: XCTestCase {
    func testDuration() {
        XCTAssertEqual(RouteOptions.duration(20), "1 min")
        XCTAssertEqual(RouteOptions.duration(45 * 60), "45 min")
        XCTAssertEqual(RouteOptions.duration(85 * 60), "1 h 25 min")
        XCTAssertEqual(RouteOptions.duration(7_200), "2 h")
    }

    func testChooseRouteByVoice() {
        let toll = RouteToll(toll: Toll(name: "A", latitude: 0, longitude: 0, cars: 1, buses: 1, semiTrucks: 1, source: "ANI", date: ""), price: 1)
        let options = [RouteOption(route: MKRoute(), avoidsTolls: false, tolls: [toll], hasUnknownTolls: false),
                       RouteOption(route: MKRoute(), avoidsTolls: true, tolls: [], hasUnknownTolls: false)]
        XCTAssertEqual(RouteOptions.choice(in: "ruta dos", options: options), 1)
        XCTAssertEqual(RouteOptions.choice(in: "la más rápida", options: options), 0)
        XCTAssertEqual(RouteOptions.choice(in: "sin peajes", options: options), 1)
        XCTAssertNil(RouteOptions.choice(in: "busca dos hoteles", options: options))
        XCTAssertNil(RouteOptions.choice(in: "ruta dos", options: []))
    }

    func testRouteCrossesUnsafeZone() {
        // Ruta recta de oeste a este por la latitud 4.65 (Bogotá), ~2,2 km.
        var coordinates = [CLLocationCoordinate2D(latitude: 4.65, longitude: -74.10), CLLocationCoordinate2D(latitude: 4.65, longitude: -74.08)]
        let line = MKPolyline(coordinates: &coordinates, count: 2)
        let onRoute = UnsafeArea(latitude: 4.6505, longitude: -74.09, radius: 150)      // ~55 m de la vía
        let farAway = UnsafeArea(latitude: 4.67, longitude: -74.09, radius: 300)       // ~2,2 km al norte
        XCTAssertTrue(RouteOptions.crosses(line, areas: [onRoute]))
        XCTAssertFalse(RouteOptions.crosses(line, areas: [farAway]))
        XCTAssertFalse(RouteOptions.crosses(line, areas: []))
    }

    func testChooseSafestRouteByVoice() {
        var risky = RouteOption(route: MKRoute(), avoidsTolls: false, tolls: [], hasUnknownTolls: false)
        risky.crossesUnsafeZone = true
        let safe = RouteOption(route: MKRoute(), avoidsTolls: false, tolls: [], hasUnknownTolls: false)
        XCTAssertEqual(RouteOptions.choice(in: "la más segura", options: [risky, safe]), 1)
    }

    func testUnsafeZoneByVoice() {
        XCTAssertEqual(MapAssistant.unsafeZoneSubtype(in: GameText.normalize("Marca zona insegura")), "person")
        XCTAssertEqual(MapAssistant.unsafeZoneSubtype(in: GameText.normalize("hay atracos en semáforo")), "trafficLightRobbery")
        XCTAssertEqual(MapAssistant.unsafeZoneSubtype(in: GameText.normalize("acaban de robar aquí")), "robbery")
        // Elegir la ruta más segura no es marcar una zona.
        XCTAssertNil(MapAssistant.unsafeZoneSubtype(in: GameText.normalize("la más segura")))
    }

    func testHelpServiceByVoice() {
        func service(_ phrase: String) -> HelpService? { MapAssistant.serviceRequest(in: GameText.normalize(phrase)) }
        XCTAssertEqual(service("Go, pide una grúa"), .tow)
        XCTAssertEqual(service("necesito una ambulancia"), .ambulance)
        XCTAssertEqual(service("llama a la policía"), .police)
        XCTAssertEqual(service("necesito un mecánico de moto"), .mechanicMoto)
        XCTAssertEqual(service("necesito un taller"), .mechanicCar)
        // Sin verbo de pedido, o con "calle", no es pedir un servicio.
        XCTAssertNil(service("hay policía adelante"))
        XCTAssertNil(service("llévame a la calle del taller"))
        XCTAssertEqual(MapAssistant.dutyCommand(in: GameText.normalize("estoy en servicio")), true)
        XCTAssertEqual(MapAssistant.dutyCommand(in: GameText.normalize("fuera de servicio")), false)
    }

    func testHelpServiceSuggestionAndDecoding() throws {
        XCTAssertEqual(HelpService.suggested(for: "accident", vehicle: .car), .ambulance)
        XCTAssertEqual(HelpService.suggested(for: "noStart", vehicle: .car), .tow)
        XCTAssertEqual(HelpService.suggested(for: "flatTire", vehicle: .motorcycle), .mechanicMoto)
        XCTAssertNil(HelpService.suggested(for: "other", vehicle: .car))
        XCTAssertTrue(HelpService.ambulance.isEmergency)
        // Un servicio desconocido del servidor no rompe la lectura del reporte.
        let json = Data("""
        [{"id":"7f1c2a8e-0000-4000-8000-000000000003","author_id":"7f1c2a8e-0000-4000-8000-000000000004",
          "author_name":"Puma","author_avatar":"🙂","kind":"incident","incident":"help","subtype":"noStart",
          "latitude":4.6,"longitude":-74.1,"created_at":"2026-12-15T10:00:00Z","expires_at":"2026-12-15T13:00:00Z",
          "confirmations":0,"dismissals":0,"service":"tow","provider_id":"7f1c2a8e-0000-4000-8000-000000000005"},
         {"id":"7f1c2a8e-0000-4000-8000-000000000006","author_id":"7f1c2a8e-0000-4000-8000-000000000004",
          "author_name":"Puma","author_avatar":"🙂","kind":"incident","incident":"help","subtype":"noStart",
          "latitude":4.6,"longitude":-74.1,"created_at":"2026-12-15T10:00:00Z","expires_at":"2026-12-15T13:00:00Z",
          "confirmations":0,"dismissals":0,"service":"helicopter"}]
        """.utf8)
        let pins = try LetsGoCloud.decodePins(json)
        XCTAssertEqual(pins.count, 2)
        XCTAssertEqual(pins[0].service, .tow)
        XCTAssertNotNil(pins[0].providerId)
        XCTAssertNil(pins[1].service)
    }

    func testUnsafeZoneRadius() throws {
        XCTAssertEqual(MapPin.zoneRadius(for: "trafficLightRobbery"), 150)
        XCTAssertEqual(MapPin.zoneRadius(for: "person"), 400)
        let json = Data("""
        [{"id":"7f1c2a8e-0000-4000-8000-000000000001","author_id":"7f1c2a8e-0000-4000-8000-000000000002",
          "author_name":"Puma","author_avatar":"🙂","kind":"incident","incident":"suspicious","subtype":"robbery",
          "latitude":4.6,"longitude":-74.1,"created_at":"2026-12-15T10:00:00Z","expires_at":"2026-12-16T10:00:00Z",
          "confirmations":0,"dismissals":0,"radius_m":250}]
        """.utf8)
        let pin = try XCTUnwrap(LetsGoCloud.decodePins(json).first)
        XCTAssertTrue(pin.isUnsafeZone)
        XCTAssertEqual(pin.zoneRadius, 250)
    }

    func testSimilarRoutesCountOnce() {
        XCTAssertTrue(RouteOptions.isSame(time: 600, distance: 5_000, as: 620, distance: 5_100))
        XCTAssertFalse(RouteOptions.isSame(time: 600, distance: 5_000, as: 900, distance: 5_100))
    }

    func testRainAndHelpIcons() {
        XCTAssertNil(WeatherReport.rain(0))
        XCTAssertNil(WeatherReport.rain(3))
        XCTAssertEqual(WeatherReport.rain(95), 1)
        XCTAssertLessThan(WeatherReport.rain(51) ?? 1, WeatherReport.rain(65) ?? 0)
        for id in ["sos"] + IncidentKind.help.subtypes.map(\.id) { XCTAssertNotNil(UIImage(named: "help-\(id)"), id) }
    }
}

@MainActor
final class ReplyTests: XCTestCase {
    func testReplyByVoice() {
        XCTAssertEqual(MapAssistant.replyText(in: "Responde que voy en camino"), "voy en camino")
        XCTAssertEqual(MapAssistant.replyText(in: "contesta gracias"), "gracias")
        XCTAssertEqual(MapAssistant.replyText(in: "responder"), "")
        XCTAssertNil(MapAssistant.replyText(in: "llévame a casa"))
    }

    func testAudioReplyDecodes() throws {
        let json = #"{"id":"11111111-1111-1111-1111-111111111111","pin_id":"22222222-2222-2222-2222-222222222222","author_id":"33333333-3333-3333-3333-333333333333","author_name":"P","author_avatar":"🐯","body":null,"audio_path":"a/b.m4a","created_at":0}"#
        let message = try JSONDecoder().decode(HelpMessage.self, from: Data(json.utf8))
        XCTAssertNil(message.body)
        XCTAssertEqual(message.audioPath, "a/b.m4a")
    }

    func testWhichReportsAllowReplies() throws {
        func pin(_ kind: String, _ incident: String) -> String {
            #"{"id":"\#(UUID().uuidString)","author_id":"33333333-3333-3333-3333-333333333333","author_name":"P","author_avatar":"🐯","kind":"\#(kind)","incident":\#(incident),"body":"x","latitude":4.6,"longitude":-74.08,"created_at":"2026-12-03T03:00:00+00:00","expires_at":"2099-12-03T06:06:10+00:00","confirmations":0,"dismissals":0}"#
        }
        let json = [pin("chat", "null"), pin("audio", "null"), pin("incident", "\"help\""), pin("incident", "\"police\"")].joined(separator: ",")
        XCTAssertEqual(try LetsGoCloud.decodePins(Data("[\(json)]".utf8)).map(\.allowsReplies), [true, true, true, true], "Todos los reportes permiten chat y audio")
    }
}

@MainActor
final class DecemberUpdatesTests: XCTestCase {
    private var bogota: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Bogota")!
        return calendar
    }

    private func day(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
        bogota.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    func testWakeKeepsNumbersForExpenses() {
        XCTAssertEqual(MapAssistant.wakeCommand("Go, registra peaje de Chinauta por 19.000 pesos"), "registra peaje de Chinauta por 19.000 pesos")
        XCTAssertEqual(MapAssistant.wakeCommand("Let's go, take me home"), "take me home")
        XCTAssertEqual(MapAssistant.wakeCommand("Gol, llévame a casa"), "llévame a casa")
        XCTAssertNil(MapAssistant.wakeCommand("ganamos el gol"))
        let command = MapAssistant.wakeCommand("Go, registra peaje de Chinauta por 19.000 pesos") ?? ""
        XCTAssertEqual(ExpenseCommand.parse(command, .es), .add(concept: "Peaje de chinauta", category: .toll, amount: 19_000))
    }

    func testCalculatorBigNumbersAndWords() {
        func es(_ text: String) -> Double? { VoiceCalculator.evaluate(text, language: .es) }
        XCTAssertEqual(es("1.000.000 por 3"), 3_000_000)
        XCTAssertEqual(es("1,000,000 más 1"), 1_000_001)
        XCTAssertEqual(es("1 000 000 entre 4"), 250_000)
        XCTAssertEqual(es("dos millones quinientos mil más uno"), 2_500_001)
        XCTAssertEqual(es("2 millones por 2"), 4_000_000)
        XCTAssertEqual(es("veinticinco mil menos mil"), 24_000)
        XCTAssertEqual(es("1.250.000,5 más 0,5"), 1_250_001)
        XCTAssertEqual(es("dos por tres"), 6)
        XCTAssertEqual(VoiceCalculator.evaluate("two million plus one", language: .en), 2_000_001)
        XCTAssertEqual(NumberWords.value(of: ["un", "millon", "doscientos", "mil"]), 1_200_000)
        XCTAssertEqual(NumberWords.spoken(1_000, .es), "mil")
        XCTAssertFalse(NumberWords.spoken(1_000, .es).contains("punto"))
    }

    func testColombianHolidays() {
        let holidays = ColombiaHolidays.dates(2026, calendar: bogota)
        for (m, d) in [(1, 12), (3, 23), (4, 2), (4, 3), (5, 18), (6, 8), (6, 15), (6, 29), (8, 17), (10, 12), (11, 2), (11, 16), (12, 8), (12, 25)] {
            XCTAssertTrue(holidays.contains { bogota.isDate($0, inSameDayAs: day(2026, m, d)) }, "\(m)/\(d)")
        }
        XCTAssertFalse(ColombiaHolidays.isHoliday(day(2026, 12, 7), calendar: bogota))
    }

    func testPicoYPlaca() throws {
        let data = try Data(contentsOf: try XCTUnwrap(Bundle.main.url(forResource: "picoyplaca", withExtension: "json", subdirectory: "Knowledge")
            ?? Bundle.main.url(forResource: "picoyplaca", withExtension: "json")))
        struct File: Decodable { let cities: [PicoYPlacaCity] }
        let cities = try JSONDecoder().decode(File.self, from: data).cities
        let bogota = try XCTUnwrap(PicoYPlaca.city(near: .init(latitude: 4.65, longitude: -74.08), in: cities))
        XCTAssertEqual(bogota.n, "Bogotá")
        // Lunes 7 de diciembre de 2026 (impar): no circulan 6 a 0.
        XCTAssertNotNil(PicoYPlaca.check(plate: "ABC126", city: bogota, on: day(2026, 12, 7), calendar: self.bogota))
        XCTAssertNil(PicoYPlaca.check(plate: "ABC123", city: bogota, on: day(2026, 12, 7), calendar: self.bogota))
        // Viernes 18 (par): no circulan 1 a 5.
        XCTAssertNotNil(PicoYPlaca.check(plate: "ABC123", city: bogota, on: day(2026, 12, 18), calendar: self.bogota))
        // Festivo, fin de semana, moto y taxi: no aplica.
        XCTAssertNil(PicoYPlaca.check(plate: "ABC126", city: bogota, on: day(2026, 12, 8), calendar: self.bogota))
        XCTAssertNil(PicoYPlaca.check(plate: "ABC126", city: bogota, on: day(2026, 12, 12), calendar: self.bogota))
        // Placa de moto: en Bogotá no aplica.
        XCTAssertNil(PicoYPlaca.check(plate: "ABC16F", city: bogota, on: day(2026, 12, 7), calendar: self.bogota))
        let medellin = try XCTUnwrap(PicoYPlaca.city(near: .init(latitude: 6.25, longitude: -75.57), in: cities))
        XCTAssertNotNil(PicoYPlaca.check(plate: "ABC125", city: medellin, on: day(2026, 12, 7), calendar: self.bogota))
        XCTAssertNil(PicoYPlaca.city(near: .init(latitude: 10.4, longitude: -75.5), in: cities), "Cartagena no tiene reglas cargadas")
        // Moto en Medellín: cuenta el primer número (lunes 5 y 8).
        XCTAssertNotNil(PicoYPlaca.check(plate: "XYZ58D", city: medellin, on: day(2026, 12, 7), calendar: self.bogota))
        XCTAssertNil(PicoYPlaca.check(plate: "XYZ15D", city: medellin, on: day(2026, 12, 7), calendar: self.bogota))
    }

    func testPlateCategory() {
        XCTAssertEqual(PicoYPlaca.category(plate: "ABC123"), "car")
        XCTAssertEqual(PicoYPlaca.category(plate: "abc-123"), "car")
        XCTAssertEqual(PicoYPlaca.category(plate: "ABC12D"), "moto")
        XCTAssertEqual(PicoYPlaca.category(plate: "ABC12"), "moto")
        XCTAssertNil(PicoYPlaca.category(plate: "12ABC"))
        XCTAssertNil(PicoYPlaca.category(plate: "AB1234"))
    }

    func testVoiceModes() {
        XCTAssertTrue(VoiceMode.all.allows(.social))
        XCTAssertFalse(VoiceMode.alerts.allows(.social))
        XCTAssertTrue(VoiceMode.alerts.allows(.navigation))
        XCTAssertTrue(VoiceMode.alerts.allows(.alert))
        XCTAssertFalse(VoiceMode.off.allows(.navigation))
        XCTAssertTrue(VoiceMode.off.allows(.requested))
    }

    func testDayNight() {
        XCTAssertTrue(MapAppearance.automatic.isNight(at: day(2026, 12, 7, 20)))
        XCTAssertFalse(MapAppearance.automatic.isNight(at: day(2026, 12, 7, 10)))
        XCTAssertTrue(MapAppearance.night.isNight(at: day(2026, 12, 7, 10)))
    }

    func testPlannedDestinationKept() throws {
        var trip = TripRecord(startedAt: Date(), startName: "Bogotá", startLatitude: 4.6, startLongitude: -74.08)
        trip.plannedName = "Melgar"
        trip.plannedLatitude = 4.2
        trip.plannedLongitude = -74.64
        trip.arrived = false
        trip.endName = "Fusagasugá"
        let decoded = try JSONDecoder().decode(TripRecord.self, from: JSONEncoder().encode(trip))
        XCTAssertEqual(decoded.plannedPlace?.name, "Melgar")
        XCTAssertEqual(decoded.arrived, false)
        // Viajes guardados antes de esta versión no tienen destino planeado.
        let old = TripRecord(startedAt: Date(), startName: "A", startLatitude: 0, startLongitude: 0)
        XCTAssertNil(try JSONDecoder().decode(TripRecord.self, from: JSONEncoder().encode(old)).plannedPlace)
    }

    func testReportIconsAndAvatars() {
        for kind in IncidentKind.allCases { XCTAssertNotNil(UIImage(named: "report-\(kind.rawValue)"), kind.rawValue) }
        for avatar in DriverProfile.driverAvatars { XCTAssertNotNil(UIImage(named: "avatar-\(avatar)"), avatar) }
        XCTAssertEqual(DriverAvatar.emoji("f:woman"), "👩")
        XCTAssertEqual(DriverAvatar.emoji("🦊"), "🦊")
        XCTAssertNotNil(UIImage(named: "report-star"))
    }

    func testShareURL() {
        let url = RouteOptions.shareURL(SavedPlace(name: "Melgar", address: "", coordinate: .init(latitude: 4.2047, longitude: -74.6416)))
        XCTAssertTrue(url.absoluteString.contains("daddr=4.204700,-74.641600"), url.absoluteString)
    }
}

final class LiveShareTests: XCTestCase {
    func testLiveShareURL() {
        let id = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        XCTAssertEqual(LetsGoCloud.liveShareURL(id).absoluteString, "https://capitalgamescolombia.com/viaje/11111111-2222-3333-4444-555555555555")
    }

    @MainActor
    func testSharedRouteIsCapped() {
        var coords = (0..<5000).map { CLLocationCoordinate2D(latitude: 4.6 + Double($0) * 0.0001, longitude: -74.08) }
        let polyline = MKPolyline(coordinates: &coords, count: coords.count)
        XCTAssertEqual(polyline.pointCount, 5000)
        XCTAssertTrue(NavigationEngine.sharedRoute([]).isEmpty)
    }
}

@MainActor
final class SubtypeIconTests: XCTestCase {
    func testEveryReportOptionHasItsIcon() {
        for kind in IncidentKind.allCases {
            for subtype in kind.subtypes {
                let name = ReportIcon.imageName(kind, subtype.id)
                XCTAssertNotEqual(name, "report-\(kind.rawValue)", "\(kind.rawValue)/\(subtype.id) sin icono propio")
                XCTAssertNotNil(UIImage(named: name), name)
            }
        }
        XCTAssertEqual(ReportIcon.imageName(.hazard, "pothole"), "sub-hazard-pothole")
        XCTAssertEqual(ReportIcon.imageName(.roadside, "flatTire"), "help-flatTire")
        XCTAssertEqual(ReportIcon.imageName(.hazard, nil), "report-hazard")
    }
}

@MainActor
final class WalkieTalkieTests: XCTestCase {
    func testCityDetection() {
        XCTAssertEqual(RadioCity.containing(.init(latitude: 4.70, longitude: -74.05))?.id, "bogota")
        XCTAssertEqual(RadioCity.containing(.init(latitude: 6.21, longitude: -75.57))?.id, "medellin")
        XCTAssertNil(RadioCity.containing(.init(latitude: 5.5, longitude: -72.0)), "Fuera de las ciudades con sala")
    }

    func testRadioImagesExist() {
        for category in VoiceReportCategory.allCases { XCTAssertNotNil(UIImage(named: category.imageName), category.rawValue) }
        for name in ["radio-mic", "radio-walkie", "radio-info"] { XCTAssertNotNil(UIImage(named: name), name) }
    }

    func testSeededGeneratorIsRepeatable() {
        var a = SeededGenerator(seed: 42), b = SeededGenerator(seed: 42)
        XCTAssertEqual((0..<5).map { _ in a.next() }, (0..<5).map { _ in b.next() })
    }
}

@MainActor
final class VoiceLaunchTests: XCTestCase {
    /// Cada app, módulo, utilidad y juego del inicio se abre con el asistente «Lets Go».
    func testEveryTargetOpensByVoice() {
        let apps = AppCatalogStore.shared.visibleApps
        for target in LaunchTarget.all {
            let name = target.title
            for phrase in ["abre \(name)", "Lets Go, abre \(name)", "Go, abre \(name)", name] {
                XCTAssertEqual(LaunchCommand.parse(phrase, apps: apps), target, "«\(phrase)» no abre \(target.identifier)")
            }
        }
    }

    func testCommonPhrases() {
        let apps = AppCatalogStore.shared.visibleApps
        XCTAssertEqual(LaunchCommand.parse("abre el radioteléfono", apps: apps), .radioPhone)
        XCTAssertEqual(LaunchCommand.parse("abre el walkie talkie", apps: apps), .radioPhone)
        XCTAssertEqual(LaunchCommand.parse("open the drivers' radio", apps: apps), .radioPhone)
        XCTAssertEqual(LaunchCommand.parse("abre la radio de conductores", apps: apps), .radioPhone)
        XCTAssertEqual(LaunchCommand.parse("pon la radio", apps: apps), .radio)
        XCTAssertEqual(LaunchCommand.parse("abre lets go maps", apps: apps), .map)
        XCTAssertEqual(LaunchCommand.parse("abre los mapas", apps: apps), .map)
        XCTAssertEqual(LaunchCommand.parse("abre la calculadora", apps: apps), .utility(.calculator))
        XCTAssertEqual(LaunchCommand.parse("abre mis gastos", apps: apps), .utility(.expenses))
        XCTAssertEqual(LaunchCommand.parse("quiero jugar trivia", apps: apps), .game(.trivia))
        XCTAssertEqual(LaunchCommand.parse("abre los audiolibros", apps: apps), .game(.audiobooks))
        XCTAssertEqual(LaunchCommand.parse("busca un cine cerca", apps: apps), .service(.cinema))
    }

    func testMapAssistantOpenCommand() {
        XCTAssertTrue(MapAssistant.isOpenCommand(GameText.normalize("Go, abre YouTube")))
        XCTAssertTrue(MapAssistant.isOpenCommand(GameText.normalize("pon la radio")))
        XCTAssertFalse(MapAssistant.isOpenCommand(GameText.normalize("llévame a casa")))
        XCTAssertFalse(MapAssistant.isOpenCommand(GameText.normalize("busca una gasolinera")))
    }
}

final class RadioSignalTests: XCTestCase {
    func testSignalRoundTrip() throws {
        let signal = RadioSignal(t: "report", ts: 100, id: UUID().uuidString, cat: "accident", lat: 4.6, lng: -74.1, alias: "Puma", avatar: "f:man", dur: 3)
        let decoded = try JSONDecoder().decode(RadioSignal.self, from: JSONEncoder().encode(signal))
        XCTAssertEqual(decoded.cat, "accident")
        XCTAssertEqual(decoded.lat, 4.6)
        // Un "floor" mínimo (solo t y ts) también se decodifica.
        let floor = try JSONDecoder().decode(RadioSignal.self, from: Data(#"{"t":"stop","ts":5}"#.utf8))
        XCTAssertEqual(floor.t, "stop")
        XCTAssertNil(floor.id)
    }
}

@MainActor
final class DrivingStateTests: XCTestCase {
    func testMovingNeedsTwoFastReadingsAndStopsAfter15s() {
        let driving = DrivingState.shared
        let t0 = Date()
        driving.update(0, at: t0.addingTimeInterval(-1000))
        driving.update(0, at: t0)
        driving.update(0, at: t0.addingTimeInterval(20))
        XCTAssertFalse(driving.isMoving)
        driving.update(15, at: t0.addingTimeInterval(21))
        XCTAssertFalse(driving.isMoving, "Una lectura aislada no cuenta")
        driving.update(15, at: t0.addingTimeInterval(22))
        XCTAssertTrue(driving.isMoving)
        XCTAssertTrue(driving.restrictsTouch)
        driving.update(0, at: t0.addingTimeInterval(23))
        XCTAssertTrue(driving.isMoving, "Un semáforo corto no lo detiene")
        driving.update(0, at: t0.addingTimeInterval(40))
        XCTAssertFalse(driving.isMoving)
    }

    func testVideoApps() {
        func app(_ url: String) -> LinkedApp { LinkedApp(url: URL(string: url)!, names: ["es": "X"], symbolName: "", tintHex: "#000000") }
        XCTAssertTrue(app("https://m.youtube.com").isVideo)
        XCTAssertTrue(app("https://www.netflix.com").isVideo)
        XCTAssertFalse(app("https://music.youtube.com").isVideo)
        XCTAssertFalse(app("https://open.spotify.com").isVideo)
    }
}

final class RadioVoiceCommandTests: XCTestCase {
    func testRadioCommands() {
        XCTAssertEqual(MapAssistant.radioMessage(in: "Go, habla en la radio"), "")
        XCTAssertEqual(MapAssistant.radioMessage(in: "Lets Go, reporta en la radio que hay trancón en la 80"), "hay trancon en la 80")
        XCTAssertNil(MapAssistant.radioMessage(in: "pon la radio"))
        XCTAssertEqual(VoiceReportCategory.infer(from: "hay trancón en la 80"), .traffic)
        XCTAssertEqual(VoiceReportCategory.infer(from: "choque en la autopista"), .accident)
        XCTAssertEqual(VoiceReportCategory.infer(from: "hueco grande"), .hazard)
        XCTAssertEqual(VoiceReportCategory.infer(from: "cierre por obras"), .closure)
        XCTAssertNil(VoiceReportCategory.infer(from: "buenas tardes"))
    }
}

@MainActor
final class RadioSoundsTests: XCTestCase {
    func testSoundsAreShortAndValidWav() {
        for sound in RadioSounds.Sound.allCases {
            let samples = RadioSounds.samples(for: sound)
            XCTAssertFalse(samples.isEmpty)
            XCTAssertLessThan(Double(samples.count) / 22_050, 0.4, "Los sonidos de radio son cortos")
            XCTAssertTrue(samples.allSatisfy { abs($0) <= 1 })
            let wav = RadioSounds.wav(samples)
            XCTAssertEqual(String(data: wav.prefix(4), encoding: .ascii), "RIFF")
            XCTAssertEqual(wav.count, 44 + samples.count * 2)
        }
    }
}

final class InboxDecodingTests: XCTestCase {
    func testThreadAndStarDecoding() throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let thread = #"[{"other_id":"11111111-1111-1111-1111-111111111111","other_name":"Puma","other_avatar":"f:fox","last_body":"Gracias","last_at":"2026-12-09T15:00:00Z","last_from_me":false,"unread":2}]"#
        let rows = try decoder.decode([LetsGoCloud.Thread].self, from: Data(thread.utf8))
        XCTAssertEqual(rows.first?.unread, 2)
        XCTAssertEqual(rows.first?.other_name, "Puma")
        let star = #"[{"id":"22222222-2222-2222-2222-222222222222","from_id":"11111111-1111-1111-1111-111111111111","from_name":"Puma","from_avatar":"","created_at":"2026-12-09T15:00:00Z"}]"#
        XCTAssertEqual(try decoder.decode([LetsGoCloud.ReceivedStar].self, from: Data(star.utf8)).first?.from_name, "Puma")
    }
}

final class PublishThrottleTests: XCTestCase {
    func testPositionIsWrittenAlmostLive() {
        let t0 = Date()
        let a = CLLocation(latitude: 4.6, longitude: -74.08)
        XCTAssertTrue(LetsGoCloud.shouldPublish(from: nil, to: a, now: t0))
        let near = CLLocation(latitude: 4.60010, longitude: -74.08)   // ~11 m
        XCTAssertFalse(LetsGoCloud.shouldPublish(from: (a, t0), to: near, now: t0.addingTimeInterval(5)))
        let far = CLLocation(latitude: 4.6005, longitude: -74.08)     // ~55 m
        XCTAssertTrue(LetsGoCloud.shouldPublish(from: (a, t0), to: far, now: t0.addingTimeInterval(3)))
        // No más de una vez cada 2 s aunque se mueva rápido.
        XCTAssertFalse(LetsGoCloud.shouldPublish(from: (a, t0), to: far, now: t0.addingTimeInterval(1)))
        // Quieto: igual se refresca cada 10 s.
        XCTAssertTrue(LetsGoCloud.shouldPublish(from: (a, t0), to: near, now: t0.addingTimeInterval(11)))
    }
}

@MainActor
final class RadioRoomsTests: XCTestCase {
    func testRoomVoiceIntents() {
        func intent(_ phrase: String) -> RadioRoomsStore.VoiceIntent? { RadioRoomsStore.voiceIntent(in: GameText.normalize(phrase)) }
        XCTAssertEqual(intent("¿Dónde está Carlos?"), .whereIs("carlos"))
        XCTAssertEqual(intent("entra a la sala flota norte"), .enter("flota norte"))
        XCTAssertEqual(intent("crea una sala llamada mensajería rápida"), .create("mensajeria rapida"))
        XCTAssertEqual(intent("únete a la sala con código L G M 7 K 4 P"), .join("l g m 7 k 4 p"))
        XCTAssertNil(intent("llévame a casa"))
    }

    func testVoiceMessageToMember() {
        func intent(_ phrase: String) -> RadioRoomsStore.VoiceIntent? { RadioRoomsStore.voiceIntent(in: GameText.normalize(phrase)) }
        XCTAssertEqual(intent("Dile a Carlos que ya llegué"), .message("carlos", "ya llegue"))
        XCTAssertEqual(intent("escríbele a Ana María que voy en camino"), .message("ana maria", "voy en camino"))
        XCTAssertEqual(intent("tell Carlos that I am on my way"), .message("carlos", "i am on my way"))
        // Comandos de otras funciones no son mensajes.
        XCTAssertNil(intent("dile a la radio que hay un accidente"))
        XCTAssertNil(intent("tell me a joke"))
        XCTAssertNil(intent("dile a Carlos"))
    }

    func testRoomChatByVoice() {
        func intent(_ phrase: String) -> RadioRoomsStore.VoiceIntent? { RadioRoomsStore.voiceIntent(in: GameText.normalize(phrase)) }
        XCTAssertEqual(intent("Dile a todos que hay un trancón en la 80"), .roomChat("hay un trancon en la 80"))
        XCTAssertEqual(intent("escribe en la sala que voy llegando"), .roomChat("voy llegando"))
        XCTAssertEqual(intent("tell everyone that the road is clear"), .roomChat("the road is clear"))
        XCTAssertEqual(intent("¿Qué dicen en la sala?"), .readChat)
        XCTAssertEqual(intent("lee el chat"), .readChat)
        // «dile a todos» no es un mensaje privado a alguien llamado «todos».
        XCTAssertNotEqual(intent("dile a todos que ya llegué"), .message("todos", "ya llegue"))
    }

    func testChatChannelKeys() {
        let room = try? LetsGoCloud.jsonDecoder.decode(RadioRoom.self, from: Data("""
        {"id":"7F1C2A8E-0000-4000-8000-0000000000AA","code":"LGM-7K4P","name":"Flota","expires_at":"2027-01-14T10:00:00Z"}
        """.utf8))
        XCTAssertNotNil(room)
        // La base exige el uuid en minúsculas (canal 'room-<uuid>').
        XCTAssertEqual(room.map { "room-\($0.id.uuidString.lowercased())" }, "room-7f1c2a8e-0000-4000-8000-0000000000aa")
    }

    func testMessageToUnknownNameIsNotClaimed() async {
        // Sin un miembro que se llame así, el asistente sigue con sus otros comandos.
        let reply = await RadioRoomsStore.shared.handleVoice(GameText.normalize("dile a Zacarías que ya llegué"))
        XCTAssertNil(reply)
    }

    func testDirectMessageDecodingWithAndWithoutAudio() throws {
        let list = try LetsGoCloud.jsonDecoder.decode([LetsGoCloud.DirectMessage].self, from: Data("""
        [{"id":"7f1c2a8e-0000-4000-8000-000000000020","from_id":"7f1c2a8e-0000-4000-8000-000000000021",
          "to_id":"7f1c2a8e-0000-4000-8000-000000000022","body":"Hola","read_at":null,"created_at":"2026-12-16T10:00:00Z"},
         {"id":"7f1c2a8e-0000-4000-8000-000000000023","from_id":"7f1c2a8e-0000-4000-8000-000000000021",
          "to_id":"7f1c2a8e-0000-4000-8000-000000000022","body":null,
          "audio_path":"7f1c2a8e-0000-4000-8000-000000000021/7f1c2a8e-0000-4000-8000-000000000024.m4a",
          "read_at":null,"created_at":"2026-12-16T10:01:00.5+00:00"}]
        """.utf8))
        XCTAssertEqual(list.count, 2)
        XCTAssertFalse(list[0].isAudio)
        XCTAssertEqual(list[0].body, "Hola")
        XCTAssertTrue(list[1].isAudio)
        XCTAssertEqual(list[1].body, "")
    }

    func testWhereIsOnlyClaimsRoomMembers() async {
        // Sin miembros que coincidan, «¿dónde está la gasolinera?» no es de las salas.
        let reply = await RadioRoomsStore.shared.handleVoice(GameText.normalize("¿dónde está la gasolinera?"))
        XCTAssertNil(reply)
    }

    func testSpellCode() {
        XCTAssertEqual(RadioRoomsStore.spell("LGM-7K4P"), "L G M 7 K 4 P")
    }

    func testRoomAndMemberDecoding() throws {
        let rooms = try LetsGoCloud.jsonDecoder.decode([RadioRoom].self, from: Data("""
        [{"id":"7f1c2a8e-0000-4000-8000-000000000010","code":"LGM-7K4P","name":"Flota Norte","owner_id":"7f1c2a8e-0000-4000-8000-000000000011",
          "is_owner":true,"members":4,"created_at":"2026-12-15T10:00:00Z","expires_at":"2027-01-14T10:00:00Z"},
         {"id":"7f1c2a8e-0000-4000-8000-000000000012","code":"LGM-AB23","name":"Recién creada","expires_at":"2027-01-14T10:00:00.123+00:00"}]
        """.utf8))
        XCTAssertEqual(rooms.count, 2)
        XCTAssertTrue(rooms[0].isOwner)
        XCTAssertEqual(rooms[0].members, 4)
        // Crear o unirse devuelven menos campos: se completan por defecto.
        XCTAssertFalse(rooms[1].isOwner)
        XCTAssertEqual(rooms[1].members, 1)
        XCTAssertEqual(rooms[0].inviteURL.absoluteString, "https://capitalgamescolombia.com/sala/LGM-7K4P")

        let members = try LetsGoCloud.jsonDecoder.decode([RoomMember].self, from: Data("""
        [{"driver_id":"7f1c2a8e-0000-4000-8000-000000000013","nickname":"Carlos","avatar":"🙂","vehicle":"van","color":"#FFFFFF",
          "role":"member","latitude":6.24,"longitude":-75.58,"heading":90,"speed":12,"updated_at":"2026-12-15T10:00:00Z",
          "sos":false,"help_pin":"7f1c2a8e-0000-4000-8000-000000000014","help_subtype":"noStart","help_service":"tow"},
         {"driver_id":"7f1c2a8e-0000-4000-8000-000000000015","nickname":null,"avatar":null,"vehicle":null,"color":null,
          "role":"owner","latitude":null,"longitude":null,"heading":null,"speed":null,"updated_at":null,
          "sos":false,"help_pin":null,"help_subtype":null,"help_service":null}]
        """.utf8))
        XCTAssertTrue(members[0].needsHelp)
        XCTAssertEqual(members[0].helpText, "\(IncidentKind.help.subtypeTitle("noStart") ?? "") · \(HelpService.tow.title)")
        XCTAssertNotNil(members[0].coordinate)
        XCTAssertTrue(members[1].isOwner)
        XCTAssertNil(members[1].coordinate)
        XCTAssertEqual(members[1].name, String(localized: "Conductor"))
    }

    func testFleetRegionFitsEveryone() throws {
        let bogota = CLLocationCoordinate2D(latitude: 4.65, longitude: -74.08)
        let medellin = CLLocationCoordinate2D(latitude: 6.24, longitude: -75.58)
        let region = try XCTUnwrap(RadioRoomsStore.region(fitting: [bogota, medellin]))
        XCTAssertGreaterThan(region.span.latitudeDelta, 6.24 - 4.65)
        XCTAssertGreaterThan(region.span.longitudeDelta, 75.58 - 74.08)
        XCTAssertNil(RadioRoomsStore.region(fitting: []))
    }
}
