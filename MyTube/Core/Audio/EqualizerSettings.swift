import Foundation

/// Ecualizador gráfico de 10 bandas (ISO, octavas).
struct EqualizerSettings: Codable, Equatable, Sendable {
    static let frequencies: [Float] = [32, 64, 125, 250, 500, 1_000, 2_000, 4_000, 8_000, 16_000]
    static let gainRange: ClosedRange<Float> = -12...12

    var isEnabled: Bool = false
    var gains: [Float] = Array(repeating: 0, count: 10)
    var presetID: String = EqualizerPreset.flat.id

    /// Pre-amplificación negativa para evitar saturación cuando se suben bandas.
    var preampDB: Float {
        guard isEnabled else { return 0 }
        return -max(0, gains.max() ?? 0) * 0.6
    }

    var effectiveGains: [Float] {
        isEnabled ? gains : Array(repeating: 0, count: Self.frequencies.count)
    }

    mutating func apply(_ preset: EqualizerPreset) {
        gains = preset.gains
        presetID = preset.id
    }

    static func label(for frequency: Float) -> String {
        frequency >= 1_000 ? "\(Int(frequency / 1_000))k" : "\(Int(frequency))"
    }
}

struct EqualizerPreset: Identifiable, Hashable, Sendable {
    let id: String
    let name: String.LocalizationValue
    let symbol: String
    let gains: [Float]

    var localizedName: String { String(localized: name) }

    static func == (lhs: EqualizerPreset, rhs: EqualizerPreset) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    static let flat       = EqualizerPreset(id: "flat", name: "Plano", symbol: "minus", gains: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
    static let road       = EqualizerPreset(id: "road", name: "Carretera", symbol: "car.fill", gains: [3, 3, 2, 0, -1, 0, 2, 3, 3, 2])
    static let bass       = EqualizerPreset(id: "bass", name: "Más graves", symbol: "speaker.wave.3.fill", gains: [6, 5, 4, 2, 0, 0, 0, 0, 0, 0])
    static let vocal      = EqualizerPreset(id: "vocal", name: "Voz", symbol: "mic.fill", gains: [-2, -1, 0, 1, 3, 4, 4, 3, 1, 0])
    static let rock       = EqualizerPreset(id: "rock", name: "Rock", symbol: "guitars.fill", gains: [5, 4, 2, 0, -1, -1, 1, 3, 4, 5])
    static let pop        = EqualizerPreset(id: "pop", name: "Pop", symbol: "music.mic", gains: [-1, 1, 3, 4, 3, 1, 0, -1, -1, -1])
    static let electronic = EqualizerPreset(id: "electronic", name: "Electrónica", symbol: "waveform", gains: [5, 4, 1, 0, -2, 1, 0, 2, 4, 5])
    static let treble     = EqualizerPreset(id: "treble", name: "Más agudos", symbol: "sparkles", gains: [0, 0, 0, 0, 0, 1, 2, 4, 5, 6])

    static let all: [EqualizerPreset] = [flat, road, bass, vocal, rock, pop, electronic, treble]
    static let customID = "custom"
}
