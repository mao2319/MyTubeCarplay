import CoreLocation
import Foundation
import MapKit
import UserNotifications

/// Sala privada de la Radio de conductores (empresa, flota, grupo). Se entra con su código (LGM-7K4P).
struct RadioRoom: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let code: String
    let name: String
    var isOwner: Bool
    var members: Int
    var expiresAt: Date

    enum CodingKeys: String, CodingKey {
        case id, code, name, members
        case isOwner = "is_owner", expiresAt = "expires_at"
    }

    init(id: UUID, code: String, name: String, isOwner: Bool, members: Int, expiresAt: Date) {
        self.id = id; self.code = code; self.name = name
        self.isOwner = isOwner; self.members = members; self.expiresAt = expiresAt
    }

    /// Crear y unirse devuelven menos campos: lo que falte toma un valor por defecto.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        code = try c.decode(String.self, forKey: .code)
        name = try c.decode(String.self, forKey: .name)
        isOwner = (try? c.decode(Bool.self, forKey: .isOwner)) ?? false
        members = (try? c.decode(Int.self, forKey: .members)) ?? 1
        expiresAt = try c.decode(Date.self, forKey: .expiresAt)
    }

    /// Días que le quedan (0 = vence hoy).
    var daysLeft: Int { max(0, Calendar.current.dateComponents([.day], from: Date(), to: expiresAt).day ?? 0) }
    var isExpiringSoon: Bool { daysLeft <= 5 }

    /// Enlace para invitar (abre la app con el código; sin la app, la página muestra el código y dónde descargarla).
    var inviteURL: URL { URL(string: "https://capitalgamescolombia.com/sala/\(code)")! }
    var inviteText: String {
        String(localized: "Únete a la sala «\(name)» en la Radio de conductores de Let's Go MyCar con el código \(code): \(inviteURL.absoluteString)")
    }
}

/// Miembro de una sala privada con su última ubicación (en todo el país).
struct RoomMember: Codable, Identifiable, Equatable, Sendable {
    let driverId: UUID
    let nickname: String?
    let avatar: String?
    let vehicle: String?
    let role: String
    let latitude: Double?
    let longitude: Double?
    let heading: Double?
    let updatedAt: Date?
    let sos: Bool?
    let helpPin: UUID?
    let helpSubtype: String?
    let helpService: String?

    var id: UUID { driverId }
    var name: String { nickname ?? String(localized: "Conductor") }
    var isOwner: Bool { role == "owner" }
    var needsHelp: Bool { sos == true || helpPin != nil }

    var coordinate: CLLocationCoordinate2D? {
        guard let latitude, let longitude else { return nil }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    /// Ubicación de los últimos 10 minutos (si no, se muestra como última conocida).
    var isLive: Bool { updatedAt.map { Date().timeIntervalSince($0) < 600 } ?? false }

    /// "SOS", "No prende · Grúa pedida"…
    var helpText: String? {
        if sos == true { return String(localized: "SOS activo") }
        guard helpPin != nil else { return nil }
        let what = IncidentKind.help.subtypeTitle(helpSubtype) ?? IncidentKind.help.title
        guard let service = helpService.flatMap(HelpService.init(rawValue:)) else { return what }
        return "\(what) · \(service.title)"
    }

    enum CodingKeys: String, CodingKey {
        case nickname, avatar, vehicle, role, latitude, longitude, heading, sos
        case driverId = "driver_id", updatedAt = "updated_at", helpPin = "help_pin"
        case helpSubtype = "help_subtype", helpService = "help_service"
    }
}

// MARK: - Servidor

extension LetsGoCloud {
    private func roomsRPC(_ name: String, _ args: [String: Any] = [:]) async throws -> Data {
        try await rpc(name, args)
    }

    func myRooms() async throws -> [RadioRoom] {
        try Self.jsonDecoder.decode([RadioRoom].self, from: try await roomsRPC("letsgo_my_rooms"))
    }

    func createRoom(name: String) async throws -> RadioRoom {
        let rooms = try Self.jsonDecoder.decode([RadioRoom].self, from: try await roomsRPC("letsgo_room_create", ["p_name": name]))
        guard var room = rooms.first else { throw CloudError.server(String(localized: "No se pudo crear la sala.")) }
        room.isOwner = true
        return room
    }

    func joinRoom(code: String) async throws -> RadioRoom {
        let rooms = try Self.jsonDecoder.decode([RadioRoom].self, from: try await roomsRPC("letsgo_room_join", ["p_code": code]))
        guard let room = rooms.first else { throw CloudError.server(String(localized: "No encontramos una sala vigente con ese código.")) }
        return room
    }

    func leaveRoom(_ id: UUID) async throws { _ = try await roomsRPC("letsgo_room_leave", ["p_room": id.uuidString]) }
    func closeRoom(_ id: UUID) async throws { _ = try await roomsRPC("letsgo_room_close", ["p_room": id.uuidString]) }
    func removeMember(_ driver: UUID, from room: UUID) async throws {
        _ = try await roomsRPC("letsgo_room_remove", ["p_room": room.uuidString, "p_driver": driver.uuidString])
    }

    func renewRoom(_ id: UUID) async throws -> Date {
        let data = try await roomsRPC("letsgo_room_renew", ["p_room": id.uuidString])
        return try Self.jsonDecoder.decode(Date.self, from: data)
    }

    func roomMembers(_ id: UUID) async throws -> [RoomMember] {
        try Self.jsonDecoder.decode([RoomMember].self, from: try await roomsRPC("letsgo_room_members", ["p_room": id.uuidString]))
    }
}

// MARK: - Estado de las salas

/// Mis salas privadas, los miembros de la sala abierta, recordatorios de vencimiento y avisos de ayuda.
@MainActor
final class RadioRoomsStore: ObservableObject {
    static let shared = RadioRoomsStore()

    @Published private(set) var rooms: [RadioRoom] = []
    @Published private(set) var members: [UUID: [RoomMember]] = [:]
    @Published private(set) var loading = false
    /// Miembro tocado en el mapa de la sala (la Radio abre su ficha).
    @Published var selectedMember: RoomMember?

    /// Miembros de la sala con ubicación, sin mí.
    func others(in room: RadioRoom?) -> [RoomMember] {
        guard let room else { return [] }
        let me = LetsGoCloud.shared.userId
        return (members[room.id] ?? []).filter { $0.driverId != me && $0.coordinate != nil }
    }

    /// Región que encuadra a toda la flota (y a mí), con un margen.
    static func region(fitting coordinates: [CLLocationCoordinate2D]) -> MKCoordinateRegion? {
        guard let first = coordinates.first else { return nil }
        var minLat = first.latitude, maxLat = first.latitude, minLng = first.longitude, maxLng = first.longitude
        for c in coordinates {
            minLat = min(minLat, c.latitude); maxLat = max(maxLat, c.latitude)
            minLng = min(minLng, c.longitude); maxLng = max(maxLng, c.longitude)
        }
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLng + maxLng) / 2)
        let span = MKCoordinateSpan(latitudeDelta: max(0.03, (maxLat - minLat) * 1.4), longitudeDelta: max(0.03, (maxLng - minLng) * 1.4))
        return MKCoordinateRegion(center: center, span: span)
    }
    /// Código recibido por enlace de invitación (la Radio abre «Unirme» con él).
    @Published var pendingInvite: String?
    /// Mis salas me siguen aunque la app esté en segundo plano (seguimiento de flota). Se acepta al unirse.
    @Published var backgroundTracking: Bool = UserDefaults.standard.object(forKey: "radio.roomsBackground") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(backgroundTracking, forKey: "radio.roomsBackground")
            NavigationEngine.shared.refreshBackgroundMode()
        }
    }

    static let maxOwnedRooms = 3
    /// "30 días": lo que dura una sala (se configura en el portal).
    static var renewDaysText: String {
        let days = RemoteConfigStore.shared.config.radio.roomDays
        return days == 1 ? String(localized: "1 día") : String(localized: "\(days) días")
    }
    private static let cacheKey = "radio.rooms"
    /// Ayudas ya avisadas (para no repetir el aviso en cada actualización).
    private var announcedHelp: Set<String> = []

    var ownedCount: Int { rooms.filter(\.isOwner).count }
    var canCreate: Bool { ownedCount < Self.maxOwnedRooms }
    /// Soy miembro de alguna sala vigente: mi ubicación se publica para ellas.
    var isInPrivateRoom: Bool { rooms.contains { $0.expiresAt > Date() } }

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.cacheKey),
           let saved = try? JSONDecoder().decode([RadioRoom].self, from: data) {
            rooms = saved.filter { $0.expiresAt > Date() }
        }
    }

    func load() async {
        guard LetsGoCloud.shared.isConfigured else { return }
        loading = true
        defer { loading = false }
        guard let fresh = try? await LetsGoCloud.shared.myRooms() else { return }
        rooms = fresh
        save()
        scheduleExpiryReminders()
        NavigationEngine.shared.refreshBackgroundMode()
    }

    func create(name: String) async throws -> RadioRoom {
        let room = try await LetsGoCloud.shared.createRoom(name: name)
        await load()
        return rooms.first { $0.id == room.id } ?? room
    }

    func join(code: String) async throws -> RadioRoom {
        let room = try await LetsGoCloud.shared.joinRoom(code: code)
        await load()
        return rooms.first { $0.id == room.id } ?? room
    }

    func leave(_ room: RadioRoom) async throws {
        // El dueño no sale: cierra la sala (todos los miembros quedan fuera).
        if room.isOwner {
            try await LetsGoCloud.shared.closeRoom(room.id)
        } else {
            try await LetsGoCloud.shared.leaveRoom(room.id)
        }
        rooms.removeAll { $0.id == room.id }
        members[room.id] = nil
        save()
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: Self.reminderIds(room.id))
        if WalkieTalkieStore.shared.room?.id == room.id { WalkieTalkieStore.shared.enterCity() }
        NavigationEngine.shared.refreshBackgroundMode()
    }

    func renew(_ room: RadioRoom) async throws {
        let expires = try await LetsGoCloud.shared.renewRoom(room.id)
        if let index = rooms.firstIndex(where: { $0.id == room.id }) { rooms[index].expiresAt = expires }
        save()
        scheduleExpiryReminders()
    }

    func remove(_ member: RoomMember, from room: RadioRoom) async throws {
        try await LetsGoCloud.shared.removeMember(member.driverId, from: room.id)
        members[room.id]?.removeAll { $0.driverId == member.driverId }
    }

    /// Miembros de una sala con su ubicación. Avisa si alguno pidió ayuda o activó el SOS.
    func refreshMembers(of room: RadioRoom) async {
        guard let list = try? await LetsGoCloud.shared.roomMembers(room.id) else { return }
        members[room.id] = list
        announceHelp(in: room, list)
    }

    /// Revisa todas mis salas (cada actualización del mapa): avisos de ayuda aunque la radio esté cerrada.
    func refreshAllMembers() async {
        for room in rooms where room.expiresAt > Date() { await refreshMembers(of: room) }
    }

    // MARK: - Avisos

    private func announceHelp(in room: RadioRoom, _ list: [RoomMember]) {
        let me = LetsGoCloud.shared.userId
        let lang = GameLanguage.current
        let here = NavigationEngine.shared.location
        // Quien ya no pide ayuda se olvida: si vuelve a activar un SOS se anuncia de nuevo.
        for member in list where !member.needsHelp {
            announcedHelp = announcedHelp.filter { !$0.hasPrefix("\(member.driverId)-") }
        }
        for member in list where member.needsHelp && member.driverId != me {
            let key = "\(member.driverId)-\(member.helpPin?.uuidString ?? "sos")"
            guard announcedHelp.insert(key).inserted, let what = member.helpText else { continue }
            var distance = ""
            if let here, let at = member.coordinate {
                let km = Int((CLLocation(latitude: at.latitude, longitude: at.longitude).distance(from: here) / 1000).rounded())
                distance = lang.t(", a \(km) kilómetros", ", \(km) kilometers away")
            }
            NavigationEngine.shared.say(lang.t("\(member.name), de la sala \(room.name), pidió ayuda: \(what)\(distance). Ábrela en la radio para verlo en el mapa.",
                                               "\(member.name), from the \(room.name) room, needs help: \(what)\(distance). Open the radio to see them on the map."), .alert)
            let content = UNMutableNotificationContent()
            content.title = lang.t("\(member.name) pidió ayuda", "\(member.name) needs help")
            content.body = lang.t("Sala \(room.name): \(what)\(distance).", "\(room.name) room: \(what)\(distance).")
            content.sound = .default
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "room-help-\(key)", content: content, trigger: nil), withCompletionHandler: nil)
        }
    }

    private static func reminderIds(_ room: UUID) -> [String] { ["room-expiry-\(room)-3", "room-expiry-\(room)-1"] }

    /// Recordatorios de vencimiento: 3 días y 1 día antes (se reprograman al renovar).
    private func scheduleExpiryReminders() {
        let center = UNUserNotificationCenter.current()
        let lang = GameLanguage.current
        for room in rooms {
            center.removePendingNotificationRequests(withIdentifiers: Self.reminderIds(room.id))
            for days in [3, 1] {
                let fire = room.expiresAt.addingTimeInterval(-Double(days) * 86_400)
                guard fire > Date() else { continue }
                let content = UNMutableNotificationContent()
                content.title = lang.t("La sala \(room.name) vence pronto", "The \(room.name) room expires soon")
                content.body = room.isOwner
                    ? lang.t("Vence en \(days) \(days == 1 ? "día" : "días"). Renuévala en la Radio de conductores.",
                             "It expires in \(days) day(s). Renew it in the drivers' radio.")
                    : lang.t("Vence en \(days) \(days == 1 ? "día" : "días"). Pídele al administrador de la sala que la renueve.",
                             "It expires in \(days) day(s). Ask the room admin to renew it.")
                let trigger = UNCalendarNotificationTrigger(
                    dateMatching: Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fire), repeats: false)
                center.add(UNNotificationRequest(identifier: "room-expiry-\(room.id)-\(days)", content: content, trigger: trigger), withCompletionHandler: nil)
            }
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(rooms) { UserDefaults.standard.set(data, forKey: Self.cacheKey) }
    }

    // MARK: - Voz

    enum VoiceIntent: Equatable {
        case whereIs(String), enter(String), create(String), join(String)
        /// «dile a Carlos que ya llegué»: mensaje privado a un miembro (nombre, texto).
        case message(String, String)
        /// «dile a todos que…»: chat de la sala abierta (pública o privada).
        case roomChat(String)
        /// «lee el chat»: los últimos mensajes de la sala en voz alta.
        case readChat
    }

    /// Texto normalizado → intención de voz de las salas (nil si no es de las salas).
    static func voiceIntent(in text: String) -> VoiceIntent? {
        func after(_ triggers: [String]) -> String? {
            for trigger in triggers {
                if let range = text.range(of: trigger) {
                    let rest = text[range.upperBound...].trimmingCharacters(in: .whitespaces)
                    if !rest.isEmpty { return rest }
                }
            }
            return nil
        }
        if let body = after(["dile a todos que ", "diles a todos que ", "escribe en la sala que ", "escribe en la sala ",
                             "escribe en el chat que ", "escribe en el chat ", "mensaje a la sala ", "tell everyone that ",
                             "text the room ", "write in the chat "]) {
            return .roomChat(body)
        }
        if ["lee el chat", "leer el chat", "que dicen en la sala", "que dicen en el chat", "mensajes de la sala", "read the chat",
            "read the room chat"].contains(where: { text.contains($0) }) {
            return .readChat
        }
        if let name = after(["donde esta ", "donde va ", "where is "]) { return .whereIs(name) }
        // «dile a <nombre> que <texto>»; «dile a la radio…» es de la radio, no un mensaje.
        for (trigger, separator) in [("dile a ", " que "), ("escribele a ", " que "), ("mandale un mensaje a ", " que "),
                                     ("envia un mensaje a ", " que "), ("tell ", " that "), ("text ", " that ")] {
            guard text.hasPrefix(trigger) || text.contains(" " + trigger) else { continue }
            guard let rest = after([trigger]), let split = rest.range(of: separator) else { continue }
            let name = rest[..<split.lowerBound].trimmingCharacters(in: .whitespaces)
            let body = rest[split.upperBound...].trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, !body.isEmpty, !["la radio", "the radio", "todos", "everyone"].contains(name) else { continue }
            return .message(name, body)
        }
        if let code = after(["sala con codigo ", "sala con el codigo ", "codigo de sala ", "room with code ", "room code "]) {
            return .join(code)
        }
        if let name = after(["crea una sala llamada ", "crear una sala llamada ", "crea la sala ", "create a room called "]) {
            return .create(name)
        }
        if let name = after(["entra a la sala ", "entrar a la sala ", "abre la sala ", "cambia a la sala ", "open the room ", "join the room "]) {
            return .enter(name)
        }
        return nil
    }

    /// Ejecuta un comando de voz de las salas. Devuelve lo que dice el asistente (nil si no era de las salas).
    func handleVoice(_ text: String) async -> String? {
        guard let intent = Self.voiceIntent(in: text) else { return nil }
        let lang = GameLanguage.current
        switch intent {
        case .whereIs(let name):
            if members.isEmpty { await refreshAllMembers() }
            let all = members.values.flatMap { $0 }
            // Solo si es alguien de mis salas: «¿dónde está la gasolinera?» sigue siendo una búsqueda de lugares.
            guard let member = all.first(where: {
                let known = GameText.normalize($0.name)
                return known.count >= 3 && (known.contains(name) || name.contains(known))
            }) else { return nil }
            var reply = RoomMemberRow.status(member)
            if let help = member.helpText { reply = "\(help). " + reply }
            return lang.t("\(member.name): \(reply).", "\(member.name): \(reply).")
        case .roomChat(let text):
            let radio = WalkieTalkieStore.shared
            let body = text.prefix(1).uppercased() + text.dropFirst()
            do {
                try await radio.sendChat(String(body))
                return lang.t("Listo, lo escribí en \(radio.channelName): \(body).", "Done, I posted in \(radio.channelName): \(body).")
            } catch {
                return error.localizedDescription
            }
        case .readChat:
            let radio = WalkieTalkieStore.shared
            await radio.loadChat()
            let recent = radio.chat.suffix(3)
            guard !recent.isEmpty else {
                return lang.t("No hay mensajes recientes en \(radio.channelName).", "There are no recent messages in \(radio.channelName).")
            }
            radio.markChatRead()
            let lines = recent.map { "\($0.author_name): \($0.body)" }.joined(separator: ". ")
            return lang.t("Últimos mensajes en \(radio.channelName). \(lines).", "Latest messages in \(radio.channelName). \(lines).")
        case .message(let name, let text):
            if members.isEmpty { await refreshAllMembers() }
            let me = LetsGoCloud.shared.userId
            guard let member = members.values.flatMap({ $0 }).first(where: {
                let known = GameText.normalize($0.name)
                return $0.driverId != me && known.count >= 3 && (known.contains(name) || name.contains(known))
            }) else { return nil }
            let body = text.prefix(1).uppercased() + text.dropFirst()
            do {
                try await LetsGoCloud.shared.sendMessage(to: member.driverId, body: String(body))
                return lang.t("Listo, le escribí a \(member.name): \(body).", "Done, I texted \(member.name): \(body).")
            } catch {
                return error.localizedDescription
            }
        case .enter(let name):
            guard let room = rooms.first(where: { GameText.normalize($0.name).contains(name) || name.contains(GameText.normalize($0.name)) }) else {
                return rooms.isEmpty ? nil : lang.t("No tienes una sala llamada \(name).", "You don't have a room called \(name).")
            }
            WalkieTalkieStore.shared.enterRoom(room)
            LaunchRouter.shared.route(.radioPhone)
            return lang.t("Entraste a la sala \(room.name). Di «habla en la radio» para hablarle a todos.",
                          "You're in the \(room.name) room. Say \"talk on the radio\" to talk to everyone.")
        case .create(let name):
            do {
                let room = try await create(name: String(name.prefix(40)).capitalized)
                return lang.t("Creé la sala \(room.name). El código es \(Self.spell(room.code)). Compártelo desde la radio.",
                              "I created the \(room.name) room. The code is \(Self.spell(room.code)). Share it from the radio.")
            } catch {
                return error.localizedDescription
            }
        case .join(let code):
            do {
                let room = try await join(code: code.replacingOccurrences(of: " ", with: ""))
                WalkieTalkieStore.shared.enterRoom(room)
                return lang.t("Te uniste a la sala \(room.name). Sus miembros te ven en el mapa.",
                              "You joined the \(room.name) room. Its members can see you on the map.")
            } catch {
                return error.localizedDescription
            }
        }
    }

    /// "LGM-7K4P" → "L G M 7 K 4 P" (para leerlo en voz alta).
    static func spell(_ code: String) -> String {
        code.filter { $0.isLetter || $0.isNumber }.map(String.init).joined(separator: " ")
    }
}
