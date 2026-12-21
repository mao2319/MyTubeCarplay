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

/// Asistente de voz de Let's Go Maps (con el efecto Siri): saluda al abrir el mapa,
/// entiende destinos, Hogar, favoritos y servicios ("busca un baño"), agrega paradas
/// y deja elegir resultados con la voz. Solo habla de lugares cuando el conductor lo pide.
@MainActor
final class MapAssistant: ObservableObject {
    static let shared = MapAssistant()

    let voice = VoiceEngine()
    /// Motor aparte para esperar "Let's Go" sin encender el brillo de Siri.
    let wakeVoice = VoiceEngine()
    @Published private(set) var isActive = false
    /// Manos libres activo: escuchando la palabra "Let's Go".
    @Published private(set) var isWaitingForWakeWord = false
    private var wakeTask: Task<Void, Never>?
    @Published private(set) var prompt = ""
    @Published var results: PlaceResults?
    /// El conductor pidió ayuda con la voz: el mapa abre la solicitud.
    @Published var wantsHelp = false
    /// «SOS», «auxilio»: abre la ayuda SOS (con la opción de pedir un servicio).
    @Published var wantsSOS = false
    /// Servicio pedido con la voz ("pide una grúa"): la solicitud se abre con él elegido.
    var requestedService: HelpService?

    /// «SOS», «activa el SOS», «auxilio», «emergencia», «help me».
    static func isSOSRequest(_ text: String) -> Bool {
        let padded = " \(text) "
        return [" sos ", " auxilio ", " emergencia ", " es una emergencia ", " help me ", " emergency ", " mayday "].contains { padded.contains($0) }
    }
    /// Pidió abrir otra app ("abre YouTube"): el mapa se cierra y el inicio la abre.
    @Published var wantsToLeave = false
    private var greetedAt: Date?
    private var task: Task<Void, Never>?

    private var engine: NavigationEngine { .shared }
    private var store: MapStore { .shared }
    private var lang: GameLanguage { GameLanguage.current }

    // MARK: - Momentos en que habla

    /// Al abrir el mapa: solo el saludo según la hora (una vez cada 10 minutos como máximo).
    func greet() {
        if let greetedAt, Date().timeIntervalSince(greetedAt) < 600 { return }
        greetedAt = Date()
        engine.say(Self.greeting(hour: Calendar.current.component(.hour, from: Date()), lang), .info)
    }

    static func greeting(hour: Int, _ lang: GameLanguage) -> String {
        switch hour {
        case 5..<12: return lang.t("¡Buenos días!", "Good morning!")
        case 12..<19: return lang.t("¡Buenas tardes!", "Good afternoon!")
        default: return lang.t("¡Buenas noches!", "Good evening!")
        }
    }

    /// Botón del micrófono en el mapa.
    func listen() {
        converse(lang.t("Te escucho. ¿A dónde vamos?", "I'm listening. Where to?"))
    }

    /// "responde voy en camino" → "voy en camino"; "responder" → "" (pregunta qué decir).
    static func replyText(in spoken: String) -> String? {
        let words = spoken.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: " ").map(String.init)
        guard let first = words.first, ["responde", "responder", "respondele", "contesta", "contestar", "contestale", "reply", "answer"].contains(GameText.normalize(first)) else { return nil }
        var rest = Array(words.dropFirst())
        if let next = rest.first, ["que", "that", "con"].contains(GameText.normalize(next)) { rest.removeFirst() }
        return rest.joined(separator: " ").trimmingCharacters(in: .punctuationCharacters)
    }

    private func sendReply(_ text: String) async {
        guard let thread = LetsGoCloud.shared.lastThread else {
            engine.say(lang.t("No hay ningún mensaje para responder.", "There's no message to reply to."))
            return
        }
        var message = text
        if message.isEmpty {
            guard !isActive else { return }
            isActive = true
            wakeVoice.submit("")
            prompt = lang.t("¿Qué le respondo?", "What should I reply?")
            await voice.prepare(language: lang)
            await voice.speak(prompt)
            guard isActive else { return }
            message = await voice.listen(timeout: 10) ?? ""
            guard isActive else { return }
            voice.stop()
            isActive = false
        }
        guard !message.isEmpty else { return }
        do {
            try await LetsGoCloud.shared.sendHelpMessage(message, to: thread)
            engine.say(lang.t("Respuesta enviada.", "Reply sent."))
        } catch {
            engine.say(lang.t("No se pudo enviar la respuesta.", "The reply couldn't be sent."))
        }
    }

    /// Al terminar el viaje: "¿Quieres saber los gastos registrados del viaje?" (solo si hay).
    func offerExpenses(of trip: UUID) {
        let list = ExpenseStore.shared.ofTrip(trip)
        guard !list.isEmpty, store.voiceMode == .all, !isActive else { return }
        task?.cancel()
        task = Task { [weak self] in
            guard let self else { return }
            // Espera a que termine el resumen del viaje.
            try? await Task.sleep(for: .seconds(1))
            for _ in 0..<60 where self.engine.isSpeaking { try? await Task.sleep(for: .milliseconds(500)) }
            guard !Task.isCancelled, !self.isActive else { return }
            self.isActive = true
            self.wakeVoice.submit("")
            self.prompt = self.lang.t("¿Quieres saber los gastos registrados del viaje?", "Do you want to hear the trip's expenses?")
            await self.voice.prepare(language: self.lang)
            await self.voice.speak(self.prompt)
            guard !Task.isCancelled, self.isActive else { return }
            let answer = await self.voice.listen(timeout: 7)
            guard !Task.isCancelled, self.isActive else { return }
            if let answer, GameText.yesNo(from: answer, language: self.lang) == true {
                self.prompt = ExpenseStore.summary(list, self.lang)
                await self.voice.speak(self.prompt)
                guard !Task.isCancelled, self.isActive else { return }
            }
            self.voice.stop()
            self.isActive = false
        }
    }

    func cancel() {
        task?.cancel()
        voice.stop()
        isActive = false
    }

    // MARK: - Manos libres ("Let's Go, …")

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
                await self.wakeVoice.prepare(language: self.lang, mixing: true)
                guard self.wakeVoice.speechAvailable else {
                    // Sin permiso de micrófono o voz: se reintenta más tarde.
                    try? await Task.sleep(for: .seconds(10))
                    continue
                }
                // Tocaron el micrófono mientras se preparaba: es el turno de la conversación.
                guard !Task.isCancelled, !self.isActive else { continue }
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

    /// "Let's Go, llévame a casa" → "llevame a casa"; "Go" o "Hey Go" solos → "" (pregunta qué necesita).
    /// "Go" suelto solo vale al comienzo, para no activarse a mitad de una conversación.
    static func wakeCommand(_ heard: String) -> String? {
        // Se compara normalizado pero se devuelve el texto original: "19.000" no debe volverse "19 000".
        let original = heard.split(whereSeparator: \.isWhitespace).map(String.init)
        let words = original.map { GameText.normalize($0) }
        func rest(after index: Int) -> String {
            original.dropFirst(index + 1).joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:!¡?¿"))
        }
        for (i, word) in words.enumerated() {
            let previous = i > 0 ? words[i - 1] : ""
            if word == "letsgo" || word == "let s go" { return rest(after: i) }
            if word == "mapa", previous == "oye" { return rest(after: i) }
            // "Gol" se acepta solo al comienzo: el reconocimiento a veces oye así "Go".
            guard ["go", "gou", "goo", "gow"].contains(word) || (word == "gol" && i == 0) else { continue }
            if i == 0 { return rest(after: i) }
            if ["lets", "let", "let s", "lest", "hey", "ey", "oye", "ok", "okay", "ei"].contains(previous) { return rest(after: i) }
            if previous == "s", i > 1, words[i - 2] == "let" { return rest(after: i) }
        }
        return nil
    }

    // MARK: - Conversación

    private func converse(_ text: String) {
        guard !isActive else { return }
        task?.cancel()
        isActive = true
        wakeVoice.submit("") // libera el micrófono del modo manos libres
        prompt = text
        task = Task { [weak self] in
            guard let self else { return }
            await self.voice.prepare(language: self.lang)
            await self.voice.speak(text)
            guard !Task.isCancelled else { return } // cancel() ya limpió el estado
            let answer = await self.voice.listen(timeout: 7)
            guard !Task.isCancelled else { return }
            self.voice.stop()
            self.isActive = false
            if let answer, !answer.isEmpty {
                await self.handle(answer)
            } else {
                self.engine.showBanner(self.lang.t("Cuando quieras, toca el micrófono y dime a dónde vamos.", "Whenever you're ready, tap the mic and tell me where to go."))
            }
        }
    }

    /// "marca zona insegura", "zona peligrosa", "atraco en semáforo", "robo reciente" → tipo de zona.
    static func unsafeZoneSubtype(in text: String) -> String? {
        if ["atraco en semaforo", "atracos en semaforo", "robo en semaforo", "robos en semaforo"].contains(where: { text.contains($0) }) {
            return "trafficLightRobbery"
        }
        if ["robo reciente", "acaban de robar", "hubo un robo", "recent robbery"].contains(where: { text.contains($0) }) { return "robbery" }
        if ["zona insegura", "zona peligrosa", "zona poco segura", "barrio peligroso", "sector peligroso",
            "unsafe area", "unsafe zone", "dangerous area"].contains(where: { text.contains($0) }) {
            return "person"
        }
        return nil
    }

    /// "pide una grúa", "necesito una ambulancia", "llama a la policía". Exige un verbo de pedido,
    /// para que "hay policía adelante" no se tome como pedir policía.
    static func serviceRequest(in text: String) -> HelpService? {
        let verbs = ["pide", "pideme", "pedir", "necesito", "llama a", "llamar a", "solicita", "solicitar", "envia", "enviame", "manda", "mandame",
                     "need", "call", "send", "request", "get me"]
        // Palabras completas: "call" no debe coincidir con "calle".
        let padded = " \(text) "
        guard verbs.contains(where: { padded.contains(" \($0) ") }) else { return nil }
        return HelpService.requested(in: text)
    }

    /// "estoy en servicio" → true; "fuera de servicio" → false (proveedores).
    static func dutyCommand(in text: String) -> Bool? {
        if ["fuera de servicio", "salir de servicio", "termina mi servicio", "off duty"].contains(where: { text.contains($0) }) { return false }
        if ["estoy en servicio", "entrar en servicio", "activa modo servicio", "modo proveedor", "on duty"].contains(where: { text.contains($0) }) { return true }
        return nil
    }

    private func setDuty(_ on: Bool) async {
        let cloud = LetsGoCloud.shared
        await cloud.loadMyProvider()
        guard cloud.myProvider != nil else {
            engine.say(lang.t("Aún no estás registrado como proveedor. Regístrate en Ajustes del mapa, en Servicios de ayuda.",
                              "You're not registered as a provider yet. Sign up in Map settings, under Help services."))
            return
        }
        do {
            try await cloud.setOnDuty(on)
            if on { cloud.requestServiceNotifications() }
            engine.say(on ? lang.t("Listo, estás en servicio. Te aviso de cada solicitud cercana.", "Done, you're on duty. I'll tell you about each nearby request.")
                          : lang.t("Listo, estás fuera de servicio.", "Done, you're off duty."))
        } catch {
            engine.say(lang.t("No pude cambiar tu estado. Inténtalo de nuevo.", "I couldn't change your status. Try again."))
        }
    }

    /// Proveedor: toma la solicitud abierta de su tipo más cercana y lo lleva al sitio.
    private func takeNearestService() async {
        let cloud = LetsGoCloud.shared
        guard let here = engine.location else { return }
        let open = cloud.pins.filter { cloud.attends($0) && $0.providerId == nil && $0.expiresAt > Date() }
        guard let nearest = open.min(by: {
            CLLocation(latitude: $0.latitude, longitude: $0.longitude).distance(from: here)
                < CLLocation(latitude: $1.latitude, longitude: $1.longitude).distance(from: here)
        }) else {
            engine.say(cloud.myProvider?.onDuty == true
                ? lang.t("No hay solicitudes abiertas de tu servicio cerca.", "There are no open requests for your service nearby.")
                : lang.t("Primero di «estoy en servicio».", "First say \"I'm on duty\"."))
            return
        }
        do {
            guard try await cloud.takeService(nearest) else {
                engine.say(lang.t("Otro proveedor la tomó primero.", "Another provider took it first."))
                return
            }
            try? await cloud.sendHelpMessage(String(localized: "Voy en camino"), to: nearest.id)
            engine.say(lang.t("Tomaste el servicio de \(nearest.authorName). Te llevo.", "You took \(nearest.authorName)'s request. Taking you there."))
            await engine.navigate(to: SavedPlace(name: String(localized: "Ayuda a \(nearest.authorName)"), address: "", coordinate: nearest.coordinate))
        } catch {
            engine.say(lang.t("No pude tomar el servicio. Inténtalo de nuevo.", "I couldn't take the request. Try again."))
        }
    }

    private func markUnsafeZone(_ subtype: String) async {
        guard let location = engine.location else {
            engine.say(lang.t("Aún no tengo tu ubicación. Inténtalo en unos segundos.", "I don't have your location yet. Try again in a few seconds."))
            return
        }
        do {
            try await LetsGoCloud.shared.publishIncident(.suspicious, subtype: subtype, at: location.coordinate)
            engine.say(lang.t("Listo, marqué una zona poco segura aquí. Las rutas de otros conductores la evitarán.",
                              "Done, I marked an unsafe area here. Other drivers' routes will avoid it."))
        } catch {
            engine.say(lang.t("No pude marcar la zona. Inténtalo de nuevo.", "I couldn't mark the area. Try again."))
        }
    }

    func handle(_ answer: String) async {
        let text = GameText.normalize(answer)
        let navigating = engine.routeTarget != nil

        if let message = Self.radioMessage(in: answer) {
            engine.say(WalkieTalkieStore.shared.talkHandsFree(message: message.isEmpty ? nil : message), .requested)
            return
        }
        if let reply = await AlarmAssistant.respond(to: answer, lang) {
            engine.say(reply)
            return
        }
        if let reply = await UtilityVoice.respond(to: answer, lang) {
            engine.say(reply)
            return
        }
        if let reply = await WeatherVoice.respond(to: answer, lang) {
            engine.say(reply)
            return
        }
        if let reply = ExpenseAssistant.respond(to: answer, lang) {
            engine.say(reply)
            return
        }
        // Salas privadas de la radio: "¿dónde está Carlos?", "entra a la sala Flota", "crea una sala llamada…".
        if let reply = await RadioRoomsStore.shared.handleVoice(text) {
            engine.say(reply)
            return
        }
        if let reply = Self.replyText(in: answer) {
            await sendReply(reply)
            return
        }
        if Self.isSOSRequest(text) {
            engine.say(lang.t("Te abro la ayuda SOS. Elige qué pasó y, si lo necesitas, un servicio.",
                              "Opening SOS help. Choose what happened and, if you need it, a service."), .requested)
            wantsSOS = true
            return
        }
        if let service = Self.serviceRequest(in: text) {
            requestedService = service
            engine.say(service.isEmergency
                ? lang.t("Para \(service.title.lowercased()), llama primero al 123. Te abro la solicitud para avisar también a quienes estén cerca.",
                         "For \(service.title.lowercased()), call emergency services first. I'll open the request to alert people nearby too.")
                : lang.t("Te abro la solicitud de \(service.title.lowercased()). Elige qué pasó y envíala.",
                         "Opening a \(service.title.lowercased()) request. Choose what happened and send it."))
            wantsHelp = true
            return
        }
        if let onDuty = Self.dutyCommand(in: text) {
            await setDuty(onDuty)
            return
        }
        if ["toma el servicio", "tomo el servicio", "acepto el servicio", "toma la solicitud", "take the request", "accept the request"]
            .contains(where: { text.contains($0) }) {
            await takeNearestService()
            return
        }
        if ["necesito ayuda", "pedir ayuda", "estoy varad", "estoy pinchad", "no prende", "sin bateria", "need help", "stranded", "flat tire"].contains(where: { text.contains($0) }) {
            wantsHelp = true
            return
        }
        if let subtype = Self.unsafeZoneSubtype(in: text) {
            await markUnsafeZone(subtype)
            return
        }
        if ["trafico", "trancon", "traffic"].contains(where: { text.contains($0) }), !["reporta", "report"].contains(where: { text.contains($0) }) {
            engine.announceTraffic()
            return
        }
        if let index = RouteOptions.choice(in: answer, options: engine.routeOptions) {
            engine.selectOption(engine.routeOptions[index].id, announce: true)
            engine.showsOptions = false
            return
        }
        if ["otra ruta", "otras rutas", "rutas alternas", "other routes"].contains(where: { text.contains($0) }) {
            await engine.loadOptions()
            return
        }
        if ["peaje", "toll"].contains(where: { text.contains($0) }) {
            engine.announceTolls()
            return
        }

        if Self.isOpenCommand(text), let target = LaunchCommand.parse(answer, apps: AppCatalogStore.shared.visibleApps), target != .map {
            if case .service(let service) = target {
                await showResults(service: service, addAsStop: navigating)
                return
            }
            engine.say(lang.t("Abriendo \(target.title).", "Opening \(target.title)."))
            LaunchRouter.shared.route(target)
            // Si se abrió en la pantalla del auto, el mapa del iPhone sigue abierto.
            if LaunchRouter.shared.pendingPhone != nil { wantsToLeave = true }
            return
        }
        if ["no", "nada", "ninguno", "ninguna", "cancelar", "no gracias", "nothing", "no thanks", "cancel"].contains(text) {
            results = nil
            engine.say(lang.t("Perfecto. Aquí estoy cuando me necesites.", "Okay. I'm here when you need me."))
            return
        }
        if let list = results, let index = VoiceChoice.index(in: answer, names: list.items.map { $0.item.name ?? "" }) {
            results = nil
            await go(to: list.items[index].place, asStop: list.addAsStop)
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
            await go(to: favorite, asStop: navigating && wantsStop(text))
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

    /// "habla en la radio" → "" (abre el micrófono); "reporta en la radio trancón en la 80" → "trancón en la 80".
    nonisolated static func radioMessage(in raw: String) -> String? {
        let text = GameText.normalize(raw)
        let triggers = ["habla en la radio", "hablar en la radio", "hablar por la radio", "habla por la radio", "reporta en la radio",
                        "reportar en la radio", "di en la radio", "dile a la radio", "avisa en la radio", "talk on the radio", "report on the radio"]
        guard let trigger = triggers.first(where: { text.contains($0) }) else { return nil }
        let rest = text.components(separatedBy: trigger).dropFirst().joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        let cleaned = rest.hasPrefix("que ") ? String(rest.dropFirst(4)) : rest
        return cleaned
    }

    /// "abre…", "pon la radio", "quiero jugar…", "open…".
    nonisolated static func isOpenCommand(_ text: String) -> Bool {
        let t = " " + text + " "
        return [" abre ", " abrir ", " abreme ", " pon ", " ponme ", " quiero jugar", " jugar ", " juguemos", " open ", " launch ", " play ", " inicia "]
            .contains { t.contains($0) }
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
        let list = PlaceResults(title: title, items: items.prefix(12).map { PlaceResult(item: $0, distance: engine.distance(to: $0.placemark.coordinate)) },
                                addAsStop: addAsStop)
        results = list
        Task { await self.loadEstimates(list.id) }
        await askChoice(list)
    }

    /// Tiempo y distancia por carretera de los primeros resultados.
    private func loadEstimates(_ id: UUID) async {
        guard let current = results, current.id == id else { return }
        for (index, item) in current.items.prefix(6).enumerated() {
            let estimate = await engine.estimate(to: item.place)
            guard results?.id == id else { return }
            if let estimate {
                results?.items[index].distance = estimate.distance
                results?.items[index].travelTime = estimate.time
            }
        }
    }

    /// Lee los primeros resultados y escucha cuál quiere el conductor ("el segundo", el nombre o "cancelar").
    private func askChoice(_ list: PlaceResults) async {
        guard !isActive else { return }
        isActive = true
        wakeVoice.submit("")
        let names = list.items.map { $0.item.name ?? list.title }
        var lines: [String] = []
        for (index, item) in list.items.prefix(3).enumerated() {
            var line = "\(index + 1): \(names[index])"
            if let meters = item.distance {
                let distance = store.unit.spoken(meters, language: lang)
                line += lang.t(", a \(distance)", ", \(distance) away")
            }
            lines.append(line)
        }
        let spoken = lines.joined(separator: ". ")
        var question = lang.t("Encontré \(list.items.count). \(spoken). ¿Cuál eliges?", "I found \(list.items.count). \(spoken). Which one?")
        await voice.prepare(language: lang)
        for _ in 0..<2 {
            prompt = question
            await voice.speak(question)
            guard isActive, results?.id == list.id else { break }
            let answer = await voice.listen(timeout: 8)
            guard isActive, results?.id == list.id else { break }
            guard let answer, !answer.isEmpty else { break } // la ventana queda abierta para tocar
            let text = GameText.normalize(answer)
            if ["no", "ninguno", "ninguna", "cancelar", "cancela", "cerrar", "cierra", "cancel", "close", "none"].contains(text) {
                results = nil
                break
            }
            if let index = VoiceChoice.index(in: answer, names: names) {
                voice.stop()
                isActive = false
                results = nil
                await go(to: list.items[index].place, asStop: list.addAsStop)
                return
            }
            question = lang.t("No te entendí. Di el número o el nombre.", "I didn't get that. Say the number or the name.")
        }
        if isActive { voice.stop() }
        isActive = false
    }

    /// La ventana de resultados se cerró: deja de escuchar la elección.
    func resultsClosed() {
        if isActive { cancel() }
    }

    /// El conductor eligió un resultado en la ventana.
    func choose(_ result: PlaceResult, asStop: Bool) async {
        if isActive {
            voice.stop()
            isActive = false
        }
        results = nil
        await go(to: result.place, asStop: asStop)
    }
}

/// Elegir de una lista con la voz: "el segundo", "la opción 3", "el más cercano" o el nombre.
enum VoiceChoice {
    private static let ordinals: [[String]] = [
        ["primero", "primera", "primer", "uno", "una", "1", "mas cercano", "mas cercana", "first", "one", "closest", "nearest"],
        ["segundo", "segunda", "dos", "2", "second", "two"],
        ["tercero", "tercera", "tercer", "tres", "3", "third", "three"],
        ["cuarto", "cuarta", "cuatro", "4", "fourth", "four"],
        ["quinto", "quinta", "cinco", "5", "fifth", "five"],
        ["sexto", "sexta", "seis", "6", "sixth", "six"],
        ["septimo", "septima", "siete", "7", "seventh", "seven"],
        ["octavo", "octava", "ocho", "8", "eighth", "eight"],
        ["noveno", "novena", "nueve", "9", "ninth", "nine"],
        ["decimo", "decima", "diez", "10", "tenth", "ten"],
        ["once", "11", "eleven"],
        ["doce", "12", "twelve"],
    ]

    static func index(in reply: String, names: [String]) -> Int? {
        let text = " " + GameText.normalize(reply) + " "
        let normalized = names.map { GameText.normalize($0) }
        // Nombre completo primero.
        if let exact = normalized.firstIndex(where: { $0.count >= 3 && text.contains(" \($0) ") }) { return exact }
        // Una palabra que solo tenga uno de los nombres ("hotel" en todos no cuenta).
        let tokens: [Set<String>] = normalized.map { name in
            Set(name.split(separator: " ").map(String.init).filter { $0.count >= 4 })
        }
        var matches: [Int] = []
        for (index, words) in tokens.enumerated() {
            let unique = words.filter { word in tokens.filter { $0.contains(word) }.count == 1 }
            if unique.contains(where: { text.contains(" \($0) ") }) { matches.append(index) }
        }
        if matches.count == 1 { return matches[0] }
        for (index, words) in ordinals.enumerated() where index < names.count {
            if words.contains(where: { text.contains(" \($0) ") }) { return index }
        }
        return nil
    }
}
