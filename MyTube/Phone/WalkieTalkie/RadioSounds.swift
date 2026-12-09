import AVFoundation
import LiveKit
import SwiftUI

/// Sonidos clásicos de radioteléfono, sintetizados en el iPhone (sin archivos ni derechos de terceros):
/// - `talkPermit`: pitido corto al empezar a hablar (el micrófono ya transmite).
/// - `roger`: «roger beep» de dos tonos al soltar el botón.
/// - `squelchOpen`: chasquido de estática cuando otro conductor empieza a hablar.
/// - `squelchTail`: cola de estática cuando otro termina.
@MainActor
final class RadioSounds {
    static let shared = RadioSounds()

    enum Sound: CaseIterable {
        case talkPermit, roger, squelchOpen, squelchTail
    }

    private var players: [Sound: AVAudioPlayer] = [:]
    private static let rate = 22_050.0

    private init() {
        for sound in Sound.allCases {
            if let player = try? AVAudioPlayer(data: Self.wav(Self.samples(for: sound))) {
                player.volume = sound == .squelchOpen || sound == .squelchTail ? 0.45 : 0.6
                player.prepareToPlay()
                players[sound] = player
            }
        }
    }

    func play(_ sound: Sound) {
        guard let player = players[sound] else { return }
        player.currentTime = 0
        player.play()
    }

    // MARK: - Síntesis

    static func samples(for sound: Sound) -> [Float] {
        switch sound {
        case .talkPermit:
            return tone(1_400, 0.09) + silence(0.02) + tone(1_800, 0.07)
        case .roger:
            return tone(2_400, 0.07) + tone(1_600, 0.09)
        case .squelchOpen:
            return noise(0.07, fadeIn: true)
        case .squelchTail:
            return noise(0.22, fadeIn: false)
        }
    }

    private static func tone(_ frequency: Double, _ seconds: Double) -> [Float] {
        let count = Int(rate * seconds)
        return (0..<count).map { i in
            let t = Double(i) / rate
            // Rampa corta al inicio y al final para que no «chasquee».
            let ramp = min(1, min(Double(i), Double(count - i)) / (rate * 0.005))
            return Float(sin(2 * .pi * frequency * t) * 0.55 * ramp)
        }
    }

    private static func silence(_ seconds: Double) -> [Float] {
        Array(repeating: 0, count: Int(rate * seconds))
    }

    /// Estática filtrada (suena a radio, no a ruido blanco puro).
    private static func noise(_ seconds: Double, fadeIn: Bool) -> [Float] {
        let count = Int(rate * seconds)
        var generator = SeededGenerator(seed: 0x5EED_CAFE)
        var last: Float = 0
        return (0..<count).map { i in
            let white = Float(Double(generator.next() % 2_000) / 1_000 - 1)
            last = last * 0.55 + white * 0.45 // paso bajo simple
            let progress = Float(i) / Float(count)
            let envelope = fadeIn ? min(1, progress * 6) * (1 - progress * 0.3) : (1 - progress) * (1 - progress)
            return last * 0.5 * envelope
        }
    }

    /// WAV PCM de 16 bits mono.
    static func wav(_ samples: [Float]) -> Data {
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        let pcmBytes = samples.count * 2
        data.append(contentsOf: Array("RIFF".utf8)); append(UInt32(36 + pcmBytes))
        data.append(contentsOf: Array("WAVE".utf8)); data.append(contentsOf: Array("fmt ".utf8))
        append(UInt32(16)); append(UInt16(1)); append(UInt16(1)); append(UInt32(rate)); append(UInt32(rate * 2)); append(UInt16(2)); append(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); append(UInt32(pcmBytes))
        for sample in samples { append(Int16(max(-1, min(1, sample)) * Float(Int16.max))) }
        return data
    }
}

/// Guarda en el iPhone lo que el conductor dijo en la radio, para que pueda escucharse a sí mismo.
/// Recibe el audio del micrófono que LiveKit transmite; no se sube a ningún servidor.
final class SelfMessageRecorder: NSObject, AudioRenderer, @unchecked Sendable {
    private let lock = NSLock()
    private var file: AVAudioFile?
    private(set) var url: URL?
    private var frames: AVAudioFramePosition = 0

    func begin() -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("radio-mine", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("\(UUID().uuidString).caf")
        lock.lock()
        self.url = url
        file = nil
        frames = 0
        lock.unlock()
        return url
    }

    /// Devuelve el archivo si se grabó algo (más de medio segundo).
    func end() -> URL? {
        lock.lock()
        defer { lock.unlock() }
        let result = file != nil && frames > 0 ? url : nil
        let seconds = file.map { Double(frames) / $0.processingFormat.sampleRate } ?? 0
        file = nil
        return seconds >= 0.5 ? result : nil
    }

    func render(pcmBuffer: AVAudioPCMBuffer) {
        lock.lock()
        defer { lock.unlock() }
        guard let url else { return }
        if file == nil {
            file = try? AVAudioFile(forWriting: url, settings: pcmBuffer.format.settings,
                                    commonFormat: pcmBuffer.format.commonFormat, interleaved: pcmBuffer.format.isInterleaved)
        }
        guard let file else { return }
        do {
            try file.write(from: pcmBuffer)
            frames += AVAudioFramePosition(pcmBuffer.frameLength)
        } catch {}
    }

    /// Mensajes propios de sesiones anteriores: se borran (no se acumulan).
    static func clearOld() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("radio-mine", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
    }
}

/// Reproduce mi propio mensaje grabado en el iPhone.
@MainActor
final class SelfMessagePlayer: NSObject, ObservableObject, AVAudioPlayerDelegate {
    static let shared = SelfMessagePlayer()
    @Published private(set) var playing: URL?
    private var player: AVAudioPlayer?

    func toggle(_ url: URL) {
        if playing == url {
            stop()
            return
        }
        stop()
        guard let player = try? AVAudioPlayer(contentsOf: url) else { return }
        player.delegate = self
        player.volume = 1
        player.play()
        self.player = player
        playing = url
    }

    func stop() {
        player?.stop()
        player = nil
        playing = nil
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.stop() }
    }
}

/// Botón «Escuchar mi mensaje» / «Detener».
struct SelfMessageButton: View {
    let url: URL
    @ObservedObject private var player = SelfMessagePlayer.shared

    var body: some View {
        let on = player.playing == url
        Button { player.toggle(url) } label: {
            Label(on ? "Detener" : "Escuchar mi mensaje", systemImage: on ? "stop.fill" : "play.fill")
                .font(.subheadline.weight(.bold))
                .padding(.horizontal, 14)
                .frame(minHeight: 40)
                .background(RadioPalette.green.opacity(0.25), in: Capsule())
                .overlay(Capsule().strokeBorder(RadioPalette.green, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
    }
}
