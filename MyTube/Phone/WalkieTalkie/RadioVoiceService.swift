import AVFAudio
import Foundation
import LiveKit

/// Mensaje corto entre conductores de la sala (por el canal de datos de LiveKit, no se guarda).
/// - "floor": turno de palabra ("start"/"stop").
/// - "report": reporte de voz recién hecho (categoría y dónde).
/// - "loc": ubicación compartida (o nil para dejar de compartir).
struct RadioSignal: Codable, Sendable {
    var t: String
    var ts: Double = Date().timeIntervalSince1970
    var id: String? = nil
    var cat: String? = nil
    var lat: Double? = nil
    var lng: Double? = nil
    var alias: String? = nil
    var avatar: String? = nil
    var dur: Double? = nil
    /// Texto del reporte dicho al asistente.
    var text: String? = nil
}

/// Conexión de audio en tiempo real (LiveKit). Una sola por app: la maneja WalkieTalkieStore.
final class RadioVoiceService: NSObject, RoomDelegate, @unchecked Sendable {
    enum Event: Sendable {
        case state(ConnectionState)
        case participantsChanged
        case left(String)
        case signal(from: String, topic: String, RadioSignal)
    }

    let room = Room()
    /// Se llama en el hilo principal.
    var onEvent: (@MainActor @Sendable (Event) -> Void)?

    override init() {
        super.init()
        room.add(delegate: self)
    }

    func connect(url: String, token: String) async throws {
        try await room.connect(url: url, token: token)
    }

    func disconnect() async {
        await room.disconnect()
    }

    /// Deja el audio listo para la radio: el motor arranca ya en «reproducir y grabar» con el micrófono en silencio.
    /// Sin esto la sesión empieza en `.playback` y, cuando alguien habla, el cambio de categoría a mitad de la
    /// llamada desarma el procesamiento de voz de iOS: no se oía a nadie hasta abrir el propio micrófono.
    /// Devuelve false si no hay permiso de micrófono (se puede escuchar, pero no hablar).
    static func prepareAudio() async -> Bool {
        guard await AVAudioApplication.requestRecordPermission() else { return false }
        AudioSessionManager.radioHoldsSession = true
        do {
            try await AudioManager.shared.setRecordingAlwaysPreparedMode(true)
            return true
        } catch {
            return false
        }
    }

    static func releaseAudio() async {
        try? await AudioManager.shared.setRecordingAlwaysPreparedMode(false)
        AudioSessionManager.radioHoldsSession = false
        AudioSessionManager.configure()
    }

    /// Micrófono abierto solo mientras se mantiene presionado el botón.
    func setMicrophone(_ enabled: Bool) async throws {
        try await room.localParticipant.setMicrophone(enabled: enabled)
    }

    /// Copia local de lo que digo (para escucharme). Se engancha al micrófono que se está transmitiendo.
    func attach(_ recorder: SelfMessageRecorder) {
        guard let track = room.localParticipant.localAudioTracks.first?.track as? LocalAudioTrack else { return }
        track.add(audioRenderer: recorder)
    }

    func detach(_ recorder: SelfMessageRecorder) {
        guard let track = room.localParticipant.localAudioTracks.first?.track as? LocalAudioTrack else { return }
        track.remove(audioRenderer: recorder)
    }

    func send(_ signal: RadioSignal, topic: String) async {
        guard let data = try? JSONEncoder().encode(signal) else { return }
        try? await room.localParticipant.publish(data: data, options: DataPublishOptions(topic: topic, reliable: true))
    }

    /// Conductores conectados (sin mí): identidad, apodo y avatar.
    var participants: [(identity: String, name: String, avatar: String)] {
        room.remoteParticipants.values.compactMap { participant in
            guard let identity = participant.identity?.stringValue else { return nil }
            var avatar = ""
            if let metadata = participant.metadata, let data = metadata.data(using: .utf8),
               let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                avatar = object["avatar"] as? String ?? ""
            }
            return (identity, participant.name ?? "Conductor", avatar)
        }
    }

    private func emit(_ event: Event) {
        let handler = onEvent
        Task { @MainActor in handler?(event) }
    }

    // MARK: - RoomDelegate

    func room(_ room: Room, didUpdateConnectionState connectionState: ConnectionState, from oldConnectionState: ConnectionState) {
        emit(.state(connectionState))
    }

    func room(_ room: Room, participantDidConnect participant: RemoteParticipant) {
        emit(.participantsChanged)
    }

    func room(_ room: Room, participantDidDisconnect participant: RemoteParticipant) {
        emit(.left(participant.identity?.stringValue ?? ""))
    }

    func room(_ room: Room, participant: Participant, didUpdateMetadata metadata: String?) {
        emit(.participantsChanged)
    }

    func room(_ room: Room, participant: Participant, didUpdateName name: String) {
        emit(.participantsChanged)
    }

    func room(_ room: Room, participant: RemoteParticipant?, didReceiveData data: Data, forTopic topic: String, encryptionType: EncryptionType) {
        guard let identity = participant?.identity?.stringValue,
              let signal = try? JSONDecoder().decode(RadioSignal.self, from: data) else { return }
        emit(.signal(from: identity, topic: topic, signal))
    }
}
