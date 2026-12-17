import AppIntents

/// Siri y Atajos. El nombre de la app en la pantalla de inicio es "Let's Go", así que las frases quedan
/// naturales: "Oye Siri, Let's Go abre YouTube", "Oye Siri, Let's Go abre ahorcado", "Oye Siri, karaoke en Let's Go".
/// Si CarPlay está conectado, todo se abre en la pantalla del auto.
extension GameKind: AppEnum {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { TypeDisplayRepresentation(name: "Juego") }

    static var caseDisplayRepresentations: [GameKind: DisplayRepresentation] {
        [
            .trivia: DisplayRepresentation(title: "Trivia en familia"),
            .millionaire: DisplayRepresentation(title: "Rumbo al billón"),
            .genie: DisplayRepresentation(title: "Genio adivino"),
            .hangman: DisplayRepresentation(title: "Ahorcado"),
            .song: DisplayRepresentation(title: "Adivina la canción"),
            .film: DisplayRepresentation(title: "Adivina la película"),
            .radio: DisplayRepresentation(title: "Adivina la emisora"),
            .animals: DisplayRepresentation(title: "Detective de animales"),
            .ispy: DisplayRepresentation(title: "Veo veo"),
            .boom: DisplayRepresentation(title: "Boom"),
            .rps: DisplayRepresentation(title: "Piedra, papel o tijera"),
            .words: DisplayRepresentation(title: "Palabras encadenadas"),
            .jokes: DisplayRepresentation(title: "Chistes"),
            .audiobooks: DisplayRepresentation(title: "Audiolibros"),
            .karaoke: DisplayRepresentation(title: "Karaoke"),
            .assistant: DisplayRepresentation(title: "Asistente Let's Go"),
        ]
    }
}

/// Destino abrible (app vinculada, radio, karaoke o juego) para Siri y Atajos.
struct LaunchTargetEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { TypeDisplayRepresentation(name: "Destino") }
    static var defaultQuery: LaunchTargetQuery { LaunchTargetQuery() }

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct LaunchTargetQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [LaunchTargetEntity] {
        await MainActor.run { Self.all().filter { identifiers.contains($0.id) } }
    }

    func suggestedEntities() async throws -> [LaunchTargetEntity] {
        await MainActor.run { Self.all() }
    }

    @MainActor
    static func all() -> [LaunchTargetEntity] {
        LaunchTarget.all.map { LaunchTargetEntity(id: $0.identifier, name: $0.title) }
    }
}

struct OpenTargetIntent: AppIntent {
    static var title: LocalizedStringResource { "Abrir en Let's Go" }
    static var description: IntentDescription { IntentDescription("Abre una app, la radio, el karaoke o un juego de Let's Go MyCar.") }
    static var openAppWhenRun: Bool { true }

    @Parameter(title: "Qué abrir", requestValueDialog: IntentDialog("¿Qué quieres abrir?"))
    var target: LaunchTargetEntity

    init() {}

    init(target: LaunchTargetEntity) {
        self.target = target
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        if let destination = LaunchTarget(identifier: target.id) {
            LaunchRouter.shared.route(destination)
        }
        return .result()
    }
}

struct PlayGameIntent: AppIntent {
    static var title: LocalizedStringResource { "Jugar en Let's Go" }
    static var description: IntentDescription { IntentDescription("Abre un juego de voz de Let's Go MyCar.") }
    static var openAppWhenRun: Bool { true }

    @Parameter(title: "Juego", requestValueDialog: IntentDialog("¿Qué juego quieres?"))
    var game: GameKind

    init() {}

    init(game: GameKind) {
        self.game = game
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        LaunchRouter.shared.route(game == .karaoke ? .karaoke : .game(game))
        return .result()
    }
}

extension ServiceKind: AppEnum {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { TypeDisplayRepresentation(name: "Lugar") }

    static var caseDisplayRepresentations: [ServiceKind: DisplayRepresentation] {
        [
            .restaurant: DisplayRepresentation(title: "Restaurantes"),
            .gasStation: DisplayRepresentation(title: "Gasolineras"),
            .evCharger: DisplayRepresentation(title: "Electrolineras"),
            .restroom: DisplayRepresentation(title: "Baños"),
            .parking: DisplayRepresentation(title: "Parqueaderos"),
            .hotel: DisplayRepresentation(title: "Hoteles"),
            .motel: DisplayRepresentation(title: "Moteles"),
            .pharmacy: DisplayRepresentation(title: "Farmacias"),
            .hospital: DisplayRepresentation(title: "Hospitales"),
            .atm: DisplayRepresentation(title: "Cajeros"),
            .mechanic: DisplayRepresentation(title: "Talleres"),
            .tireRepair: DisplayRepresentation(title: "Montallantas"),
            .carWash: DisplayRepresentation(title: "Lavaderos"),
            .tow: DisplayRepresentation(title: "Grúas"),
            .police: DisplayRepresentation(title: "Policía"),
            .fastFood: DisplayRepresentation(title: "Comida rápida"),
            .pizza: DisplayRepresentation(title: "Pizzerías"),
            .cafe: DisplayRepresentation(title: "Cafeterías"),
            .bakery: DisplayRepresentation(title: "Panaderías"),
            .bar: DisplayRepresentation(title: "Bares"),
            .supermarket: DisplayRepresentation(title: "Supermercados"),
            .mall: DisplayRepresentation(title: "Centros comerciales"),
            .bank: DisplayRepresentation(title: "Bancos"),
            .airport: DisplayRepresentation(title: "Aeropuertos"),
            .busStation: DisplayRepresentation(title: "Terminales de buses"),
            .cinema: DisplayRepresentation(title: "Cines"),
            .amusementPark: DisplayRepresentation(title: "Parques de diversiones"),
            .university: DisplayRepresentation(title: "Universidades"),
            .school: DisplayRepresentation(title: "Colegios"),
            .stadium: DisplayRepresentation(title: "Estadios"),
            .hardwareStore: DisplayRepresentation(title: "Ferreterías"),
            .butcher: DisplayRepresentation(title: "Carnicerías"),
            .produce: DisplayRepresentation(title: "Frutas y verduras"),
            .empanadas: DisplayRepresentation(title: "Empanadas"),
            .gym: DisplayRepresentation(title: "Gimnasios"),
            .sports: DisplayRepresentation(title: "Deportes"),
            .iceCream: DisplayRepresentation(title: "Heladerías"),
            .donuts: DisplayRepresentation(title: "Donas"),
            .cakes: DisplayRepresentation(title: "Tortas"),
        ]
    }
}

/// "Oye Siri, clima en Let's Go": Siri responde sin abrir la app.
struct WeatherIntent: AppIntent {
    static var title: LocalizedStringResource { "Clima con Let's Go" }
    static var description: IntentDescription { IntentDescription("Temperatura actual y pronóstico de tu ubicación.") }
    static var openAppWhenRun: Bool { false }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let lang = GameLanguage.current
        guard let report = await HomeAssistant.currentWeather() else {
            return .result(dialog: IntentDialog(stringLiteral: lang.t("No pude obtener tu ubicación o el clima. Abre Let's Go e inténtalo de nuevo.",
                                                                      "I couldn't get your location or the weather. Open Let's Go and try again.")))
        }
        return .result(dialog: IntentDialog(stringLiteral: report.spoken(day: 0, lang)))
    }
}

/// "Oye Siri, restaurantes cerca en Let's Go": abre la lista con distancia y tiempo, y te lleva.
struct NearbyPlacesIntent: AppIntent {
    static var title: LocalizedStringResource { "Lugares cerca con Let's Go" }
    static var description: IntentDescription { IntentDescription("Busca restaurantes, gasolineras y otros lugares cerca y te lleva.") }
    static var openAppWhenRun: Bool { true }

    @Parameter(title: "Lugar", requestValueDialog: IntentDialog("¿Qué buscas cerca?"))
    var service: ServiceKind

    init() {}

    init(service: ServiceKind) {
        self.service = service
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        HomeAssistant.shared.findNearby(service)
        return .result()
    }
}

struct MyTubeShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: OpenTargetIntent(),
            phrases: [
                "\(.applicationName) abre \(\.$target)",
                "\(.applicationName) abrir \(\.$target)",
                "\(.applicationName) pon \(\.$target)",
                "Abre \(\.$target) en \(.applicationName)",
                "\(.applicationName) open \(\.$target)",
                "Open \(\.$target) in \(.applicationName)",
            ],
            shortTitle: "Abrir",
            systemImageName: "waveform"
        )
        AppShortcut(
            intent: PlayGameIntent(),
            phrases: [
                "\(.applicationName) juega \(\.$game)",
                "Jugar \(\.$game) en \(.applicationName)",
                "Jugar en \(.applicationName)",
                "\(.applicationName) play \(\.$game)",
                "Play \(\.$game) in \(.applicationName)",
            ],
            shortTitle: "Jugar",
            systemImageName: "gamecontroller.fill"
        )
        AppShortcut(
            intent: WeatherIntent(),
            phrases: [
                "Clima en \(.applicationName)",
                "\(.applicationName) clima",
                "\(.applicationName) pronóstico del tiempo",
                "\(.applicationName) weather",
                "Weather in \(.applicationName)",
            ],
            shortTitle: "Clima",
            systemImageName: "cloud.sun.fill"
        )
        AppShortcut(
            intent: NearbyPlacesIntent(),
            phrases: [
                "\(.applicationName) busca \(\.$service) cerca",
                "\(\.$service) cerca en \(.applicationName)",
                "\(.applicationName) recomiéndame \(\.$service)",
                "\(.applicationName) find \(\.$service) nearby",
                "\(\.$service) near me in \(.applicationName)",
            ],
            shortTitle: "Cerca de mí",
            systemImageName: "mappin.and.ellipse"
        )
        AppShortcut(
            intent: PlayGameIntent(game: .karaoke),
            phrases: [
                "Karaoke en \(.applicationName)",
                "Cantar en \(.applicationName)",
                "\(.applicationName) karaoke",
                "Karaoke in \(.applicationName)",
                "Sing in \(.applicationName)",
            ],
            shortTitle: "Karaoke",
            systemImageName: "music.mic"
        )
    }
}
