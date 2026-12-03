import Foundation

/// Órdenes de voz de la radio.
enum RadioCommand: Equatable {
    case pause, resume, stop, next, previous, myLocation, whatsPlaying
    /// "emisoras de México", "cambia a Medellín".
    case place(String)
    /// "pon Blue Radio".
    case station(String)

    /// `strict`: fuera de la sección Radio solo se aceptan frases que nombran emisoras.
    static func parse(_ spoken: String, strict: Bool = false) -> RadioCommand? {
        let text = GameText.normalize(spoken)
        guard !text.isEmpty else { return nil }
        if strict, !["emisora", "emisoras", "radio station", "radio stations"].contains(where: { " \(text) ".contains(" \($0) ") }) { return nil }

        func has(_ words: [String]) -> Bool { words.contains { " \(text) ".contains(" \($0) ") } }
        if has(["que suena", "que emisora", "que estoy oyendo", "what s playing", "which station"]) { return .whatsPlaying }
        if has(["mi ubicacion", "mi ciudad", "donde estoy", "cerca de mi", "emisoras cerca", "my location", "near me"]) { return .myLocation }
        if has(["siguiente", "proxima emisora", "otra emisora", "cambia de emisora", "cambiar de emisora", "cambia la emisora", "next", "another station"]) { return .next }
        if has(["anterior", "previous"]) { return .previous }
        if has(["pausa", "pausar", "silencio", "pause", "mute"]) { return .pause }
        if has(["apaga", "apagar", "deten", "detener", "stop", "turn off"]) { return .stop }
        if ["sigue", "continua", "continuar", "reanuda", "reproduce", "reproducir", "play", "resume", "enciende", "enciende la radio"].contains(text) { return .resume }

        let places = ["cambia el pais a", "cambiar el pais a", "cambia de pais a", "cambia pais a", "cambia la ciudad a", "cambiar la ciudad a", "cambia de ciudad a",
                      "cambia ciudad a", "emisoras de", "emisoras en", "emisora de", "estaciones de", "estaciones en", "radios de", "radio de", "radio en",
                      "cambia a", "cambiar a", "cambiate a", "stations from", "stations in", "radio from", "change country to", "change city to", "change to", "switch to"]
        if let name = remainder(text, after: places) { return .place(name) }
        let stations = ["pon la emisora", "ponme la emisora", "busca la emisora", "escuchar la emisora", "pon la radio", "quiero escuchar", "quiero oir", "ponme", "pon",
                        "sintoniza", "escuchar", "busca", "la emisora", "emisora", "tune to", "listen to", "play", "put on"]
        if let name = remainder(text, after: stations) { return .station(name) }
        return strict ? nil : .station(text)
    }

    private static func remainder(_ text: String, after phrases: [String]) -> String? {
        for phrase in phrases {
            guard let range = " \(text) ".range(of: " \(phrase) ") else { continue }
            var rest = String(" \(text) "[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            for article in ["el pais de ", "la ciudad de ", "el pais ", "la ciudad ", "pais ", "ciudad "] where rest.hasPrefix(article) {
                rest = String(rest.dropFirst(article.count))
            }
            if !rest.isEmpty { return rest }
        }
        return nil
    }
}

/// Asistente de la sección Radio: toca el botón (o di «Go» con la radio en pausa) y da la orden.
@MainActor
final class RadioAssistant: ObservableObject {
    static let shared = RadioAssistant()

    let voice = VoiceEngine()
    private let wakeVoice = VoiceEngine()
    @Published private(set) var isActive = false
    @Published private(set) var message = ""

    private var task: Task<Void, Never>?
    private var wakeTask: Task<Void, Never>?
    private var player: RadioPlayer { .shared }
    private var directory: RadioDirectory { .shared }
    private var lang: GameLanguage { .current }

    // MARK: - Ciclo de vida (mientras Radio está en pantalla)

    func appear() {
        HomeAssistant.shared.suspend()
        guard MapStore.shared.handsFree, wakeTask == nil else { return }
        wakeTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                // Con la radio sonando el micrófono oiría la emisora: se usa el botón.
                if self.isActive || self.player.isPlaying || self.player.isBuffering {
                    try? await Task.sleep(for: .milliseconds(800))
                    continue
                }
                await self.wakeVoice.prepare(language: self.lang, mixing: true)
                guard self.wakeVoice.speechAvailable else {
                    try? await Task.sleep(for: .seconds(10))
                    continue
                }
                let heard = await self.wakeVoice.listen(timeout: 25)
                guard !Task.isCancelled, !self.isActive, let heard, let order = MapAssistant.wakeCommand(heard) else { continue }
                self.begin(order)
            }
        }
    }

    func disappear() {
        wakeTask?.cancel()
        wakeTask = nil
        wakeVoice.submit("")
        wakeVoice.stop()
        cancel()
        HomeAssistant.shared.resume()
    }

    /// Al tocar una emisora se suelta el micrófono.
    func releaseMicrophone() {
        wakeVoice.submit("")
        wakeVoice.stop()
        cancel()
    }

    func toggle() {
        if isActive { cancel() } else { begin("") }
    }

    func cancel() {
        guard isActive else { return }
        task?.cancel()
        voice.stop()
        isActive = false
    }

    private func begin(_ order: String) {
        guard !isActive else { return }
        isActive = true
        wakeVoice.submit("")
        wakeVoice.stop()
        let wasPlaying = player.isPlaying
        player.pause()
        task = Task { [weak self] in
            guard let self else { return }
            await self.voice.prepare(language: self.lang)
            guard !Task.isCancelled else { return }
            var spoken = order
            if spoken.isEmpty {
                self.message = self.lang.t("¿Qué emisora, ciudad o país?", "Which station, city or country?")
                spoken = await self.voice.listen(timeout: 8) ?? ""
                guard !Task.isCancelled else { return }
            }
            await self.run(spoken, resume: wasPlaying)
        }
    }

    private func run(_ spoken: String, resume: Bool) async {
        guard let command = RadioCommand.parse(spoken) else {
            finish(play: nil, resume: resume)
            return
        }
        message = lang.t("Buscando…", "Searching…")
        let result = await perform(command)
        guard !Task.isCancelled else { return }
        message = result.reply
        await voice.speak(result.reply)
        guard !Task.isCancelled else { return }
        var chosen = result.station
        // Cambió de lugar: se puede elegir una de las emisoras con la voz.
        if !result.options.isEmpty {
            let answer = await voice.listen(timeout: 7) ?? ""
            guard !Task.isCancelled else { return }
            if let index = VoiceChoice.index(in: answer, names: result.options.map(\.name)) {
                chosen = result.options[index]
            } else if GameText.yesNo(from: answer, language: lang) == true {
                chosen = result.options[0]
            }
        }
        let keepsPaused = command == .pause || command == .stop || !result.options.isEmpty
        finish(play: chosen, resume: (resume && !keepsPaused) || command == .resume)
    }

    private func finish(play station: RadioStation?, resume: Bool) {
        voice.stop()
        isActive = false
        if let station {
            player.play(station)
        } else if resume, player.current != nil {
            player.resume()
        }
    }

    // MARK: - Acciones

    struct Result {
        var reply: String
        var station: RadioStation?
        var options: [RadioStation] = []
    }

    func perform(_ command: RadioCommand) async -> Result {
        switch command {
        case .pause:
            player.pause()
            return Result(reply: lang.t("Radio en pausa.", "Radio paused."))
        case .resume:
            return Result(reply: player.current == nil ? lang.t("Elige una emisora.", "Pick a station.") : lang.t("Sigue la radio.", "Resuming."))
        case .stop:
            player.stop()
            return Result(reply: lang.t("Radio apagada.", "Radio off."))
        case .next: return neighbor(1)
        case .previous: return neighbor(-1)
        case .whatsPlaying:
            let name = player.current?.name
            return Result(reply: name.map { lang.t("Suena \($0).", "You're listening to \($0).") } ?? lang.t("No hay ninguna emisora sonando.", "No station is playing."))
        case .myLocation:
            await directory.useCurrentLocation()
            return placeResult()
        case .place(let name): return await change(to: name)
        case .station(let name): return await find(name)
        }
    }

    private func neighbor(_ step: Int) -> Result {
        let stations = directory.stations.map(\.station)
        guard !stations.isEmpty else { return Result(reply: lang.t("Aún no hay emisoras cargadas.", "No stations loaded yet.")) }
        let position = stations.firstIndex { $0.id == player.current?.id } ?? (step > 0 ? -1 : 0)
        let station = stations[(position + step + stations.count) % stations.count]
        return Result(reply: station.name, station: station)
    }

    private func country(named name: String) async -> RadioCountry? {
        await directory.loadCountries()
        let aliases = ["estados unidos": "US", "ee uu": "US", "usa": "US", "inglaterra": "GB", "reino unido": "GB"]
        if let code = aliases[name] { return directory.countries.first { $0.code == code } }
        return directory.countries.first { GameText.normalize($0.localizedName) == name || GameText.normalize($0.name) == name }
    }

    private func change(to name: String) async -> Result {
        if let country = await country(named: name) {
            await directory.choose(country)
            return placeResult()
        }
        // "cambia a Blue Radio" también puede ser una emisora de la lista.
        if let station = listed(name) { return Result(reply: station.name, station: station) }
        if let place = await LocationProvider.shared.searchPlaces(name).first {
            await directory.choose(place)
            return placeResult()
        }
        return Result(reply: lang.t("No encontré «\(name)».", "I couldn't find “\(name)”."))
    }

    private func placeResult() -> Result {
        let title = directory.place?.title ?? ""
        let options = Array(directory.stations.prefix(8).map(\.station))
        guard !options.isEmpty else { return Result(reply: lang.t("No encontré emisoras en \(title).", "I found no stations in \(title).")) }
        let names = options.prefix(3).enumerated().map { "\($0.offset + 1), \($0.element.name)" }.joined(separator: "; ")
        return Result(reply: lang.t("Emisoras de \(title): \(names). ¿Cuál pongo?", "Stations from \(title): \(names). Which one?"), options: options)
    }

    private func listed(_ name: String) -> RadioStation? { Self.match(name, in: directory.stations.map(\.station)) }

    /// Nombre exacto, luego el que lo contiene, luego el que comparte más palabras.
    static func match(_ name: String, in stations: [RadioStation]) -> RadioStation? {
        let wanted = GameText.normalize(name)
        guard !wanted.isEmpty else { return nil }
        let normalized = stations.map { GameText.normalize($0.name) }
        if let i = normalized.firstIndex(of: wanted) { return stations[i] }
        if wanted.count >= 3, let i = normalized.firstIndex(where: { " \($0) ".contains(" \(wanted) ") }) { return stations[i] }
        let ignored: Set<String> = ["radio", "la", "el", "fm"]
        let parts: [String] = wanted.split(separator: " ").map(String.init)
        let words: Set<String> = Set(parts.filter { $0.count > 1 && !ignored.contains($0) })
        guard !words.isEmpty else { return nil }
        for (index, candidate) in normalized.enumerated() {
            let tokens: Set<String> = Set(candidate.split(separator: " ").map(String.init))
            if words.isSubset(of: tokens) { return stations[index] }
        }
        return nil
    }

    private func find(_ spoken: String) async -> Result {
        let name = spoken == "blue radio" ? "blu radio" : spoken // así la transcribe el iPhone
        if let station = listed(name) { return Result(reply: station.name, station: station) }
        let client = RadioBrowserClient.shared
        var found = (try? await client.search(name: name, countryCode: directory.place?.countryCode)) ?? []
        if found.isEmpty { found = (try? await client.search(name: name)) ?? [] }
        if let station = Self.match(name, in: found) ?? found.first { return Result(reply: station.name, station: station) }
        // "México" o "Medellín" a secas.
        return await change(to: name)
    }
}
