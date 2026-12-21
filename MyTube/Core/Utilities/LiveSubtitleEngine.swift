import AVFoundation
import NaturalLanguage
import Speech

/// Caja segura para compartir los destinos del audio entre el hilo del micrófono y el actor.
final class SinkBox: @unchecked Sendable {
    private let lock = NSLock()
    private var requests: [SFSpeechAudioBufferRecognitionRequest] = []
    private var currentLevel: Float = 0
    private var paused = false

    func setPaused(_ value: Bool) {
        lock.lock(); paused = value; lock.unlock()
    }

    func set(_ requests: [SFSpeechAudioBufferRecognitionRequest]) {
        lock.lock(); self.requests = requests; lock.unlock()
    }
    func append(_ buffer: AVAudioPCMBuffer) {
        // Volumen de la voz (RMS) para las ondas de «escuchando».
        var rms: Float = 0
        if let channel = buffer.floatChannelData?[0], buffer.frameLength > 0 {
            let count = Int(buffer.frameLength)
            var sum: Float = 0
            for i in stride(from: 0, to: count, by: 4) { sum += channel[i] * channel[i] }
            rms = (sum / Float(max(1, count / 4))).squareRoot()
        }
        lock.lock()
        let isPaused = paused
        let current = isPaused ? [] : requests
        currentLevel = isPaused ? 0 : currentLevel * 0.6 + rms * 0.4
        lock.unlock()
        current.forEach { $0.append(buffer) }
    }

    var level: Float {
        lock.lock(); defer { lock.unlock() }
        return currentLevel
    }
}

/// Traductor de conversación en vivo: escucha de corrido, detecta por turno si se habla
/// español o inglés (dos reconocedores en paralelo + NaturalLanguage), muestra subtítulos
/// en tiempo real y, al terminar cada turno, entrega el texto para traducir y leer en voz.
@MainActor
final class LiveSubtitleEngine: ObservableObject {
    /// Texto del turno actual (en vivo) y su idioma detectado.
    @Published private(set) var source = ""
    @Published private(set) var sourceLang: GameLanguage?
    /// Última traducción (la escribe la vista) y su idioma.
    @Published var translated = ""
    @Published var translatedLang: GameLanguage?
    @Published private(set) var running = false
    @Published var message = ""
    /// Leer la traducción en voz alta al terminar cada turno.
    @Published var voiceEnabled = true
    /// La app está leyendo la traducción: no escucha (si no, se traduciría a sí misma en bucle).
    @Published private(set) var speaking = false
    /// Última traducción leída: si el micrófono la capta como eco, se ignora.
    private var lastSpoken = ""
    private var speakingWatch: Task<Void, Never>?

    private let synth = AVSpeechSynthesizer()

    /// Volumen actual del micrófono (0…~0.3) para animar las ondas; 0 si no está escuchando.
    var inputLevel: Float { running ? sinks.level : 0 }

    /// Uno nuevo por sesión: el formato del micrófono puede cambiar entre usos (iPhone, Bluetooth, CarPlay).
    private var audioEngine = AVAudioEngine()
    private let sinks = SinkBox()
    private var recognizers: [GameLanguage: SFSpeechRecognizer] = [:]
    private var requests: [GameLanguage: SFSpeechAudioBufferRecognitionRequest] = [:]
    private var tasks: [GameLanguage: SFSpeechRecognitionTask] = [:]
    private var texts: [GameLanguage: String] = [:]
    private let detector = NLLanguageRecognizer()
    private var silence: Task<Void, Never>?
    private var tapInstalled = false

    /// Turnos completos por dirección (los traduce y lee la vista).
    private(set) var esSegments: AsyncStream<String>?   // español dicho → traducir a inglés
    private(set) var enSegments: AsyncStream<String>?
    private var esEmit: AsyncStream<String>.Continuation?
    private var enEmit: AsyncStream<String>.Continuation?

    func start() async {
        guard !running else { return }
        guard await Self.authorize() else {
            message = String(localized: "Activa el micrófono y el reconocimiento de voz para traducir.")
            return
        }
        reset()
        esSegments = AsyncStream { esEmit = $0 }
        enSegments = AsyncStream { enEmit = $0 }

        do {
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.playAndRecord, mode: .spokenAudio, options: [.duckOthers, .defaultToSpeaker, .allowBluetoothA2DP])
            try audio.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            message = String(localized: "No se pudo usar el micrófono.")
            return
        }

        for lang in [GameLanguage.es, .en] {
            guard let recognizer = SFSpeechRecognizer(locale: lang.locale) ?? SFSpeechRecognizer(locale: Locale(identifier: lang.fallbackLocaleIdentifier)),
                  recognizer.isAvailable else { continue }
            recognizers[lang] = recognizer
        }
        guard !recognizers.isEmpty else {
            message = String(localized: "El reconocimiento de voz no está disponible.")
            return
        }

        audioEngine = AVAudioEngine()
        let input = audioEngine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard AVAudioSession.sharedInstance().isInputAvailable, format.sampleRate > 0, format.channelCount > 0 else {
            message = String(localized: "No se pudo usar el micrófono.")
            return
        }
        input.installTap(onBus: 0, bufferSize: 2048, format: nil) { [sinks] buffer, _ in
            sinks.append(buffer)
        }
        tapInstalled = true
        startTurn()

        audioEngine.prepare()
        do { try audioEngine.start() } catch {
            message = String(localized: "No se pudo iniciar el audio.")
            return
        }
        running = true
    }

    /// Arranca (o reinicia) ambos reconocedores para un nuevo turno.
    private func startTurn() {
        for (lang, task) in tasks { task.cancel(); _ = lang }
        tasks = [:]; requests = [:]; texts = [:]
        source = ""
        for (lang, recognizer) in recognizers {
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            requests[lang] = request
            tasks[lang] = recognizer.recognitionTask(with: request) { [weak self] result, _ in
                guard let self, let result else { return }
                let text = result.bestTranscription.formattedString
                let final = result.isFinal
                Task { @MainActor in self.handle(lang, text, isFinal: final) }
            }
        }
        sinks.set(Array(requests.values))
    }

    private func handle(_ lang: GameLanguage, _ text: String, isFinal: Bool) {
        guard running, !speaking else { return }
        texts[lang] = text
        // Alguien empezó a hablar: la traducción anterior ya se leyó, se limpia la pantalla.
        if !translated.isEmpty, !text.trimmingCharacters(in: .whitespaces).isEmpty {
            translated = ""
            translatedLang = nil
        }
        guard let active = pickSpoken() else { return }
        sourceLang = active
        source = texts[active] ?? ""
        // Si hay una pausa, se cierra el turno y se traduce/lee.
        resetSilence()
    }

    /// Elige el idioma del turno: el que NaturalLanguage confirma, con desempate por longitud.
    private func pickSpoken() -> GameLanguage? {
        let candidates = texts.filter { !$0.value.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !candidates.isEmpty else { return nil }
        var best: (lang: GameLanguage, score: Int)?
        for (lang, text) in candidates {
            detector.reset(); detector.processString(text)
            let matches = detector.dominantLanguage?.rawValue.hasPrefix(lang.rawValue) ?? false
            let score = text.count + (matches ? 1_000 : 0)
            if best == nil || score > best!.score { best = (lang, score) }
        }
        return best?.lang
    }

    private func resetSilence() {
        silence?.cancel()
        silence = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.3))
            guard !Task.isCancelled else { return }
            await self?.finishTurn()
        }
    }

    /// Cierra el turno: entrega el texto a su dirección y reinicia la escucha.
    private func finishTurn() {
        guard running, let lang = sourceLang else { return }
        let text = (texts[lang] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 2, !isEcho(text) else { startTurn(); return }
        if lang == .es { esEmit?.yield(text) } else { enEmit?.yield(text) }
        startTurn()
    }

    /// ¿Es lo mismo que la app acaba de leer (captado por el micrófono)?
    private func isEcho(_ text: String) -> Bool {
        let heard = GameText.normalize(text), spoken = GameText.normalize(lastSpoken)
        guard !heard.isEmpty, !spoken.isEmpty else { return false }
        return spoken.contains(heard) || heard.contains(spoken)
    }

    func stop() {
        running = false
        speakingWatch?.cancel(); speakingWatch = nil
        speaking = false
        sinks.setPaused(false)
        silence?.cancel(); silence = nil
        if audioEngine.isRunning {
            audioEngine.stop()
            if tapInstalled { audioEngine.inputNode.removeTap(onBus: 0); tapInstalled = false }
        }
        for request in requests.values { request.endAudio() }
        for task in tasks.values { task.cancel() }
        requests = [:]; tasks = [:]; sinks.set([])
        esEmit?.finish(); enEmit?.finish(); esEmit = nil; enEmit = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func reset() {
        source = ""; translated = ""; sourceLang = nil; translatedLang = nil; texts = [:]; message = ""
    }

    /// Resultado de un turno traducido: lo muestra y, si la voz está activa, lo lee en el idioma destino.
    func didTranslateSegment(_ text: String, to lang: GameLanguage) {
        translated = text
        translatedLang = lang
        source = ""   // lo dicho ya se tradujo: se borra
        guard voiceEnabled, !text.isEmpty else { return }
        lastSpoken = text
        // Mientras lee, el micrófono no alimenta el reconocimiento; al terminar empieza un turno limpio.
        speaking = true
        sinks.setPaused(true)
        silence?.cancel()
        synth.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = VoiceCatalog.voice(for: lang) ?? AVSpeechSynthesisVoice(language: lang.fallbackLocaleIdentifier)
        synth.speak(utterance)
        speakingWatch?.cancel()
        speakingWatch = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            while let self, self.synth.isSpeaking, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(150))
            }
            // Un instante para que se apague el eco del parlante.
            try? await Task.sleep(for: .milliseconds(450))
            guard let self, !Task.isCancelled, self.running else { return }
            self.startTurn()
            self.sinks.setPaused(false)
            self.speaking = false
        }
    }

    nonisolated private static func authorize() async -> Bool {
        let speech = await withCheckedContinuation { c in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) }
        }
        guard speech == .authorized else { return false }
        return await withCheckedContinuation { c in
            AVAudioApplication.requestRecordPermission { c.resume(returning: $0) }
        }
    }
}
