import CoreLocation
import EventKit
import Foundation

/// Utilidades que responden directo por voz desde el inicio, el mapa o CarPlay (sin abrir la pantalla):
/// reloj mundial, recordatorios, calendario y brújula. Calculadora, tiempo, gastos y alarmas tienen su propio asistente.
@MainActor
enum UtilityVoice {
    static func respond(to spoken: String, _ lang: GameLanguage) async -> String? {
        let text = GameText.normalize(spoken)
        if let place = worldTimePlace(text) { return await worldTime(place, lang) }
        if let reminder = reminderText(spoken) { return addReminder(reminder, lang) }
        if let day = agendaDay(text) { return await agenda(day: day, lang) }
        if isHeadingQuestion(text) { return heading(lang) }
        return nil
    }

    // MARK: - Reloj mundial

    /// «¿Qué hora es en Tokio?», «hora en Madrid», «what time is it in London».
    static func worldTimePlace(_ text: String) -> String? {
        for trigger in ["que hora es en ", "hora en ", "what time is it in ", "time in "] {
            if let range = text.range(of: trigger) {
                let place = text[range.upperBound...].trimmingCharacters(in: .whitespaces)
                if !place.isEmpty, !["casa", "home"].contains(place) { return place }
            }
        }
        return nil
    }

    private static func worldTime(_ place: String, _ lang: GameLanguage) async -> String {
        let placemark = try? await CLGeocoder().geocodeAddressString(place).first
        guard let zone = placemark?.timeZone else {
            return lang.t("No encontré la hora de «\(place)».", "I couldn't find the time in “\(place)”.")
        }
        var style = Date.FormatStyle(date: .omitted, time: .shortened).locale(lang.locale)
        style.timeZone = zone
        let name = placemark?.locality ?? placemark?.country ?? place.capitalized
        let time = Date().formatted(style)
        let diff = (zone.secondsFromGMT() - TimeZone.current.secondsFromGMT()) / 3600
        let offset = diff == 0 ? lang.t("la misma hora que aquí", "the same time as here")
            : diff > 0 ? lang.t("\(diff) horas más que aquí", "\(diff) hours ahead of here")
                       : lang.t("\(-diff) horas menos que aquí", "\(-diff) hours behind here")
        return lang.t("En \(name) son las \(time), \(offset).", "In \(name) it's \(time), \(offset).")
    }

    // MARK: - Recordatorios

    /// «Recuérdame comprar leche en 20 minutos» → «comprar leche en 20 minutos».
    static func reminderText(_ spoken: String) -> String? {
        let normalized = GameText.normalize(spoken)
        for prefix in ["recuerdame que ", "recuerdame ", "remind me to ", "remind me "] where normalized.hasPrefix(prefix) {
            let words = spoken.split(separator: " ")
            let drop = prefix.split(separator: " ").count
            let rest = words.dropFirst(drop).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            return rest.isEmpty ? nil : rest
        }
        return nil
    }

    private static func addReminder(_ text: String, _ lang: GameLanguage) -> String {
        let date = RemindersStore.parseDate(from: GameText.normalize(text))
        // Sin «en 10 minutos» en el texto guardado.
        let clean = text.replacingOccurrences(of: #"\s+(en|in)\s+(\d+|\w+)\s+(minutos?|horas?|minutes?|hours?)\s*$"#,
                                              with: "", options: [.regularExpression, .caseInsensitive])
        RemindersStore().add(text: clean.capitalizedFirst, date: date)
        if let date {
            return lang.t("Listo, te recuerdo «\(clean)» a las \(date.formatted(date: .omitted, time: .shortened)).",
                          "Okay, I'll remind you “\(clean)” at \(date.formatted(date: .omitted, time: .shortened)).")
        }
        return lang.t("Anoté «\(clean)» en tus recordatorios.", "I added “\(clean)” to your reminders.")
    }

    // MARK: - Calendario

    /// 0 = hoy, 1 = mañana.
    static func agendaDay(_ text: String) -> Int? {
        let asks = ["que tengo", "mi agenda", "mis eventos", "eventos de", "mi calendario", "en el calendario", "tengo citas",
                    "what s on my calendar", "my schedule", "my agenda", "what do i have"]
        guard asks.contains(where: { text.contains($0) }) else { return nil }
        return [" mañana", " manana", " tomorrow"].contains(where: { (" " + text).contains($0) }) ? 1 : 0
    }

    private static func agenda(day: Int, _ lang: GameLanguage) async -> String {
        let store = EKEventStore()
        var status = EKEventStore.authorizationStatus(for: .event)
        if status == .notDetermined {
            _ = try? await store.requestFullAccessToEvents()
            status = EKEventStore.authorizationStatus(for: .event)
        }
        guard status == .fullAccess else {
            return lang.t("Para leer tu agenda, permite el acceso al Calendario en Ajustes.",
                          "To read your schedule, allow Calendar access in Settings.")
        }
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: calendar.date(byAdding: .day, value: day, to: Date()) ?? Date())
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        let events = store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: nil))
            .sorted { $0.startDate < $1.startDate }
        let when = day == 0 ? lang.t("hoy", "today") : lang.t("mañana", "tomorrow")
        guard !events.isEmpty else { return lang.t("No tienes eventos \(when).", "You have no events \(when).") }
        let list = events.prefix(5).map { event -> String in
            let title = event.title ?? lang.t("Evento", "Event")
            if event.isAllDay { return lang.t("\(title), todo el día", "\(title), all day") }
            return lang.t("a las \(event.startDate.formatted(date: .omitted, time: .shortened)), \(title)",
                          "at \(event.startDate.formatted(date: .omitted, time: .shortened)), \(title)")
        }.joined(separator: "; ")
        return lang.t("\(when.capitalizedFirst) tienes \(events.count) \(events.count == 1 ? "evento" : "eventos"): \(list).",
                      "\(when.capitalizedFirst) you have \(events.count) \(events.count == 1 ? "event" : "events"): \(list).")
    }

    // MARK: - Brújula

    static func isHeadingQuestion(_ text: String) -> Bool {
        ["hacia donde voy", "en que direccion voy", "hacia donde estoy mirando", "que rumbo llevo", "mi rumbo", "brujula",
         "which way am i heading", "what direction am i", "my heading"].contains { text.contains($0) }
    }

    private static func heading(_ lang: GameLanguage) -> String {
        let engine = NavigationEngine.shared
        guard engine.location != nil else {
            return lang.t("Necesito tu ubicación para darte el rumbo.", "I need your location to tell your heading.")
        }
        let degrees = (engine.heading.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        let names = lang == .es
            ? ["norte", "noreste", "este", "sureste", "sur", "suroeste", "oeste", "noroeste"]
            : ["north", "northeast", "east", "southeast", "south", "southwest", "west", "northwest"]
        let name = names[Int((degrees / 45).rounded()) % 8]
        return lang.t("Vas hacia el \(name), \(Int(degrees)) grados.", "You're heading \(name), \(Int(degrees)) degrees.")
    }
}
