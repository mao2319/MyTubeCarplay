import AVFoundation
import Speech

/// Voz de los juegos: habla con AVSpeechSynthesizer y escucha con el reconocimiento de voz de Apple
/// (en el dispositivo cuando el idioma lo permite). También acepta respuestas escritas o tocadas.
@MainActor
final class VoiceEngine: NSObject, ObservableObject {
    enum Activity: Equatable { case idle, speaking, listening }

    @Published private(set) var activity: Activity = .idle
    @Published private(set) var partialTranscript = ""
    /// false si no hay permiso de micrófono/voz: el juego sigue con respuestas tocadas o escritas.
    @Published private(set) var speechAvailable = false

    private(set) var language: GameLanguage = .es
    private let synthesizer = AVSpeechSynthesizer()
    private var speakContinuation: CheckedContinuation<Void, Never>?
    private var listenContinuation: CheckedContinuation<String?, Never>?

    private let audioEngine = AVAudioEngine()
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var tapInstalled = false
    private var silenceTimer: Task<Void, Never>?
    private var timeoutTimer: Task<Void, Never>?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func prepare(language: GameLanguage) async {
        self.language = language
        recognizer = SFSpeechRecognizer(locale: language.locale)
            ?? SFSpeechRecognizer(locale: Locale(identifier: language.fallbackLocaleIdentifier))

        let speechStatus = await Self.requestSpeechAuthorization()
        let micGranted = await AVAudioApplication.requestRecordPermission()
        speechAvailable = speechStatus == .authorized && micGranted && (recognizer?.isAvailable ?? false)

        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothA2DP])
        try? session.setActive(true)
    }

    // MARK: - Hablar

    func speak(_ text: String) async {
        stopListening(result: nil)
        guard !text.isEmpty else { return }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: language.localeIdentifier)
            ?? AVSpeechSynthesisVoice(language: language.fallbackLocaleIdentifier)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        utterance.postUtteranceDelay = 0.1
        activity = .speaking
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            speakContinuation = continuation
            synthesizer.speak(utterance)
        }
        if activity == .speaking { activity = .idle }
    }

    fileprivate func finishSpeaking() {
        speakContinuation?.resume()
        speakContinuation = nil
    }

    // MARK: - Escuchar

    /// Escucha una respuesta. Termina con 1,3 s de silencio tras hablar, con el tiempo límite,
    /// o cuando el usuario toca/escribe una respuesta (`submit`).
    func listen(timeout: TimeInterval = 8) async -> String? {
        stopListening(result: nil)
        partialTranscript = ""
        activity = .listening
        let result = await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
            listenContinuation = continuation
            if speechAvailable { startRecognition() }
            timeoutTimer = Task { [weak self] in
                try? await Task.sleep(for: .seconds(timeout))
                guard !Task.isCancelled else { return }
                self?.finishFromTranscript()
            }
        }
        if activity == .listening { activity = .idle }
        return result
    }

    /// Respuesta tocada o escrita en pantalla.
    func submit(_ text: String) {
        stopListening(result: text)
    }

    func stop() {
        stopListening(result: nil)
        synthesizer.stopSpeaking(at: .immediate)
        finishSpeaking()
        activity = .idle
        AudioSessionManager.configure()
    }

    private func startRecognition() {
        guard let recognizer, recognizer.isAvailable else { return }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .search
        request.contextualStrings = Array(GameText.optionLetters)
        if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
        self.request = request

        let input = audioEngine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return }
        Self.installTap(on: input, format: format, request: request)
        tapInstalled = true
        audioEngine.prepare()
        do {
            try audioEngine.start()
        } catch {
            return
        }
        task = Self.recognize(with: recognizer, request: request) { [weak self] text, isFinal in
            Task { @MainActor in self?.handle(text: text, isFinal: isFinal) }
        }
    }

    private func handle(text: String?, isFinal: Bool) {
        guard listenContinuation != nil, let text, !text.isEmpty else { return }
        partialTranscript = text
        silenceTimer?.cancel()
        if isFinal {
            stopListening(result: text)
            return
        }
        silenceTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.3))
            guard !Task.isCancelled else { return }
            self?.finishFromTranscript()
        }
    }

    private func finishFromTranscript() {
        let text = partialTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        stopListening(result: text.isEmpty ? nil : text)
    }

    private func stopListening(result: String?) {
        silenceTimer?.cancel(); silenceTimer = nil
        timeoutTimer?.cancel(); timeoutTimer = nil
        if audioEngine.isRunning { audioEngine.stop() }
        if tapInstalled {
            audioEngine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        request?.endAudio(); request = nil
        task?.cancel(); task = nil
        if let continuation = listenContinuation {
            listenContinuation = nil
            continuation.resume(returning: result)
        }
    }

    // MARK: - Ayudantes fuera del actor principal (los callbacks llegan en hilos de audio)

    nonisolated private static func requestSpeechAuthorization() async -> SFSpeechRecognizerAuthorizationStatus {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
    }

    nonisolated private static func installTap(on input: AVAudioInputNode, format: AVAudioFormat,
                                               request: SFSpeechAudioBufferRecognitionRequest) {
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }
    }

    nonisolated private static func recognize(with recognizer: SFSpeechRecognizer,
                                              request: SFSpeechAudioBufferRecognitionRequest,
                                              onResult: @escaping @Sendable (String?, Bool) -> Void) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, _ in
            onResult(result?.bestTranscription.formattedString, result?.isFinal ?? false)
        }
    }
}

extension VoiceEngine: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.finishSpeaking() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.finishSpeaking() }
    }
}
