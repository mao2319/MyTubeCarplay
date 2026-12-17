import AVFAudio
import Combine
import CoreLocation
import SwiftUI

/// Sesión única del Radioteléfono. Vive fuera de las pantallas: abrir o cerrar el mapa, la lista de
/// conductores o Let's Go Maps no la reinicia.
///
/// FASE 4: si la radio está configurada en Supabase (función radio-token + LiveKit) la voz es real:
/// micrófono solo mientras se mantiene el botón, turnos y reportes por el canal de datos de la sala.
/// Si no, funciona en modo demostración con datos simulados. Ver docs/RADIOTELEFONO.md.
@MainActor
final class WalkieTalkieStore: ObservableObject {
    static let shared = WalkieTalkieStore()

    // Ciudad o sala privada
    @Published private(set) var city: RadioCity = RadioCity.all[0]
    /// Sala privada abierta (nil = la sala pública de la ciudad).
    @Published private(set) var room: RadioRoom?
    /// Nombre del canal para mostrar: la sala privada o la ciudad.
    var channelName: String { room?.name ?? city.name }
    /// Identifica el canal: al cambiarlo, una conexión vieja que termina tarde no pisa la nueva.
    private var channelKey: String { room.map { "room-\($0.id)" } ?? "city-\(city.id)" }
    /// true: la ciudad sigue al GPS. false: la eligió el conductor y no cambia sola.
    @Published private(set) var automaticCity = true
    @Published private(set) var connection: RadioConnection = .offline

    // Sala
    @Published private(set) var drivers: [RadioDriver] = []
    @Published private(set) var speakerId: UUID?
    @Published private(set) var reports: [VoiceReport] = []
    @Published private(set) var ptt: PTTState = .connecting
    @Published private(set) var transmittingSince: Date?
    /// Reporte recién creado al soltar: se ofrece elegir la categoría unos segundos.
    @Published var pendingCategoryReport: UUID?
    /// Momento en que se liberó la sala para quien pidió turno (la pantalla muestra «Tu turno»).
    @Published private(set) var turnGranted: Date?
    /// Sin servidor de voz: conductores y conversación simulados.
    @Published private(set) var isDemo = true
    /// El iPhone no dio permiso de micrófono.
    @Published private(set) var micDenied = false

    // Chat de texto de la sala (migración 0033)
    @Published private(set) var chat: [LetsGoCloud.ChannelMessage] = []
    @Published private(set) var unreadChat = 0
    /// La hoja del chat está abierta: lo nuevo no cuenta como sin leer.
    var chatOpen = false { didSet { if chatOpen { unreadChat = 0 } } }
    /// Canal del chat en la base: 'city-bogota' o 'room-<uuid en minúsculas>'.
    var chatChannel: String { room.map { "room-\($0.id.uuidString.lowercased())" } ?? "city-\(city.id)" }

    // Privacidad (local)
    @Published var sharesLocation = false {
        didSet { UserDefaults.standard.set(sharesLocation, forKey: "radio.sharesLocation"); refreshMe() }
    }
    @Published var notifyReports = true {
        didSet { UserDefaults.standard.set(notifyReports, forKey: "radio.notifyReports") }
    }
    @Published var hiddenCategories: Set<VoiceReportCategory> = []

    private(set) var myId = UUID()
    private var voice: RadioVoiceService?
    private let selfRecorder = SelfMessageRecorder()
    /// Cuándo empecé a hablar (para resolver si dos conductores empiezan a la vez).
    private var myFloorStart: Double = 0
    private var timers: Set<AnyCancellable> = []
    private var cityCandidate: (city: RadioCity, count: Int)?
    /// La radio está encendida (interruptor de la cabecera). Apagada no escucha ni transmite.
    @Published private(set) var started = false

    private init() {
        sharesLocation = UserDefaults.standard.bool(forKey: "radio.sharesLocation")
        if UserDefaults.standard.object(forKey: "radio.notifyReports") != nil {
            notifyReports = UserDefaults.standard.bool(forKey: "radio.notifyReports")
        }
        if let manual = UserDefaults.standard.string(forKey: "radio.manualCity"), let saved = RadioCity.all.first(where: { $0.id == manual }) {
            city = saved
            automaticCity = false
        }
        // Última sala privada abierta (si sigo siendo miembro y no venció).
        if let saved = UserDefaults.standard.string(forKey: "radio.room").flatMap(UUID.init(uuidString:)) {
            room = RadioRoomsStore.shared.rooms.first { $0.id == saved && $0.expiresAt > Date() }
        }
    }

    // MARK: - Canal (ciudad o sala privada)

    func enterRoom(_ newRoom: RadioRoom) {
        room = newRoom
        UserDefaults.standard.set(newRoom.id.uuidString, forKey: "radio.room")
        switchChannel()
    }

    /// Vuelve a la sala pública: la de una ciudad elegida, o la que diga el GPS.
    func enterCity(_ newCity: RadioCity? = nil) {
        room = nil
        UserDefaults.standard.removeObject(forKey: "radio.room")
        if let newCity {
            automaticCity = false
            UserDefaults.standard.set(newCity.id, forKey: "radio.manualCity")
            city = newCity
        }
        switchChannel()
    }

    private func switchChannel() {
        speakerId = nil
        transmittingSince = nil
        drivers = []
        reports = []
        pendingCategoryReport = nil
        chat = []
        unreadChat = 0
        Task { await loadChat() }
        if started { connect() } else { start() }
    }

    // MARK: - Chat de texto

    /// Recarga los mensajes de las últimas 24 h del canal. Sin la migración 0033 queda vacío.
    func loadChat() async {
        let channel = chatChannel
        guard let list = try? await LetsGoCloud.shared.channelMessages(channel), channel == chatChannel else { return }
        let blocked = MapStore.shared.blockedDrivers
        let fresh = list.filter { !blocked.contains($0.author_id) }
        let known = Set(chat.map(\.id))
        if !chatOpen, !chat.isEmpty {
            unreadChat += fresh.filter { !known.contains($0.id) && $0.author_id != myId }.count
        }
        for message in fresh where !known.contains(message.id) { announceSOSIfNeeded(message) }
        chat = fresh
    }

    /// Publica en el chat de la sala: se guarda y llega al instante a quien tiene la radio encendida.
    func sendChat(_ text: String) async throws {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let message = try await LetsGoCloud.shared.sendChannelMessage(chatChannel, body: clean)
        if !chat.contains(where: { $0.id == message.id }) { chat.append(message) }
        if let voice, !isDemo, connection == .connected {
            let signal = RadioSignal(t: "chat", ts: message.created_at.timeIntervalSince1970, id: message.id.uuidString,
                                     alias: message.author_name, avatar: message.author_avatar, text: message.body)
            Task { await voice.send(signal, topic: "chat") }
        }
    }

    func markChatRead() { unreadChat = 0 }

    // MARK: - SOS en las salas

    /// Mensajes de SOS ya anunciados (no se repiten al recargar).
    private var announcedSOS: Set<UUID> = []
    static let sosPrefix = "🆘"
    static let sosEndedPrefix = "✅"

    /// Publica mi SOS (o que ya estoy bien) en el chat de la sala abierta, la pública de mi ciudad y mis salas privadas.
    func broadcastSOS(on: Bool, message: String?) async {
        let note = message?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let body = on
            ? Self.sosPrefix + " " + String(localized: "SOS: necesito ayuda.") + (note.isEmpty ? "" : " " + note) + " " + String(localized: "Mírame en el mapa.")
            : Self.sosEndedPrefix + " " + String(localized: "Cancelé el SOS: ya estoy bien. Gracias.")
        var channels = [chatChannel]
        let here = NavigationEngine.shared.location?.coordinate
        let homeCity = here.flatMap { RadioCity.containing($0) } ?? city
        channels.append("city-\(homeCity.id)")
        channels += RadioRoomsStore.shared.rooms.filter { $0.expiresAt > Date() }.map { "room-\($0.id.uuidString.lowercased())" }
        var seen = Set<String>()
        for channel in channels where seen.insert(channel).inserted {
            if channel == chatChannel {
                try? await sendChat(String(body.prefix(280)))   // también llega al instante por la radio
            } else {
                _ = try? await LetsGoCloud.shared.sendChannelMessage(channel, body: String(body.prefix(280)))
            }
        }
    }

    /// SOS de otro conductor en el chat: alerta de voz (una sola vez por mensaje, y solo si es reciente).
    private func announceSOSIfNeeded(_ message: LetsGoCloud.ChannelMessage) {
        guard message.author_id != myId, message.body.hasPrefix(Self.sosPrefix),
              Date().timeIntervalSince(message.created_at) < 15 * 60, announcedSOS.insert(message.id).inserted else { return }
        let text = message.body.dropFirst(Self.sosPrefix.count).trimmingCharacters(in: .whitespaces)
        NavigationEngine.shared.say(String(localized: "Alerta SOS en \(channelName). \(message.author_name): \(text)"), .alert)
    }

    func reportChat(_ message: LetsGoCloud.ChannelMessage) async {
        chat.removeAll { $0.id == message.id }
        try? await LetsGoCloud.shared.flagChannelMessage(message.id)
    }

    private func receiveChat(_ signal: RadioSignal, from id: UUID) {
        guard let messageId = signal.id.flatMap(UUID.init(uuidString:)), let body = signal.text, !body.isEmpty,
              !chat.contains(where: { $0.id == messageId }), !MapStore.shared.blockedDrivers.contains(id) else { return }
        let alias = signal.alias ?? String(localized: "Conductor")
        // El mensaje en vivo se muestra ya; la base lo confirma (moderación) en la siguiente recarga.
        if let data = try? JSONSerialization.data(withJSONObject: [
            "id": messageId.uuidString, "author_id": id.uuidString, "author_name": alias, "author_avatar": signal.avatar ?? "",
            "body": String(body.prefix(280)), "created_at": ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: signal.ts)),
        ]), let message = try? LetsGoCloud.jsonDecoder.decode(LetsGoCloud.ChannelMessage.self, from: data) {
            chat.append(message)
        }
        if !chatOpen { unreadChat += 1 }
        if let message = chat.last, message.id == messageId, body.hasPrefix(Self.sosPrefix) {
            announceSOSIfNeeded(message)
            return
        }
        // En el carro se escucha: «Carlos en la sala: voy llegando».
        if notifyReports {
            NavigationEngine.shared.say(String(localized: "\(alias) en \(channelName): \(body)"), .social)
        }
    }

    // MARK: - Ciclo de vida

    /// Se llama al abrir el módulo. Si ya estaba conectada, no hace nada (una sola sesión).
    func start() {
        UserDefaults.standard.set(false, forKey: "radio.switchedOff")
        guard !started else { return }
        started = true
        SelfMessageRecorder.clearOld()
        NavigationEngine.shared.start()
        // Ciclo de la comunidad: mi ubicación para mis salas privadas y los avisos de ayuda de sus miembros.
        LetsGoCloud.shared.start()
        // La radio sigue conectada al salir de la app (la ubicación en segundo plano la mantiene viva).
        NavigationEngine.shared.refreshBackgroundMode()
        if automaticCity, let here = NavigationEngine.shared.location?.coordinate, let detected = RadioCity.containing(here) {
            city = detected
        }
        connect()
        // Ciudad automática: se revisa con el GPS cada 10 s.
        Timer.publish(every: 10, on: .main, in: .common).autoconnect()
            .sink { [weak self] _ in self?.checkCity() }
            .store(in: &timers)
        // Conversación simulada (solo en modo demostración).
        Timer.publish(every: 9, on: .main, in: .common).autoconnect()
            .sink { [weak self] _ in self?.simulateRoom() }
            .store(in: &timers)
        // Ubicación compartida con la sala (solo si el conductor lo activó).
        Timer.publish(every: 10, on: .main, in: .common).autoconnect()
            .sink { [weak self] _ in self?.sendLocation() }
            .store(in: &timers)
        // Reportes guardados: confirmaciones nuevas y vencidos fuera.
        Timer.publish(every: 60, on: .main, in: .common).autoconnect()
            .sink { [weak self] _ in Task { await self?.loadSavedReports() } }
            .store(in: &timers)
    }

    private func connect() {
        connection = .connecting
        ptt = .connecting
        speakerId = nil
        let target = channelKey
        Task {
            if await connectLive(target) { return }
            #if DEBUG
            // Solo en pruebas: sala simulada para revisar la interfaz sin servidor.
            try? await Task.sleep(for: .milliseconds(700))
            guard channelKey == target else { return }
            isDemo = true
            loadRoom()
            connection = .connected
            if ptt == .connecting { ptt = .idle }
            #else
            // En producción nunca se muestran conductores falsos: sin conexión y reintento.
            guard channelKey == target else { return }
            isDemo = false
            drivers = []
            reports = []
            connection = .offline
            ptt = .error
            try? await Task.sleep(for: .seconds(15))
            if channelKey == target, connection == .offline { connect() }
            #endif
        }
    }

    /// Entra a la sala real (de la ciudad o privada). false si la radio aún no está configurada o no hay internet.
    private func connectLive(_ target: String) async -> Bool {
        guard LetsGoCloud.shared.isConfigured else { return false }
        let credentials: (url: String, token: String)
        do {
            credentials = try await LetsGoCloud.shared.radioToken(city: city.id, room: room?.id)
        } catch {
            // Ya no soy miembro o la sala venció: vuelvo a la sala de la ciudad.
            if room != nil, "\(error)".contains("not_a_member") {
                room = nil
                UserDefaults.standard.removeObject(forKey: "radio.room")
                return await connectLive(channelKey)
            }
            return false
        }
        let service: RadioVoiceService
        if let voice {
            service = voice
            await service.disconnect()
        } else {
            service = RadioVoiceService()
            service.onEvent = { [weak self] event in self?.handle(event) }
            voice = service
        }
        do {
            try await service.connect(url: credentials.url, token: credentials.token)
        } catch {
            return false
        }
        guard channelKey == target else { return true }
        // Escuchar desde ya (y hablar sin demora): ver RadioVoiceService.prepareAudio.
        _ = await RadioVoiceService.prepareAudio()
        micDenied = AVAudioApplication.shared.recordPermission == .denied
        isDemo = false
        if let userId = LetsGoCloud.shared.userId { myId = userId }
        reports = []
        refreshParticipants()
        connection = .connected
        ptt = .idle
        sendLocation(force: true)
        await loadSavedReports()
        return true
    }

    /// Simula una caída y reconexión (modo demostración).
    func simulateReconnect() {
        guard isDemo, connection == .connected else { return }
        connection = .reconnecting
        ptt = .connecting
        Task {
            try? await Task.sleep(for: .seconds(2))
            connection = .connected
            ptt = speakerId == nil ? .idle : .busy
        }
    }

    /// Salir de la sala: se desconecta la voz y deja de aparecer en el mapa. Al volver a abrirla se entra de nuevo.
    func leave() {
        UserDefaults.standard.set(true, forKey: "radio.switchedOff")
        guard started else { return }
        if ptt == .transmitting { pressEnded(cancelled: true) }
        timers.removeAll()
        started = false
        let old = voice
        voice = nil
        old?.onEvent = nil
        Task {
            await old?.disconnect()
            await RadioVoiceService.releaseAudio()
        }
        speakerId = nil
        drivers = []
        reports = []
        pendingCategoryReport = nil
        isDemo = true
        connection = .offline
        ptt = .connecting
        NavigationEngine.shared.refreshBackgroundMode()
    }

    // MARK: - Ciudad

    func selectCity(_ newCity: RadioCity) {
        // Desde una sala privada: se sale de ella a la sala de esa ciudad.
        if room != nil { enterCity(newCity); return }
        automaticCity = false
        UserDefaults.standard.set(newCity.id, forKey: "radio.manualCity")
        changeCity(to: newCity)
    }

    func useAutomaticCity() {
        automaticCity = true
        UserDefaults.standard.removeObject(forKey: "radio.manualCity")
        cityCandidate = nil
        let detected = NavigationEngine.shared.location.flatMap { RadioCity.containing($0.coordinate) }
        if room != nil {
            if let detected { city = detected }
            enterCity()
            return
        }
        if let detected, detected != city {
            changeCity(to: detected)
        }
    }

    /// Cambia de sala solo tras 3 lecturas seguidas en otra ciudad (evita saltos por un GPS aislado).
    /// En una sala privada no aplica: la flota sigue en su sala aunque viaje por el país.
    private func checkCity() {
        guard room == nil, automaticCity, let location = NavigationEngine.shared.location, location.horizontalAccuracy < 200,
              let detected = RadioCity.containing(location.coordinate) else { return }
        guard detected != city else { cityCandidate = nil; return }
        let count = cityCandidate?.city == detected ? (cityCandidate?.count ?? 0) + 1 : 1
        cityCandidate = (detected, count)
        if count >= 3 {
            cityCandidate = nil
            changeCity(to: detected)
        }
    }

    private func changeCity(to newCity: RadioCity) {
        guard newCity != city || drivers.isEmpty else { return }
        city = newCity
        speakerId = nil
        transmittingSince = nil
        connect()
    }

    // MARK: - Push-to-Talk

    /// Dedo sobre el botón (aún no transmite).
    func pressBegan() {
        if ptt == .error, connection == .offline { connect(); return }
        switch ptt {
        case .idle: ptt = .pressing
        case .busy: ptt = .queued // pide turno
        default: break
        }
    }

    /// Pasó el tiempo mínimo con el dedo puesto: empieza a transmitir.
    func pressConfirmed() {
        guard ptt == .pressing, speakerId == nil, connection == .connected else { return }
        ptt = .transmitting
        speakerId = myId
        transmittingSince = Date()
        myFloorStart = Date().timeIntervalSince1970
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        RadioSounds.shared.play(.talkPermit)
        guard let voice, !isDemo else { return }
        let start = myFloorStart
        _ = selfRecorder.begin()
        Task {
            await voice.send(RadioSignal(t: "start", ts: start), topic: "floor")
            do {
                try await voice.setMicrophone(true)
                voice.attach(selfRecorder)
                micDenied = false
            } catch {
                // Sin permiso de micrófono u otro error: se suelta el turno.
                micDenied = true
                if ptt == .transmitting { pressEnded(cancelled: true) }
                ptt = .error
            }
        }
    }

    /// Soltó o deslizó fuera: si transmitía, se crea un único reporte de esa transmisión.
    func pressEnded(cancelled: Bool = false) {
        switch ptt {
        case .pressing:
            ptt = .idle
        case .transmitting:
            let duration = Date().timeIntervalSince(transmittingSince ?? Date())
            var mine: URL?
            if let voice, !isDemo {
                voice.detach(selfRecorder)
                mine = selfRecorder.end()
                Task {
                    try? await voice.setMicrophone(false)
                    await voice.send(RadioSignal(t: "stop"), topic: "floor")
                }
            }
            RadioSounds.shared.play(.roger)
            speakerId = nil
            transmittingSince = nil
            ptt = .idle
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            if !cancelled, duration >= 0.6 { addMyReport(duration: duration, audio: mine) }
        default:
            break
        }
    }

    // MARK: - Manos libres ("Go, habla en la radio")

    /// Sin tocar la pantalla. Con texto ("reporta en la radio trancón en la 80") se publica el reporte con su
    /// categoría y transcripción; sin texto se abre el micrófono hasta 10 s. Devuelve lo que dice el asistente.
    @discardableResult
    func talkHandsFree(message: String?) -> String {
        let lang = GameLanguage.current
        guard isLive else { return lang.t("Abre la Radio de conductores para hablar en la sala.", "Open the drivers' radio to talk in the room.") }
        let text = message?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !text.isEmpty {
            let me = NavigationEngine.shared.location
            let coordinate = (me?.horizontalAccuracy ?? 999) < 100 ? me?.coordinate : nil
            let profile = MapStore.shared.profile
            let category = VoiceReportCategory.infer(from: text) ?? .info
            let report = VoiceReport(id: UUID(), driverId: myId, alias: profile.nickname, avatar: profile.avatar, city: city.name,
                                     date: Date(), coordinate: coordinate, category: category, transcript: String(text.prefix(500)), duration: 0)
            reports.insert(report, at: 0)
            sendReport(report)
            return lang.t("Listo, reporté \(category.title.lowercased()) en la sala \(channelName).",
                          "Done, I reported \(category.title.lowercased()) in the \(channelName) room.")
        }
        guard speakerId == nil else {
            ptt = .queued
            return lang.t("Alguien está hablando. Te aviso cuando sea tu turno.", "Someone is talking. I'll let you know when it's your turn.")
        }
        ptt = .pressing
        pressConfirmed()
        Task {
            try? await Task.sleep(for: .seconds(10))
            if ptt == .transmitting { pressEnded() }
        }
        return lang.t("Te escuchan. Habla ahora.", "They can hear you. Talk now.")
    }

    func cancelTurn() {
        if ptt == .queued { ptt = speakerId == nil ? .idle : .busy }
    }

    private func addMyReport(duration: TimeInterval, audio: URL? = nil) {
        let me = NavigationEngine.shared.location
        // Sin permiso o sin buena señal: se transmite igual, pero el reporte queda sin marcador.
        let coordinate = (me?.horizontalAccuracy ?? 999) < 100 ? me?.coordinate : nil
        let profile = MapStore.shared.profile
        let report = VoiceReport(id: UUID(), driverId: myId, alias: profile.nickname, avatar: profile.avatar, city: city.name,
                                 date: Date(), coordinate: coordinate, category: .info, transcript: nil, duration: duration,
                                 localAudio: audio)
        reports.insert(report, at: 0)
        pendingCategoryReport = report.id
        sendReport(report)
        Task {
            try? await Task.sleep(for: .seconds(8))
            if pendingCategoryReport == report.id { pendingCategoryReport = nil }
        }
    }

    func setCategory(_ category: VoiceReportCategory, for id: UUID) {
        guard let index = reports.firstIndex(where: { $0.id == id }) else { return }
        reports[index].category = category
        pendingCategoryReport = nil
        sendReport(reports[index])
    }

    /// Reportes de voz guardados en la ciudad (los de las últimas 2 horas). Las salas privadas no los guardan.
    func loadSavedReports() async {
        guard !isDemo, room == nil, let rows = try? await LetsGoCloud.shared.radioReports(city: city.id) else { return }
        let mine = await LetsGoCloud.shared.myRadioVotes(rows.map(\.id))
        let saved = rows.map { row in
            VoiceReport(id: row.id, driverId: row.author_id, alias: row.author_name, avatar: row.author_avatar, city: city.name,
                        date: row.created_at,
                        coordinate: row.latitude.flatMap { lat in row.longitude.map { CLLocationCoordinate2D(latitude: lat, longitude: $0) } },
                        category: VoiceReportCategory(rawValue: row.category) ?? .info, transcript: row.transcript,
                        verification: row.confirmations > 0 ? .confirmed(row.confirmations) : .unverified,
                        confirmedByMe: mine.contains(row.id), duration: row.duration)
        }
        let myAudio = Dictionary(reports.compactMap { r in r.localAudio.map { (r.id, $0) } }, uniquingKeysWith: { a, _ in a })
        let savedWithAudio = saved.map { report -> VoiceReport in
            var copy = report
            copy.localAudio = myAudio[report.id]
            return copy
        }
        let savedIds = Set(saved.map(\.id))
        // Estrellas de los autores (perfil del conductor en el detalle).
        await LetsGoCloud.shared.loadStars(for: Array(Set(rows.map(\.author_id))))
        // Los recién llegados por la sala que aún no se han guardado se conservan.
        let recent = reports.filter { !savedIds.contains($0.id) && Date().timeIntervalSince($0.date) < 120 }
        reports = (recent + savedWithAudio).sorted { $0.date > $1.date }
    }

    /// Denunciar un reporte: se oculta para mí y, con 3 denuncias, para todos hasta que el equipo lo revise.
    func flag(_ report: VoiceReport) {
        reports.removeAll { $0.id == report.id }
        guard !isDemo else { return }
        Task { try? await LetsGoCloud.shared.flagRadioReport(report.id) }
    }

    /// El reporte viaja a la sala con el mismo id: si cambia la categoría, se actualiza (no se duplica).
    private func sendReport(_ report: VoiceReport) {
        guard let voice, !isDemo else { return }
        let transcript = report.transcript
        let cityId = city.id
        // En una sala privada el reporte solo viaja por la sala: no queda en la lista pública de la ciudad.
        if room == nil {
            Task {
                try? await LetsGoCloud.shared.saveRadioReport(id: report.id, city: cityId, category: report.category.rawValue,
                                                              coordinate: report.coordinate, duration: report.duration, transcript: transcript)
            }
        }
        let signal = RadioSignal(t: "report", id: report.id.uuidString, cat: report.category.rawValue,
                                 lat: report.coordinate?.latitude, lng: report.coordinate?.longitude,
                                 alias: report.alias, avatar: report.avatar, dur: report.duration, text: report.transcript)
        Task { await voice.send(signal, topic: "report") }
    }

    private func sendLocation(force: Bool = false) {
        guard let voice, !isDemo, connection == .connected else { return }
        if sharesLocation, let here = NavigationEngine.shared.location?.coordinate {
            Task { await voice.send(RadioSignal(t: "loc", lat: here.latitude, lng: here.longitude), topic: "loc") }
        } else if force {
            Task { await voice.send(RadioSignal(t: "loc"), topic: "loc") }
        }
    }

    // MARK: - Sala real

    private func handle(_ event: RadioVoiceService.Event) {
        guard !isDemo || connection != .connected else { return }
        switch event {
        case .state(let state):
            switch state {
            case .connected:
                connection = .connected
                if ptt == .connecting || ptt == .error { ptt = speakerId == nil ? .idle : .busy }
            case .reconnecting:
                connection = .reconnecting
                ptt = .connecting
            case .connecting:
                connection = .connecting
            case .disconnected, .disconnecting:
                if !isDemo {
                    connection = .offline
                    speakerId = nil
                    ptt = .error
                }
            @unknown default:
                break
            }
        case .participantsChanged:
            refreshParticipants()
        case .left(let identity):
            if let id = UUID(uuidString: identity) {
                drivers.removeAll { $0.id == id }
                if speakerId == id { floorReleased() }
            }
        case .signal(let from, let topic, let signal):
            guard let id = UUID(uuidString: from) else { return }
            receive(signal, topic: topic, from: id)
        }
    }

    private func receive(_ signal: RadioSignal, topic: String, from id: UUID) {
        switch (topic, signal.t) {
        case ("floor", "start"):
            if ptt == .transmitting {
                // Empezaron casi a la vez: gana quien empezó antes (o el id menor si empataron).
                let theyWin = signal.ts < myFloorStart || (signal.ts == myFloorStart && id.uuidString < myId.uuidString)
                guard theyWin else { return }
                pressEnded(cancelled: true)
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
            }
            if speakerId != id { RadioSounds.shared.play(.squelchOpen) }
            speakerId = id
            if ptt == .idle || ptt == .pressing { ptt = .busy }
        case ("floor", "stop"):
            if speakerId == id {
                RadioSounds.shared.play(.squelchTail)
                floorReleased()
            }
        case ("report", _):
            guard let reportId = signal.id.flatMap(UUID.init(uuidString:)) else { return }
            let category = signal.cat.flatMap(VoiceReportCategory.init(rawValue:)) ?? .info
            if let index = reports.firstIndex(where: { $0.id == reportId }) {
                reports[index].category = category
            } else {
                let coordinate = signal.lat.flatMap { lat in signal.lng.map { CLLocationCoordinate2D(latitude: lat, longitude: $0) } }
                reports.insert(VoiceReport(id: reportId, driverId: id, alias: signal.alias ?? "Conductor", avatar: signal.avatar ?? "",
                                           city: city.name, date: Date(timeIntervalSince1970: signal.ts), coordinate: coordinate,
                                           category: category, transcript: signal.text, duration: signal.dur ?? 0), at: 0)
            }
        case ("confirm", _):
            guard let reportId = signal.id.flatMap(UUID.init(uuidString:)), let index = reports.firstIndex(where: { $0.id == reportId }) else { return }
            if case .confirmed(let n) = reports[index].verification {
                reports[index].verification = .confirmed(n + 1)
            } else {
                reports[index].verification = .confirmed(1)
            }
        case ("chat", _):
            receiveChat(signal, from: id)
        case ("loc", _):
            guard let index = drivers.firstIndex(where: { $0.id == id }) else { return }
            if let lat = signal.lat, let lng = signal.lng {
                drivers[index].sharesLocation = true
                drivers[index].coordinate = .init(latitude: lat, longitude: lng)
            } else {
                drivers[index].sharesLocation = false
                drivers[index].coordinate = nil
            }
        default:
            break
        }
    }

    /// Quedó libre la sala: si pidió turno, se le avisa.
    private func floorReleased() {
        speakerId = nil
        if ptt == .queued {
            ptt = .idle
            turnGranted = Date()
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } else if ptt == .busy {
            ptt = .idle
        }
    }

    private func refreshParticipants() {
        guard let voice else { return }
        let profile = MapStore.shared.profile
        let me = RadioDriver(id: myId, alias: profile.nickname, avatar: profile.avatar, vehicle: profile.vehicle.title,
                             sharesLocation: sharesLocation, coordinate: sharesLocation ? NavigationEngine.shared.location?.coordinate : nil, isMe: true)
        let previous = Dictionary(drivers.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        drivers = [me] + voice.participants.compactMap { participant in
            guard let id = UUID(uuidString: participant.identity) else { return nil }
            let old = previous[id]
            return RadioDriver(id: id, alias: participant.name, avatar: participant.avatar.isEmpty ? "f:person" : participant.avatar,
                               vehicle: "", sharesLocation: old?.sharesLocation ?? false, coordinate: old?.coordinate)
        }
    }

    // MARK: - Reportes y conductores

    var visibleReports: [VoiceReport] {
        let blocked = MapStore.shared.blockedDrivers
        // En la sala real vencen como en Supabase: 30 min por defecto, ajustable en el panel.
        let oldest = isDemo ? Date.distantPast : Date().addingTimeInterval(-Double(Self.reportMinutes) * 60)
        return reports.filter { !hiddenCategories.contains($0.category) && !blocked.contains($0.driverId) && $0.date > oldest }
    }

    var visibleDrivers: [RadioDriver] {
        let blocked = MapStore.shared.blockedDrivers
        return drivers.filter { !blocked.contains($0.id) }
    }

    var speaker: RadioDriver? { speakerId.flatMap { id in drivers.first { $0.id == id } } }

    static var reportMinutes: Int { RemoteConfigStore.shared.config.radio.reportMinutes }

    /// La radio real está abierta y conectada (Let's Go Maps muestra su barra y sus reportes).
    var isLive: Bool { started && !isDemo && connection != .offline }

    /// Reportes de voz con lugar, para dibujarlos también en Let's Go Maps (solo los de la sala real).
    var mapReports: [VoiceReport] {
        isLive ? visibleReports.filter { $0.coordinate != nil } : []
    }

    func confirm(_ report: VoiceReport) {
        guard let index = reports.firstIndex(where: { $0.id == report.id }), !reports[index].confirmedByMe, report.driverId != myId else { return }
        if !isDemo {
            Task {
                try? await LetsGoCloud.shared.confirmRadioReport(report.id)
                await voice?.send(RadioSignal(t: "confirm", id: report.id.uuidString), topic: "confirm")
            }
        }
        reports[index].confirmedByMe = true
        if case .confirmed(let n) = reports[index].verification {
            reports[index].verification = .confirmed(n + 1)
        } else {
            reports[index].verification = .confirmed(1)
        }
    }

    func block(_ driverId: UUID) {
        MapStore.shared.block(driverId)
        objectWillChange.send()
    }

    func toggle(_ category: VoiceReportCategory) {
        if hiddenCategories.contains(category) { hiddenCategories.remove(category) } else { hiddenCategories.insert(category) }
    }

    // MARK: - Datos simulados

    private func refreshMe() {
        if !isDemo { sendLocation(force: true) }
        guard let index = drivers.firstIndex(where: { $0.isMe }) else { return }
        drivers[index].sharesLocation = sharesLocation
        drivers[index].coordinate = sharesLocation ? NavigationEngine.shared.location?.coordinate : nil
    }

    private func loadRoom() {
        let center = city.coordinate
        var generator = SeededGenerator(seed: city.id.unicodeScalars.reduce(UInt64(1469598103934665603)) { ($0 ^ UInt64($1.value)) &* 1099511628211 })
        func near(_ km: Double) -> CLLocationCoordinate2D {
            let dLat = Double.random(in: -km...km, using: &generator) / 111
            let dLng = Double.random(in: -km...km, using: &generator) / 111
            return .init(latitude: center.latitude + dLat, longitude: center.longitude + dLng)
        }
        let people: [(String, String, String, Bool)] = [
            ("Puma22", "f:man", "Carro", true), ("LaMona", "f:woman", "Moto", true), ("Tigre_Vial", "f:beard", "Camioneta", false),
            ("Andrea.R", "f:curly", "Carro", true), ("DonJulio", "f:older", "Taxi", false), ("Camila", "f:blonde", "Carro", true),
            ("Rutero", "😎", "Moto", false), ("Pablo M", "f:white", "Bus", true),
        ]
        let me = MapStore.shared.profile
        drivers = [RadioDriver(id: myId, alias: me.nickname, avatar: me.avatar, vehicle: me.vehicle.title,
                               sharesLocation: sharesLocation, coordinate: sharesLocation ? NavigationEngine.shared.location?.coordinate : nil, isMe: true)]
            + people.map { RadioDriver(id: UUID(), alias: $0.0, avatar: $0.1, vehicle: $0.2, sharesLocation: $0.3,
                                       coordinate: $0.3 ? near(6) : nil, heading: Double.random(in: 0..<360, using: &generator)) }
        let samples: [(VoiceReportCategory, String, Int, Bool)] = [
            (.traffic, "Trancón pesado en la calle principal, mejor tomen la paralela.", 3, true),
            (.accident, "Choque entre dos carros en el carril izquierdo, ya llegó tránsito.", 9, true),
            (.hazard, "Hueco grande en el carril derecho después del puente.", 17, true),
            (.blocked, "Vía bloqueada por manifestación, desvíen por la avenida.", 26, true),
            (.info, "Buenas tardes, la vía al aeropuerto va fluida.", 34, false),
            (.closure, "Cierre por obras en la noche, solo un carril habilitado.", 48, true),
        ]
        reports = samples.enumerated().map { index, sample in
            let author = drivers[1 + index % (drivers.count - 1)]
            return VoiceReport(id: UUID(), driverId: author.id, alias: author.alias, avatar: author.avatar, city: city.name,
                               date: Date().addingTimeInterval(-Double(sample.2) * 60), coordinate: sample.3 ? near(5) : nil,
                               category: sample.0, transcript: sample.1,
                               verification: index % 3 == 0 ? .confirmed(index + 2) : .unverified, duration: Double(4 + index))
        }
    }

    /// Cada ~9 s puede hablar un conductor (unos segundos) y se mueven los que comparten ubicación.
    private func simulateRoom() {
        guard isDemo, connection == .connected else { return }
        for index in drivers.indices where !drivers[index].isMe && drivers[index].sharesLocation {
            if let c = drivers[index].coordinate {
                drivers[index].coordinate = .init(latitude: c.latitude + Double.random(in: -0.002...0.002),
                                                  longitude: c.longitude + Double.random(in: -0.002...0.002))
            }
        }
        refreshMe()
        guard speakerId == nil, ptt != .transmitting, ptt != .pressing, Bool.random() else { return }
        let others = visibleDrivers.filter { !$0.isMe }
        guard let talker = others.randomElement() else { return }
        speakerId = talker.id
        RadioSounds.shared.play(.squelchOpen)
        if ptt == .idle { ptt = .busy }
        Task {
            try? await Task.sleep(for: .seconds(Double.random(in: 3...5)))
            guard speakerId == talker.id else { return }
            RadioSounds.shared.play(.squelchTail)
            speakerId = nil
            // Si pidió turno, se le avisa que ya puede hablar (no se abre el micrófono sin su dedo).
            if ptt == .queued {
                ptt = .idle
                turnGranted = Date()
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } else if ptt == .busy {
                ptt = .idle
            }
        }
    }
}

/// Aleatorio repetible por ciudad (los mismos conductores simulados al volver).
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed == 0 ? 0x9E3779B97F4A7C15 : seed }
    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }
}
