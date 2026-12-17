import CoreLocation
import EventKit
import Foundation

/// Utilidades que responden directo por voz desde el inicio, el mapa o CarPlay (sin abrir la pantalla):
/// reloj mundial, recordatorios, calendario y brújula. Calculadora, tiempo, gastos y alarmas tienen su propio asistente.
@MainActor
enum UtilityVoice {
    static func respond(to spoken: String, _ lang: GameLanguage) async -> String? {
        let text = GameText.normalize(spoken)
        if let place = addClockPlace(text) { return await addClock(place, lang) }
        if let place = worldTimePlace(text) { return await worldTime(place, lang) }
        if let reminder = reminderText(spoken) { return addReminder(reminder, lang) }
        if let day = agendaDay(text) { return await agenda(day: day, lang) }
        if isHeadingQuestion(text) { return heading(lang) }
        if let command = routeCommand(text) { return route(command, lang) }
        return nil
    }

    // MARK: - Recorridos (brújula)

    enum RouteCommand: Equatable { case start, stop, status }

    /// «Graba mi recorrido», «termina el recorrido», «¿cuánto llevo recorrido?».
    static func routeCommand(_ text: String) -> RouteCommand? {
        let padded = " \(text) "
        // Solo «recorrido» («ruta» es de la navegación: «inicia la ruta a Medellín»).
        guard [" recorrido", " route recording", " record my route", " my route"].contains(where: { padded.contains($0) }) else { return nil }
        if [" graba", " grabar", " empieza", " inicia", " comienza", " record", " start"].contains(where: { padded.contains($0) }) { return .start }
        if [" termina", " deten", " para ", " finaliza", " guarda", " stop", " end"].contains(where: { padded.contains($0) }) { return .stop }
        if [" cuanto llevo", " cuantos kilometros", " how far", " how long"].contains(where: { padded.contains($0) }) { return .status }
        return nil
    }

    private static func route(_ command: RouteCommand, _ lang: GameLanguage) -> String {
        let model = CompassModel.shared
        let unit = MapStore.shared.unit
        switch command {
        case .start:
            guard !model.recording else { return lang.t("Ya estoy grabando tu recorrido.", "I'm already recording your route.") }
            model.startRecording()
            return lang.t("Listo, grabo tu recorrido. Di «termina el recorrido» para guardarlo.",
                          "Okay, recording your route. Say “stop the route” to save it.")
        case .stop:
            guard model.recording else { return lang.t("No estoy grabando ningún recorrido.", "I'm not recording a route.") }
            guard let track = model.stopRecording() else {
                return lang.t("El recorrido fue muy corto y no lo guardé.", "The route was too short, so I didn't save it.")
            }
            let minutes = max(1, Int(track.duration / 60))
            return lang.t("Guardé tu recorrido: \(unit.spoken(track.distance, language: lang)) en \(minutes) minutos.",
                          "Saved your route: \(unit.spoken(track.distance, language: lang)) in \(minutes) minutes.")
        case .status:
            guard model.recording, let start = model.recordStart else {
                return lang.t("No estoy grabando ningún recorrido.", "I'm not recording a route.")
            }
            let minutes = max(1, Int(Date().timeIntervalSince(start) / 60))
            return lang.t("Llevas \(unit.spoken(model.trailDistance, language: lang)) en \(minutes) minutos.",
                          "So far \(unit.spoken(model.trailDistance, language: lang)) in \(minutes) minutes.")
        }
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

    /// «Agrega el reloj de Tokio», «add a clock for London».
    static func addClockPlace(_ text: String) -> String? {
        for trigger in ["agrega el reloj de ", "agrega un reloj de ", "agrega reloj de ", "anade el reloj de ", "añade el reloj de ",
                        "add a clock for ", "add the clock for ", "add clock for "] {
            if let range = text.range(of: trigger) {
                let place = text[range.upperBound...].trimmingCharacters(in: .whitespaces)
                if !place.isEmpty { return place }
            }
        }
        return nil
    }

    /// Zona horaria y nombre de un lugar dicho.
    static func timeZone(for place: String) async -> (zone: TimeZone, name: String)? {
        guard let placemark = try? await CLGeocoder().geocodeAddressString(place).first, let zone = placemark.timeZone else { return nil }
        return (zone, placemark.locality ?? placemark.country ?? place.capitalized)
    }

    static func addClock(_ place: String, _ lang: GameLanguage) async -> String {
        guard let found = await timeZone(for: place) else { return lang.t("No encontré «\(place)».", "I couldn't find “\(place)”.") }
        WorldClockStore.shared.add(found.zone.identifier)
        var style = Date.FormatStyle(date: .omitted, time: .shortened).locale(lang.locale)
        style.timeZone = found.zone
        return lang.t("Agregué el reloj de \(found.name). Allá son las \(Date().formatted(style)).",
                      "Added a clock for \(found.name). It's \(Date().formatted(style)) there.")
    }

    /// «Tienes relojes de Madrid, 3:00 p. m.; Tokio, 5:00 a. m.» (sin la zona propia). nil si no hay otros.
    static func clocksSummary(_ lang: GameLanguage) -> String? {
        let others = WorldClockStore.shared.zones.filter { $0 != TimeZone.current.identifier }.compactMap(TimeZone.init(identifier:))
        guard !others.isEmpty else { return nil }
        let list = others.prefix(5).map { zone -> String in
            var style = Date.FormatStyle(date: .omitted, time: .shortened).locale(lang.locale)
            style.timeZone = zone
            return "\(WorldClockStore.cityName(zone.identifier)), \(Date().formatted(style))"
        }.joined(separator: "; ")
        return lang.t("Tus relojes: \(list).", "Your clocks: \(list).")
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

    /// Al abrir el calendario: hoy (con detalle), mañana y la semana (cuántos).
    static func agendaOverview(_ lang: GameLanguage) async -> String {
        let today = await agenda(day: 0, lang)
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return today }
        let store = EKEventStore()
        let calendar = Calendar.current
        func count(from start: Date, days: Int) -> Int {
            let end = calendar.date(byAdding: .day, value: days, to: start) ?? start
            return store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: nil)).count
        }
        let startToday = calendar.startOfDay(for: Date())
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: startToday) ?? startToday
        let tomorrowCount = count(from: tomorrow, days: 1)
        let weekCount = count(from: startToday, days: 7)
        return today + " " + lang.t("Mañana: \(tomorrowCount) \(tomorrowCount == 1 ? "evento" : "eventos"). Esta semana: \(weekCount) en total.",
                                     "Tomorrow: \(tomorrowCount) \(tomorrowCount == 1 ? "event" : "events"). This week: \(weekCount) in total.")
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

/// La orden con la que se abrió una utilidad por voz («inicia el cronómetro», «calcula 25 por 4»): la pantalla
/// la ejecuta al abrirse. Solo se guarda si dice algo más que el nombre de la utilidad.
@MainActor
enum UtilityInbox {
    private static var pending: (kind: UtilityKind, command: String)?

    static func store(_ spoken: String, for kind: UtilityKind) {
        var rest = " " + LaunchCommand.strip(spoken) + " "
        for alias in kind.aliases.map(LaunchCommand.strip).sorted(by: { $0.count > $1.count }) where !alias.isEmpty {
            rest = rest.replacingOccurrences(of: " \(alias) ", with: " ")
        }
        let leftover = rest.trimmingCharacters(in: .whitespaces)
        pending = leftover.isEmpty ? nil : (kind, spoken)
    }

    /// La orden pendiente de esa utilidad (una sola vez).
    static func take(_ kind: UtilityKind) -> String? {
        guard let pending, pending.kind == kind else { return nil }
        self.pending = nil
        return pending.command
    }
}
