import AVFoundation

/// Efectos de sonido sintetizados en el dispositivo (sin archivos ni derechos de terceros).
/// Ruleta con clics que se frenan, campana de acierto, zumbador, explosión "boom", redoble y fanfarria.
@MainActor
final class SoundFX {
    static let shared = SoundFX()

    enum Effect {
        case correct, wrong, tick, boom, drumroll, fanfare, whoosh, reveal
        /// Clics de ruleta que se frenan durante `seconds`.
        case wheelSpin(seconds: Double)
    }

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    private var cache: [String: AVAudioPCMBuffer] = [:]

    private init() {
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 0.8
    }

    func stop() {
        player.stop()
        if engine.isRunning { engine.stop() }
    }

    /// Reproduce el efecto y espera a que termine.
    func play(_ effect: Effect) async {
        guard AppSettings.shared.soundEffects, ensureRunning() else { return }
        switch effect {
        case .wheelSpin(let seconds):
            await spinWheel(seconds: seconds)
        default:
            guard let buffer = buffer(for: effect) else { return }
            await schedule(buffer)
        }
    }

    private func ensureRunning() -> Bool {
        if engine.isRunning { return true }
        do {
            try engine.start()
            return true
        } catch {
            return false
        }
    }

    private func schedule(_ buffer: AVAudioPCMBuffer) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            Self.schedule(buffer, on: player) { continuation.resume() }
            if !player.isPlaying { player.play() }
        }
    }

    /// Fuera del actor principal: el aviso de fin llega en un hilo de audio.
    nonisolated private static func schedule(_ buffer: AVAudioPCMBuffer, on player: AVAudioPlayerNode,
                                             completion: @escaping @Sendable () -> Void) {
        player.scheduleBuffer(buffer, at: nil, options: [], completionCallbackType: .dataPlayedBack) { _ in
            completion()
        }
    }

    private func spinWheel(seconds: Double) async {
        guard let click = buffer(for: .tick) else { return }
        var elapsed = 0.0
        var interval = 0.045
        while elapsed < seconds {
            if Task.isCancelled { return }
            player.scheduleBuffer(click, at: nil, options: [], completionHandler: nil)
            if !player.isPlaying { player.play() }
            try? await Task.sleep(for: .seconds(interval))
            elapsed += interval
            interval *= 1.09 // la ruleta se frena
        }
    }

    // MARK: - Síntesis

    private func buffer(for effect: Effect) -> AVAudioPCMBuffer? {
        let key: String
        switch effect {
        case .correct: key = "correct"
        case .wrong: key = "wrong"
        case .tick: key = "tick"
        case .boom: key = "boom"
        case .drumroll: key = "drumroll"
        case .fanfare: key = "fanfare"
        case .whoosh: key = "whoosh"
        case .reveal: key = "reveal"
        case .wheelSpin: key = "tick"
        }
        if let cached = cache[key] { return cached }
        let samples: [Float]
        switch key {
        case "correct": samples = Synth.tones([(880, 0.12), (1318.5, 0.22)], wave: .sine, gain: 0.5)
        case "wrong": samples = Synth.tones([(196, 0.18), (146.8, 0.32)], wave: .square, gain: 0.22)
        case "tick": samples = Synth.click()
        case "boom": samples = Synth.explosion()
        case "drumroll": samples = Synth.drumroll(seconds: 1.6)
        case "fanfare": samples = Synth.tones([(523.3, 0.12), (659.3, 0.12), (784, 0.12), (1046.5, 0.45)], wave: .triangle, gain: 0.45)
        case "whoosh": samples = Synth.whoosh()
        default: samples = Synth.tones([(659.3, 0.1), (987.8, 0.18)], wave: .triangle, gain: 0.4)
        }
        let buffer = Synth.makeBuffer(samples, format: format)
        cache[key] = buffer
        return buffer
    }
}

/// Generadores de audio simples (44,1 kHz, mono).
enum Synth {
    static let rate: Double = 44_100

    enum Wave { case sine, square, triangle }

    static func makeBuffer(_ samples: [Float], format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { channel.update(from: $0.baseAddress!, count: samples.count) }
        return buffer
    }

    /// Secuencia de notas con ataque y caída suaves.
    static func tones(_ notes: [(frequency: Double, duration: Double)], wave: Wave, gain: Float) -> [Float] {
        var out: [Float] = []
        for note in notes {
            let count = Int(note.duration * rate)
            for i in 0..<count {
                let t = Double(i) / rate
                let phase = 2 * Double.pi * note.frequency * t
                var value: Double
                switch wave {
                case .sine: value = sin(phase)
                case .square: value = sin(phase) >= 0 ? 1 : -1
                case .triangle: value = 2 / Double.pi * asin(sin(phase))
                }
                let attack = min(1, t / 0.008)
                let release = min(1, Double(count - i) / (0.04 * rate))
                value *= attack * release
                out.append(Float(value) * gain)
            }
        }
        return out
    }

    /// Clic seco de ruleta.
    static func click() -> [Float] {
        let count = Int(0.012 * rate)
        return (0..<count).map { i in
            let decay = exp(-Double(i) / (0.0025 * rate))
            return Float((Double.random(in: -1...1) * 0.6 + sin(2 * .pi * 2_200 * Double(i) / rate) * 0.4) * decay) * 0.7
        }
    }

    /// Explosión: ruido con caída larga más un golpe grave.
    static func explosion() -> [Float] {
        let count = Int(1.2 * rate)
        var low: Double = 0
        return (0..<count).map { i in
            let t = Double(i) / rate
            low += (Double.random(in: -1...1) - low) * 0.08 // filtro pasa-bajos
            let noise = low * exp(-t * 3.2) * 2.2
            let thump = sin(2 * .pi * (60 - 25 * t) * t) * exp(-t * 6)
            return Float(max(-1, min(1, noise + thump))) * 0.85
        }
    }

    /// Redoble de tambor que crece en intensidad.
    static func drumroll(seconds: Double) -> [Float] {
        let count = Int(seconds * rate)
        let hit = Int(0.045 * rate)
        return (0..<count).map { i in
            let t = Double(i) / rate
            let local = Double(i % hit) / rate
            let envelope = exp(-local * 70) * (0.35 + 0.65 * t / seconds)
            return Float(Double.random(in: -1...1) * envelope) * 0.6
        }
    }

    /// Barrido de aire para revelar algo.
    static func whoosh() -> [Float] {
        let count = Int(0.45 * rate)
        var low: Double = 0
        return (0..<count).map { i in
            let t = Double(i) / 0.45 / rate
            let cutoff = 0.02 + 0.25 * sin(.pi * t)
            low += (Double.random(in: -1...1) - low) * cutoff
            return Float(low * sin(.pi * t)) * 0.9
        }
    }
}
