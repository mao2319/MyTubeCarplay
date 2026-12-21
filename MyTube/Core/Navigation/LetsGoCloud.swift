import CoreLocation
import Foundation
import SwiftUI
import UserNotifications

/// Parte social de Let's Go Maps sobre Supabase (proyecto de Capital Games), con el mismo patrón que
/// el chat de domicilios de ventas365:
/// - Sesión anónima (sin cuentas): el conductor solo tiene apodo, avatar y vehículo.
/// - Lecturas y escrituras por REST, protegidas con RLS (cada quien escribe solo lo suyo).
/// - Avisos en vivo por Realtime (broadcast): la base solo avisa "recarga" en el canal de la zona
///   (`letsgo:cell:<lat>:<lng>`) o del conductor (`letsgo:user:<id>`); los datos se leen después.
///   Si el socket falla, la app igual recarga cada 8 s.
/// - Notas de voz en un bucket privado; los mensajes y reportes duran 1 hora en el mapa.
@MainActor
final class LetsGoCloud: ObservableObject {
    static let shared = LetsGoCloud()

    @Published private(set) var userId: UUID?
    @Published private(set) var nearbyDrivers: [NearbyDriver] = []
    /// Mi SOS en vivo está activo.
    @Published private(set) var sosActive = false
    /// Conductores cercanos que pidieron ayuda SOS en vivo.
    var sosDrivers: [NearbyDriver] { nearbyDrivers.filter { $0.sos } }
    @Published private(set) var pins: [MapPin] = []
    @Published private(set) var greetings: [Greeting] = []
    @Published private(set) var isLive = false
    /// Chat de cada solicitud de ayuda.
    @Published private(set) var helpMessages: [UUID: [HelpMessage]] = [:]
    /// Solicitud cuyo chat está abierto.
    var watchedHelp: UUID?
    /// Mi solicitud de ayuda activa.
    var myHelp: MapPin? { pins.first { $0.incident == .help && $0.authorId == userId && $0.expiresAt > Date() } }
    var onHelpMessage: ((HelpMessage) -> Void)?
    /// Correo asociado (nil = cuenta anónima).
    @Published private(set) var email: String?
    @Published private(set) var myStars = 0
    /// Estrellas de otros conductores (para mostrarlas junto a su apodo).
    @Published private(set) var driverStars: [UUID: Int] = [:]
    /// Estrellas que ya di en esta sesión ("conductor:ayuda").
    @Published private(set) var givenStars = Set<String>()
    /// Última conversación anunciada: "Go, responde voy en camino".
    var lastThread: UUID?
    /// Conversaciones en las que respondí (para avisar lo nuevo).
    private var joinedThreads = Set<UUID>()
    @Published var lastError: String?

    /// Se llama cuando aparecen pines nuevos (para leerlos en voz alta).
    var onNewPins: (([MapPin]) -> Void)?
    var onGreeting: ((Greeting) -> Void)?

    private let baseURL: URL?
    private let anonKey: String?
    private var accessToken: String?
    private var refreshToken: String?
    private var tokenExpiry = Date.distantPast
    private var knownPinIds = Set<UUID>()
    private var lastGreetingCheck = Date().addingTimeInterval(-3600)
    private var loop: Task<Void, Never>?
    private let socket = RealtimeSocket()
    private var joinedCells = Set<String>()

    var isConfigured: Bool { baseURL != nil && anonKey != nil }

    private init() {
        let info = Bundle.main.infoDictionary ?? [:]
        baseURL = (info["LetsGoSupabaseURL"] as? String).flatMap { $0.isEmpty ? nil : URL(string: $0) }
        anonKey = (info["LetsGoSupabaseAnonKey"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        socket.onBroadcast = { [weak self] topic, event in
            Task { @MainActor in await self?.handleBroadcast(topic: topic, event: event) }
        }
        socket.onState = { [weak self] live in
            Task { @MainActor in self?.isLive = live }
        }
    }

    // MARK: - Ciclo de vida (mientras el mapa está abierto)

    func start() {
        guard isConfigured, loop == nil else { return }
        restorePins()
        restoreIdentity()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.tick()
                let waitingForGPS = NavigationEngine.shared.location == nil
                // Con el mapa abierto o un SOS, los conductores se ven casi en vivo (cada 3 s).
                let live = NavigationEngine.shared.mapInUse || (self?.sosActive ?? false)
                try? await Task.sleep(for: .seconds(waitingForGPS ? 1 : (live ? 3 : 8)))
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
        socket.disconnect()
        joinedCells = []
    }

    private func tick() async {
        guard let location = NavigationEngine.shared.location else { return }
        do {
            _ = try await token()
            await sendPendingClose()
            if email == nil, myStars == 0 { await refreshAccount(); await refreshMyStars() }
            // Si falla publicar la posición, igual se cargan los reportes. Los miembros de una sala privada
            // la publican para su sala aunque no se dejen ver por todos (sharing = false).
            let rooms = RadioRoomsStore.shared
            if MapStore.shared.shareLocation || rooms.isInPrivateRoom {
                try? await publishPosition(location, publicly: MapStore.shared.shareLocation)
            }
            if !roomsChecked {
                roomsChecked = true
                await rooms.load()
                await reportPlan(PurchaseStore.shared.planLabel)
            }
            if rooms.isInPrivateRoom, Date().timeIntervalSince(lastRoomsRefresh) > 30 {
                lastRoomsRefresh = Date()
                await rooms.refreshAllMembers()
            }
            try await refresh(around: location.coordinate)
            // Lo demás (saludos, chats de ayuda, proveedor, bandeja) a su ritmo: cada ~9 s.
            tickCount += 1
            if tickCount % 3 == 1 || !(NavigationEngine.shared.mapInUse || sosActive) {
                try await checkGreetings()
                await refreshHelpChats()
                if !providerChecked { providerChecked = true; await loadMyProvider() }
                await refreshMyHelpProvider()
                if threads.isEmpty && receivedStars.isEmpty { await refreshInbox() }
            }
            connectRealtime(around: location.coordinate)
            lastError = nil
        } catch {
            lastError = error.localizedDescription
            removeExpiredPins()
        }
    }

    private func handleBroadcast(topic: String, event: String) async {
        guard let location = NavigationEngine.shared.location else { return }
        if event == "dm" {
            await refreshInbox(announce: true)
        } else if event == "star" {
            await refreshMyStars(announce: true)
            await refreshInbox(announce: false)
        } else if event == "greeting" {
            try? await checkGreetings()
        } else if event == "help" {
            await refreshHelpChats()
        } else {
            try? await refresh(around: location.coordinate)
        }
    }

    // MARK: - Sesión anónima

    private var tokenTask: Task<String, Error>?

    /// Una sola renovación a la vez: dos en paralelo con la misma sesión la invalidarían.
    private func token() async throws -> String {
        if let accessToken, tokenExpiry.timeIntervalSinceNow > 60 { return accessToken }
        if let tokenTask { return try await tokenTask.value }
        let task = Task { try await self.renewSession() }
        tokenTask = task
        defer { tokenTask = nil }
        return try await task.value
    }

    private func renewSession() async throws -> String {
        if refreshToken == nil, let saved = KeychainStore.load(account: "letsgo.auth"),
           let stored = try? JSONDecoder().decode(StoredSession.self, from: saved) {
            refreshToken = stored.refreshToken
            userId = stored.userId
        }
        if let refreshToken {
            do {
                return accept(try await authRequest(path: "token?grant_type=refresh_token", body: ["refresh_token": refreshToken]))
            } catch CloudError.sessionExpired {
                // Solo si el servidor rechazó la sesión se crea otra. Con mala señal se conserva la identidad
                // (si no, el conductor perdería su solicitud de ayuda y su chat).
            }
        }
        // Nueva sesión anónima (Supabase › Authentication › Allow anonymous sign-ins).
        return accept(try await authRequest(path: "signup", body: [:]))
    }

    private struct AuthResponse: Decodable {
        struct User: Decodable { let id: UUID }
        let access_token: String
        let refresh_token: String
        let expires_in: Double
        let user: User
    }

    private struct StoredSession: Codable { let refreshToken: String; let userId: UUID }

    private func accept(_ session: AuthResponse) -> String {
        accessToken = session.access_token
        refreshToken = session.refresh_token
        tokenExpiry = Date().addingTimeInterval(session.expires_in)
        userId = session.user.id
        if let data = try? JSONEncoder().encode(StoredSession(refreshToken: session.refresh_token, userId: session.user.id)) {
            KeychainStore.save(data, account: "letsgo.auth")
        }
        socket.updateToken(session.access_token)
        return session.access_token
    }

    private func authRequest(path: String, body: [String: String]) async throws -> AuthResponse {
        guard let baseURL, let anonKey else { throw CloudError.notConfigured }
        var request = URLRequest(url: URL(string: "auth/v1/\(path)", relativeTo: baseURL)!)
        request.httpMethod = "POST"
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            let text = String(data: data, encoding: .utf8) ?? ""
            // Supabase › Authentication › Sign In / Providers › "Allow anonymous sign-ins" está apagado.
            if text.contains("anonymous_provider_disabled") || text.contains("Anonymous sign-ins are disabled") || text.contains("signup_disabled") {
                throw CloudError.disabled
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if path.hasPrefix("token"), [400, 401, 403].contains(status) { throw CloudError.sessionExpired }
            if path.hasPrefix("verify") { throw CloudError.server(String(localized: "El código no es válido o ya venció.")) }
            throw CloudError.server("")
        }
        return try JSONDecoder().decode(AuthResponse.self, from: data)
    }

    // MARK: - REST

    enum CloudError: LocalizedError {
        case notConfigured, disabled, sessionExpired, server(String)
        var errorDescription: String? {
            switch self {
            case .notConfigured: String(localized: "La comunidad de Let's Go Maps aún no está configurada.")
            case .disabled: String(localized: "La comunidad aún no está activada. Inténtalo más tarde.")
            case .sessionExpired: String(localized: "No se pudo conectar con la comunidad.")
            case .server(let message): message.isEmpty ? String(localized: "No se pudo conectar con la comunidad.") : message
            }
        }
    }

    @discardableResult
    private func rest(_ path: String, method: String = "GET", query: [URLQueryItem] = [], body: Data? = nil,
                      prefer: String? = nil, contentType: String = "application/json") async throws -> Data {
        guard let baseURL, let anonKey else { throw CloudError.notConfigured }
        let jwt = try await token()
        var components = URLComponents(url: URL(string: path, relativeTo: baseURL)!, resolvingAgainstBaseURL: true)!
        if !query.isEmpty { components.queryItems = query }
        var request = URLRequest(url: components.url!)
        request.httpMethod = method
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(jwt)", forHTTPHeaderField: "Authorization")
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        if let prefer { request.setValue(prefer, forHTTPHeaderField: "Prefer") }
        request.httpBody = body
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let message = (try? JSONDecoder().decode([String: String].self, from: data))?["message"] ?? String(data: data, encoding: .utf8) ?? ""
            throw CloudError.server(Self.friendly(message))
        }
        return data
    }

    /// Mensajes de la base en español (los lanza el trigger de moderación y el límite de publicaciones).
    private static func friendly(_ message: String) -> String {
        if message.contains("letsgo_rate_limit") { return String(localized: "Publicaste muchos mensajes seguidos. Espera unos minutos.") }
        if message.contains("letsgo_stars_once") || message.contains("duplicate key") { return String(localized: "Ya le diste una estrella por esta ayuda.") }
        if message.contains("letsgo_help_active") { return String(localized: "Ya tienes una solicitud de ayuda activa en el mapa.") }
        if message.contains("letsgo_room_limit") { return String(localized: "Ya tienes 3 salas privadas. Cierra una para crear otra.") }
        if message.contains("letsgo_room_not_found") { return String(localized: "No encontramos una sala vigente con ese código. Revísalo o pide uno nuevo.") }
        if message.contains("letsgo_room_full") { return String(localized: "Esa sala ya tiene 200 miembros.") }
        if message.contains("letsgo_room_owner_leave") { return String(localized: "Eres el administrador: para salir, cierra la sala.") }
        if message.contains("letsgo_room_not_owner") { return String(localized: "Solo el administrador de la sala puede hacer eso.") }
        if message.contains("letsgo_banned") { return String(localized: "Tu cuenta está suspendida en la comunidad de Let's Go.") }
        if message.contains("letsgo_not_provider") { return String(localized: "Activa «En servicio» en tu registro de proveedor para tomar solicitudes.") }
        // Tabla o función que aún no existe en la base (migración sin aplicar).
        if message.contains("Could not find the") || message.contains("does not exist") || message.contains("schema cache") {
            return String(localized: "Esta función aún no está disponible. Inténtalo más tarde.")
        }
        if message.contains("letsgo_banned") { return String(localized: "Tu cuenta no puede publicar en la comunidad.") }
        if message.contains("letsgo_unknown_driver") { return String(localized: "Ese conductor ya no está disponible.") }
        if message.contains("letsgo_own_report") { return String(localized: "No puedes confirmar tu propio reporte.") }
        if message.contains("letsgo_blocked_words") { return String(localized: "El mensaje tiene palabras no permitidas por las normas de la comunidad.") }
        return message
    }

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            let formats: [ISO8601DateFormatter.Options] = [[.withInternetDateTime, .withFractionalSeconds], [.withInternetDateTime]]
            for options in formats {
                let formatter = ISO8601DateFormatter()
                formatter.formatOptions = options
                if let date = formatter.date(from: text) { return date }
            }
            // Microsegundos de Postgres: se ignora la fracción.
            let plain = text.replacingOccurrences(of: "\\.[0-9]+", with: "", options: .regularExpression)
            if let date = ISO8601DateFormatter().date(from: plain) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Fecha no válida"))
        }
        return d
    }()

    // MARK: - Mi vehículo y los demás

    private var lastPublished: (location: CLLocation, at: Date)?

    /// Se escribe la posición solo si el conductor se movió 40 m o pasaron 45 s (una fila por conductor que se
    /// actualiza, no un historial): así la base no se satura aunque haya muchos conductores.
    nonisolated static func shouldPublish(from last: (location: CLLocation, at: Date)?, to location: CLLocation, now: Date = Date()) -> Bool {
        guard let last else { return true }
        // Casi en vivo para los demás: cada 15 m (sin más de una vez cada 2 s) o cada 10 s quieto.
        let elapsed = now.timeIntervalSince(last.at)
        return (location.distance(from: last.location) >= 15 && elapsed >= 2) || elapsed >= 10
    }

    /// `publicly`: visible para todos los conductores cercanos; si no, solo para las salas privadas.
    private func publishPosition(_ location: CLLocation, publicly: Bool = true) async throws {
        guard Self.shouldPublish(from: lastPublished, to: location) else { return }
        lastPublished = (location, Date())
        let profile = MapStore.shared.profile
        let row: [String: Any] = [
            "nickname": profile.nickname, "avatar": profile.avatar, "vehicle": profile.vehicle.rawValue, "color": profile.colorHex,
            "latitude": (location.coordinate.latitude * 10_000).rounded() / 10_000,
            "longitude": (location.coordinate.longitude * 10_000).rounded() / 10_000,
            "heading": NavigationEngine.shared.heading, "speed": max(0, location.speed),
            "sharing": publicly || sosActive, "updated_at": ISO8601DateFormatter().string(from: Date()),
        ]
        try await rest("rest/v1/letsgo_drivers", method: "POST", query: [URLQueryItem(name: "on_conflict", value: "id")],
                       body: try JSONSerialization.data(withJSONObject: row), prefer: "resolution=merge-duplicates,return=minimal")
    }

    /// Deja de mostrarse a los demás.
    func hideMe() async {
        lastPublished = nil
        _ = try? await rest("rest/v1/letsgo_drivers", method: "PATCH", query: [URLQueryItem(name: "id", value: "eq.\(userId?.uuidString ?? "")")],
                            body: try? JSONSerialization.data(withJSONObject: ["sharing": false]), prefer: "return=minimal")
    }

    // MARK: - SOS en vivo

    /// Activa o cancela el SOS propio. Al activarlo, fuerza compartir la ubicación para que
    /// la comunidad vea el vehículo moverse en tiempo real.
    func setSOS(on: Bool, message: String? = nil, plate: String? = nil) async {
        if on, !MapStore.shared.shareLocation { MapStore.shared.shareLocation = true }
        var args: [String: Any] = ["p_on": on]
        if let message, !message.isEmpty { args["p_message"] = message }
        if let plate, !plate.isEmpty { args["p_plate"] = plate }
        let body = try? JSONSerialization.data(withJSONObject: args)
        _ = try? await rest("rest/v1/rpc/letsgo_sos_set", method: "POST", body: body, prefer: "return=minimal")
        let changed = sosActive != on
        sosActive = on
        lastPublished = nil // forzar que la próxima posición se publique ya
        // Las salas de la Radio (la pública de mi ciudad y mis salas privadas) se enteran al instante.
        if changed { Task { await WalkieTalkieStore.shared.broadcastSOS(on: on, message: message) } }
        // Con el SOS activo la ubicación sigue en segundo plano, para que la comunidad lo vea moverse.
        NavigationEngine.shared.refreshBackgroundMode()
    }

    /// "Voy a ayudar": suma un ayudante al SOS de otro conductor. Devuelve el total.
    @discardableResult
    func helpSOS(_ id: UUID) async -> Int {
        let body = try? JSONSerialization.data(withJSONObject: ["p_id": id.uuidString])
        guard let data = try? await rest("rest/v1/rpc/letsgo_sos_help", method: "POST", body: body),
              let count = try? JSONDecoder().decode(Int.self, from: data) else { return 0 }
        return count
    }

    func refresh(around center: CLLocationCoordinate2D) async throws {
        let blocked = MapStore.shared.blockedDrivers
        let body = try JSONSerialization.data(withJSONObject: ["p_lat": center.latitude, "p_lng": center.longitude, "p_radius_m": 15_000])
        let driversData = try await rest("rest/v1/rpc/letsgo_nearby_drivers", method: "POST", body: body)
        let drivers = (try? Self.decoder.decode([NearbyDriver].self, from: driversData)) ?? []
        // Los vehículos de los demás se deslizan hasta su nueva posición (no saltan).
        withAnimation(.linear(duration: 2.5)) {
            nearbyDrivers = drivers.filter { $0.id != userId && !blocked.contains($0.id) }
        }
        await loadStars(for: nearbyDrivers.map(\.id))

        let pinsData = try await rest("rest/v1/letsgo_pins", query: [
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: "or", value: Self.pinFilter(around: center, userId: userId)),
            URLQueryItem(name: "order", value: "created_at.desc"),
            URLQueryItem(name: "limit", value: "300"),
        ])
        let loaded = try Self.decodePins(pinsData).filter { !blocked.contains($0.authorId) }
        let fresh = loaded.filter { !knownPinIds.contains($0.id) && $0.authorId != userId }
        let firstLoad = knownPinIds.isEmpty
        knownPinIds.formUnion(loaded.map(\.id))
        pins = loaded
        // Cierre aún sin enviar: no se vuelve a mostrar.
        if let userId, let date = UserDefaults.standard.object(forKey: Self.closeHelpKey) as? Date {
            pins = Self.withoutMyHelp(pins, userId: userId, before: date)
        }
        savePins()
        if !firstLoad, !fresh.isEmpty {
            onNewPins?(fresh)
            announceServiceRequests(fresh)
        }
    }

    private var providerChecked = false
    private var tickCount = 0
    private var roomsChecked = false
    private var lastRoomsRefresh = Date.distantPast

    /// Proveedor en servicio: aviso de voz y notificación por cada solicitud nueva de su tipo.
    private func announceServiceRequests(_ fresh: [MapPin]) {
        guard let here = NavigationEngine.shared.location else { return }
        let lang = GameLanguage.current
        for pin in fresh where attends(pin) && pin.providerId == nil {
            let km = CLLocation(latitude: pin.latitude, longitude: pin.longitude).distance(from: here) / 1000
            let distance = km < 1 ? lang.t("a menos de un kilómetro", "less than a kilometer away")
                                  : lang.t("a \(Int(km.rounded())) kilómetros", "\(Int(km.rounded())) kilometers away")
            let what = pin.service?.title.lowercased() ?? ""
            NavigationEngine.shared.say(lang.t("Nueva solicitud de \(what) \(distance). Ábrela en el mapa para tomarla.",
                                               "New \(what) request \(distance). Open it on the map to take it."), .alert)
            let content = UNMutableNotificationContent()
            content.title = lang.t("Solicitud de \(what)", "\(pin.service?.title ?? "") request")
            content.body = lang.t("\(pin.authorName) necesita ayuda \(distance).", "\(pin.authorName) needs help \(distance).")
            content.sound = .default
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "service-\(pin.id.uuidString)",
                                                                         content: content, trigger: nil), withCompletionHandler: nil)
        }
    }

    /// Reportes a ~25 km, solicitudes de ayuda a ~110 km y las mías donde sea (aunque ya me haya movido).
    static func pinFilter(around center: CLLocationCoordinate2D, userId: UUID?) -> String {
        func box(_ span: Double) -> String {
            let values = [center.latitude - span, center.latitude + span, center.longitude - span, center.longitude + span].map { String(format: "%.5f", locale: Locale(identifier: "en_US_POSIX"), $0) }
            return "latitude.gte.\(values[0]),latitude.lte.\(values[1]),longitude.gte.\(values[2]),longitude.lte.\(values[3])"
        }
        var parts = ["and(\(box(0.25)))", "and(incident.eq.help,\(box(1)))"]
        if let userId { parts.append("author_id.eq.\(userId.uuidString.lowercased())") }
        return "(" + parts.joined(separator: ",") + ")"
    }

    private struct Lossy<T: Decodable>: Decodable {
        let value: T?
        init(from decoder: Decoder) { value = try? T(from: decoder) }
    }

    /// Un reporte que no se entienda no debe borrar los demás.
    static func decodePins(_ data: Data) throws -> [MapPin] {
        try decoder.decode([Lossy<MapPin>].self, from: data).compactMap(\.value)
    }

    // MARK: - Reportes guardados (se ven al abrir el mapa, aun antes de tener señal)

    private static var pinsURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("letsgo-map/pins.json")
    }

    private func savePins() {
        if let data = try? JSONEncoder().encode(pins) { try? data.write(to: Self.pinsURL, options: .atomic) }
    }

    private func restorePins() {
        guard pins.isEmpty, let data = try? Data(contentsOf: Self.pinsURL),
              let saved = try? JSONDecoder().decode([MapPin].self, from: data) else { return }
        pins = saved.filter { $0.expiresAt > Date() }
    }

    /// La identidad se conoce aunque no haya señal: así se reconoce mi solicitud de ayuda.
    private func restoreIdentity() {
        guard userId == nil, let saved = KeychainStore.load(account: "letsgo.auth"),
              let stored = try? JSONDecoder().decode(StoredSession.self, from: saved) else { return }
        refreshToken = stored.refreshToken
        userId = stored.userId
    }

    private func removeExpiredPins() {
        if pins.contains(where: { $0.expiresAt <= Date() }) { pins.removeAll { $0.expiresAt <= Date() } }
    }

    // MARK: - Publicar (reportes, mensajes, notas de voz)

    func publishIncident(_ kind: IncidentKind, subtype: String?, at coordinate: CLLocationCoordinate2D) async throws {
        var fields: [String: Any] = ["kind": "incident", "incident": kind.rawValue,
                                     "latitude": coordinate.latitude, "longitude": coordinate.longitude]
        if let subtype { fields["subtype"] = subtype }
        guard kind == .suspicious else { return try await publish(fields) }
        do {
            try await publish(fields.merging(["radius_m": MapPin.zoneRadius(for: subtype)]) { $1 })
        } catch {
            // Base de datos sin la columna del radio (migración 0029 pendiente): se publica igual, con el radio por defecto.
            try await publish(fields)
        }
    }

    /// Zonas poco seguras vigentes (las que las rutas deben evitar).
    var unsafeZones: [MapPin] { pins.filter { $0.isUnsafeZone && $0.expiresAt > Date() } }

    func publishChat(_ text: String, at coordinate: CLLocationCoordinate2D) async throws {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        try await publish(["kind": "chat", "body": String(clean.prefix(280)), "latitude": coordinate.latitude, "longitude": coordinate.longitude])
    }

    func publishAudio(_ file: URL, at coordinate: CLLocationCoordinate2D) async throws {
        let path = try await uploadAudio(file)
        try await publish(["kind": "audio", "audio_path": path, "latitude": coordinate.latitude, "longitude": coordinate.longitude])
    }

    private func uploadAudio(_ file: URL) async throws -> String {
        _ = try await token()
        guard let userId else { throw CloudError.notConfigured }
        let path = "\(userId.uuidString.lowercased())/\(UUID().uuidString.lowercased()).m4a"
        let data = try Data(contentsOf: file)
        try await rest("storage/v1/object/letsgo-audio/\(path)", method: "POST", body: data, contentType: "audio/mp4")
        return path
    }

    // MARK: - Solicitudes de ayuda

    func publishHelp(subtype: String, urgent: Bool, note: String, service: HelpService? = nil,
                     at coordinate: CLLocationCoordinate2D) async throws {
        var fields: [String: Any] = ["kind": "incident", "incident": IncidentKind.help.rawValue, "subtype": subtype, "urgent": urgent,
                                     "latitude": coordinate.latitude, "longitude": coordinate.longitude]
        let clean = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !clean.isEmpty { fields["body"] = String(clean.prefix(140)) }
        guard let service else { return try await publish(fields) }
        do {
            try await publish(fields.merging(["service": service.rawValue]) { $1 })
        } catch {
            // Base de datos sin la columna del servicio (migración 0030 pendiente): la ayuda se publica igual.
            try await publish(fields)
        }
    }

    // MARK: - Proveedores de servicio (grúa, ambulancia, policía, talleres)

    struct ServiceProvider: Codable, Equatable {
        var service: HelpService
        var name: String
        var plate: String?
        var phone: String
        var onDuty: Bool
        var revoked: Bool

        enum CodingKeys: String, CodingKey {
            case service, name, plate, phone
            case onDuty = "on_duty", revoked
        }
    }

    /// Proveedor que tomó mi solicitud de ayuda (con su ubicación en vivo).
    struct AssignedProvider: Codable, Equatable {
        let providerId: UUID
        let service: String
        let name: String
        let plate: String?
        let phone: String
        let latitude: Double?
        let longitude: Double?

        var coordinate: CLLocationCoordinate2D? {
            guard let latitude, let longitude else { return nil }
            return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        }

        enum CodingKeys: String, CodingKey {
            case providerId = "provider_id", service, name, plate, phone, latitude, longitude
        }
    }

    /// Mi registro como proveedor (nil = no soy proveedor).
    @Published private(set) var myProvider: ServiceProvider?
    /// Quién va en camino a atender mi solicitud de ayuda.
    @Published private(set) var myHelpProvider: AssignedProvider?

    /// Permiso para avisar con notificaciones (proveedor en servicio, o quien espera a su proveedor).
    func requestServiceNotifications() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// Estoy en servicio y atiendo este tipo de solicitud.
    func attends(_ pin: MapPin) -> Bool {
        guard let mine = myProvider, mine.onDuty, !mine.revoked, pin.incident == .help, pin.authorId != userId else { return false }
        return pin.service == mine.service
    }

    func loadMyProvider() async {
        guard let userId else { return }
        guard let data = try? await rest("rest/v1/letsgo_providers", query: [
            URLQueryItem(name: "select", value: "service,name,plate,phone,on_duty,revoked"),
            URLQueryItem(name: "id", value: "eq.\(userId.uuidString.lowercased())"),
        ]) else { return }
        myProvider = (try? JSONDecoder().decode([ServiceProvider].self, from: data))?.first
    }

    /// Registra o actualiza mi registro de proveedor.
    func saveProvider(_ provider: ServiceProvider) async throws {
        _ = try await token()
        guard let userId else { throw CloudError.notConfigured }
        let fields: [String: Any] = ["id": userId.uuidString.lowercased(), "service": provider.service.rawValue, "name": provider.name,
                                     "plate": provider.plate.map { $0 as Any } ?? NSNull(), "phone": provider.phone, "on_duty": provider.onDuty]
        try await rest("rest/v1/letsgo_providers", method: "POST", body: try JSONSerialization.data(withJSONObject: fields),
                       prefer: "resolution=merge-duplicates,return=minimal")
        await loadMyProvider()
    }

    func setOnDuty(_ on: Bool) async throws {
        guard var provider = myProvider else { return }
        provider.onDuty = on
        try await saveProvider(provider)
    }

    func deleteProvider() async throws {
        guard let userId else { return }
        try await rest("rest/v1/letsgo_providers", method: "DELETE",
                       query: [URLQueryItem(name: "id", value: "eq.\(userId.uuidString.lowercased())")])
        myProvider = nil
    }

    /// Tomo una solicitud de ayuda. Devuelve false si otro proveedor ya la tomó.
    func takeService(_ pin: MapPin) async throws -> Bool {
        let body = try JSONSerialization.data(withJSONObject: ["p_pin": pin.id.uuidString])
        let data = try await rest("rest/v1/rpc/letsgo_take_service", method: "POST", body: body)
        let taken = (try? JSONDecoder().decode(Bool.self, from: data)) ?? false
        if taken {
            if !MapStore.shared.shareLocation { MapStore.shared.shareLocation = true }
            updatePin(pin.id) { $0.providerId = self.userId }
        }
        return taken
    }

    /// El proveedor suelta el servicio, o quien pidió ayuda lo rechaza.
    func releaseService(_ pin: MapPin) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["p_pin": pin.id.uuidString])
        try await rest("rest/v1/rpc/letsgo_release_service", method: "POST", body: body, prefer: "return=minimal")
        updatePin(pin.id) { $0.providerId = nil }
        if pin.authorId == userId { myHelpProvider = nil }
    }

    /// Para mi solicitud de ayuda: quién la tomó y dónde va.
    func refreshMyHelpProvider() async {
        guard let help = myHelp, help.providerId != nil else { myHelpProvider = nil; return }
        let body = try? JSONSerialization.data(withJSONObject: ["p_pin": help.id.uuidString])
        guard let data = try? await rest("rest/v1/rpc/letsgo_service_provider", method: "POST", body: body) else { return }
        let assigned = (try? JSONDecoder().decode([AssignedProvider].self, from: data))?.first
        // Recién asignado: aviso de voz y notificación a quien pidió ayuda.
        if let assigned, myHelpProvider?.providerId != assigned.providerId {
            let lang = GameLanguage.current
            let what = HelpService(rawValue: assigned.service)?.title ?? lang.t("Ayuda", "Help")
            let plate = assigned.plate.map { lang.t(", placa \($0)", ", plate \($0)") } ?? ""
            NavigationEngine.shared.say(lang.t("\(what) en camino: \(assigned.name)\(plate).",
                                               "\(what) on the way: \(assigned.name)\(plate)."), .alert)
            let content = UNMutableNotificationContent()
            content.title = lang.t("\(what) en camino", "\(what) on the way")
            content.body = assigned.name + plate
            content.sound = .default
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "provider-\(help.id.uuidString)",
                                                                         content: content, trigger: nil), withCompletionHandler: nil)
        }
        myHelpProvider = assigned
    }

    private func updatePin(_ id: UUID, _ change: (inout MapPin) -> Void) {
        guard let index = pins.firstIndex(where: { $0.id == id }) else { return }
        change(&pins[index])
    }

    /// Hora del viaje nuevo: las solicitudes de ayuda anteriores se cierran (se reintenta si no hay señal).
    private static let closeHelpKey = "letsgo.closeHelpBefore"

    /// Al iniciar un viaje otra vez, mi solicitud de ayuda ya no hace falta. Devuelve true si había una.
    @discardableResult
    func closeMyHelp(before date: Date = Date()) -> Bool {
        restorePins()
        restoreIdentity()
        guard isConfigured, let userId else { return false }
        let had = myHelp != nil
        UserDefaults.standard.set(date, forKey: Self.closeHelpKey)
        pins = Self.withoutMyHelp(pins, userId: userId, before: date)
        savePins()
        Task { await self.sendPendingClose() }
        return had
    }

    static func withoutMyHelp(_ pins: [MapPin], userId: UUID, before date: Date) -> [MapPin] {
        pins.filter { !($0.incident == .help && $0.authorId == userId && $0.createdAt <= date) }
    }

    private func sendPendingClose() async {
        guard let date = UserDefaults.standard.object(forKey: Self.closeHelpKey) as? Date,
              (try? await token()) != nil, let userId else { return }
        let deleted = try? await rest("rest/v1/letsgo_pins", method: "DELETE", query: [
            URLQueryItem(name: "author_id", value: "eq.\(userId.uuidString.lowercased())"),
            URLQueryItem(name: "incident", value: "eq.help"),
            URLQueryItem(name: "created_at", value: "lte.\(date.ISO8601Format())"),
        ], prefer: "return=minimal")
        if deleted != nil { UserDefaults.standard.removeObject(forKey: Self.closeHelpKey) }
    }

    private func refreshHelpChats() async {
        let now = Date()
        let mine = pins.filter { $0.authorId == userId && $0.allowsReplies && $0.expiresAt > now }.prefix(6).map(\.id)
        let alive = Set(pins.filter { $0.expiresAt > now }.map(\.id))
        joinedThreads.formIntersection(alive)
        for id in Set(mine + Array(joinedThreads.prefix(6)) + [watchedHelp].compactMap { $0 }) { await loadHelpMessages(id) }
    }

    func loadHelpMessages(_ pin: UUID) async {
        guard let data = try? await rest("rest/v1/letsgo_help_messages", query: [
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: "pin_id", value: "eq.\(pin.uuidString)"),
            URLQueryItem(name: "order", value: "created_at.desc"),
            URLQueryItem(name: "limit", value: "200"),
        ]), let loaded = try? Self.decoder.decode([HelpMessage].self, from: data) else { return }
        let known = helpMessages[pin]
        helpMessages[pin] = loaded.reversed()
        await loadStars(for: loaded.map(\.authorId))
        // En la primera carga solo se avisan los mensajes recientes (pudo estar cerrado el mapa).
        let blocked = MapStore.shared.blockedDrivers
        let fresh = loaded.filter { message in
            message.authorId != userId && !blocked.contains(message.authorId)
                && (known.map { list in !list.contains { $0.id == message.id } } ?? (message.createdAt.timeIntervalSinceNow > -120))
        }
        if let newest = fresh.first { onHelpMessage?(newest) }
    }

    func sendHelpMessage(_ text: String, to pin: UUID) async throws {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        try await syncProfile()
        let body = try JSONSerialization.data(withJSONObject: ["pin_id": pin.uuidString, "body": String(clean.prefix(280))])
        try await rest("rest/v1/letsgo_help_messages", method: "POST", body: body, prefer: "return=minimal")
        joinedThreads.insert(pin)
        await loadHelpMessages(pin)
    }

    /// Responder con voz.
    func sendAudioReply(_ file: URL, to pin: UUID) async throws {
        try await syncProfile()
        let path = try await uploadAudio(file)
        let body = try JSONSerialization.data(withJSONObject: ["pin_id": pin.uuidString, "audio_path": path])
        try await rest("rest/v1/letsgo_help_messages", method: "POST", body: body, prefer: "return=minimal")
        joinedThreads.insert(pin)
        await loadHelpMessages(pin)
    }

    // MARK: - Estrellas de reconocimiento

    /// Estrella para quien ayudó (una por conductor y por ayuda).
    func giveStar(to driver: UUID, for pin: UUID?) async throws {
        try await syncProfile()
        var row: [String: Any] = ["to_id": driver.uuidString]
        if let pin { row["pin_id"] = pin.uuidString }
        try await rest("rest/v1/letsgo_stars", method: "POST", body: try JSONSerialization.data(withJSONObject: row), prefer: "return=minimal")
        givenStars.insert(Self.starKey(driver, pin))
        driverStars[driver, default: 0] += 1
    }

    // MARK: - Chat privado y bandeja

    struct DirectMessage: Decodable, Identifiable, Sendable, Equatable {
        let id: UUID
        let from_id: UUID
        let to_id: UUID
        /// Vacío cuando el mensaje es solo una nota de voz (migración 0032).
        let body: String
        let audio_path: String?
        let read_at: Date?
        let created_at: Date

        var isAudio: Bool { audio_path != nil }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(UUID.self, forKey: .id)
            from_id = try c.decode(UUID.self, forKey: .from_id)
            to_id = try c.decode(UUID.self, forKey: .to_id)
            body = try c.decodeIfPresent(String.self, forKey: .body) ?? ""
            audio_path = try c.decodeIfPresent(String.self, forKey: .audio_path)
            read_at = try c.decodeIfPresent(Date.self, forKey: .read_at)
            created_at = try c.decode(Date.self, forKey: .created_at)
        }

        private enum CodingKeys: String, CodingKey { case id, from_id, to_id, body, audio_path, read_at, created_at }
    }

    struct Thread: Decodable, Identifiable, Sendable, Equatable {
        let other_id: UUID
        let other_name: String
        let other_avatar: String
        let last_body: String
        let last_at: Date
        let last_from_me: Bool
        let unread: Int
        var id: UUID { other_id }
    }

    struct ReceivedStar: Decodable, Identifiable, Sendable, Equatable {
        let id: UUID
        let from_id: UUID
        let from_name: String
        let from_avatar: String
        let created_at: Date
    }

    struct DriverCard: Decodable, Sendable {
        let id: UUID
        let nickname: String
        let avatar: String
        let stars: Int
    }

    /// Conversaciones y estrellas recibidas; cambian con los avisos en vivo ('dm', 'star').
    @Published private(set) var threads: [Thread] = []
    @Published private(set) var receivedStars: [ReceivedStar] = []
    /// Cambia cada vez que llega algo nuevo (los chats abiertos recargan).
    @Published private(set) var inboxVersion = 0

    /// Lo que hay sin ver: mensajes sin leer y estrellas nuevas desde la última visita a la bandeja.
    var unseenCount: Int {
        let seen = UserDefaults.standard.object(forKey: "letsgo.starsSeenAt") as? Date ?? .distantPast
        return threads.reduce(0) { $0 + $1.unread } + receivedStars.filter { $0.created_at > seen }.count
    }

    func markStarsSeen() {
        UserDefaults.standard.set(Date(), forKey: "letsgo.starsSeenAt")
        objectWillChange.send()
    }

    func refreshInbox(announce: Bool = false) async {
        guard isConfigured else { return }
        let before = threads.reduce(0) { $0 + $1.unread }
        if let data = try? await rest("rest/v1/rpc/letsgo_my_threads", method: "POST", body: Data("{}".utf8)),
           let rows = try? Self.decoder.decode([Thread].self, from: data) {
            let blocked = MapStore.shared.blockedDrivers
            threads = rows.filter { !blocked.contains($0.other_id) }
        }
        if let data = try? await rest("rest/v1/rpc/letsgo_my_received_stars", method: "POST", body: Data("{}".utf8)),
           let rows = try? Self.decoder.decode([ReceivedStar].self, from: data) {
            receivedStars = rows
        }
        inboxVersion += 1
        let after = threads.reduce(0) { $0 + $1.unread }
        if announce, after > before, let latest = threads.first(where: { $0.unread > 0 }) {
            if latest.last_body.isEmpty {
                NavigationEngine.shared.say(String(localized: "\(latest.other_name) te envió una nota de voz."), .social)
            } else {
                NavigationEngine.shared.say(String(localized: "Mensaje de \(latest.other_name): \(latest.last_body)"), .social)
            }
        }
    }

    func messages(with other: UUID) async throws -> [DirectMessage] {
        guard let me = userId?.uuidString.lowercased() else { return [] }
        let them = other.uuidString.lowercased()
        func load(_ columns: String) async throws -> [DirectMessage] {
            let data = try await rest("rest/v1/letsgo_direct_messages", query: [
                URLQueryItem(name: "select", value: columns),
                URLQueryItem(name: "or", value: "(and(from_id.eq.\(me),to_id.eq.\(them)),and(from_id.eq.\(them),to_id.eq.\(me)))"),
                URLQueryItem(name: "order", value: "created_at.asc"),
                URLQueryItem(name: "limit", value: "300"),
            ])
            return try Self.decoder.decode([DirectMessage].self, from: data)
        }
        // Sin la migración 0032 no existe audio_path: se lee el chat de texto como antes.
        if let list = try? await load("id,from_id,to_id,body,audio_path,read_at,created_at") { return list }
        return try await load("id,from_id,to_id,body,read_at,created_at")
    }

    /// Nota de voz privada (máx. 20 s). Requiere la migración 0032.
    func sendAudioMessage(to other: UUID, file: URL) async throws {
        try await syncProfile()
        let path = try await uploadAudio(file)
        do {
            try await rest("rest/v1/letsgo_direct_messages", method: "POST",
                           body: try JSONSerialization.data(withJSONObject: ["to_id": other.uuidString, "audio_path": path]),
                           prefer: "return=minimal")
        } catch {
            // Sin la fila el audio queda huérfano: se borra.
            _ = try? await rest("storage/v1/object/letsgo-audio", method: "DELETE",
                                body: try? JSONSerialization.data(withJSONObject: ["prefixes": [path]]))
            throw error
        }
    }

    func downloadAudio(_ message: DirectMessage) async throws -> URL {
        guard let path = message.audio_path else { throw CloudError.server("") }
        return try await downloadAudio(path: path, id: message.id)
    }

    func sendMessage(to other: UUID, body: String) async throws {
        try await syncProfile()
        try await rest("rest/v1/letsgo_direct_messages", method: "POST",
                       body: try JSONSerialization.data(withJSONObject: ["to_id": other.uuidString, "body": String(body.prefix(500))]),
                       prefer: "return=minimal")
    }

    /// Marca como leídos los mensajes que ese conductor me envió.
    func markRead(from other: UUID) async {
        guard let me = userId?.uuidString.lowercased() else { return }
        let now = ISO8601DateFormatter().string(from: Date())
        _ = try? await rest("rest/v1/letsgo_direct_messages", method: "PATCH", query: [
            URLQueryItem(name: "from_id", value: "eq.\(other.uuidString.lowercased())"),
            URLQueryItem(name: "to_id", value: "eq.\(me)"),
            URLQueryItem(name: "read_at", value: "is.null"),
        ], body: try? JSONSerialization.data(withJSONObject: ["read_at": now]), prefer: "return=minimal")
        await refreshInbox()
    }

    func flagMessage(_ id: UUID) async throws {
        try await rest("rest/v1/letsgo_direct_message_flags", method: "POST",
                       body: try JSONSerialization.data(withJSONObject: ["message_id": id.uuidString]), prefer: "return=minimal")
    }

    func driverCard(_ id: UUID) async -> DriverCard? {
        guard let body = try? JSONSerialization.data(withJSONObject: ["p_id": id.uuidString]),
              let data = try? await rest("rest/v1/rpc/letsgo_driver_card", method: "POST", body: body) else { return nil }
        return (try? JSONDecoder().decode([DriverCard].self, from: data))?.first
    }

    // MARK: - Chat de las salas de la Radio (migración 0033)

    struct ChannelMessage: Decodable, Identifiable, Equatable, Sendable {
        let id: UUID
        let author_id: UUID
        let author_name: String
        let author_avatar: String
        let body: String
        let created_at: Date
    }

    /// Mensajes de las últimas 24 h del canal ('city-bogota' o 'room-<uuid>').
    func channelMessages(_ channel: String) async throws -> [ChannelMessage] {
        let data = try await rest("rest/v1/letsgo_channel_messages", query: [
            URLQueryItem(name: "select", value: "id,author_id,author_name,author_avatar,body,created_at"),
            URLQueryItem(name: "channel", value: "eq.\(channel)"),
            URLQueryItem(name: "order", value: "created_at.desc"),
            URLQueryItem(name: "limit", value: "100"),
        ])
        return try Self.decoder.decode([ChannelMessage].self, from: data).reversed()
    }

    func sendChannelMessage(_ channel: String, body: String) async throws -> ChannelMessage {
        try await syncProfile()
        let data = try await rest("rest/v1/letsgo_channel_messages", method: "POST",
                                  body: try JSONSerialization.data(withJSONObject: ["channel": channel, "body": String(body.prefix(280))]),
                                  prefer: "return=representation")
        guard let message = try Self.decoder.decode([ChannelMessage].self, from: data).first else { throw CloudError.server("") }
        return message
    }

    func flagChannelMessage(_ id: UUID) async throws {
        try await rest("rest/v1/letsgo_channel_message_flags", method: "POST",
                       body: try JSONSerialization.data(withJSONObject: ["message_id": id.uuidString]), prefer: "return=minimal")
    }

    // MARK: - Radioteléfono

    /// Permiso para entrar a la sala de voz de una ciudad (función radio-token de Supabase, firma un token de LiveKit).
    /// Llama a una función del servidor (RPC) con la sesión del conductor.
    @discardableResult
    func rpc(_ name: String, _ args: [String: Any] = [:]) async throws -> Data {
        try await rest("rest/v1/rpc/\(name)", method: "POST", body: try JSONSerialization.data(withJSONObject: args))
    }

    /// Lector de respuestas del servidor (fechas ISO con o sin fracciones).
    static var jsonDecoder: JSONDecoder { decoder }

    /// Informa la licencia del conductor (gratis, prueba, premium…) para el portal. Si falla, no importa.
    func reportPlan(_ plan: String) async {
        guard let userId else { return }
        _ = try? await rest("rest/v1/letsgo_drivers", method: "PATCH",
                            query: [URLQueryItem(name: "id", value: "eq.\(userId.uuidString.lowercased())")],
                            body: try? JSONSerialization.data(withJSONObject: ["plan": plan]), prefer: "return=minimal")
    }

    /// Permiso para entrar a la sala de una ciudad o a una sala privada (de la que se es miembro).
    func radioToken(city: String? = nil, room: UUID? = nil) async throws -> (url: String, token: String) {
        guard let baseURL, let anonKey else { throw CloudError.notConfigured }
        try? await syncProfile()
        var request = URLRequest(url: URL(string: "functions/v1/radio-token", relativeTo: baseURL)!)
        request.httpMethod = "POST"
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(try await token())", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let target: [String: String] = room.map { ["room": $0.uuidString.lowercased()] } ?? ["city": city ?? ""]
        request.httpBody = try JSONSerialization.data(withJSONObject: target)
        request.timeoutInterval = 15
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (200..<300).contains((response as? HTTPURLResponse)?.statusCode ?? 0) else {
            throw CloudError.server(String(data: data, encoding: .utf8) ?? "radio_token")
        }
        struct Reply: Decodable { let url: String; let token: String }
        let reply = try JSONDecoder().decode(Reply.self, from: data)
        return (reply.url, reply.token)
    }

    /// Reporte de voz guardado (Fase 5). El audio no se guarda.
    struct RadioReportRow: Decodable, Sendable {
        let id: UUID
        let author_id: UUID
        let author_name: String
        let author_avatar: String
        let category: String
        let latitude: Double?
        let longitude: Double?
        let duration: Double
        let transcript: String?
        let confirmations: Int
        let created_at: Date
    }

    /// Reportes de voz vigentes de una ciudad (los ocultos por denuncias no llegan).
    func radioReports(city: String) async throws -> [RadioReportRow] {
        let now = ISO8601DateFormatter().string(from: Date())
        let data = try await rest("rest/v1/letsgo_radio_reports", query: [
            URLQueryItem(name: "select", value: "id,author_id,author_name,author_avatar,category,latitude,longitude,duration,transcript,confirmations,created_at"),
            URLQueryItem(name: "city", value: "eq.\(city)"),
            URLQueryItem(name: "expires_at", value: "gt.\(now)"),
            URLQueryItem(name: "order", value: "created_at.desc"),
            URLQueryItem(name: "limit", value: "60"),
        ])
        return try Self.decoder.decode([RadioReportRow].self, from: data)
    }

    /// Guarda (o actualiza la categoría de) un reporte de voz. El id es el de la transmisión: no se duplica.
    func saveRadioReport(id: UUID, city: String, category: String, coordinate: CLLocationCoordinate2D?, duration: Double,
                         transcript: String? = nil) async throws {
        var row: [String: Any] = ["id": id.uuidString, "city": city, "category": category, "duration": min(300, max(0, duration))]
        if let transcript, !transcript.isEmpty { row["transcript"] = String(transcript.prefix(500)) }
        if let coordinate {
            row["latitude"] = coordinate.latitude
            row["longitude"] = coordinate.longitude
        }
        try await rest("rest/v1/letsgo_radio_reports", method: "POST", query: [URLQueryItem(name: "on_conflict", value: "id")],
                       body: try JSONSerialization.data(withJSONObject: row), prefer: "resolution=merge-duplicates,return=minimal")
    }

    func confirmRadioReport(_ id: UUID) async throws {
        try await rest("rest/v1/letsgo_radio_report_votes", method: "POST",
                       body: try JSONSerialization.data(withJSONObject: ["report_id": id.uuidString]), prefer: "return=minimal")
    }

    func flagRadioReport(_ id: UUID) async throws {
        try await rest("rest/v1/letsgo_radio_report_flags", method: "POST",
                       body: try JSONSerialization.data(withJSONObject: ["report_id": id.uuidString]), prefer: "return=minimal")
    }

    /// Cuáles de estos reportes ya confirmé.
    func myRadioVotes(_ ids: [UUID]) async -> Set<UUID> {
        guard !ids.isEmpty else { return [] }
        struct Row: Decodable { let report_id: UUID }
        let list = ids.map { $0.uuidString.lowercased() }.joined(separator: ",")
        guard let data = try? await rest("rest/v1/letsgo_radio_report_votes", query: [
            URLQueryItem(name: "select", value: "report_id"), URLQueryItem(name: "report_id", value: "in.(\(list))"),
        ]), let rows = try? JSONDecoder().decode([Row].self, from: data) else { return [] }
        return Set(rows.map(\.report_id))
    }

    // MARK: - Viaje en vivo

    /// Enlace público del viaje compartido (página del portal).
    nonisolated static func liveShareURL(_ id: UUID) -> URL {
        URL(string: "https://capitalgamescolombia.com/viaje/\(id.uuidString.lowercased())")!
    }

    /// Crea el enlace del viaje en vivo. Solo se publica el apodo y el avatar, nunca la placa ni el correo.
    func createLiveShare(_ fields: [String: Any]) async throws -> UUID {
        struct Row: Decodable { let id: UUID }
        let data = try await rest("rest/v1/letsgo_shares", method: "POST", query: [URLQueryItem(name: "select", value: "id")],
                                  body: try JSONSerialization.data(withJSONObject: fields), prefer: "return=representation")
        guard let id = try JSONDecoder().decode([Row].self, from: data).first?.id else { throw CloudError.server(String(localized: "No se pudo crear el enlace.")) }
        return id
    }

    func updateLiveShare(_ id: UUID, _ fields: [String: Any]) async throws {
        try await rest("rest/v1/letsgo_shares", method: "PATCH", query: [URLQueryItem(name: "id", value: "eq.\(id.uuidString.lowercased())")],
                       body: try JSONSerialization.data(withJSONObject: fields), prefer: "return=minimal")
    }

    static func starKey(_ driver: UUID, _ pin: UUID?) -> String { "\(driver.uuidString):\(pin?.uuidString ?? "")" }

    func loadStars(for ids: [UUID]) async {
        let missing = Array(Set(ids).subtracting(driverStars.keys).prefix(100))
        guard !missing.isEmpty else { return }
        struct Row: Decodable { let id: UUID; let stars: Int }
        let body = try? JSONSerialization.data(withJSONObject: ["p_ids": missing.map(\.uuidString)])
        guard let data = try? await rest("rest/v1/rpc/letsgo_driver_stars", method: "POST", body: body),
              let rows = try? JSONDecoder().decode([Row].self, from: data) else { return }
        for row in rows { driverStars[row.id] = row.stars }
    }

    func refreshMyStars(announce: Bool = false) async {
        guard let userId else { return }
        struct Row: Decodable { let stars: Int? }
        guard let data = try? await rest("rest/v1/letsgo_drivers", query: [
            URLQueryItem(name: "select", value: "stars"), URLQueryItem(name: "id", value: "eq.\(userId.uuidString.lowercased())"),
        ]), let stars = (try? JSONDecoder().decode([Row].self, from: data))?.first?.stars else { return }
        if announce, stars > myStars {
            let lang = GameLanguage.current
            NavigationEngine.shared.say(lang.t("¡Recibiste una estrella de reconocimiento! Ya tienes \(stars).", "You got a recognition star! You now have \(stars)."), .social)
        }
        myStars = stars
    }

    // MARK: - Cuenta con correo (código de seguridad)

    enum EmailFlow { case link, signIn }

    /// Correo de la sesión actual.
    func refreshAccount() async {
        struct User: Decodable { let email: String?; let is_anonymous: Bool? }
        guard let data = try? await authCall("GET", "user"), let user = try? JSONDecoder().decode(User.self, from: data) else { return }
        email = (user.email?.isEmpty == false && user.is_anonymous != true) ? user.email : nil
    }

    /// Envía el código. Si el correo ya tiene cuenta, se inicia sesión en ella (otro iPhone).
    func requestEmailCode(_ address: String) async throws -> EmailFlow {
        let email = address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard email.range(of: #"^[^@\s]+@[^@\s]+\.[^@\s]+$"#, options: .regularExpression) != nil else {
            throw CloudError.server(String(localized: "Escribe un correo válido."))
        }
        do {
            _ = try await authCall("PUT", "user", body: ["email": email])
            return .link
        } catch CloudError.server(let message) where message.contains("email_exists") || message.contains("already been registered") {
            _ = try await authCall("POST", "otp", body: ["email": email, "create_user": false], bearer: false)
            return .signIn
        }
    }

    func verifyEmailCode(_ address: String, code: String, flow: EmailFlow) async throws {
        let email = address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let token = code.filter(\.isNumber)
        let data = try await authCall("POST", "verify", body: ["type": flow == .link ? "email_change" : "email", "email": email, "token": token],
                                      bearer: flow == .link)
        if let session = try? JSONDecoder().decode(AuthResponse.self, from: data) { _ = accept(session) }
        if flow == .signIn {
            // Otra identidad: se recarga todo y se trae el perfil guardado.
            pins = []
            knownPinIds = []
            helpMessages = [:]
            driverStars = [:]
            await restoreProfile()
        } else {
            try? await syncProfile()
        }
        await refreshAccount()
        await refreshMyStars()
    }

    /// Cerrar sesión: el iPhone vuelve a una cuenta anónima nueva.
    func signOutAccount() {
        KeychainStore.delete(account: "letsgo.auth")
        accessToken = nil
        refreshToken = nil
        userId = nil
        email = nil
        myStars = 0
        pins = []
        knownPinIds = []
        helpMessages = [:]
    }

    private func restoreProfile() async {
        guard let userId else { return }
        struct Row: Decodable { let nickname: String; let avatar: String; let vehicle: String; let color: String; let stars: Int? }
        guard let data = try? await rest("rest/v1/letsgo_drivers", query: [
            URLQueryItem(name: "select", value: "nickname,avatar,vehicle,color,stars"), URLQueryItem(name: "id", value: "eq.\(userId.uuidString.lowercased())"),
        ]), let row = (try? JSONDecoder().decode([Row].self, from: data))?.first else { return }
        var profile = MapStore.shared.profile
        profile.nickname = row.nickname
        profile.avatar = row.avatar
        profile.vehicle = VehicleKind(rawValue: row.vehicle) ?? profile.vehicle
        profile.colorHex = row.color
        MapStore.shared.profile = profile
        myStars = row.stars ?? 0
    }

    /// Llamada a Supabase Auth con la sesión actual.
    private func authCall(_ method: String, _ path: String, body: [String: Any]? = nil, bearer: Bool = true) async throws -> Data {
        guard let baseURL, let anonKey else { throw CloudError.notConfigured }
        var request = URLRequest(url: URL(string: "auth/v1/\(path)", relativeTo: baseURL)!)
        request.httpMethod = method
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if bearer { request.setValue("Bearer \(try await token())", forHTTPHeaderField: "Authorization") }
        if let body { request.httpBody = try JSONSerialization.data(withJSONObject: body) }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (200..<300).contains((response as? HTTPURLResponse)?.statusCode ?? 0) else {
            let text = String(data: data, encoding: .utf8) ?? ""
            if path == "verify" { throw CloudError.server(String(localized: "El código no es válido o ya venció.")) }
            if text.contains("over_email_send_rate_limit") || text.contains("rate limit") {
                throw CloudError.server(String(localized: "Se enviaron muchos códigos. Espera unos minutos."))
            }
            throw CloudError.server(text.contains("email_exists") || text.contains("already been registered") ? "email_exists" : String(localized: "No se pudo enviar el código. Inténtalo de nuevo."))
        }
        return data
    }

    /// Mis reportes, también los vencidos.
    func myPins() async throws -> [MapPin] {
        try Self.decodePins(try await rest("rest/v1/rpc/letsgo_my_pins", method: "POST", body: Data("{}".utf8)))
    }

    func reportHelpMessage(_ message: HelpMessage) async {
        let body = try? JSONSerialization.data(withJSONObject: ["p_message": message.id.uuidString])
        _ = try? await rest("rest/v1/rpc/letsgo_report_help_message", method: "POST", body: body)
        helpMessages[message.pinId]?.removeAll { $0.id == message.id }
    }

    /// Guarda apodo, avatar y vehículo (sin posición si no se comparte) para firmar las publicaciones.
    private func syncProfile() async throws {
        let profile = MapStore.shared.profile
        var row: [String: Any] = ["nickname": profile.nickname, "avatar": profile.avatar,
                                  "vehicle": profile.vehicle.rawValue, "color": profile.colorHex,
                                  "updated_at": ISO8601DateFormatter().string(from: Date())]
        if !MapStore.shared.shareLocation { row["sharing"] = false }
        try await rest("rest/v1/letsgo_drivers", method: "POST", query: [URLQueryItem(name: "on_conflict", value: "id")],
                       body: try JSONSerialization.data(withJSONObject: row), prefer: "resolution=merge-duplicates,return=minimal")
    }

    private func publish(_ fields: [String: Any]) async throws {
        try await syncProfile()
        try await rest("rest/v1/letsgo_pins", method: "POST", body: try JSONSerialization.data(withJSONObject: fields), prefer: "return=minimal")
        if let location = NavigationEngine.shared.location { try? await refresh(around: location.coordinate) }
    }

    /// "Sigue ahí" (alarga su duración) o "Ya no está" (con 3 votos desaparece).
    func vote(_ pin: MapPin, stillThere: Bool) async {
        let body = try? JSONSerialization.data(withJSONObject: ["p_pin": pin.id.uuidString, "p_still_there": stillThere])
        _ = try? await rest("rest/v1/rpc/letsgo_vote_pin", method: "POST", body: body)
        if let location = NavigationEngine.shared.location { try? await refresh(around: location.coordinate) }
    }

    /// Reportar contenido inapropiado (con 3 reportes se oculta y lo revisa el equipo en el portal).
    func report(_ pin: MapPin, reason: String) async {
        let body = try? JSONSerialization.data(withJSONObject: ["pin_id": pin.id.uuidString, "reason": reason])
        _ = try? await rest("rest/v1/letsgo_pin_reports", method: "POST", body: body, prefer: "return=minimal")
    }

    func deletePin(_ pin: MapPin) async {
        _ = try? await rest("rest/v1/letsgo_pins", method: "DELETE", query: [URLQueryItem(name: "id", value: "eq.\(pin.id.uuidString)")])
        pins.removeAll { $0.id == pin.id }
        savePins()
    }

    /// Descarga la nota de voz a un archivo temporal para reproducirla.
    func downloadAudio(_ pin: MapPin) async throws -> URL {
        guard let path = pin.audioPath else { throw CloudError.server("") }
        return try await downloadAudio(path: path, id: pin.id)
    }

    func downloadAudio(path: String, id: UUID) async throws -> URL {
        let data = try await rest("storage/v1/object/authenticated/letsgo-audio/\(path)")
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(id.uuidString).m4a")
        try data.write(to: file, options: .atomic)
        return file
    }

    // MARK: - Saludos

    func greet(_ driver: NearbyDriver, emoji: String) async throws {
        try await syncProfile()
        let body = try JSONSerialization.data(withJSONObject: ["to_id": driver.id.uuidString, "emoji": emoji])
        try await rest("rest/v1/letsgo_greetings", method: "POST", body: body, prefer: "return=minimal")
    }

    private func checkGreetings() async throws {
        guard let userId else { return }
        let since = ISO8601DateFormatter().string(from: lastGreetingCheck)
        let data = try await rest("rest/v1/letsgo_greetings", query: [
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: "to_id", value: "eq.\(userId.uuidString)"),
            URLQueryItem(name: "created_at", value: "gt.\(since)"),
            URLQueryItem(name: "order", value: "created_at.asc"),
        ])
        let list = ((try? Self.decoder.decode([Greeting].self, from: data)) ?? []).filter { !MapStore.shared.blockedDrivers.contains($0.fromId) }
        if let last = list.last { lastGreetingCheck = last.createdAt }
        for greeting in list where !greetings.contains(where: { $0.id == greeting.id }) {
            greetings.insert(greeting, at: 0)
            onGreeting?(greeting)
        }
    }

    // MARK: - Eliminar mis datos (también en el servidor)

    func deleteMyData() async {
        guard isConfigured, KeychainStore.load(account: "letsgo.auth") != nil || accessToken != nil else { return }
        // Notas de voz propias
        if let userId,
           let list = try? await rest("storage/v1/object/list/letsgo-audio", method: "POST",
                                      body: try? JSONSerialization.data(withJSONObject: ["prefix": userId.uuidString.lowercased(), "limit": 1000])),
           let files = try? JSONSerialization.jsonObject(with: list) as? [[String: Any]] {
            let names = files.compactMap { $0["name"] as? String }.map { "\(userId.uuidString.lowercased())/\($0)" }
            if !names.isEmpty {
                _ = try? await rest("storage/v1/object/letsgo-audio", method: "DELETE",
                                    body: try? JSONSerialization.data(withJSONObject: ["prefixes": names]))
            }
        }
        _ = try? await rest("rest/v1/rpc/letsgo_delete_me", method: "POST", body: Data("{}".utf8))
        stop()
        KeychainStore.delete(account: "letsgo.auth")
        accessToken = nil
        refreshToken = nil
        userId = nil
        pins = []
        nearbyDrivers = []
        greetings = []
        knownPinIds = []
        helpMessages = [:]
        try? FileManager.default.removeItem(at: Self.pinsURL)
    }

    // MARK: - Realtime (canales de la zona y del conductor)

    /// Celdas de 0,2° (~22 km); se escuchan la propia y las 8 vecinas.
    static func cell(_ coordinate: CLLocationCoordinate2D) -> (Int, Int) {
        (Int((coordinate.latitude * 5).rounded(.down)), Int((coordinate.longitude * 5).rounded(.down)))
    }

    private func connectRealtime(around center: CLLocationCoordinate2D) {
        guard let baseURL, let anonKey, let accessToken else { return }
        let (row, col) = Self.cell(center)
        var topics = Set<String>()
        for dr in -1...1 { for dc in -1...1 { topics.insert("letsgo:cell:\(row + dr):\(col + dc)") } }
        if let userId { topics.insert("letsgo:user:\(userId.uuidString.lowercased())") }
        socket.connect(baseURL: baseURL, apiKey: anonKey, token: accessToken)
        for topic in topics.subtracting(joinedCells) { socket.join(topic) }
        for topic in joinedCells.subtracting(topics) { socket.leave(topic) }
        joinedCells = topics
    }
}

/// Cliente mínimo de Supabase Realtime (protocolo Phoenix sobre WebSocket) para recibir broadcasts.
final class RealtimeSocket: NSObject, @unchecked Sendable {
    var onBroadcast: (@Sendable (String, String) -> Void)?
    var onState: (@Sendable (Bool) -> Void)?

    private var task: URLSessionWebSocketTask?
    private var heartbeat: Timer?
    private var ref = 0
    private var token = ""
    private var topics = Set<String>()
    private let queue = DispatchQueue(label: "letsgo.realtime")

    func connect(baseURL: URL, apiKey: String, token: String) {
        queue.sync {
            self.token = token
            guard task == nil else { return }
            var components = URLComponents(url: URL(string: "realtime/v1/websocket", relativeTo: baseURL)!, resolvingAgainstBaseURL: true)!
            components.scheme = components.scheme == "http" ? "ws" : "wss"
            components.queryItems = [URLQueryItem(name: "apikey", value: apiKey), URLQueryItem(name: "vsn", value: "1.0.0")]
            let socket = URLSession.shared.webSocketTask(with: components.url!)
            task = socket
            socket.resume()
            receive(socket)
            DispatchQueue.main.async { [weak self] in
                self?.heartbeat = Timer.scheduledTimer(withTimeInterval: 25, repeats: true) { _ in
                    self?.send(topic: "phoenix", event: "heartbeat", payload: [:])
                }
            }
            onState?(true)
        }
    }

    func updateToken(_ token: String) {
        queue.sync { self.token = token }
        for topic in queue.sync(execute: { topics }) {
            send(topic: "realtime:\(topic)", event: "access_token", payload: ["access_token": token])
        }
    }

    func join(_ topic: String) {
        queue.sync { _ = topics.insert(topic) }
        let token = queue.sync { self.token }
        send(topic: "realtime:\(topic)", event: "phx_join", payload: [
            "config": ["broadcast": ["self": false, "ack": false], "presence": ["key": ""], "private": false],
            "access_token": token,
        ])
    }

    func leave(_ topic: String) {
        queue.sync { _ = topics.remove(topic) }
        send(topic: "realtime:\(topic)", event: "phx_leave", payload: [:])
    }

    func disconnect() {
        queue.sync {
            task?.cancel(with: .goingAway, reason: nil)
            task = nil
            topics = []
        }
        DispatchQueue.main.async { [weak self] in
            self?.heartbeat?.invalidate()
            self?.heartbeat = nil
        }
        onState?(false)
    }

    private func send(topic: String, event: String, payload: [String: Any]) {
        let message: [String: Any] = queue.sync {
            ref += 1
            return ["topic": topic, "event": event, "payload": payload, "ref": "\(ref)"]
        }
        guard let data = try? JSONSerialization.data(withJSONObject: message), let text = String(data: data, encoding: .utf8) else { return }
        queue.sync { task }?.send(.string(text)) { _ in }
    }

    private func receive(_ socket: URLSessionWebSocketTask) {
        socket.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure:
                self.queue.sync { self.task = nil }
                self.onState?(false)
            case .success(let message):
                if case .string(let text) = message,
                   let data = text.data(using: .utf8),
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   json["event"] as? String == "broadcast",
                   let topic = (json["topic"] as? String)?.replacingOccurrences(of: "realtime:", with: ""),
                   let payload = json["payload"] as? [String: Any] {
                    self.onBroadcast?(topic, payload["event"] as? String ?? "update")
                }
                self.receive(socket)
            }
        }
    }
}
