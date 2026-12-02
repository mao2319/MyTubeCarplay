import CoreLocation
import MapKit

/// Resultado de búsqueda con distancia y tiempo estimados en auto.
struct PlaceResult: Identifiable {
    let id = UUID()
    let item: MKMapItem
    var distance: CLLocationDistance?
    var travelTime: TimeInterval?

    var place: SavedPlace { SavedPlace(item: item) }
}

/// Resultados que se muestran en una ventana para elegir y empezar el viaje (o agregar una parada).
struct PlaceResults: Identifiable {
    let id = UUID()
    let title: String
    var items: [PlaceResult]
    /// Con una ruta activa, elegir un resultado lo agrega como parada.
    let addAsStop: Bool
}

/// Asistente de voz de Lets Go Map (con el efecto Siri): saluda al abrir el mapa, pregunta la ruta
/// del día, entiende destinos, Hogar, favoritos y servicios ("busca un baño"), agrega paradas
/// y ofrece un descanso después de 2 horas manejando.
@MainActor
final class MapAssistant: ObservableObject {
    static let shared = MapAssistant()

    let voice = VoiceEngine()
    /// Motor aparte para esperar "Lets Go" sin encender el brillo de Siri.
    let wakeVoice = VoiceEngine()
    @Published private(set) var isActive = false
    /// Manos libres activo: escuchando la palabra "Lets Go".
    @Published private(set) var isWaitingForWakeWord = false
    private var wakeTask: Task<Void, Never>?
    @Published private(set) var prompt = ""
    @Published var results: PlaceResults?
    private var greetedAt: Date?
    private var task: Task<Void, Never>?

    private var engine: NavigationEngine { .shared }
    private var store: MapStore { .shared }
    private var lang: GameLanguage { GameLanguage.current }

    // MARK: - Momentos en que habla

    /// Al abrir el mapa: saludo y pregunta por la ruta (una vez cada 10 minutos como máximo).
    func greet() {
        if let greetedAt, Date().timeIntervalSince(greetedAt) < 600 { return }
        greetedAt = Date()
        let name = store.profile.nickname
        let text: String
        if let target = engine.routeTarget {
            text = lang.t("¡Hola de nuevo, \(name)! Seguimos hacia \(target.name). ¿Quieres agregar una parada o cambiar el destino?",
                          "Welcome back, \(name)! We're still heading to \(target.name). Want to add a stop or change the destination?")
        } else {
            text = lang.t(Self.greetingES.randomElement()!.replacingOccurrences(of: "{name}", with: name),
                          Self.greetingEN.randomElement()!.replacingOccurrences(of: "{name}", with: name))
        }
        converse(text)
    }

    /// Botón del micrófono en el mapa.
    func listen() {
        converse(lang.t("Te escucho. ¿A dónde vamos?", "I'm listening. Where to?"))
    }

    /// Después de 2 horas manejando.
    func offerRest() {
        let hours = Int((Date().timeIntervalSince(engine.trip?.startedAt ?? Date())) / 3600)
        converse(lang.t("Llevas más de \(max(2, hours)) horas manejando. ¿Quieres que busque un baño, una estación de servicio o un restaurante?",
                        "You've been driving for over \(max(2, hours)) hours. Want me to find a restroom, a gas station or a restaurant?"),
                 restMode: true)
    }

    func cancel() {
        task?.cancel()
        voice.stop()
        isActive = false
    }

    // MARK: - Manos libres ("Lets Go, …")

    func startHandsFree() {
        guard store.handsFree, wakeTask == nil else { return }
        wakeTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                // No escucha mientras el asistente conversa o habla (para no oírse a sí mismo).
                if self.isActive || self.engine.isSpeaking {
                    self.isWaitingForWakeWord = false
                    try? await Task.sleep(for: .milliseconds(800))
                    continue
                }
                // Tras una conversación el audio vuelve a solo reproducción: se reactiva el micrófono.
                await self.wakeVoice.prepare(language: self.lang)
                guard self.wakeVoice.speechAvailable else {
                    // Sin permiso de micrófono o voz: se reintenta más tarde.
                    try? await Task.sleep(for: .seconds(10))
                    continue
                }
                self.isWaitingForWakeWord = true
                let heard = await self.wakeVoice.listen(timeout: 25)
                guard !Task.isCancelled, !self.isActive, let heard, let command = Self.wakeCommand(heard) else { continue }
                self.isWaitingForWakeWord = false
                await SoundFX.shared.play(.reveal)
                if command.isEmpty {
                    self.converse(self.lang.t("¿Sí? Te escucho.", "Yes? I'm listening."))
                } else {
                    await self.handle(command)
                }
            }
        }
    }

    func stopHandsFree() {
        wakeTask?.cancel()
        wakeTask = nil
        wakeVoice.submit("")
        wakeVoice.stop()
        isWaitingForWakeWord = false
    }

    /// "Lets Go, llévame a casa" → "llévame a casa"; "Lets Go" solo → "" (pregunta qué necesita).
    static func wakeCommand(_ heard: String) -> String? {
        let text = GameText.normalize(heard)
        for wake in ["oye lets go", "hey lets go", "lets go", "let s go", "lets goo", "lest go", "lets gou", "oye mapa"] {
            if let range = text.range(of: wake) {
                return String(text[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }

    private static let greetingES = [
        "¡Hola, {name}! ¿Cuál es la ruta de hoy?",
        "¡Hola, {name}! ¿A dónde vamos hoy?",
        "¡Buen día, {name}! Dime tu destino y te llevo.",
    ]
    private static let greetingEN = [
        "Hi, {name}! What's today's route?",
        "Hi, {name}! Where are we going today?",
        "Hello, {name}! Tell me your destination and I'll take you there.",
    ]

    // MARK: - Conversación

    private func converse(_ text: String, restMode: Bool = false) {
        guard !isActive else { return }
        task?.cancel()
        isActive = true
        wakeVoice.submit("") // libera el micrófono del modo manos libres
        prompt = text
        task = Task { [weak self] in
            guard let self else { return }
            await self.voice.prepare(language: self.lang)
            await self.voice.speak(text)
            let answer = await self.voice.listen(timeout: 7)
            self.voice.stop()
            self.isActive = false
            guard !Task.isCancelled else { return }
            if let answer, !answer.isEmpty {
                await self.handle(answer, restMode: restMode)
            } else if !restMode {
                self.engine.showBanner(self.lang.t("Cuando quieras, toca el micrófono y dime a dónde vamos.", "Whenever you're ready, tap the mic and tell me where to go."))
            }
        }
    }

    func handle(_ answer: String, restMode: Bool = false) async {
        let text = GameText.normalize(answer)
        let navigating = engine.routeTarget != nil

        if ["no", "nada", "ninguno", "ninguna", "cancelar", "no gracias", "nothing", "no thanks", "cancel"].contains(text) {
            engine.say(restMode ? lang.t("Está bien. Maneja con cuidado.", "Okay. Drive safely.") : lang.t("Perfecto. Aquí estoy cuando me necesites.", "Okay. I'm here when you need me."))
            return
        }
        if ["solo manejar", "manejar", "viaje libre", "sin destino", "just drive", "free drive"].contains(where: { text.contains($0) }) {
            if !engine.isTripActive { await engine.startTrip() }
            return
        }
        if ["casa", "hogar", "home"].contains(where: { text.contains($0) }) {
            guard let home = store.home else {
                engine.say(lang.t("Aún no tienes Hogar. Búscalo y desliza para fijarlo.", "You don't have a Home yet. Search for it and swipe to set it."))
                return
            }
            await go(to: home, asStop: navigating && wantsStop(text))
            return
        }
        if let favorite = store.favorites.first(where: { text.contains(GameText.normalize($0.name)) }) {
            await go(to: favorite, asStop: navigating && (restMode || wantsStop(text)))
            return
        }
        if let service = ServiceKind.match(text) {
            await showResults(service: service, addAsStop: navigating)
            return
        }
        let query = Self.destinationQuery(from: answer)
        guard !query.isEmpty else { return }
        await showResults(text: query, addAsStop: navigating && wantsStop(text))
    }

    private func wantsStop(_ text: String) -> Bool {
        ["parada", "pasar por", "antes", "de camino", "stop", "on the way"].contains { text.contains($0) }
    }

    /// "llévame al aeropuerto" → "aeropuerto".
    static func destinationQuery(from raw: String) -> String {
        var text = " " + raw.lowercased() + " "
        for filler in ["llévame a", "llevame a", "llévame al", "llevame al", "vamos a", "vamos al", "quiero ir a", "quiero ir al", "ir a", "ir al",
                       "agrega una parada en", "agrega una parada", "parada en", "busca", "buscar", "take me to", "navigate to", "go to",
                       "add a stop at", "let's go to", "lets go to", "por favor", "please"] {
            text = text.replacingOccurrences(of: " \(filler) ", with: " ")
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
    }

    private func go(to place: SavedPlace, asStop: Bool) async {
        if asStop {
            await engine.addStop(place)
        } else {
            await engine.navigate(to: place)
        }
    }

    // MARK: - Resultados en ventana

    func showResults(service: ServiceKind, addAsStop: Bool) async {
        let items = await engine.search(service)
        await present(title: service.title, items: items, addAsStop: addAsStop)
    }

    func showResults(text: String, addAsStop: Bool) async {
        let items = await engine.search(text: text)
        await present(title: text.capitalizedFirst, items: items, addAsStop: addAsStop)
    }

    private func present(title: String, items: [MKMapItem], addAsStop: Bool) async {
        guard !items.isEmpty else {
            engine.say(lang.t("No encontré «\(title)» cerca.", "I couldn't find “\(title)” nearby."))
            return
        }
        var list = PlaceResults(title: title, items: items.prefix(12).map { PlaceResult(item: $0, distance: engine.distance(to: $0.placemark.coordinate)) },
                                addAsStop: addAsStop)
        results = list
        let first = list.items[0]
        engine.say(lang.t("Encontré \(list.items.count) resultados. El más cercano es \(first.item.name ?? title)\(first.distance.map { ", a " + store.unit.spoken($0, language: lang) } ?? ""). Elige uno en la pantalla.",
                          "I found \(list.items.count) results. The closest is \(first.item.name ?? title)\(first.distance.map { ", " + store.unit.spoken($0, language: lang) + " away" } ?? ""). Pick one on the screen."))
        // Tiempo y distancia por carretera de los primeros resultados.
        for index in list.items.indices.prefix(6) {
            if let estimate = await engine.estimate(to: list.items[index].place) {
                list.items[index].distance = estimate.distance
                list.items[index].travelTime = estimate.time
                if results?.id == list.id { results = list }
            }
        }
    }

    /// El conductor eligió un resultado en la ventana.
    func choose(_ result: PlaceResult, asStop: Bool) async {
        results = nil
        await go(to: result.place, asStop: asStop)
    }
}
