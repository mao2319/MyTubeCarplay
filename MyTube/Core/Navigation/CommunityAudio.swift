import AVFoundation
import CoreLocation
import Foundation

/// Graba notas de voz cortas (máx. 20 s, AAC) para alertar a otros conductores.
@MainActor
final class AudioNoteRecorder: NSObject, ObservableObject {
    static let maxSeconds: TimeInterval = 20

    @Published private(set) var isRecording = false
    @Published private(set) var elapsed: TimeInterval = 0

    private var recorder: AVAudioRecorder?
    private var timer: Task<Void, Never>?
    private(set) var fileURL: URL?

    func start() async -> Bool {
        guard await AVAudioApplication.requestRecordPermission() else { return false }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothA2DP])
        try? session.setActive(true)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("nota-\(UUID().uuidString).m4a")
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 22_050, AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue, AVEncoderBitRateKey: 32_000,
        ]
        guard let recorder = try? AVAudioRecorder(url: url, settings: settings) else { return false }
        recorder.record(forDuration: Self.maxSeconds)
        self.recorder = recorder
        fileURL = url
        isRecording = true
        elapsed = 0
        timer = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                guard let self, let recorder = self.recorder else { return }
                self.elapsed = recorder.currentTime
                if !recorder.isRecording { self.isRecording = false; return }
            }
        }
        return true
    }

    /// Detiene la grabación y devuelve el archivo (nil si fue demasiado corta).
    func stop() -> URL? {
        timer?.cancel()
        let duration = recorder?.currentTime ?? elapsed
        recorder?.stop()
        recorder = nil
        isRecording = false
        AudioSessionManager.configure()
        return duration >= 0.8 || elapsed >= 0.8 ? fileURL : nil
    }

    func cancel() {
        _ = stop()
        if let fileURL { try? FileManager.default.removeItem(at: fileURL) }
        fileURL = nil
    }
}

/// Lee en voz alta lo que pasa cerca: reportes nuevos, mensajes, notas de voz y saludos.
@MainActor
final class CommunityAnnouncer {
    static let shared = CommunityAnnouncer()

    private var player: AVAudioPlayer?
    private var queue: [MapPin] = []
    private var busy = false

    func attach() {
        LetsGoCloud.shared.onNewPins = { [weak self] pins in self?.handle(pins) }
        LetsGoCloud.shared.onHelpMessage = { message in
            let lang = GameLanguage.current
            LetsGoCloud.shared.lastThread = message.pinId
            if let body = message.body {
                NavigationEngine.shared.say(lang.t("\(message.authorName) respondió: \(body)", "\(message.authorName) replied: \(body)"), .social)
            } else {
                NavigationEngine.shared.say(lang.t("\(message.authorName) respondió con una nota de voz.", "\(message.authorName) replied with a voice note."), .social)
                // En el chat abierto la escucha quien la toque.
                if MapStore.shared.autoPlayAudio, MapStore.shared.voiceMode == .all, LetsGoCloud.shared.watchedHelp != message.pinId {
                    Task {
                        try? await Task.sleep(for: .seconds(3))
                        await CommunityAnnouncer.shared.play(message)
                    }
                }
            }
        }
        LetsGoCloud.shared.onGreeting = { greeting in
            let lang = GameLanguage.current
            let text = Greeting.options.first { $0.emoji == greeting.emoji }.map { lang.t($0.es, $0.en) } ?? greeting.emoji
            NavigationEngine.shared.say(lang.t("\(greeting.fromName) te saluda: \(text)", "\(greeting.fromName) says: \(text)"), .social)
        }
    }

    private func handle(_ pins: [MapPin]) {
        guard MapStore.shared.readCommunity, let location = NavigationEngine.shared.location else { return }
        let nearby = pins.filter {
            CLLocation(latitude: $0.latitude, longitude: $0.longitude).distance(from: location) < ($0.incident == .help ? 15_000 : 3_000)
        }
        queue.append(contentsOf: nearby)
        Task { await drain() }
    }

    private func drain() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        while !queue.isEmpty {
            let pin = queue.removeFirst()
            await announce(pin)
            try? await Task.sleep(for: .seconds(1))
        }
    }

    private func announce(_ pin: MapPin) async {
        let engine = NavigationEngine.shared
        let lang = GameLanguage.current
        if pin.allowsReplies { LetsGoCloud.shared.lastThread = pin.id }
        let distance = engine.distance(to: pin.coordinate).map { MapStore.shared.unit.spoken($0, language: lang) } ?? ""
        switch pin.kind {
        case .incident:
            guard let kind = pin.incident else { return }
            if kind == .help {
                let what = kind.subtypeTitle(pin.subtype)?.lowercased() ?? ""
                let urgent = pin.urgent == true ? lang.t(" urgente", " urgently") : ""
                engine.say(lang.t("\(pin.authorName) necesita ayuda\(urgent) a \(distance): \(what). Toca SOS en el mapa para escribirle.",
                                  "\(pin.authorName) needs help\(urgent), \(distance) away: \(what). Tap SOS on the map to message them."), .alert)
                return
            }
            engine.say(lang.t("Atención: \(kind.spokenName(pin.subtype, language: lang)) reportado a \(distance).",
                              "Heads up: \(kind.spokenName(pin.subtype, language: lang)) reported \(distance) away."), .alert)
        case .chat:
            engine.say(lang.t("Mensaje de \(pin.authorName) a \(distance): \(pin.body ?? "")",
                              "Message from \(pin.authorName), \(distance) away: \(pin.body ?? "")"), .social)
        case .audio:
            engine.say(lang.t("Nota de voz de \(pin.authorName) a \(distance).", "Voice note from \(pin.authorName), \(distance) away."), .social)
            if MapStore.shared.autoPlayAudio, MapStore.shared.voiceMode == .all { await play(pin) }
        }
    }

    func play(_ pin: MapPin) async {
        guard let file = try? await LetsGoCloud.shared.downloadAudio(pin) else { return }
        playFile(file)
    }

    func play(_ message: HelpMessage) async {
        guard let path = message.audioPath, let file = try? await LetsGoCloud.shared.downloadAudio(path: path, id: message.id) else { return }
        playFile(file)
    }

    private func playFile(_ file: URL) {
        try? AVAudioSession.sharedInstance().setActive(true)
        player = try? AVAudioPlayer(contentsOf: file)
        player?.play()
    }
}
