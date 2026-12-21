import CoreLocation
import MapKit

/// Lugares cerca que el asistente muestra en una ventana del inicio.
struct NearbyPlaces: Identifiable {
    let id = UUID()
    let service: ServiceKind?
    let title: String
    var items: [PlaceResult]
}

/// Asistente "Let's Go" del inicio. Se activa con el efecto Siri apenas el iPhone se conecta al carro
/// y queda en manos libres ("Let's Go, …"). Entiende:
///  • Clima: «háblame del pronóstico del tiempo», «¿va a llover mañana?», «clima en Medellín».
///  • Lugares cerca: «recomiéndame restaurantes cerca», «dame una gasolinera cerca» (lista + te lleva).
///  • Rutas: «llévame al aeropuerto».  • Apps, radio y juegos: «pon Spotify», «juguemos ahorcado».
///  • Todo lo demás lo responde Apple Intelligence en el iPhone cuando está disponible.
@MainActor
final class HomeAssistant: ObservableObject {
    static let shared = HomeAssistant()

    let voice = VoiceEngine()
    /// Motor aparte para esperar "Let's Go" sin encender el brillo de Siri.
    let wakeVoice = VoiceEngine()

    @Published private(set) var isActive = false
    @Published private(set) var isThinking = false
    @Published private(set) var isWaitingForWakeWord = false
    /// Lo que dice el asistente (se muestra en la tarjeta).
    @Published private(set) var prompt = ""
    /// Lo último que entendió del conductor.
    @Published private(set) var heard = ""
    @Published var weather: WeatherReport?
    @Published var places: NearbyPlaces?
    /// La tarjeta queda visible un momento después de responder.
    @Published var showsCard = false

    private var connected = false
    private var foreground = false
    private var suspended = false
    private var greetedConnection = false
    private var task: Task<Void, Never>?
    private var wakeTask: Task<Void, Never>?
    private var hideTask: Task<Void, Never>?
    /// Pregunta pendiente ("¿A cuál te llevo?").
    private var followUp: ((String) async -> Void)?

    private var lang: GameLanguage { GameLanguage.current }
    private var engine: NavigationEngine { .shared }

    // MARK: - Ciclo de vida

    /// El iPhone se conectó al carro: saluda con el efecto Siri, escucha y queda en manos libres.
    func carConnected() {
        connected = true
        guard !suspended else { return }
        if !greetedConnection {
            greetedConnection = true
            let name = MapStore.shared.profile.nickname
            converse(lang.t("¡Hola, \(name)! Ya estamos conectados al carro. ¿En qué te ayudo?",
                            "Hi, \(name)! We're connected to the car. How can I help?"))
        }
        startHandsFree()
    }

    func carDisconnected() {
        connected = false
        greetedConnection = false
        stopHandsFree()
        cancel()
        if foreground, !suspended { startHandsFree() }
    }

    /// Botón "Let's Go" del inicio.
    func activate() {
        cancel()
        converse(lang.t("Te escucho. ¿En qué te ayudo?", "I'm listening. How can I help?"))
    }

    /// Pedido desde Siri o Atajos ("restaurantes cerca en Let's Go").
    func findNearby(_ service: ServiceKind) {
        cancel()
        heard = service.title
        run { [weak self] in await self?.answerPlaces(service) }
    }

    /// Clima en voz alta (pedido desde CarPlay).
    func tellWeather() {
        cancel()
        run { [weak self] in await self?.answerWeather(day: 0, city: nil) }
    }

    /// Clima de la ubicación actual (lo usa también Siri sin abrir la app).
    static func currentWeather() async -> WeatherReport? {
        let engine = NavigationEngine.shared
        var location = engine.location
        if location == nil {
            engine.start()
            for _ in 0..<15 where engine.location == nil { try? await Task.sleep(for: .milliseconds(400)) }
            location = engine.location
            engine.stopIfIdle()
        }
        guard let location else { return nil }
        let placemark = try? await CLGeocoder().reverseGeocodeLocation(location).first
        let name = placemark?.locality ?? placemark?.subAdministrativeArea ?? GameLanguage.current.t("tu zona", "your area")
        return await WeatherService.fetch(at: location.coordinate, place: name)
    }

    /// El mapa, un juego o una app ocupan la pantalla (tienen su propio asistente o audio).
    func suspend() {
        guard !suspended else { return }
        suspended = true
        stopHandsFree()
        // Si está guiando lo que acaba de abrir («¿Qué oración rezamos?»), la conversación sigue.
        if !guiding { cancel() }
    }

    func resume() {
        guard suspended else { return }
        suspended = false
        // Se cerró lo que estaba guiando: la conversación termina con la pantalla.
        if guiding {
            guiding = false
            cancel()
        }
        if connected || foreground { startHandsFree() }
    }

    /// El inicio está en pantalla: espera "Go", "Hey Go" o "Let's Go" aunque no haya carro conectado.
    func setForeground(_ active: Bool) {
        foreground = active
        if active {
            if !suspended { startHandsFree() }
        } else if !connected {
            stopHandsFree()
        }
    }

    /// Cambió el ajuste de manos libres.
    func handsFreeChanged() {
        stopHandsFree()
        if !suspended, connected || foreground { startHandsFree() }
    }

    func cancel() {
        task?.cancel()
        followUp = nil
        voice.stop()
        isActive = false
        isThinking = false
    }

    func dismissCard() {
        cancel()
        showsCard = false
        weather = nil
    }

    // MARK: - Manos libres

    private func startHandsFree() {
        guard MapStore.shared.handsFree, wakeTask == nil else { return }
        wakeTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                // Un juego o el karaoke (también en CarPlay) usan el micrófono: se espera.
                if self.isActive || self.isThinking || self.voice.activity != .idle || GameCenter.shared.active?.isFinished == false
                    || ((RadioPlayer.shared.isPlaying || WebPlayback.shared.isPlaying) && !self.connected) {
                    self.isWaitingForWakeWord = false
                    try? await Task.sleep(for: .milliseconds(700))
                    continue
                }
                await self.wakeVoice.prepare(language: self.lang, mixing: true)
                guard self.wakeVoice.speechAvailable else {
                    // El micrófono o el reconocimiento no estaban listos: se reintenta pronto.
                    try? await Task.sleep(for: .seconds(2))
                    continue
                }
                guard !Task.isCancelled, !self.isActive else { continue }
                self.isWaitingForWakeWord = true
                let heard = await self.wakeVoice.listen(timeout: 25)
                guard !Task.isCancelled, !self.isActive, let heard, let command = MapAssistant.wakeCommand(heard) else { continue }
                self.isWaitingForWakeWord = false
                await SoundFX.shared.play(.reveal)
                if command.isEmpty {
                    self.converse(self.lang.t("¿Sí? Te escucho.", "Yes? I'm listening."))
                } else {
                    self.isThinking = true
                    self.run { await self.handle(command) }
                }
            }
        }
    }

    private func stopHandsFree() {
        wakeTask?.cancel()
        wakeTask = nil
        wakeVoice.submit("")
        wakeVoice.stop()
        isWaitingForWakeWord = false
    }

    // MARK: - Conversación

    private func run(_ work: @escaping () async -> Void) {
        task?.cancel()
        wakeVoice.submit("")
        task = Task { await work() }
    }

    /// Habla y escucha la respuesta del conductor.
    private func converse(_ text: String) {
        guard !isActive else { return }
        isActive = true
        run { [weak self] in await self?.speakAndListen(text) }
    }

    private func speakAndListen(_ text: String) async {
        isActive = true
        showCard()
        prompt = text
        await voice.prepare(language: lang)
        guard voice.speechAvailable else {
            // Sin micrófono o sin reconocimiento de voz no puede escuchar: lo dice en vez de quedarse callado.
            prompt = lang.t("Para escucharte necesito el micrófono y el reconocimiento de voz. Actívalos en Ajustes › Let's Go MyCar.",
                            "To hear you I need the microphone and speech recognition. Turn them on in Settings › Let's Go MyCar.")
            await voice.speak(prompt)
            isActive = false
            followUp = nil
            scheduleHide()
            return
        }
        await voice.speak(text)
        guard !Task.isCancelled else { return } // cancel() ya limpió el estado
        // Tiempo para pensar la respuesta después de la pregunta.
        let answer = await voice.listen(timeout: 12)
        guard !Task.isCancelled else { return }
        voice.stop()
        isActive = false
        guard let answer, !answer.isEmpty else {
            followUp = nil
            scheduleHide()
            return
        }
        if let pending = followUp {
            followUp = nil
            heard = answer
            await pending(answer)
        } else {
            await handle(answer)
        }
    }

    /// Responde en voz alta. Si termina en pregunta («¿Qué necesitas?»), espera la respuesta del conductor.
    private func say(_ text: String) async {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("?") {
            followUp = nil
            await speakAndListen(text)
            return
        }
        showCard()
        prompt = text
        isThinking = false
        await voice.prepare(language: lang)
        await voice.speak(text)
        voice.stop()
        scheduleHide()
    }

    /// Pregunta y espera respuesta (p. ej. "¿A cuál te llevo?").
    private func ask(_ text: String, then next: @escaping (String) async -> Void) async {
        isThinking = false
        followUp = next
        await speakAndListen(text)
    }

    private func showCard() {
        hideTask?.cancel()
        showsCard = true
    }

    private func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(12))
            guard let self, !Task.isCancelled, !self.isActive, self.places == nil else { return }
            self.showsCard = false
            self.weather = nil
        }
    }

    // MARK: - Intenciones

    enum Intent: Equatable {
        case cancel, time, calculate(String), weather(day: Int, city: String?), places(ServiceKind), navigate(String), launch, open
    }

    /// Clasifica lo que dijo el conductor (sin red). `open`: pregunta libre para Apple Intelligence.
    static func intent(for raw: String) -> Intent {
        let text = GameText.normalize(raw)
        let padded = " \(text) "
        if ["no", "nada", "cancelar", "cancela", "no gracias", "nothing", "cancel", "no thanks", "olvidalo", "never mind"].contains(text) { return .cancel }
        if ["que hora es", "la hora", "what time"].contains(where: { text.contains($0) }) { return .time }

        let asks = ["cuanto es", "cuanto da", "calcula", "what is", "what s", "how much is"]
        if asks.contains(where: { text.hasPrefix($0) }), VoiceCalculator.isOperation(raw, language: GameLanguage.current),
           VoiceCalculator.evaluate(raw, language: GameLanguage.current) != nil {
            return .calculate(raw)
        }

        let weatherWords = ["clima", "pronostico", "temperatura", "llover", "lluvia", "llueve", "lloviendo", "hace frio", "hace calor",
                            "del tiempo", "el tiempo hoy", "como esta el tiempo", "weather", "forecast", "temperature", "rain", "how hot", "how cold"]
        if weatherWords.contains(where: { padded.contains(" \($0)") }) {
            let day = ["mañana", "tomorrow"].contains(where: { padded.contains(" \($0) ") }) && !padded.contains(" en la mañana ") ? 1 : 0
            return .weather(day: day, city: weatherCity(from: raw))
        }

        let launchVerbs = ["abre", "abrir", "abreme", "pon", "ponme", "poner", "juega", "jugar", "juguemos", "open", "play", "launch",
                           "reza", "rezar", "rezemos", "recemos", "oremos", "orar", "pray"]
        if let first = text.split(separator: " ").first, launchVerbs.contains(String(first)) { return .launch }

        let navWords = ["llevame", "lleveme", "vamos a", "vamos al", "navega", "ruta a", "ruta al", "como llego", "quiero ir",
                        "take me", "navigate", "directions to", "drive to", "go to"]
        if let service = ServiceKind.match(text) {
            // "Llévame al aeropuerto": son lugares de destino, se navega directo en vez de mostrar una lista.
            let destinations: Set<ServiceKind> = [.airport, .busStation, .mall]
            if destinations.contains(service), navWords.contains(where: { text.contains($0) }) {
                let query = MapAssistant.destinationQuery(from: raw)
                if !query.isEmpty { return .navigate(query) }
            }
            return .places(service)
        }
        if navWords.contains(where: { text.contains($0) }) {
            let query = MapAssistant.destinationQuery(from: raw)
                .replacingOccurrences(of: "cómo llego a ", with: "").replacingOccurrences(of: "como llego a ", with: "")
            if !query.isEmpty { return .navigate(query) }
        }
        return .open
    }

    /// "clima en Medellín" → "Medellín"; "¿va a llover hoy?" → nil (ubicación actual).
    static func weatherCity(from raw: String) -> String? {
        let lower = raw.lowercased().trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
        let pattern = #"(?:\sen|\sin|\spara|\sfor)\s+([\p{L}][\p{L}\s\.-]{1,40})$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: lower, range: NSRange(lower.startIndex..., in: lower)),
              let range = Range(match.range(at: 1), in: lower) else { return nil }
        var city = String(lower[range]).trimmingCharacters(in: .whitespaces)
        for suffix in [" hoy", " mañana", " ahora", " today", " tomorrow", " now"] where city.hasSuffix(suffix) {
            city = String(city.dropLast(suffix.count))
        }
        let local = ["este momento", "el momento", "esta ciudad", "mi ciudad", "la ciudad", "aqui", "aquí", "donde estoy", "mi zona",
                     "la zona", "este lugar", "this city", "my city", "my area", "here", "the area", "la tarde", "la noche", "the afternoon"]
        guard !city.isEmpty, !local.contains(city), !["hoy", "mañana", "today", "tomorrow"].contains(city) else { return nil }
        return city.capitalized
    }

    func handle(_ answer: String) async {
        heard = answer
        showCard()
        if let reply = await AlarmAssistant.respond(to: answer, lang) {
            await say(reply)
            return
        }
        // «Agrega Medellín al clima», «quita Cali del clima».
        if let reply = await WeatherVoice.respond(to: answer, lang) {
            await say(reply)
            return
        }
        // Reloj mundial, recordatorios, agenda y brújula, respondidos sin abrir la pantalla.
        if let reply = await UtilityVoice.respond(to: answer, lang) {
            await say(reply)
            return
        }
        if let reply = ExpenseAssistant.respond(to: answer, lang) {
            await say(reply)
            return
        }
        // Salas privadas de la radio: "¿dónde está Carlos?", "entra a la sala Flota", "crea una sala llamada…".
        if let reply = await RadioRoomsStore.shared.handleVoice(GameText.normalize(answer)) {
            await say(reply)
            return
        }
        // Radio desde el inicio: "pon la emisora Blue Radio", "emisoras de México".
        if let command = RadioCommand.parse(answer, strict: true) {
            isThinking = true
            let result = await RadioAssistant.shared.perform(command)
            // No encontró el nombre exacto: sugiere parecidas y espera a que el conductor elija.
            if result.suggestions, !result.options.isEmpty {
                let options = result.options
                await ask(result.reply) { [weak self] reply in
                    guard let self else { return }
                    if let index = VoiceChoice.index(in: reply, names: options.map(\.name)) {
                        RadioPlayer.shared.play(options[index])
                        await self.say(options[index].name)
                    } else if case .cancel = Self.intent(for: reply) {
                        await self.say(self.lang.t("Listo.", "Okay."))
                    } else {
                        await self.handle(reply)
                    }
                }
                return
            }
            await say(result.reply.replacingOccurrences(of: lang.t(" ¿Cuál pongo?", " Which one?"), with: ""))
            if let station = result.station ?? result.options.first { RadioPlayer.shared.play(station) }
            return
        }
        switch Self.intent(for: answer) {
        case .cancel:
            await say(lang.t("Listo. Aquí estoy cuando me necesites.", "Okay. I'm here whenever you need me."))
        case .time:
            let time = Date().formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(lang.locale))
            await say(lang.t("Son las \(time).", "It's \(time)."))
        case .calculate(let operation):
            if let value = VoiceCalculator.evaluate(operation, language: lang) {
                let result = NumberWords.spoken(value, lang)
                await say(lang.t("Es \(result).", "It's \(result)."))
            }
        case .weather(let day, let city):
            await answerWeather(day: day, city: city)
        case .places(let service):
            await answerPlaces(service)
        case .navigate(let query):
            await navigate(query)
        case .launch:
            await launch(answer, fallbackToAI: true)
        case .open:
            await launch(answer, fallbackToAI: true, launchOnlyExact: true)
        }
    }

    // MARK: - Clima

    private func answerWeather(day: Int, city: String?) async {
        isThinking = true
        prompt = lang.t("Consultando el clima…", "Checking the weather…")
        var coordinate: CLLocationCoordinate2D?
        var placeName = city ?? ""
        if let city {
            let placemark = try? await CLGeocoder().geocodeAddressString(city).first
            coordinate = placemark?.location?.coordinate
            placeName = placemark?.locality ?? city
        } else if let location = await currentLocation() {
            coordinate = location.coordinate
            let placemark = try? await CLGeocoder().reverseGeocodeLocation(location).first
            placeName = placemark?.locality ?? placemark?.subAdministrativeArea ?? lang.t("tu zona", "your area")
        }
        guard let coordinate else {
            await say(city == nil
                ? lang.t("Necesito tu ubicación para darte el clima. Actívala en Ajustes y vuelve a preguntarme.",
                         "I need your location for the weather. Turn it on in Settings and ask me again.")
                : lang.t("No encontré «\(city ?? "")».", "I couldn't find “\(city ?? "")”."))
            return
        }
        guard let report = await WeatherService.fetch(at: coordinate, place: placeName) else {
            await say(lang.t("No pude consultar el clima ahora. Inténtalo en un momento.", "I couldn't get the weather right now. Try again in a moment."))
            return
        }
        weather = report
        await say(report.spoken(day: day, lang))
    }

    // MARK: - Lugares cerca

    private func answerPlaces(_ service: ServiceKind) async {
        isThinking = true
        prompt = lang.t("Buscando \(service.title.lowercased()) cerca…", "Looking for \(service.title.lowercased()) nearby…")
        guard await currentLocation() != nil else {
            await say(lang.t("Necesito tu ubicación para buscar lugares cerca. Actívala en Ajustes.",
                             "I need your location to find places nearby. Turn it on in Settings."))
            return
        }
        let found = await engine.search(service)
        guard !found.isEmpty else {
            await say(lang.t("No encontré \(service.title.lowercased()) cerca.", "I couldn't find any \(service.title.lowercased()) nearby."))
            return
        }
        var list = NearbyPlaces(service: service, title: service.title,
                                items: found.prefix(10).map { PlaceResult(item: $0, distance: engine.distance(to: $0.placemark.coordinate)) })
        places = list
        // Distancia y tiempo por carretera de los primeros.
        for index in list.items.indices.prefix(5) {
            if let estimate = await engine.estimate(to: list.items[index].place) {
                list.items[index].distance = estimate.distance
                list.items[index].travelTime = estimate.time
                if places?.id == list.id { places = list }
            }
        }
        let options = list.items
        let top = Array(options.prefix(3))
        let summary = await recommendation(for: top, service: service)
        await ask(summary) { [weak self] reply in
            guard let self else { return }
            if let index = VoiceChoice.index(in: reply, names: options.map { $0.item.name ?? "" }) {
                await self.go(to: options[index])
            } else if case .cancel = Self.intent(for: reply) {
                await self.say(self.lang.t("Listo. La lista queda en pantalla.", "Okay. The list stays on screen."))
            } else {
                await self.handle(reply)
            }
        }
    }

    private func describe(_ result: PlaceResult) -> String {
        var parts = [result.item.name ?? ""]
        if let distance = result.distance { parts.append(lang.t("a ", "") + MapStore.shared.unit.spoken(distance, language: lang) + lang.t("", " away")) }
        if let time = result.travelTime { parts.append(lang.t("\(max(1, Int(time / 60))) minutos", "\(max(1, Int(time / 60))) minutes")) }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private func recommendation(for top: [PlaceResult], service: ServiceKind) async -> String {
        let lines = top.enumerated().map { "\($0.offset + 1). \(describe($0.element))" }
        if AppleIntelligence.isAvailable {
            let question = lang.t(
                "Recomienda brevemente estas opciones de \(service.title.lowercased()) cercanas, en orden, mencionando nombre y distancia, y termina preguntando a cuál lo llevo: \(lines.joined(separator: "; "))",
                "Briefly recommend these nearby \(service.title.lowercased()) options in order, mentioning name and distance, and end by asking which one to go to: \(lines.joined(separator: "; "))")
            if let text = await AppleIntelligence.answer(question, context: context(), language: lang) { return text }
        }
        let ordinals = lang == .es ? ["Primero", "Segundo", "Tercero"] : ["First", "Second", "Third"]
        let list = top.enumerated().map { "\(ordinals[$0.offset]): \(describe($0.element))" }.joined(separator: ". ")
        return lang.t("Encontré \(places?.items.count ?? top.count) opciones de \(service.title.lowercased()) cerca. \(list). ¿A cuál te llevo?",
                      "I found \(places?.items.count ?? top.count) \(service.title.lowercased()) options nearby. \(list). Which one should I take you to?")
    }

    func go(to result: PlaceResult) async {
        places = nil
        await say(lang.t("Perfecto, te llevo a \(result.item.name ?? "tu destino").", "Great, taking you to \(result.item.name ?? "your destination")."))
        await engine.navigate(to: result.place)
        LaunchRouter.shared.route(.map)
    }

    // MARK: - Rutas, apps y preguntas libres

    private func navigate(_ query: String) async {
        isThinking = true
        prompt = lang.t("Buscando «\(query)»…", "Searching for “\(query)”…")
        if ["casa", "hogar", "home", "mi casa"].contains(GameText.normalize(query)), let home = MapStore.shared.home {
            await say(lang.t("Te llevo a casa.", "Taking you home."))
            await engine.navigate(to: home)
            LaunchRouter.shared.route(.map)
            return
        }
        guard await currentLocation() != nil else {
            await say(lang.t("Necesito tu ubicación para llevarte. Actívala en Ajustes.", "I need your location to take you there. Turn it on in Settings."))
            return
        }
        guard let first = await engine.search(text: query).first else {
            await say(lang.t("No encontré «\(query)».", "I couldn't find “\(query)”."))
            return
        }
        await go(to: PlaceResult(item: first, distance: engine.distance(to: first.placemark.coordinate)))
    }

    private func launch(_ answer: String, fallbackToAI: Bool, launchOnlyExact: Bool = false) async {
        if let target = LaunchCommand.parse(answer, apps: AppCatalogStore.shared.visibleApps),
           !launchOnlyExact || LaunchCommand.strip(answer).split(separator: " ").count <= 3 {
            // «Inicia el cronómetro», «calcula 25 por 4»: la utilidad ejecuta la orden al abrirse.
            if case .utility(let kind) = target { UtilityInbox.store(answer, for: kind) }
            await say(lang.t("Abriendo \(target.title).", "Opening \(target.title)."))
            LaunchRouter.shared.route(target)
            // Manos libres: sigue guiando en lo que abrió (aunque la pantalla tape el inicio).
            guiding = true
            defer { guiding = false }
            try? await Task.sleep(for: .milliseconds(700))
            await guide(target)
            return
        }
        guard fallbackToAI else { return }
        isThinking = true
        prompt = lang.t("Pensando…", "Thinking…")
        if let text = await AppleIntelligence.answer(answer, context: context(), language: lang) {
            await say(text)
        } else {
            await say(lang.t("Puedo darte el clima, recomendarte restaurantes o gasolineras cerca, llevarte a un destino, abrir tus apps, la radio o un juego. ¿Qué necesitas?",
                             "I can tell you the weather, recommend restaurants or gas stations nearby, take you somewhere, or open your apps, the radio or a game. What do you need?"))
        }
    }

    // MARK: - Guía después de abrir

    /// Conversación en curso sobre lo que se acaba de abrir (no se corta al taparse el inicio).
    private var guiding = false

    /// Abierto con un toque: el asistente se activa igual que si se hubiera pedido por voz
    /// («¿A qué hora pongo la alarma?», el clima de hoy, tus gastos…). Las apps que escuchan por su cuenta
    /// (calculadora, cronómetro, recordatorios, traductor, espejo) ya arrancan solas.
    /// Se apaga con «Manos libres» en Ajustes.
    func guideOpened(_ target: LaunchTarget) {
        guard MapStore.shared.handsFree, !guiding else { return }
        // Antes de que la pantalla tape el inicio (suspend() no corta una guía en curso).
        guiding = true
        isActive = false
        run { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled, self.guiding else { return }
            await self.guide(target)
            self.guiding = false
        }
    }

    /// Qué pregunta o dice el asistente al abrir cada cosa. Las pantallas que ya escuchan por su cuenta
    /// (recordatorios, cronómetro, calculadora, juegos, mapa, radio de conductores) no se guían aquí.
    private func guide(_ target: LaunchTarget) async {
        switch target {
        case .prayers(id: nil):
            await ask(lang.t("¿Qué oración rezamos? Por ejemplo: Padre Nuestro, Ave María o el Credo.",
                             "Which prayer shall we pray? For example: Our Father, Hail Mary or the Creed.")) { [weak self] reply in
                guard let self else { return }
                if let prayer = PrayerLibrary.match(GameText.normalize(reply)) {
                    PrayerSpeaker.shared.play(prayer)
                } else if case .cancel = Self.intent(for: reply) {
                    await self.say(self.lang.t("Listo. Elige la oración en la pantalla cuando quieras.", "Okay. Pick a prayer on screen whenever you want."))
                } else {
                    await self.handle(reply)
                }
            }
        case .radio:
            await ask(lang.t("¿Qué emisora pongo? Dime el nombre o la ciudad.", "Which station should I play? Tell me the name or the city.")) { [weak self] reply in
                guard let self else { return }
                if case .cancel = Self.intent(for: reply) { return await self.say(self.lang.t("Listo.", "Okay.")) }
                await self.handle(RadioCommand.parse(reply, strict: true) != nil ? reply : self.lang.t("pon la emisora ", "play the station ") + reply)
            }
        case .map:
            // El mapa tiene su propio asistente: al abrir pregunta «¿A dónde vamos?».
            try? await Task.sleep(for: .milliseconds(1200))
            guard !Task.isCancelled else { return } // cerraron el mapa enseguida
            MapAssistant.shared.listen()
        case .celebrations(id: nil):
            await celebrationsConversation(lang.t("¿Villancicos o canciones de cumpleaños? También puedes decirme el nombre, por ejemplo Noche de paz.",
                                                  "Christmas carols or birthday songs? You can also tell me the name, for example Silent Night."))
        case .onThisDay:
            await ask(lang.t("¿Te leo lo que pasó un día como hoy?", "Shall I read what happened on this day?")) { [weak self] reply in
                guard let self else { return }
                if Self.isYes(reply) {
                    await OnThisDayFeed.shared.load()
                    await self.say(EphemeridesLibrary.spokenSummary(config: RemoteConfigStore.shared.config, lang: self.lang))
                } else {
                    await self.say(self.lang.t("Listo.", "Okay."))
                }
            }
        case .utility(.calendar):
            let overview = await UtilityVoice.agendaOverview(lang)
            await ask(overview + " " + lang.t("¿Te leo los de mañana?", "Shall I read tomorrow's?")) { [weak self] reply in
                guard let self else { return }
                if Self.isYes(reply), let text = await UtilityVoice.respond(to: self.lang.t("qué tengo mañana", "what do i have tomorrow"), self.lang) {
                    await self.say(text)
                } else if !Self.isNo(reply), case .open = Self.intent(for: reply) {
                    await self.handle(reply)
                } else {
                    await self.say(self.lang.t("Listo.", "Okay."))
                }
            }
        case .utility(.weather):
            await weatherConversation()
        case .utility(.compass):
            if let text = await UtilityVoice.respond(to: lang.t("hacia dónde voy", "which way am i heading"), lang) { await say(text) }
        case .utility(.alarm):
            await ask(lang.t("¿A qué hora pongo la alarma?", "What time should I set the alarm for?")) { [weak self] reply in
                guard let self else { return }
                let text = AlarmCommand.parse(reply) != nil ? reply : self.lang.t("pon una alarma a las ", "set an alarm for ") + reply
                let answer = await AlarmAssistant.respond(to: text, self.lang)
                    ?? self.lang.t("No entendí la hora. Dila así: 6 y media de la mañana.", "I didn't get the time. Say it like: 6:30 am.")
                await self.say(answer + " " + self.lang.t("¿Algo más?", "Anything else?"))
            }
        case .utility(.expenses):
            await expensesConversation()
        case .utility(.worldClock):
            await worldClockConversation()
        default:
            break
        }
    }

    // MARK: Tiempo

    /// Clima de hoy aquí, resumen de mis ciudades y ofrece otra ciudad (y guardarla).
    private func weatherConversation() async {
        await answerWeather(day: 0, city: nil)
        let summary = await WeatherCities.shared.spokenSummary(lang)
        let question = lang.t("¿Quieres el clima de otra ciudad? Dime cuál.", "Want the weather somewhere else? Tell me where.")
        await ask([summary, question].compactMap { $0 }.joined(separator: " ")) { [weak self] reply in
            guard let self else { return }
            if Self.isNo(reply) || Self.isCancel(reply) {
                return await self.say(self.lang.t("Listo.", "Okay."))
            }
            if let answer = await WeatherVoice.respond(to: reply, self.lang) { return await self.say(answer) }
            let city = HomeAssistant.weatherCity(from: reply) ?? reply.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            await self.answerWeather(day: 0, city: city)
            let saved = WeatherCities.shared.cities.contains { GameText.normalize($0.name) == GameText.normalize(city) }
            guard !saved else { return }
            await self.ask(self.lang.t("¿Agrego \(city) a tus ciudades?", "Shall I add \(city) to your cities?")) { [weak self] yes in
                guard let self else { return }
                if Self.isYes(yes), let added = await WeatherCities.shared.add(named: city) {
                    await self.say(self.lang.t("Listo, agregué \(added.name).", "Done, I added \(added.name)."))
                } else {
                    await self.say(self.lang.t("Listo.", "Okay."))
                }
            }
        }
    }

    // MARK: Celebraciones

    /// Elige pestaña o pone la canción en Celebraciones (ya abierta), hasta que diga una canción o «no».
    private func celebrationsConversation(_ question: String) async {
        await ask(question) { [weak self] reply in
            guard let self else { return }
            if Self.isNo(reply) || Self.isCancel(reply) { return await self.say(self.lang.t("Listo.", "Okay.")) }
            let text = GameText.normalize(reply)
            if let song = CelebrationLibrary.match(text) {
                LaunchRouter.shared.celebrationRequest = song.id
                return
            }
            if CelebrationLibrary.villancicoAliases.contains(where: { text.contains($0) }) {
                LaunchRouter.shared.celebrationRequest = "villancicos"
                return await self.celebrationsConversation(self.lang.t("Estos son los villancicos. ¿Cuál pongo?", "Here are the carols. Which one should I play?"))
            }
            if CelebrationLibrary.birthdayAliases.contains(where: { text.contains($0) }) || text.contains("cumple") {
                LaunchRouter.shared.celebrationRequest = "cumpleanos"
                return await self.celebrationsConversation(self.lang.t("Estas son las de cumpleaños. ¿De qué país la pongo?", "Here are the birthday songs. Which country's should I play?"))
            }
            await self.say(self.lang.t("No encontré esa canción. Elígela en la pantalla.", "I couldn't find that song. Pick it on screen."))
        }
    }

    // MARK: Reloj mundial

    /// La hora de mis relojes; ofrece otra ciudad y agregar su reloj.
    private func worldClockConversation() async {
        let mine = UtilityVoice.clocksSummary(lang)
        let question = lang.t("¿Quieres la hora de otra ciudad o agregar un reloj? Dime la ciudad.",
                              "Want the time in another city or to add a clock? Tell me the city.")
        await ask([mine, question].compactMap { $0 }.joined(separator: " ")) { [weak self] reply in
            guard let self else { return }
            if Self.isNo(reply) || Self.isCancel(reply) { return await self.say(self.lang.t("Listo.", "Okay.")) }
            if let answer = await UtilityVoice.respond(to: reply, self.lang) { return await self.say(answer) }
            let place = reply.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            guard let found = await UtilityVoice.timeZone(for: place) else {
                return await self.say(self.lang.t("No encontré esa ciudad.", "I couldn't find that city."))
            }
            var style = Date.FormatStyle(date: .omitted, time: .shortened).locale(self.lang.locale)
            style.timeZone = found.zone
            let time = Date().formatted(style)
            guard !WorldClockStore.shared.zones.contains(found.zone.identifier) else {
                return await self.say(self.lang.t("En \(found.name) son las \(time).", "In \(found.name) it's \(time)."))
            }
            await self.ask(self.lang.t("En \(found.name) son las \(time). ¿Agrego su reloj?", "In \(found.name) it's \(time). Shall I add its clock?")) { [weak self] yes in
                guard let self else { return }
                if Self.isYes(yes) {
                    WorldClockStore.shared.add(found.zone.identifier)
                    await self.say(self.lang.t("Listo, agregué el reloj de \(found.name).", "Done, I added a clock for \(found.name)."))
                } else {
                    await self.say(self.lang.t("Listo.", "Okay."))
                }
            }
        }
    }

    // MARK: Gastos

    /// Cuántos gastos y cuánto este mes; escucharlos, registrar uno nuevo o eliminar alguno, hasta que diga que no.
    private func expensesConversation() async {
        let month = ExpenseStore.shared.expenses.filter { Calendar.current.isDate($0.date, equalTo: Date(), toGranularity: .month) }
        let total = month.reduce(0) { $0 + $1.amount }
        let intro = month.isEmpty
            ? lang.t("No tienes gastos este mes. ¿Registro uno? Por ejemplo: peaje por 16.100 pesos.",
                     "You have no expenses this month. Shall I log one? For example: toll for 16,100 pesos.")
            : lang.t("Tienes \(month.count) \(month.count == 1 ? "gasto" : "gastos") este mes, por \(ExpenseStore.spoken(total, lang)). ¿Quieres escucharlos, registrar uno nuevo o eliminar alguno?",
                     "You have \(month.count) \(month.count == 1 ? "expense" : "expenses") this month, for \(ExpenseStore.spoken(total, lang)). Do you want to hear them, log a new one or delete one?")
        await ask(intro) { [weak self] reply in await self?.expenseReply(reply) }
    }

    private func expenseReply(_ reply: String) async {
        let store = ExpenseStore.shared
        let text = GameText.normalize(reply)
        let padded = " \(text) "
        func more(_ said: String) async {
            await ask(said + " " + lang.t("¿Algo más con tus gastos?", "Anything else with your expenses?")) { [weak self] next in
                await self?.expenseReply(next)
            }
        }
        if Self.isNo(reply) || Self.isCancel(reply) {
            return await say(lang.t("Listo.", "Okay."))
        }
        // Eliminar: «elimina el peaje», «borra el último».
        if [" borra", " elimina", " quita", " delete", " remove"].contains(where: { padded.contains($0) }) {
            if [" ultimo", " last"].contains(where: { padded.contains($0) }), let last = store.expenses.first {
                store.delete(last.id)
                return await more(lang.t("Eliminé \(last.concept) por \(ExpenseStore.spoken(last.amount, lang)).",
                                         "Deleted \(last.concept) for \(ExpenseStore.spoken(last.amount, lang))."))
            }
            if let match = store.expenses.first(where: { text.contains(GameText.normalize($0.concept)) && !$0.concept.isEmpty }) {
                store.delete(match.id)
                return await more(lang.t("Eliminé \(match.concept) por \(ExpenseStore.spoken(match.amount, lang)).",
                                         "Deleted \(match.concept) for \(ExpenseStore.spoken(match.amount, lang))."))
            }
            return await ask(lang.t("¿Cuál elimino? Dime el nombre del gasto, o di el último.", "Which one should I delete? Say its name, or the last one.")) { [weak self] which in
                guard let self else { return }
                await self.expenseReply(self.lang.t("elimina ", "delete ") + which)
            }
        }
        // Escucharlos.
        if Self.isYes(reply) || [" escuchar", " escucharlos", " leelos", " lee ", " todos", " cuales", " hear", " read"].contains(where: { padded.contains($0) }) {
            let month = store.expenses.filter { Calendar.current.isDate($0.date, equalTo: Date(), toGranularity: .month) }
            guard !month.isEmpty else { return await more(lang.t("No hay gastos este mes.", "There are no expenses this month.")) }
            let list = month.prefix(10).map { "\($0.concept), \(ExpenseStore.spoken($0.amount, lang))" }.joined(separator: "; ")
            let extra = month.count > 10 ? lang.t(" Y \(month.count - 10) más.", " And \(month.count - 10) more.") : ""
            return await more(list + "." + extra)
        }
        // Registrar: «registrar un gasto nuevo» (sin valor) pregunta qué y cuánto.
        if [" nuevo", " registrar", " registra un", " anotar", " new", " log one"].contains(where: { padded.contains($0) }),
           !Self.isExpenseEntry(reply, lang),
           !text.contains(where: \.isNumber) {
            return await ask(lang.t("¿Qué gasto y cuánto? Por ejemplo: gasolina por 80 mil pesos.", "Which expense and how much? For example: gas for 80 thousand pesos.")) { [weak self] what in
                await self?.expenseReply(what)
            }
        }
        let answer = ExpenseAssistant.respond(to: reply, lang)
            ?? ExpenseAssistant.respond(to: lang.t("registra ", "log ") + reply, lang)
            ?? lang.t("No te entendí. Di el gasto y su valor.", "I didn't get that. Say the expense and its amount.")
        await more(answer)
    }

    static func isCancel(_ reply: String) -> Bool {
        if case .cancel = intent(for: reply) { return true }
        return false
    }

    /// ¿Ya dice un gasto completo («peaje por 16 mil»)?
    static func isExpenseEntry(_ reply: String, _ lang: GameLanguage) -> Bool {
        if case .add? = ExpenseCommand.parse(reply, lang) { return true }
        return false
    }

    static func isYes(_ reply: String) -> Bool {
        let text = " \(GameText.normalize(reply)) "
        return [" si ", " sí ", " claro ", " dale ", " por favor ", " yes ", " sure ", " ok ", " okay ", " leelos ", " lee "].contains { text.contains($0) }
    }

    static func isNo(_ reply: String) -> Bool {
        let text = " \(GameText.normalize(reply)) "
        return [" no ", " nada ", " gracias ", " no thanks ", " nope "].contains { text.contains($0) }
    }

    /// Contexto para Apple Intelligence: hora, idioma y si hay CarPlay.
    private func context() -> String {
        let now = Date().formatted(Date.FormatStyle(date: .complete, time: .shortened).locale(lang.locale))
        var parts = [lang.t("Fecha y hora: \(now)", "Date and time: \(now)")]
        if let weather { parts.append(lang.t("Clima en \(weather.place): \(Int(weather.temperature)) °C", "Weather in \(weather.place): \(Int(weather.temperature)) °C")) }
        if connected { parts.append(lang.t("El conductor está manejando con CarPlay.", "The driver is driving with CarPlay.")) }
        return parts.joined(separator: ". ")
    }

    private func currentLocation() async -> CLLocation? {
        if let location = engine.location, -location.timestamp.timeIntervalSinceNow < 300 { return location }
        engine.start()
        for _ in 0..<20 {
            if let location = engine.location { return location }
            try? await Task.sleep(for: .milliseconds(400))
        }
        return engine.location
    }
}
