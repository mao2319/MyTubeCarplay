import AVFoundation
import Speech

/// Voz de los juegos: habla con AVSpeechSynthesizer y escucha con el reconocimiento de voz de Apple
/// (en el dispositivo cuando el idioma lo permite). También acepta respuestas escritas o tocadas.
@MainActor
final class VoiceEngine: NSObject, ObservableObject {
    enum Activity: Equatable { case idle, speaking, listening }

    @Published private(set) var activity: Activity = .idle
    @Published private(set) var partialTranscript = ""
    /// Nivel de la voz del usuario (0…1) para animar la esfera tipo Siri.
    @Published private(set) var level: Float = 0
    /// false si no hay permiso de micrófono/voz: el juego sigue con respuestas tocadas o escritas.
    @Published private(set) var speechAvailable = false

    private(set) var language: GameLanguage = .es
    private let synthesizer = AVSpeechSynthesizer()
    private var speakContinuation: CheckedContinuation<Void, Never>?
    private var currentUtterance: ObjectIdentifier?
    private var listenContinuation: CheckedContinuation<String?, Never>?

    /// Uno nuevo en cada escucha: el formato del micrófono cambia (iPhone, Bluetooth, CarPlay) y un motor
    /// anterior conserva el viejo; instalarle el micrófono así cierra la app.
    private var audioEngine = AVAudioEngine()
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var tapInstalled = false
    private var silenceTimer: Task<Void, Never>?
    private var timeoutTimer: Task<Void, Never>?
    private var retryTimer: Task<Void, Never>?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// `mixing`: convive con la música de otras apps (espera de la palabra clave).
    func prepare(language: GameLanguage, mixing: Bool = false) async {
        self.language = language
        recognizer = SFSpeechRecognizer(locale: language.locale)
            ?? SFSpeechRecognizer(locale: Locale(identifier: language.fallbackLocaleIdentifier))

        let speechStatus = await Self.requestSpeechAuthorization()
        let micGranted = await AVAudioApplication.requestRecordPermission()
        speechAvailable = speechStatus == .authorized && micGranted && (recognizer?.isAvailable ?? false)

        // Cancelado mientras se pedían los permisos: no volver a tomar el audio.
        guard !Task.isCancelled else { return }
        // Con la radio conectada la sesión ya está en «reproducir y grabar»: cambiarla cortaría la radio.
        guard !AudioSessionManager.radioHoldsSession else { return }
        let session = AVAudioSession.sharedInstance()
        var options: AVAudioSession.CategoryOptions = [.defaultToSpeaker, .allowBluetoothA2DP]
        if mixing { options.insert(.mixWithOthers) }
        if AudioSessionManager.mixesWithWeb { options.insert(.duckOthers) }
        // Reconfigurar una sesión ya lista produce un corte en la música: solo si algo cambió.
        if session.category != .playAndRecord || session.categoryOptions != options {
            try? session.setCategory(.playAndRecord, mode: .default, options: options)
        }
        try? session.setActive(true)
        if mixing { Self.preferPhoneMicrophone(session) }
    }

    /// Escuchar «Go» con el micrófono del carro (Bluetooth o CarPlay) pasa el audio del carro a modo
    /// llamada: la música de Spotify o la radio se oye mono y apagada. Con el micrófono del iPhone, el
    /// carro sigue en modo música (alta calidad) y la palabra clave se oye igual.
    private static func preferPhoneMicrophone(_ session: AVAudioSession) {
        guard let phoneMic = session.availableInputs?.first(where: { $0.portType == .builtInMic }) else { return }
        if session.preferredInput?.portType != .builtInMic { try? session.setPreferredInput(phoneMic) }
    }

    // MARK: - Hablar

    func speak(_ text: String) async {
        stopListening(result: nil)
        guard !text.isEmpty, !Task.isCancelled else { return }
        finishSpeaking()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = VoiceCatalog.voice(for: language)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * Float(min(1.2, max(0.8, AppSettings.shared.voiceRate)))
        utterance.postUtteranceDelay = 0.1
        activity = .speaking
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            speakContinuation = continuation
            currentUtterance = ObjectIdentifier(utterance)
            synthesizer.speak(utterance)
        }
        if activity == .speaking { activity = .idle }
    }

    fileprivate func finishSpeaking() {
        let continuation = speakContinuation
        speakContinuation = nil
        currentUtterance = nil
        continuation?.resume()
    }

    /// El aviso de una frase ya cancelada no debe dar por terminada la siguiente.
    fileprivate func finishSpeaking(_ utterance: ObjectIdentifier) {
        if utterance == currentUtterance { finishSpeaking() }
    }

    // MARK: - Escuchar

    /// Escucha una respuesta. Termina con 1,3 s de silencio tras hablar, con el tiempo límite,
    /// o cuando el usuario toca/escribe una respuesta (`submit`).
    func listen(timeout: TimeInterval = 8, useMicrophone: Bool = true) async -> String? {
        stopListening(result: nil)
        // Conversación cancelada (se cerró el asistente): no abrir el micrófono.
        guard !Task.isCancelled else { return nil }
        partialTranscript = ""
        activity = useMicrophone ? .listening : .idle
        let result = await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
            listenContinuation = continuation
            if speechAvailable && useMicrophone, !startRecognition() {
                // El micrófono aún lo tiene otro (el asistente que abrió esta pantalla, un anuncio…):
                // se reintenta enseguida en vez de esperar todo el tiempo de escucha sin oír nada.
                retryTimer = Task { [weak self] in
                    for _ in 0..<15 {
                        try? await Task.sleep(for: .milliseconds(400))
                        guard let self, !Task.isCancelled, self.listenContinuation != nil else { return }
                        if self.startRecognition() { return }
                    }
                }
            }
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
        let session = AVAudioSession.sharedInstance()
        try? session.setPreferredInput(nil)
        // Si suena música de otra app (Spotify, radio), se suelta el audio y ella sigue a su volumen normal
        // (cambiar a «solo reproducción» con la sesión activa la cortaría).
        if session.isOtherAudioPlaying && !AudioSessionManager.mixesWithWeb && !AudioSessionManager.radioHoldsSession {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
        }
        AudioSessionManager.configure()
    }

    /// Devuelve false si el micrófono no pudo arrancar (se puede reintentar).
    @discardableResult
    private func startRecognition() -> Bool {
        guard let recognizer, recognizer.isAvailable else { return false }
        // Abrir el micrófono con la sesión en «solo reproducción» cierra la app: antes se comprueba.
        let session = AVAudioSession.sharedInstance()
        guard session.category == .playAndRecord || session.category == .record, session.isInputAvailable else { return false }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .search
        request.contextualStrings = Array(GameText.optionLetters) + ["Let's Go", "Hey Go", "Go"]
        if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
        self.request = request

        audioEngine = AVAudioEngine()
        let input = audioEngine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { self.request = nil; return false }
        Self.installTap(on: input, request: request) { [weak self] value in
            Task { @MainActor in self?.level = value }
        }
        tapInstalled = true
        audioEngine.prepare()
        do {
            try audioEngine.start()
        } catch {
            input.removeTap(onBus: 0)
            tapInstalled = false
            self.request = nil
            return false
        }
        task = Self.recognize(with: recognizer, request: request) { [weak self] text, isFinal in
            Task { @MainActor in self?.handle(text: text, isFinal: isFinal) }
        }
        return true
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
        retryTimer?.cancel(); retryTimer = nil
        if audioEngine.isRunning { audioEngine.stop() }
        if tapInstalled {
            audioEngine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        request?.endAudio(); request = nil
        level = 0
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

    nonisolated private static func installTap(on input: AVAudioInputNode,
                                               request: SFSpeechAudioBufferRecognitionRequest,
                                               onLevel: @escaping @Sendable (Float) -> Void) {
        // Sin formato fijo: usa siempre el actual del micrófono.
        input.installTap(onBus: 0, bufferSize: 2048, format: nil) { buffer, _ in
            request.append(buffer)
            guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
            var sum: Float = 0
            for i in 0..<Int(buffer.frameLength) { sum += samples[i] * samples[i] }
            let rms = (sum / Float(buffer.frameLength)).squareRoot()
            onLevel(min(1, rms * 12))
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
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.finishSpeaking(id) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.finishSpeaking(id) }
    }
}
