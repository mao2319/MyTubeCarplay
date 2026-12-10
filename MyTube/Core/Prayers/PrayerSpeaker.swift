import AVFoundation
import SwiftUI

/// Lee una oración en voz alta y va marcando la línea que se reza, para que el conductor
/// la siga con una mirada rápida sin soltar el volante. Usa su propio sintetizador
/// (independiente del asistente) y baja el volumen de la música mientras ora.
@MainActor
final class PrayerSpeaker: NSObject, ObservableObject {
    static let shared = PrayerSpeaker()

    @Published private(set) var current: Prayer?
    @Published private(set) var isPlaying = false
    /// Índice de la línea que se está rezando (para resaltarla y hacer scroll).
    @Published private(set) var lineIndex = 0

    private let synthesizer = AVSpeechSynthesizer()
    /// Dónde empieza cada línea dentro del texto hablado, para mapear el rango que habla el sistema.
    private var lineStarts: [Int] = []

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// true si ésta es la oración que suena ahora mismo.
    func isPlaying(_ prayer: Prayer) -> Bool { isPlaying && current?.key == prayer.key }

    /// Toca o pausa la oración. Si es otra, la cambia y empieza desde arriba.
    func toggle(_ prayer: Prayer) {
        if current?.key == prayer.key {
            if isPlaying { pause() } else { resume() }
        } else {
            play(prayer)
        }
    }

    func play(_ prayer: Prayer) {
        synthesizer.stopSpeaking(at: .immediate)
        current = prayer
        lineIndex = 0
        configureSession()

        let lines = prayer.lines
        var text = ""
        lineStarts = []
        for (index, line) in lines.enumerated() {
            lineStarts.append((text as NSString).length)
            text += line
            if index < lines.count - 1 { text += "\n" }
        }

        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = VoiceCatalog.voice(for: GameLanguage.current)
        // Un poco más pausado que el asistente: es para rezar, no para informar.
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * Float(min(1.05, max(0.72, AppSettings.shared.voiceRate * 0.82)))
        utterance.pitchMultiplier = 0.98
        // Respiro entre líneas para que se sienta como una oración.
        utterance.postUtteranceDelay = 0.2
        isPlaying = true
        synthesizer.speak(utterance)
    }

    func pause() {
        synthesizer.pauseSpeaking(at: .word)
        isPlaying = false
    }

    func resume() {
        guard current != nil else { return }
        if synthesizer.isPaused {
            configureSession()
            synthesizer.continueSpeaking()
            isPlaying = true
        } else if let current {
            play(current)
        }
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        isPlaying = false
        current = nil
        lineIndex = 0
        AudioSessionManager.configure()
    }

    private func configureSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers, .allowBluetoothA2DP])
        try? session.setActive(true)
    }

    fileprivate func mark(characterRange range: NSRange) {
        guard !lineStarts.isEmpty else { return }
        var index = 0
        for (i, start) in lineStarts.enumerated() where range.location >= start { index = i }
        if index != lineIndex { lineIndex = index }
    }

    fileprivate func finished() {
        isPlaying = false
        if let current, !current.lines.isEmpty { lineIndex = current.lines.count - 1 }
        AudioSessionManager.configure()
    }
}

extension PrayerSpeaker: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                                       willSpeakRangeOfSpeechString characterRange: NSRange,
                                       utterance: AVSpeechUtterance) {
        Task { @MainActor in self.mark(characterRange: characterRange) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.finished() }
    }
}
