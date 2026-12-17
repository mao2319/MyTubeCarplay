import Foundation
import UserNotifications

/// Alarma tipo Reloj de Apple: hora, nombre, repetición por días y activa o no.
struct Alarm: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var hour: Int
    var minute: Int
    var label: String = ""
    /// Días que se repite (1 = domingo … 7 = sábado, como Calendar). Vacío: una sola vez.
    var weekdays: Set<Int> = []
    var enabled = true
    /// Las de una sola vez: cuándo suenan. Pasada esa hora se apagan solas (como en el Reloj de Apple).
    var oneShotDate: Date?

    var time: DateComponents { DateComponents(hour: hour, minute: minute) }

    /// Próxima vez que suena (para ordenar y decir «suena en 7 horas»).
    func nextFire(after date: Date = Date(), calendar: Calendar = .current) -> Date? {
        if weekdays.isEmpty {
            return calendar.nextDate(after: date, matching: time, matchingPolicy: .nextTime)
        }
        return weekdays.compactMap { day in
            calendar.nextDate(after: date, matching: DateComponents(hour: hour, minute: minute, weekday: day), matchingPolicy: .nextTime)
        }.min()
    }

    func timeText(_ lang: GameLanguage) -> String {
        let date = Calendar.current.date(from: DateComponents(year: 2000, month: 1, day: 1, hour: hour, minute: minute)) ?? Date()
        return date.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(lang.locale))
    }

    /// «Todos los días», «Entre semana», «Fines de semana», «lun, mié» o «Una vez».
    func repeatText(_ lang: GameLanguage) -> String {
        if weekdays.isEmpty { return lang.t("Una vez", "Once") }
        if weekdays.count == 7 { return lang.t("Todos los días", "Every day") }
        if weekdays == [2, 3, 4, 5, 6] { return lang.t("Entre semana", "Weekdays") }
        if weekdays == [1, 7] { return lang.t("Fines de semana", "Weekends") }
        var calendar = Calendar.current
        calendar.locale = lang.locale
        let names = calendar.shortWeekdaySymbols
        return weekdays.sorted { ($0 + 5) % 7 < ($1 + 5) % 7 }.map { names[$0 - 1] }.joined(separator: ", ")
    }
}

/// Guarda las alarmas y las programa como notificaciones con el tono de alarma (máx. 30 s por aviso;
/// las de una sola vez se repiten cada minuto hasta 3 veces si no se detienen).
@MainActor
final class AlarmStore: ObservableObject {
    static let shared = AlarmStore()
    static let category = "letsgo.alarm"
    static let snoozeAction = "letsgo.alarm.snooze"
    static let stopAction = "letsgo.alarm.stop"
    static let snoozeMinutes = 9
    private static let key = "alarms.v1"

    @Published private(set) var alarms: [Alarm] = []
    @Published private(set) var permissionDenied = false

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode([Alarm].self, from: data) {
            alarms = saved
        }
    }

    var sorted: [Alarm] { alarms.sorted { ($0.hour, $0.minute) < ($1.hour, $1.minute) } }

    /// La próxima que va a sonar.
    var next: (alarm: Alarm, date: Date)? {
        let now = Date()
        return alarms
            .filter { alarm in alarm.enabled && (alarm.oneShotDate.map { date in date > now } ?? true) }
            .compactMap { alarm in alarm.nextFire().map { date in (alarm, date) } }
            .min { a, b in a.1 < b.1 }
            .map { pair in (alarm: pair.0, date: pair.1) }
    }

    @discardableResult
    func add(_ alarm: Alarm) async -> Alarm {
        var alarm = alarm
        alarm.oneShotDate = alarm.weekdays.isEmpty && alarm.enabled ? alarm.nextFire() : nil
        alarms.removeAll { $0.id == alarm.id }
        alarms.append(alarm)
        await save()
        return alarm
    }

    func update(_ alarm: Alarm) async { await add(alarm) }

    func toggle(_ id: UUID, on: Bool) async {
        guard let index = alarms.firstIndex(where: { $0.id == id }) else { return }
        alarms[index].enabled = on
        alarms[index].oneShotDate = on && alarms[index].weekdays.isEmpty ? alarms[index].nextFire() : nil
        await save()
    }

    /// Apaga las de una sola vez que ya sonaron.
    private func retireFired() {
        let now = Date()
        for index in alarms.indices where alarms[index].enabled && alarms[index].weekdays.isEmpty {
            if let date = alarms[index].oneShotDate, date <= now { alarms[index].enabled = false }
        }
    }

    func delete(_ id: UUID) async {
        alarms.removeAll { $0.id == id }
        await save()
    }

    func deleteAll() async {
        alarms = []
        await save()
    }

    /// Pospone la alarma que acaba de sonar.
    func snooze(label: String) async {
        let content = Self.content(title: label.isEmpty ? GameLanguage.current.t("Alarma", "Alarm") : label)
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(Self.snoozeMinutes * 60), repeats: false)
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "alarm-snooze-\(UUID().uuidString)",
                                                                              content: content, trigger: trigger))
    }

    /// Detiene las repeticiones pendientes de esa alarma (el aviso de cada minuto).
    func stopRepeats(of alarmId: String) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        let today = Date()
        let ids = pending.filter { request in
            guard request.identifier.hasPrefix("alarm-\(alarmId)-again-"),
                  let trigger = request.trigger as? UNCalendarNotificationTrigger, !trigger.repeats,
                  let fire = trigger.nextTriggerDate() else { return false }
            return fire.timeIntervalSince(today) < 5 * 60
        }.map(\.identifier)
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    // MARK: - Programación

    private func save() async {
        if let data = try? JSONEncoder().encode(alarms) { UserDefaults.standard.set(data, forKey: Self.key) }
        await reschedule()
    }

    func reschedule() async {
        retireFired()
        if let data = try? JSONEncoder().encode(alarms) { UserDefaults.standard.set(data, forKey: Self.key) }
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix("alarm-") && !$0.hasPrefix("alarm-snooze-") })
        let active = alarms.filter(\.enabled)
        guard !active.isEmpty else { return }
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        permissionDenied = !granted
        guard granted else { return }
        center.setNotificationCategories(await Self.categories(merging: center))
        for alarm in active {
            let title = alarm.label.isEmpty ? GameLanguage.current.t("Alarma", "Alarm") : alarm.label
            // Aviso principal y, en las de una sola vez, dos repeticiones (1 y 2 min después) por si no se detiene.
            // En las que se repiten por días no: iOS no deja cancelar una sola ocurrencia, y detenerlas las borraría
            // para las semanas siguientes.
            for offset in 0..<(alarm.weekdays.isEmpty ? 3 : 1) {
                var base = alarm.time
                let total = alarm.hour * 60 + alarm.minute + offset
                base.hour = (total / 60) % 24
                base.minute = total % 60
                let days: [Int?] = alarm.weekdays.isEmpty ? [nil] : alarm.weekdays.sorted().map { Optional($0) }
                for day in days {
                    var components = base
                    // Si la repetición pasa de medianoche, cae al día siguiente.
                    if let day { components.weekday = total >= 24 * 60 ? day % 7 + 1 : day }
                    let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: !alarm.weekdays.isEmpty)
                    let suffix = offset == 0 ? "main" : "again-\(offset)"
                    let id = "alarm-\(alarm.id.uuidString)-\(suffix)-\(day ?? 0)"
                    var content = Self.content(title: title)
                    content = Self.tagged(content, alarm: alarm)
                    try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
                }
            }
        }
    }

    private static func content(title: String) -> UNMutableNotificationContent {
        let lang = GameLanguage.current
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = lang.t("Toca para detenerla o mantén presionado para posponer \(snoozeMinutes) minutos.",
                              "Tap to stop it, or press and hold to snooze \(snoozeMinutes) minutes.")
        content.sound = UNNotificationSound(named: UNNotificationSoundName("alarm.wav"))
        content.categoryIdentifier = category
        content.interruptionLevel = .timeSensitive
        return content
    }

    private static func tagged(_ content: UNMutableNotificationContent, alarm: Alarm) -> UNMutableNotificationContent {
        content.userInfo = ["alarm": alarm.id.uuidString, "label": alarm.label]
        return content
    }

    private static func categories(merging center: UNUserNotificationCenter) async -> Set<UNNotificationCategory> {
        let lang = GameLanguage.current
        let alarm = UNNotificationCategory(
            identifier: category,
            actions: [
                UNNotificationAction(identifier: snoozeAction, title: lang.t("Posponer \(snoozeMinutes) min", "Snooze \(snoozeMinutes) min"), options: []),
                UNNotificationAction(identifier: stopAction, title: lang.t("Detener", "Stop"), options: [.destructive]),
            ],
            intentIdentifiers: [], options: [.customDismissAction])
        var all = await center.notificationCategories()
        all = all.filter { $0.identifier != category }
        all.insert(alarm)
        return all
    }
}

// MARK: - Voz

/// «Pon una alarma a las 6 y media», «despiértame a las 5 de la mañana todos los días», «alarma en 20 minutos»,
/// «quita la alarma de las 6», «borra todas las alarmas», «¿qué alarmas tengo?», «set an alarm for 7 am».
enum AlarmCommand: Equatable {
    case set(hour: Int, minute: Int, weekdays: Set<Int>, label: String)
    case setIn(minutes: Int)
    case delete(hour: Int, minute: Int?)
    case deleteAll
    case list
    case missingTime

    static func parse(_ spoken: String, now: Date = Date(), calendar: Calendar = .current) -> AlarmCommand? {
        let text = GameText.normalize(spoken)
        let padded = " \(text) "
        let mentionsAlarm = ["alarma", "alarmas", "despiertame", "despertador", "levantame", "alarm", "alarms", "wake me"]
            .contains { padded.contains(" \($0) ") || padded.contains(" \($0)") }
        guard mentionsAlarm else { return nil }

        let deleting = ["quita", "quitar", "borra", "borrar", "elimina", "eliminar", "cancela", "cancelar", "apaga", "desactiva",
                        "delete", "remove", "cancel", "turn off"].contains { padded.contains(" \($0) ") }
        if deleting, ["todas", "todas las alarmas", "all", "all alarms"].contains(where: { padded.contains(" \($0) ") }) { return .deleteAll }
        if ["que alarmas", "cuales alarmas", "mis alarmas", "tengo alarmas", "what alarms", "my alarms", "list alarms"].contains(where: { text.contains($0) }) {
            return .list
        }
        if let minutes = relativeMinutes(text) { return deleting ? nil : .setIn(minutes: minutes) }
        guard let parsed = clock(text) else {
            // Sin hora: «pon una alarma» pregunta la hora; «abre las alarmas» o «apaga la alarma» no son una orden aquí
            // (abren la pantalla de Alarmas). Borrar sin hora solo con «todas».
            let creating = ["pon", "ponme", "programa", "programame", "crea", "agrega", "configura", "nueva", "despiertame", "levantame",
                            "set", "create", "add", "new", "wake"].contains { padded.contains(" \($0) ") }
            return creating && !deleting ? .missingTime : nil
        }
        let (hour12, minute, parsedPeriod) = parsed
        var period = parsedPeriod
        // «Despiértame a las 6» es de mañana, salvo que diga «de la tarde».
        if period == nil, hour12 <= 12, ["despiertame", "levantame", "wake me"].contains(where: { text.contains($0) }) { period = .am }
        let hour = resolveHour(hour12, minute: minute, period: period, now: now, calendar: calendar)
        if deleting { return .delete(hour: hour, minute: minute) }
        return .set(hour: hour, minute: minute, weekdays: weekdays(text), label: label(spoken))
    }

    /// «en 20 minutos», «en una hora», «en hora y media», «in 10 minutes».
    static func relativeMinutes(_ text: String) -> Int? {
        let padded = " \(text) "
        guard let range = padded.range(of: " en ") ?? padded.range(of: " in ") else { return nil }
        let after = padded[range.upperBound...].split(separator: " ").map(String.init)
        if after.starts(with: ["hora", "y", "media"]) || after.starts(with: ["una", "hora", "y", "media"]) { return 90 }
        if after.starts(with: ["media", "hora"]) || after.starts(with: ["half", "an", "hour"]) { return 30 }
        var numberWords: [String] = []
        for word in after {
            if NumberWords.isNumberWord(word) || Int(word) != nil || word == "y" { numberWords.append(word) } else {
                guard !numberWords.isEmpty, let value = NumberWords.value(of: numberWords) else {
                    if ["hora", "hour", "an"].contains(word), numberWords.isEmpty { return word == "an" ? nil : 60 }
                    return nil
                }
                if word.hasPrefix("minuto") || word.hasPrefix("minute") { return Int(value) }
                if word.hasPrefix("hora") || word.hasPrefix("hour") { return Int(value * 60) }
                return nil
            }
        }
        return nil
    }

    enum Period { case am, pm }

    /// Hora dicha: «6:30», «6 30», «6 y media», «7 y cuarto», «las 8 menos cuarto», «seis y diez», «7 am», «5 de la tarde».
    static func clock(_ text: String) -> (Int, Int, Period?)? {
        var words = text.split(separator: " ").map(String.init)
        func isNumber(_ word: String) -> Bool { Int(word) != nil || NumberWords.isNumberWord(word) }
        // «6:30» llega como «6 30» tras normalizar. La hora va tras «a las», «para la», «at», «for» seguidos de un número
        // («quita la alarma de las 6»: el primer «la» no es la hora), o es el primer número en cifras.
        let markers: Set<String> = ["las", "la", "at", "for"]
        if let start = words.indices.first(where: { markers.contains(words[$0]) && $0 + 1 < words.count && isNumber(words[$0 + 1]) }) {
            words.removeFirst(start + 1)
        } else if let start = words.firstIndex(where: { Int($0) != nil }) {
            words.removeFirst(start)
        } else {
            return nil
        }
        guard let first = words.first else { return nil }
        let hourValue: Int
        if let digits = Int(first) { hourValue = digits } else if NumberWords.isNumberWord(first), let value = NumberWords.value(of: [first]) {
            hourValue = Int(value)
        } else { return nil }
        guard (0...23).contains(hourValue) else { return nil }
        var hour = hourValue
        var minute = 0
        var rest = Array(words.dropFirst())
        if let next = rest.first, let m = Int(next), (0...59).contains(m) {
            minute = m
            rest.removeFirst()
        } else if rest.first == "y" || rest.first == "con", rest.count > 1 {
            if rest[1] == "media" { minute = 30; rest.removeFirst(2) }
            else if rest[1] == "cuarto" { minute = 15; rest.removeFirst(2) }
            else {
                var minuteWords: [String] = []
                for word in rest.dropFirst() where NumberWords.isNumberWord(word) || Int(word) != nil || word == "y" {
                    minuteWords.append(word)
                }
                if let value = NumberWords.value(of: minuteWords.filter { $0 != "y" || minuteWords.count > 1 }), (0...59).contains(Int(value)) {
                    minute = Int(value)
                }
            }
        } else if rest.first == "menos", rest.count > 1 {
            let back = rest[1] == "cuarto" ? 15 : (Int(rest[1]) ?? NumberWords.value(of: [rest[1]]).map(Int.init) ?? 0)
            hour = (hour + 23) % 24
            minute = 60 - back
        } else if rest.first == "thirty" { minute = 30 } else if let next = rest.first, NumberWords.isNumberWord(next),
                  let value = NumberWords.value(of: Array(rest.prefix(2)).filter(NumberWords.isNumberWord)), (1...59).contains(Int(value)) {
            minute = Int(value)
        }
        let padded = " \(text) "
        var period: Period?
        if [" am ", " a m ", " de la manana ", " de la mañana ", " en la mañana ", " en la manana ", " de la madrugada ", " in the morning "].contains(where: padded.contains) { period = .am }
        if [" pm ", " p m ", " de la tarde ", " de la noche ", " in the evening ", " at night ", " tonight "].contains(where: padded.contains) { period = .pm }
        if hour > 12 { period = nil }
        return (hour, minute, period)
    }

    /// Sin «de la mañana/tarde», la próxima vez que llegue esa hora (6 a las 14:00 → 18:00; 6 a las 22:00 → 6:00).
    static func resolveHour(_ hour: Int, minute: Int, period: Period?, now: Date, calendar: Calendar) -> Int {
        switch period {
        case .am: return hour == 12 ? 0 : hour
        case .pm: return hour == 12 ? 12 : hour + 12
        case nil:
            guard hour >= 1, hour <= 12 else { return hour }
            let candidates = [hour % 12, hour % 12 + 12]
            let soonest = candidates.min { a, b in
                let da = calendar.nextDate(after: now, matching: DateComponents(hour: a, minute: minute), matchingPolicy: .nextTime) ?? .distantFuture
                let db = calendar.nextDate(after: now, matching: DateComponents(hour: b, minute: minute), matchingPolicy: .nextTime) ?? .distantFuture
                return da < db
            }
            return soonest ?? hour
        }
    }

    static func weekdays(_ text: String) -> Set<Int> {
        let padded = " \(text) "
        if ["todos los dias", "cada dia", "diario", "diaria", "every day", "daily"].contains(where: { padded.contains(" \($0) ") }) { return Set(1...7) }
        if ["entre semana", "de lunes a viernes", "dias de semana", "weekdays", "every weekday"].contains(where: { padded.contains(" \($0) ") }) {
            return [2, 3, 4, 5, 6]
        }
        if ["fines de semana", "fin de semana", "weekends", "weekend"].contains(where: { padded.contains(" \($0) ") }) { return [1, 7] }
        let names: [(String, Int)] = [("domingos", 1), ("lunes", 2), ("martes", 3), ("miercoles", 4), ("jueves", 5), ("viernes", 6), ("sabados", 7),
                                      ("domingo", 1), ("sabado", 7), ("sundays", 1), ("mondays", 2), ("tuesdays", 3), ("wednesdays", 4),
                                      ("thursdays", 5), ("fridays", 6), ("saturdays", 7)]
        guard padded.contains(" los ") || padded.contains(" cada ") || padded.contains(" on ") || padded.contains(" every ") else { return [] }
        return Set(names.filter { padded.contains(" \($0.0) ") }.map(\.1))
    }

    /// «… para ir al gimnasio» / «… que diga pastillas» / «… called gym».
    static func label(_ spoken: String) -> String {
        let lower = spoken.lowercased()
        for marker in [" que diga ", " llamada ", " con el nombre ", " para ir a ", " para ", " called ", " labeled ", " to "] {
            if let range = lower.range(of: marker, options: .backwards) {
                let candidate = spoken[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
                // «para las 6» es la hora, no el nombre.
                let normalized = GameText.normalize(candidate)
                if candidate.isEmpty || normalized.hasPrefix("las ") || normalized.hasPrefix("la ") || Int(normalized.prefix(1)) != nil { continue }
                return String(candidate.prefix(40)).capitalizedFirst
            }
        }
        return ""
    }
}

@MainActor
enum AlarmAssistant {
    static func respond(to spoken: String, _ lang: GameLanguage) async -> String? {
        guard let command = AlarmCommand.parse(spoken) else { return nil }
        let store = AlarmStore.shared
        switch command {
        case .set(let hour, let minute, let weekdays, let label):
            let alarm = await store.add(Alarm(hour: hour, minute: minute, label: label, weekdays: weekdays))
            if store.permissionDenied { return deniedText(lang) }
            return lang.t("Listo, alarma \(describe(alarm, lang)). \(until(alarm, lang))",
                          "Done, alarm \(describe(alarm, lang)). \(until(alarm, lang))")
        case .setIn(let minutes):
            let date = Date().addingTimeInterval(TimeInterval(minutes * 60))
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            let alarm = await store.add(Alarm(hour: parts.hour ?? 0, minute: parts.minute ?? 0))
            if store.permissionDenied { return deniedText(lang) }
            return lang.t("Listo, alarma a las \(alarm.timeText(lang)), en \(minutes) minutos.",
                          "Done, alarm at \(alarm.timeText(lang)), in \(minutes) minutes.")
        case .delete(let hour, let minute):
            let matches = store.alarms.filter { $0.hour == hour && (minute == nil || $0.minute == minute) }
            guard !matches.isEmpty else {
                return lang.t("No tienes una alarma a esa hora.", "You don't have an alarm at that time.")
            }
            for alarm in matches { await store.delete(alarm.id) }
            return lang.t("Quité la alarma de las \(matches[0].timeText(lang)).", "Removed the \(matches[0].timeText(lang)) alarm.")
        case .deleteAll:
            let count = store.alarms.count
            await store.deleteAll()
            return count == 0 ? lang.t("No tenías alarmas.", "You had no alarms.")
                              : lang.t("Quité todas tus alarmas.", "Removed all your alarms.")
        case .list:
            let active = store.sorted.filter(\.enabled)
            guard !active.isEmpty else { return lang.t("No tienes alarmas activas.", "You have no active alarms.") }
            let list = active.prefix(5).map { describe($0, lang) }.joined(separator: "; ")
            return lang.t("Tienes \(active.count) \(active.count == 1 ? "alarma" : "alarmas"): \(list).",
                          "You have \(active.count) \(active.count == 1 ? "alarm" : "alarms"): \(list).")
        case .missingTime:
            return lang.t("¿A qué hora? Dilo así: pon una alarma a las 6 y media de la mañana.",
                          "What time? Say it like this: set an alarm for 6:30 am.")
        }
    }

    static func describe(_ alarm: Alarm, _ lang: GameLanguage) -> String {
        var text = lang.t("a las ", "at ") + alarm.timeText(lang)
        if !alarm.weekdays.isEmpty { text += ", " + alarm.repeatText(lang).lowercased() }
        if !alarm.label.isEmpty { text += ", «\(alarm.label)»" }
        return text
    }

    static func until(_ alarm: Alarm, _ lang: GameLanguage) -> String {
        guard let next = alarm.nextFire() else { return "" }
        let minutes = Int(next.timeIntervalSinceNow / 60)
        let hours = minutes / 60, rest = minutes % 60
        if hours == 0 { return lang.t("Suena en \(max(1, rest)) minutos.", "It rings in \(max(1, rest)) minutes.") }
        return rest == 0 ? lang.t("Suena en \(hours) horas.", "It rings in \(hours) hours.")
                         : lang.t("Suena en \(hours) horas y \(rest) minutos.", "It rings in \(hours) hours and \(rest) minutes.")
    }

    private static func deniedText(_ lang: GameLanguage) -> String {
        lang.t("Guardé la alarma, pero no puede sonar: activa las notificaciones de la app en Ajustes.",
               "I saved the alarm, but it can't ring: turn on the app's notifications in Settings.")
    }
}
