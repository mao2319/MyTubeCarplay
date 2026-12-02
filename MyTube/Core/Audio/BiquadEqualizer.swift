import Foundation
import AVFoundation

/// DSP del ecualizador: cascada de filtros biquad "peaking" (RBJ Audio EQ Cookbook).
/// Se usa en tiempo real desde el MTAudioProcessingTap del reproductor de radio.
final class BiquadEqualizer: @unchecked Sendable {
    struct Coefficients: Equatable {
        var b0: Float, b1: Float, b2: Float, a1: Float, a2: Float
        static let identity = Coefficients(b0: 1, b1: 0, b2: 0, a1: 0, a2: 0)
    }

    private let lock = NSLock()
    private var settings: EqualizerSettings
    private var sampleRate: Double = 44_100
    private var channelCount = 2
    private var isFloat = true
    private var isNonInterleaved = true
    private var coefficients: [Coefficients] = []
    private var preamp: Float = 1
    /// z1, z2 por canal y banda: índice = (canal * bandas + banda) * 2
    private var state: [Float] = []

    init(settings: EqualizerSettings) {
        self.settings = settings
        rebuild()
    }

    func update(_ settings: EqualizerSettings) {
        lock.lock(); defer { lock.unlock() }
        self.settings = settings
        rebuild()
    }

    func prepare(sampleRate: Double, channels: Int, isFloat: Bool, isNonInterleaved: Bool) {
        lock.lock(); defer { lock.unlock() }
        self.sampleRate = sampleRate > 0 ? sampleRate : 44_100
        self.channelCount = max(1, channels)
        self.isFloat = isFloat
        self.isNonInterleaved = isNonInterleaved
        rebuild()
    }

    /// Llamado desde el hilo de audio. Si el lock está ocupado deja pasar el audio sin procesar.
    func process(bufferList: UnsafeMutablePointer<AudioBufferList>, frames: Int) {
        guard lock.try() else { return }
        defer { lock.unlock() }
        guard settings.isEnabled, isFloat, !coefficients.isEmpty, frames > 0 else { return }

        let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
        if isNonInterleaved {
            for (channel, buffer) in buffers.enumerated() where channel < channelCount {
                guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                processChannel(channel, data, stride: 1, frames: frames)
            }
        } else if let buffer = buffers.first, let data = buffer.mData?.assumingMemoryBound(to: Float.self) {
            let channels = min(Int(buffer.mNumberChannels), channelCount)
            for channel in 0..<channels {
                processChannel(channel, data + channel, stride: Int(buffer.mNumberChannels), frames: frames)
            }
        }
    }

    /// Procesa un arreglo (usado en pruebas).
    func process(samples: inout [Float], channel: Int = 0) {
        lock.lock(); defer { lock.unlock() }
        guard settings.isEnabled, !coefficients.isEmpty else { return }
        samples.withUnsafeMutableBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            processChannel(channel, base, stride: 1, frames: buffer.count)
        }
    }

    private func processChannel(_ channel: Int, _ data: UnsafeMutablePointer<Float>, stride: Int, frames: Int) {
        let bands = coefficients.count
        let base = channel * bands * 2
        guard base + bands * 2 <= state.count else { return }
        for frame in 0..<frames {
            var x = data[frame * stride] * preamp
            for band in 0..<bands {
                let c = coefficients[band]
                let i = base + band * 2
                let y = c.b0 * x + state[i]
                state[i] = c.b1 * x - c.a1 * y + state[i + 1]
                state[i + 1] = c.b2 * x - c.a2 * y
                x = y
            }
            data[frame * stride] = x
        }
    }

    private func rebuild() {
        let gains = settings.effectiveGains
        coefficients = zip(EqualizerSettings.frequencies, gains).map { frequency, gain in
            Self.peaking(frequency: Double(frequency), gainDB: Double(gain), q: 1.1, sampleRate: sampleRate)
        }
        preamp = powf(10, settings.preampDB / 20)
        let needed = channelCount * coefficients.count * 2
        if state.count != needed { state = Array(repeating: 0, count: needed) }
    }

    static func peaking(frequency: Double, gainDB: Double, q: Double, sampleRate: Double) -> Coefficients {
        guard gainDB != 0, frequency < sampleRate / 2 else { return .identity }
        let a = pow(10, gainDB / 40)
        let w0 = 2 * Double.pi * frequency / sampleRate
        let alpha = sin(w0) / (2 * q)
        let cosW0 = cos(w0)
        let a0 = 1 + alpha / a
        return Coefficients(
            b0: Float((1 + alpha * a) / a0),
            b1: Float((-2 * cosW0) / a0),
            b2: Float((1 - alpha * a) / a0),
            a1: Float((-2 * cosW0) / a0),
            a2: Float((1 - alpha / a) / a0)
        )
    }
}
