import SwiftUI
import UserNotifications

struct Reminder: Identifiable, Codable, Equatable {
    var id = UUID()
    var text: String
    var date: Date?
    var done = false
}

/// Lista de recordatorios con control por voz. Si tienen hora, agenda una notificación local.
@MainActor
final class RemindersStore: ObservableObject {
    @Published private(set) var items: [Reminder] { didSet { save() } }
    @Published private(set) var listening = false
    @Published private(set) var message = ""

    let voice = VoiceEngine()
    private let key = "reminders.items"
    private var voiceTask: Task<Void, Never>?
    private var lang: GameLanguage { .current }

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([Reminder].self, from: data) {
            items = saved
        } else {
            items = []
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) { UserDefaults.standard.set(data, forKey: key) }
    }

    func add(text: String, date: Date?) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let reminder = Reminder(text: clean, date: date)
        items.insert(reminder, at: 0)
        if let date, date > Date() { schedule(reminder) }
    }

    func toggle(_ reminder: Reminder) {
        guard let i = items.firstIndex(of: reminder) else { return }
        items[i].done.toggle()
    }

    func delete(at offsets: IndexSet) {
        for i in offsets { cancel(items[i]) }
        items.remove(atOffsets: offsets)
    }

    // MARK: - Notificaciones

    private func schedule(_ reminder: Reminder) {
        guard let date = reminder.date else { return }
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "Lets Go"
            content.body = reminder.text
            content.sound = .default
            let interval = max(1, date.timeIntervalSinceNow)
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            center.add(UNNotificationRequest(identifier: reminder.id.uuidString, content: content, trigger: trigger))
        }
    }

    private func cancel(_ reminder: Reminder) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [reminder.id.uuidString])
    }

    // MARK: - Voz

    func toggleVoice() { listening ? stopVoice() : startVoice() }

    func startVoice() {
        guard voiceTask == nil else { return }
        listening = true
        voiceTask = Task { [weak self] in
            guard let self else { return }
            await self.voice.prepare(language: self.lang)
            guard self.voice.speechAvailable else {
                self.message = self.lang.t("Sin permiso de micrófono.", "No microphone permission.")
                self.listening = false
                return
            }
            await self.voice.speak(self.lang.t("Dime qué quieres recordar.", "Tell me what to remind you."))
            while !Task.isCancelled {
                let heard = await self.voice.listen(timeout: 20)
                guard !Task.isCancelled else { return }
                if let heard, !heard.isEmpty { await self.handle(heard) }
            }
        }
    }

    func stopVoice() {
        voiceTask?.cancel()
        voiceTask = nil
        listening = false
        voice.stop()
    }

    private func handle(_ heard: String) async {
        var text = heard
        let lower = GameText.normalize(heard)
        if ["para", "listo", "cancelar", "stop", "done"].contains(lower) { stopVoice(); return }

        // Quita el "recuérdame …".
        for prefix in ["recuerdame que", "recuerdame", "recordar", "remind me to", "remind me"] {
            if lower.hasPrefix(prefix) {
                text = String(heard.dropFirst(min(heard.count, prefix.count))).trimmingCharacters(in: .whitespaces)
                break
            }
        }
        let date = Self.parseDate(from: lower)
        add(text: text, date: date)
        if let date {
            let whenText = date.formatted(date: .omitted, time: .shortened)
            await voice.speak(lang.t("Listo, te recuerdo a las \(whenText).", "Okay, I'll remind you at \(whenText)."))
        } else {
            await voice.speak(lang.t("Anotado.", "Noted."))
        }
    }

    /// "en 10 minutos", "en 2 horas", "en una hora".
    static func parseDate(from text: String) -> Date? {
        let words: [String: Int] = ["un": 1, "una": 1, "uno": 1, "dos": 2, "tres": 3, "cuatro": 4, "cinco": 5,
                                    "diez": 10, "quince": 15, "veinte": 20, "treinta": 30, "media": 30]
        let pattern = #"en\s+(\d+|un|una|uno|dos|tres|cuatro|cinco|diez|quince|veinte|treinta|media)\s+(minuto|minutos|hora|horas)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let numRange = Range(match.range(at: 1), in: text),
              let unitRange = Range(match.range(at: 2), in: text) else { return nil }
        let numText = String(text[numRange])
        let amount = Int(numText) ?? words[numText] ?? 1
        let unit = String(text[unitRange])
        let seconds = unit.hasPrefix("hora") ? amount * 3600 : amount * 60
        return Date().addingTimeInterval(TimeInterval(seconds))
    }
}

struct RemindersView: View {
    @StateObject private var store = RemindersStore()
    @State private var newText = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                TextField("Nuevo recordatorio", text: $newText)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { addTyped() }
                Button { addTyped() } label: { Image(systemName: "plus.circle.fill").font(.title2) }
                    .disabled(newText.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding()

            Button { store.toggleVoice() } label: {
                Label(store.listening ? "Escuchando… di qué recordar" : "Agregar con la voz",
                      systemImage: store.listening ? "waveform.circle.fill" : "mic.circle")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(store.listening ? Color.accentColor : .secondary)
            }
            if !store.message.isEmpty {
                Text(store.message).font(.footnote).foregroundStyle(.secondary).padding(.top, 4)
            }

            if store.items.isEmpty {
                ContentUnavailableView("Sin recordatorios", systemImage: "checklist",
                                       description: Text("Agrega con el botón o con la voz."))
                    .padding(.top, 30)
                Spacer()
            } else {
                List {
                    ForEach(store.items) { reminder in
                        Button { store.toggle(reminder) } label: {
                            HStack {
                                Image(systemName: reminder.done ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(reminder.done ? Color.green : Color.secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(reminder.text).strikethrough(reminder.done).foregroundStyle(.primary)
                                    if let date = reminder.date {
                                        Text(date.formatted(date: .abbreviated, time: .shortened))
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                    .onDelete { store.delete(at: $0) }
                }
                .listStyle(.plain)
            }
        }
        .onAppear { HomeAssistant.shared.suspend() }
        .onDisappear { store.stopVoice(); HomeAssistant.shared.resume() }
    }

    private func addTyped() {
        store.add(text: newText, date: nil)
        newText = ""
    }
}
