import AppIntents

/// Siri y Atajos. El nombre de la app en la pantalla de inicio es "Lets Go", así que las frases quedan
/// naturales: "Oye Siri, Lets Go abre YouTube", "Oye Siri, Lets Go abre ahorcado", "Oye Siri, karaoke en Lets Go".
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
            .radio: DisplayRepresentation(title: "Adivina la radio"),
            .animals: DisplayRepresentation(title: "Detective de animales"),
            .ispy: DisplayRepresentation(title: "Veo veo"),
            .boom: DisplayRepresentation(title: "Boom"),
            .rps: DisplayRepresentation(title: "Piedra, papel o tijera"),
            .words: DisplayRepresentation(title: "Palabras encadenadas"),
            .karaoke: DisplayRepresentation(title: "Karaoke"),
            .assistant: DisplayRepresentation(title: "Asistente Lets Go"),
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
    static var title: LocalizedStringResource { "Abrir en Lets Go" }
    static var description: IntentDescription { IntentDescription("Abre una app, la radio, el karaoke o un juego de Lets Go MyCar.") }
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
    static var title: LocalizedStringResource { "Jugar en Lets Go" }
    static var description: IntentDescription { IntentDescription("Abre un juego de voz de Lets Go MyCar.") }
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
