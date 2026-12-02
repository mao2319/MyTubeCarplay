import AVFoundation

/// Efectos de sonido sintetizados en el dispositivo (sin archivos ni derechos de terceros).
/// Ruleta con clics que se frenan, campana de acierto, zumbador, explosión "boom", redoble y fanfarria.
@MainActor
final class SoundFX {
    static let shared = SoundFX()

    enum Effect {
        case correct, wrong, tick, boom, drumroll, fanfare, whoosh, reveal
        /// Concurso: fijar respuesta, acierto y error con más dramatismo.
        case lockIn, stingCorrect, stingWrong
        /// Clics de ruleta que se frenan durante `seconds`.
        case wheelSpin(seconds: Double)
    }

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    /// Música de fondo en bucle (suspenso del concurso, mecha de la bomba).
    private let loopPlayer = AVAudioPlayerNode()
    private var currentLoop: Loop?

    /// Bucles originales sintetizados (sin música de terceros).
    enum Loop: String {
        /// Tensión de concurso: zumbido grave, latido y brillo agudo.
        case suspense
        /// Mecha encendida: chisporroteo continuo.
        case fuse
    }
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    private var cache: [String: AVAudioPCMBuffer] = [:]

    private init() {
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        engine.attach(loopPlayer)
        engine.connect(loopPlayer, to: engine.mainMixerNode, format: format)
        loopPlayer.volume = 0.55
        engine.mainMixerNode.outputVolume = 0.8
    }

    func stop() {
        stopLoop()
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

    /// Inicia un bucle de fondo (si ya suena el mismo, no hace nada).
    func startLoop(_ loop: Loop) {
        guard AppSettings.shared.soundEffects, ensureRunning(), currentLoop != loop else { return }
        loopPlayer.stop()
        let samples: [Float] = loop == .suspense ? Synth.suspense(seconds: 4.8) : Synth.fuse(seconds: 1.5)
        guard let buffer = Synth.makeBuffer(samples, format: format) else { return }
        loopPlayer.scheduleBuffer(buffer, at: nil, options: .loops, completionHandler: nil)
        loopPlayer.play()
        currentLoop = loop
    }

    func stopLoop() {
        loopPlayer.stop()
        currentLoop = nil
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
        case .lockIn: key = "lockIn"
        case .stingCorrect: key = "stingCorrect"
        case .stingWrong: key = "stingWrong"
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
        case "lockIn": samples = Synth.lockIn()
        case "stingCorrect": samples = Synth.tones([(523.3, 0.09), (659.3, 0.09), (784, 0.09), (1046.5, 0.09), (1318.5, 0.5)], wave: .triangle, gain: 0.5)
        case "stingWrong": samples = Synth.tones([(415.3, 0.22), (369.99, 0.22), (311.1, 0.22), (233.1, 0.7)], wave: .square, gain: 0.18)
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

    /// Suspenso original en bucle: zumbido grave que respira, latido doble y destellos agudos.
    static func suspense(seconds: Double) -> [Float] {
        let count = Int(seconds * rate)
        let beat = 1.2 // segundos entre latidos (≈ 50 por minuto)
        return (0..<count).map { i in
            let t = Double(i) / rate
            let breath = 0.6 + 0.4 * sin(2 * .pi * t / seconds)
            let drone = (sin(2 * .pi * 55 * t) + 0.6 * sin(2 * .pi * 82.4 * t) + 0.3 * sin(2 * .pi * 110.3 * t)) * 0.16 * breath
            let local = t.truncatingRemainder(dividingBy: beat)
            let thump1 = sin(2 * .pi * 48 * local) * exp(-local * 18)
            let second = max(0, local - 0.22)
            let thump2 = local > 0.22 ? sin(2 * .pi * 44 * second) * exp(-second * 20) * 0.7 : 0
            let shimmer = sin(2 * .pi * 1760 * t) * (0.5 + 0.5 * sin(2 * .pi * 6 * t)) * 0.012 * breath
            return Float((drone + (thump1 + thump2) * 0.55 + shimmer) * 0.8)
        }
    }

    /// Mecha encendida: chasquidos aleatorios sobre un siseo.
    static func fuse(seconds: Double) -> [Float] {
        let count = Int(seconds * rate)
        var hiss: Double = 0
        return (0..<count).map { i in
            hiss += (Double.random(in: -1...1) - hiss) * 0.6
            let crackle = Double.random(in: 0...1) > 0.9985 ? Double.random(in: -1...1) : 0
            _ = i
            return Float(hiss * 0.08 + crackle * 0.7)
        }
    }

    /// "Respuesta final": golpe grave con un brillo.
    static func lockIn() -> [Float] {
        let count = Int(0.7 * rate)
        return (0..<count).map { i in
            let t = Double(i) / rate
            let thump = sin(2 * .pi * (90 - 40 * t) * t) * exp(-t * 7)
            let ping = sin(2 * .pi * 1318.5 * t) * exp(-t * 5) * 0.25
            return Float((thump + ping) * 0.7)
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
