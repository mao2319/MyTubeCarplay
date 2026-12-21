import CoreLocation
import EventKit
import MapKit
import SwiftUI

// MARK: - Datos compartidos

/// Clima actual de la ubicación (icono del inicio y pantalla Tiempo). Se renueva cada 20 minutos.
@MainActor
final class WeatherStore: ObservableObject {
    static let shared = WeatherStore()

    @Published private(set) var report: WeatherReport?
    @Published private(set) var isLoading = false
    private var loadedAt = Date.distantPast
    private var loadedFrom: CLLocation?

    /// Clima donde va el conductor (mapa): cada 15 minutos o al moverse 10 km.
    func load(at location: CLLocation) async {
        guard !isLoading else { return }
        if report != nil, let loadedFrom, location.distance(from: loadedFrom) < 10_000, Date().timeIntervalSince(loadedAt) < 15 * 60 { return }
        isLoading = true
        defer { isLoading = false }
        let placemark = try? await CLGeocoder().reverseGeocodeLocation(location).first
        let name = placemark?.locality ?? placemark?.subAdministrativeArea ?? GameLanguage.current.t("Tu zona", "Your area")
        if let fresh = await WeatherService.fetch(at: location.coordinate, place: name) { report = fresh }
        // Aunque falle, se espera antes de volver a consultar.
        loadedAt = Date()
        loadedFrom = location
    }

    /// `ask`: puede pedir permiso de ubicación (al abrir Tiempo). El icono del inicio nunca lo pide.
    func load(ask: Bool, force: Bool = false) async {
        guard !isLoading else { return }
        if !force, report != nil, Date().timeIntervalSince(loadedAt) < 20 * 60 { return }
        let status = CLLocationManager().authorizationStatus
        guard ask || status == .authorizedWhenInUse || status == .authorizedAlways else { return }
        isLoading = true
        defer { isLoading = false }
        if let fresh = await HomeAssistant.currentWeather() {
            report = fresh
            loadedAt = Date()
        }
    }
}

/// Rumbo, coordenadas, altitud y ciudad.
@MainActor
final class CompassModel: NSObject, ObservableObject, CLLocationManagerDelegate {
    /// Uno solo: el recorrido sigue grabándose aunque se cierre la brújula.
    static let shared = CompassModel()

    @Published private(set) var heading: Double = 0
    // Recorrido en curso
    @Published private(set) var recording = false
    @Published private(set) var trail: [CLLocationCoordinate2D] = []
    @Published private(set) var trailDistance: Double = 0
    private(set) var recordStart: Date?
    private var startPlace = ""
    @Published private(set) var location: CLLocation?
    @Published private(set) var place = ""
    @Published private(set) var denied = false

    private let manager = CLLocationManager()
    private var geocodedAt: CLLocation?

    func start() {
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.headingFilter = 1
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        manager.startUpdatingLocation()
        manager.startUpdatingHeading()
    }

    func stop() {
        // Grabando, la ubicación sigue (también en segundo plano) hasta terminar el recorrido.
        guard !recording else { manager.stopUpdatingHeading(); return }
        manager.stopUpdatingLocation()
        manager.stopUpdatingHeading()
    }

    // MARK: Recorrido

    func startRecording() {
        guard !recording else { return }
        start()
        trail = location.map { [$0.coordinate] } ?? []
        trailDistance = 0
        recordStart = Date()
        startPlace = place
        recording = true
        manager.pausesLocationUpdatesAutomatically = false
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
    }

    /// Termina y guarda en «Mis recorridos». Devuelve el recorrido (nil si fue demasiado corto).
    @discardableResult
    func stopRecording() -> CompassTrack? {
        guard recording, let start = recordStart else { return nil }
        recording = false
        manager.allowsBackgroundLocationUpdates = false
        defer { trail = []; trailDistance = 0; recordStart = nil }
        guard trail.count >= 2, trailDistance >= 20 else { return nil }
        let track = CompassTrack(startedAt: start, endedAt: Date(), distance: trailDistance,
                                 startPlace: startPlace, endPlace: place,
                                 points: CompassTrackStore.simplified(trail))
        CompassTrackStore.shared.add(track)
        return track
    }

    private func update(_ new: CLLocation) {
        location = new
        if recording, new.horizontalAccuracy > 0, new.horizontalAccuracy <= 50 {
            if let last = trail.last {
                let step = CLLocation(latitude: last.latitude, longitude: last.longitude).distance(from: new)
                // Cada 8 m (sin sumar el ruido del GPS estando quieto).
                if step >= 8 {
                    trail.append(new.coordinate)
                    trailDistance += step
                }
            } else {
                trail.append(new.coordinate)
            }
        }
        if let geocodedAt, geocodedAt.distance(from: new) < 500 { return }
        geocodedAt = new
        Task {
            let found = try? await CLGeocoder().reverseGeocodeLocation(new).first
            if let found {
                place = [found.locality, found.administrativeArea, found.country].compactMap { $0 }.joined(separator: ", ")
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        Task { @MainActor in self.update(last) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        let value = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        Task { @MainActor in self.heading = value }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in self.denied = status == .denied || status == .restricted }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    /// 4°36'35" N
    static func degrees(_ value: Double, positive: String, negative: String) -> String {
        let total = Int((abs(value) * 3600).rounded())
        return "\(total / 3600)°\(total % 3600 / 60)'\(total % 60)\" \(value >= 0 ? positive : negative)"
    }

    static func cardinal(_ heading: Double, _ lang: GameLanguage) -> String {
        let names = lang == .es ? ["N", "NE", "E", "SE", "S", "SO", "O", "NO"] : ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        let index = Int((heading / 45).rounded()) % 8
        return names[(index + 8) % 8]
    }
}

// MARK: - Iconos

/// Icono de cada utilidad, con datos en vivo: día de hoy y temperatura actual.
struct UtilityIcon: View {
    let kind: UtilityKind
    var size: CGFloat = HomeIcon.size
    @ObservedObject private var weather = WeatherStore.shared

    var body: some View {
        artwork
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous))
            .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var artwork: some View {
        switch kind {
        case .calculator: calculator
        case .calendar: TimelineView(.everyMinute) { timeline in calendar(timeline.date) }
        case .weather: weatherIcon
        case .compass: compass
        case .expenses: expenses
        case .alarm: alarm
        case .stopwatch: stopwatch
        case .reminders: reminders
        case .worldClock: worldClock
        case .speedTest: speedTest
        case .translator: translator
        case .mirror: mirror
        }
    }

    /// Espejo de camerino: marco oscuro con bombillos alrededor.
    private var mirror: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: "#3A2F4A"), Color(hex: "#15101F")], startPoint: .top, endPoint: .bottom)
            RoundedRectangle(cornerRadius: size * 0.1, style: .continuous)
                .fill(Color(hex: "#0B0A12"))
                .padding(size * 0.2)
            // Bombillos alrededor.
            ForEach(0..<12, id: \.self) { i in
                Circle().fill(Color(hex: "#FFE9A8"))
                    .frame(width: size * 0.07, height: size * 0.07)
                    .shadow(color: Color(hex: "#FFE9A8").opacity(0.9), radius: size * 0.03)
                    .offset(y: -size * 0.33)
                    .rotationEffect(.degrees(Double(i) / 12 * 360))
            }
            Image(systemName: "sparkles").font(.system(size: size * 0.22, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
        }
    }

    /// Despertador: esfera negra con campana naranja, como el Reloj de Apple.
    private var alarm: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: "#2C2C2E"), Color(hex: "#0A0A0B")], startPoint: .top, endPoint: .bottom)
            Image(systemName: "alarm.fill")
                .font(.system(size: size * 0.46, weight: .bold))
                .foregroundStyle(LinearGradient(colors: [Color(hex: "#FFB340"), Color(hex: "#FF8A00")], startPoint: .top, endPoint: .bottom))
        }
    }

    private var translator: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: "#5E5CE6"), Color(hex: "#3634A3")], startPoint: .top, endPoint: .bottom)
            Image(systemName: "character.bubble.fill").font(.system(size: size * 0.42, weight: .bold)).foregroundStyle(.white)
        }
    }

    private var reminders: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: "#FF9F0A"), Color(hex: "#FF6A00")], startPoint: .top, endPoint: .bottom)
            Image(systemName: "checklist").font(.system(size: size * 0.44, weight: .bold)).foregroundStyle(.white)
        }
    }

    private var worldClock: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: "#0A84FF"), Color(hex: "#0346A5")], startPoint: .top, endPoint: .bottom)
            Image(systemName: "globe.americas.fill").font(.system(size: size * 0.5, weight: .bold)).foregroundStyle(.white)
        }
    }

    private var speedTest: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: "#30D158"), Color(hex: "#0B8A3E")], startPoint: .top, endPoint: .bottom)
            Image(systemName: "speedometer").font(.system(size: size * 0.5, weight: .bold)).foregroundStyle(.white)
        }
    }

    private var stopwatch: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: "#2B2B30"), Color(hex: "#0E0E10")], startPoint: .top, endPoint: .bottom)
            Circle().strokeBorder(.white.opacity(0.85), lineWidth: size * 0.06).padding(size * 0.2)
            // Botón superior del cronómetro.
            Capsule().fill(.white.opacity(0.85)).frame(width: size * 0.12, height: size * 0.08).offset(y: -size * 0.22)
            // Aguja.
            Capsule().fill(Color(hex: "#FF9F0A")).frame(width: size * 0.04, height: size * 0.22)
                .offset(y: -size * 0.09).rotationEffect(.degrees(40))
        }
    }

    private var calculator: some View {
        let keys: [[String]] = [["plus", "minus"], ["multiply", "equal"]]
        return ZStack {
            LinearGradient(colors: [Color(hex: "#4A4A4F"), Color(hex: "#1C1C1E")], startPoint: .top, endPoint: .bottom)
            VStack(spacing: size * 0.06) {
                ForEach(keys, id: \.self) { row in
                    HStack(spacing: size * 0.06) {
                        ForEach(row, id: \.self) { key in
                            Image(systemName: key)
                                .font(.system(size: size * 0.2, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: size * 0.34, height: size * 0.34)
                                .background(Color(hex: key == "equal" ? "#FF9F0A" : "#636366"), in: Circle())
                        }
                    }
                }
            }
        }
    }

    private func calendar(_ date: Date) -> some View {
        let locale = GameLanguage.current.locale
        return ZStack {
            Color.white
            VStack(spacing: -size * 0.03) {
                Text(date.formatted(.dateTime.weekday(.abbreviated).locale(locale)).replacingOccurrences(of: ".", with: "").uppercased())
                    .font(.system(size: size * 0.19, weight: .bold))
                    .foregroundStyle(Color(hex: "#FF3B30"))
                Text(date.formatted(.dateTime.day().locale(locale)))
                    .font(.system(size: size * 0.54, weight: .light))
                    .foregroundStyle(.black)
            }
        }
    }

    private var weatherIcon: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: "#1E6FD9"), Color(hex: "#6EC1FF")], startPoint: .top, endPoint: .bottom)
            VStack(spacing: size * 0.02) {
                Image(systemName: weather.report.map { WeatherReport.symbol($0.code) } ?? "cloud.sun.fill")
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: size * (weather.report == nil ? 0.46 : 0.34)))
                if let report = weather.report {
                    Text("\(Int(report.temperature.rounded()))°")
                        .font(.system(size: size * 0.3, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                }
            }
        }
    }

    /// Billetera con tarjetas.
    private var expenses: some View {
        let cards = ["#2F80ED", "#FFC02E", "#34C759", "#FF5A5F"]
        return ZStack {
            LinearGradient(colors: [Color(hex: "#3A3A3F"), Color(hex: "#141416")], startPoint: .top, endPoint: .bottom)
            ZStack(alignment: .top) {
                ForEach(Array(cards.enumerated()), id: \.offset) { index, hex in
                    RoundedRectangle(cornerRadius: size * 0.07, style: .continuous)
                        .fill(LinearGradient(colors: [Color(hex: hex), Color(hex: hex).opacity(0.85)], startPoint: .top, endPoint: .bottom))
                        .frame(width: size * 0.66, height: size * 0.4)
                        .offset(y: CGFloat(index) * size * 0.095)
                }
                UnevenRoundedRectangle(topLeadingRadius: size * 0.04, bottomLeadingRadius: size * 0.1, bottomTrailingRadius: size * 0.1, topTrailingRadius: size * 0.04)
                    .fill(LinearGradient(colors: [Color(hex: "#F4F4F6"), Color(hex: "#C9C9D0")], startPoint: .top, endPoint: .bottom))
                    .frame(width: size * 0.66, height: size * 0.28)
                    .overlay(alignment: .top) {
                        Capsule().fill(Color(hex: "#FF5A5F")).frame(width: size * 0.24, height: size * 0.1).offset(y: -size * 0.02)
                    }
                    .offset(y: size * 0.4)
            }
            .frame(width: size * 0.66, height: size * 0.68, alignment: .top)
        }
    }

    private var compass: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: "#2C2C2E"), .black], startPoint: .top, endPoint: .bottom)
            Circle().strokeBorder(.white.opacity(0.85), style: StrokeStyle(lineWidth: size * 0.05, dash: [size * 0.015, size * 0.045]))
                .padding(size * 0.11)
            VStack(spacing: 0) {
                CompassTriangle().fill(Color(hex: "#FF3B30"))
                CompassTriangle().fill(.white).rotationEffect(.degrees(180))
            }
            .frame(width: size * 0.17, height: size * 0.5)
            .rotationEffect(.degrees(35))
            Circle().fill(.black).frame(width: size * 0.07, height: size * 0.07)
        }
    }
}

private struct CompassTriangle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

struct UtilityTile: View {
    let kind: UtilityKind

    var body: some View {
        VStack(spacing: 8) {
            UtilityIcon(kind: kind)
            Text(kind.title)
                .font(.footnote.weight(.medium))
                .foregroundStyle(Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Pantallas

struct UtilityScreen: View {
    let kind: UtilityKind
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(kind.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Cerrar") { dismiss() }
                    }
                }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch kind {
        case .calculator: CalculatorView()
        case .calendar: CalendarView()
        case .weather: WeatherScreen()
        case .compass: CompassView()
        case .expenses: ExpensesView()
        case .alarm: AlarmsView()
        case .stopwatch: StopwatchView()
        case .reminders: RemindersView()
        case .worldClock: WorldClockView()
        case .speedTest: SpeedTestView()
        case .translator: TranslatorView()
        case .mirror: MirrorView()
        }
    }
}

// MARK: Calculadora

/// Escucha todo el tiempo: di la operación y responde en voz alta. También tiene teclado.
@MainActor
final class CalculatorModel: ObservableObject {
    let voice = VoiceEngine()
    @Published var expression = ""
    @Published private(set) var result: Double?
    @Published private(set) var message = ""
    @Published private(set) var listening = true
    private var task: Task<Void, Never>?
    private var lang: GameLanguage { .current }

    var display: String { result.map { VoiceCalculator.format($0, language: lang) } ?? "0" }

    func start() {
        guard task == nil else { return }
        listening = true
        let initial = UtilityInbox.take(.calculator)
        task = Task { [weak self] in
            guard let self else { return }
            await self.voice.prepare(language: self.lang)
            // Abierta por voz con una operación («calcula 25 por 4»): la resuelve; si no, explica qué decir.
            if self.voice.speechAvailable {
                if let initial, VoiceCalculator.isOperation(initial, language: self.lang) {
                    await self.handle(initial)
                } else {
                    await self.voice.speak(self.lang.t("Te escucho. Dime una operación, por ejemplo: 25 por 4, o el 20 por ciento de 150.",
                                                       "I'm listening. Say an operation, for example: 25 times 4, or 20 percent of 150."))
                }
            }
            while !Task.isCancelled {
                guard self.voice.speechAvailable else {
                    self.message = self.lang.t("Sin permiso de micrófono: usa el teclado.", "No microphone permission: use the keypad.")
                    self.listening = false
                    return
                }
                let heard = await self.voice.listen(timeout: 25)
                guard !Task.isCancelled else { return }
                if let heard, !heard.isEmpty { await self.handle(heard) }
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        listening = false
        voice.stop()
    }

    private func handle(_ heard: String) async {
        let text = GameText.normalize(heard)
        if ["borrar", "borra", "limpiar", "limpia", "reiniciar", "clear", "reset"].contains(text) {
            clear()
            await voice.speak(lang.t("Listo.", "Done."))
            return
        }
        if ["repetir", "repite", "repeat"].contains(text) {
            await voice.speak(result.map { NumberWords.spoken($0, lang) } ?? display)
            return
        }
        guard VoiceCalculator.isOperation(heard, language: lang) else {
            message = lang.t("Di una operación, por ejemplo «25 por 4».", "Say an operation, like “25 times 4”.")
            await voice.speak(message)
            return
        }
        expression = heard
        if calculate(), let result {
            await voice.speak(lang.t("Es ", "It's ") + NumberWords.spoken(result, lang))
        } else {
            await voice.speak(message)
        }
    }

    @discardableResult
    func calculate() -> Bool {
        guard let value = VoiceCalculator.evaluate(expression, previous: result, language: lang) else {
            message = lang.t("No pude calcular eso.", "I couldn't calculate that.")
            return false
        }
        result = value
        message = ""
        return true
    }

    func clear() {
        expression = ""
        result = nil
        message = ""
    }

    func tap(_ key: String) {
        switch key {
        case "C": clear()
        case "⌫": expression = String(expression.dropLast())
        case "=": calculate()
        default:
            // Después de un resultado, un número empieza otra operación y un signo continúa.
            if result != nil, expression.contains(where: { "+−×÷%^√".contains($0) || $0.isLetter }) {
                expression = ""
                if key.first?.isNumber == true { result = nil }
            }
            expression += ["+", "−", "×", "÷"].contains(key) ? " \(key) " : key
        }
    }
}

struct CalculatorView: View {
    @StateObject private var model = CalculatorModel()

    private var rows: [[String]] {
        [["C", "(", ")", "÷"], ["7", "8", "9", "×"], ["4", "5", "6", "−"], ["1", "2", "3", "+"],
         ["0", GameLanguage.current == .es ? "," : ".", "⌫", "="]]
    }

    var body: some View {
        VStack(spacing: 12) {
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 6) {
                Text(model.expression.isEmpty ? " " : model.expression)
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.65))
                    .lineLimit(2)
                Text(model.display)
                    .font(.system(size: 64, weight: .light, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.3)
                    .contentTransition(.numericText())
                if !model.message.isEmpty {
                    Text(model.message).font(.footnote).foregroundStyle(Color(hex: "#FF9F0A"))
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)

            Button { model.listening ? model.stop() : model.start() } label: {
                HStack(spacing: 10) {
                    SiriOrb(voice: model.voice, isFinished: !model.listening, size: 26).frame(width: 44, height: 44)
                    Text(model.listening ? "Te escucho: «25 por 4», «20 por ciento de 150»" : "Toca para hablar")
                        .font(.footnote.weight(.semibold))
                        .multilineTextAlignment(.leading)
                }
                .foregroundStyle(.white)
            }

            ForEach(rows, id: \.self) { row in
                HStack(spacing: 12) {
                    ForEach(row, id: \.self) { key in keyButton(key) }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
        .overlay { SiriEdgeGlow(voice: model.voice) }
        .environment(\.colorScheme, .dark)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .onAppear { model.start() }
        .onDisappear { model.stop() }
    }

    private func keyButton(_ key: String) -> some View {
        Button { model.tap(key) } label: {
            Text(key)
                .font(.system(size: 28, weight: .medium, design: .rounded))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 58)
                .background(color(key), in: Capsule())
        }
        .buttonStyle(PressableStyle())
    }

    private func color(_ key: String) -> Color {
        if ["÷", "×", "−", "+", "="].contains(key) { return Color(hex: "#FF9F0A") }
        if ["C", "(", ")", "⌫"].contains(key) { return Color(hex: "#636366") }
        return Color(hex: "#333336")
    }
}

// MARK: Calendario

struct CalendarView: View {
    @State private var month = Date()
    @State private var selected = Date()
    @State private var events: [EKEvent] = []
    @State private var access = EKEventStore.authorizationStatus(for: .event)
    @State private var eventStore = EKEventStore()
    /// Conteo de eventos por día de la semana actual y total, para ver la carga.
    @State private var weekCounts: [(day: Date, count: Int)] = []
    @State private var weekTotal = 0

    private var locale: Locale { GameLanguage.current.locale }
    private var calendar: Calendar {
        var calendar = Calendar.current
        calendar.locale = locale
        return calendar
    }

    var body: some View {
        List {
            Section {
                VStack(spacing: 14) {
                    header
                    weekdays
                    grid
                }
                .padding(.vertical, 8)
            }
            if access == .fullAccess {
                Section {
                    ForEach(weekCounts, id: \.day) { item in
                        Button { selected = item.day } label: {
                            HStack {
                                Text(item.day.formatted(.dateTime.weekday(.wide).day().locale(locale)).capitalizedFirst)
                                    .foregroundStyle(calendar.isDateInToday(item.day) ? Color(hex: "#FF3B30") : Color.primary)
                                Spacer()
                                if item.count > 0 {
                                    Text("\(item.count)").font(.caption.weight(.bold)).foregroundStyle(Color(.systemBackground))
                                        .padding(.horizontal, 8).padding(.vertical, 2)
                                        .background(Color.accentColor, in: Capsule())
                                } else {
                                    Text("—").foregroundStyle(Color.secondary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("Esta semana · \(weekTotal) \(weekTotal == 1 ? String(localized: "evento") : String(localized: "eventos"))")
                }
            }
            Section {
                if access == .fullAccess {
                    if events.isEmpty { Text("Sin eventos").foregroundStyle(Color.secondary) }
                    ForEach(events, id: \.eventIdentifier) { event in eventRow(event) }
                } else if access == .notDetermined {
                    Button("Mostrar mis eventos") { requestAccess() }
                } else {
                    Text("Activa el acceso a Calendario en Ajustes para ver tus eventos.").foregroundStyle(Color.secondary)
                }
            } header: {
                Text(selected.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(locale)).capitalizedFirst)
            }
        }
        .onAppear { loadEvents(); loadWeek() }
        .onChange(of: selected) { _, _ in loadEvents() }
    }

    private var header: some View {
        HStack {
            Text(month.formatted(.dateTime.month(.wide).year().locale(locale)).capitalizedFirst).font(.title2.weight(.bold))
            Spacer()
            Button("Hoy") {
                month = Date()
                selected = Date()
            }
            .font(.subheadline.weight(.semibold))
            Button { move(-1) } label: { Image(systemName: "chevron.left").frame(width: 36, height: 36) }
                .accessibilityLabel(Text("Mes anterior"))
            Button { move(1) } label: { Image(systemName: "chevron.right").frame(width: 36, height: 36) }
                .accessibilityLabel(Text("Mes siguiente"))
        }
        .buttonStyle(.borderless)
    }

    private var weekdays: some View {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return HStack {
            ForEach(0..<7, id: \.self) { i in
                Text(symbols[(first + i) % 7]).font(.caption.weight(.semibold)).foregroundStyle(Color.secondary).frame(maxWidth: .infinity)
            }
        }
    }

    private var grid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 6) {
            ForEach(Array(Self.days(in: month, calendar: calendar).enumerated()), id: \.offset) { _, day in
                if let day { dayButton(day) } else { Color.clear.frame(height: 40) }
            }
        }
    }

    private func dayButton(_ day: Date) -> some View {
        let today = calendar.isDateInToday(day)
        let isSelected = calendar.isDate(day, inSameDayAs: selected)
        return Button { selected = day } label: {
            Text("\(calendar.component(.day, from: day))")
                .font(.body.weight(today || isSelected ? .bold : .regular))
                .foregroundStyle(today ? Color.white : Color.primary)
                .frame(width: 40, height: 40)
                .background(today ? Color(hex: "#FF3B30") : (isSelected ? Color.secondary.opacity(0.25) : Color.clear), in: Circle())
        }
        .buttonStyle(.borderless)
    }

    private func eventRow(_ event: EKEvent) -> some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 2).fill(Color(cgColor: event.calendar.cgColor)).frame(width: 4, height: 36)
            VStack(alignment: .leading) {
                Text(event.title ?? "").font(.headline)
                Text(event.isAllDay ? String(localized: "Todo el día") : event.startDate.formatted(date: .omitted, time: .shortened))
                    .font(.caption).foregroundStyle(Color.secondary)
            }
        }
    }

    private func move(_ value: Int) {
        if let date = calendar.date(byAdding: .month, value: value, to: month) { month = date }
    }

    private func requestAccess() {
        Task {
            _ = try? await eventStore.requestFullAccessToEvents()
            access = EKEventStore.authorizationStatus(for: .event)
            loadEvents()
            loadWeek()
        }
    }

    /// Carga el conteo de eventos por día de la semana actual (hoy y toda la semana).
    private func loadWeek() {
        guard access == .fullAccess, let week = calendar.dateInterval(of: .weekOfYear, for: Date()) else { return }
        let all = eventStore.events(matching: eventStore.predicateForEvents(withStart: week.start, end: week.end, calendars: nil))
        var counts: [(day: Date, count: Int)] = []
        var day = week.start
        while day < week.end {
            counts.append((day, all.filter { calendar.isDate($0.startDate, inSameDayAs: day) }.count))
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        weekCounts = counts
        weekTotal = all.count
    }

    private func loadEvents() {
        guard access == .fullAccess else { return }
        let start = calendar.startOfDay(for: selected)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return }
        events = eventStore.events(matching: eventStore.predicateForEvents(withStart: start, end: end, calendars: nil))
    }

    /// Días del mes con espacios vacíos al comienzo para alinear la semana.
    static func days(in month: Date, calendar: Calendar) -> [Date?] {
        guard let interval = calendar.dateInterval(of: .month, for: month),
              let count = calendar.range(of: .day, in: .month, for: month)?.count else { return [] }
        let offset = (calendar.component(.weekday, from: interval.start) - calendar.firstWeekday + 7) % 7
        let blanks: [Date?] = Array(repeating: nil, count: offset)
        let days: [Date?] = (0..<count).map { calendar.date(byAdding: .day, value: $0, to: interval.start) }
        return blanks + days
    }
}

// MARK: Tiempo

struct WeatherScreen: View {
    @ObservedObject private var store = WeatherStore.shared
    @ObservedObject private var cities = WeatherCities.shared
    @State private var adding = false
    @State private var newCity = ""
    @State private var notFound = false
    private var lang: GameLanguage { .current }

    var body: some View {
        ScrollView {
            if let report = store.report {
                WeatherCard(report: report).padding()
            } else if store.isLoading {
                ProgressView().tint(.white).padding(.top, 120)
            } else {
                ContentUnavailableView("Sin datos del tiempo", systemImage: "location.slash",
                                       description: Text("Activa la ubicación en Ajustes o revisa tu conexión."))
                    .padding(.top, 60)
            }
            citiesSection
        }
        .frame(maxWidth: .infinity)
        .background(LinearGradient(colors: [Color(hex: "#0B3D91"), Color(hex: "#3E8EDE")], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .refreshable {
            await store.load(ask: true, force: true)
            await cities.refresh(force: true)
        }
        .task {
            await store.load(ask: true)
            await cities.refresh()
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { newCity = ""; adding = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel(Text("Agregar ciudad"))
            }
        }
        .alert("Agregar ciudad", isPresented: $adding) {
            TextField("Ciudad (ej. Medellín)", text: $newCity)
            Button("Agregar") {
                let name = newCity
                Task { if await cities.add(named: name) == nil { notFound = true } }
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("También por voz: «agrega Medellín al clima».")
        }
        .alert("No encontré esa ciudad", isPresented: $notFound) { Button("OK", role: .cancel) {} }
    }

    /// Otras ciudades guardadas: temperatura y estado; mantener presionado para quitarla.
    @ViewBuilder
    private var citiesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Mis ciudades").font(.headline)
                Spacer()
                Button { newCity = ""; adding = true } label: { Label("Agregar", systemImage: "plus.circle.fill") }
                    .font(.subheadline.weight(.semibold))
            }
            if cities.cities.isEmpty {
                Text("Agrega las ciudades que visitas para ver su clima de un vistazo. También por voz: «agrega Medellín al clima».")
                    .font(.subheadline).foregroundStyle(.white.opacity(0.75))
            }
            ForEach(cities.cities) { city in
                HStack(spacing: 12) {
                    Image(systemName: cities.reports[city.id].map { WeatherReport.symbol($0.code) } ?? "cloud")
                        .symbolRenderingMode(.multicolor)
                        .font(.title2)
                        .frame(width: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(city.name).font(.headline)
                        if let report = cities.reports[city.id] {
                            Text(WeatherReport.description(report.code, lang).capitalizedFirst).font(.caption).foregroundStyle(.white.opacity(0.75))
                        }
                    }
                    Spacer()
                    if let report = cities.reports[city.id] {
                        Text("\(Int(report.temperature.rounded()))°").font(.title2.weight(.semibold)).monospacedDigit()
                    } else {
                        ProgressView().tint(.white)
                    }
                }
                .padding(14)
                .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .contextMenu {
                    Button(role: .destructive) { withAnimation { cities.remove(city.id) } } label: {
                        Label("Quitar \(city.name)", systemImage: "trash")
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal)
        .padding(.bottom, 24)
    }
}

// MARK: Brújula

struct CompassView: View {
    @ObservedObject private var model = CompassModel.shared
    @ObservedObject private var tracks = CompassTrackStore.shared
    @State private var savedMessage: String?
    /// El mapa de donde estoy, dentro de la esfera y girando con la orientación.
    @State private var camera: MapCameraPosition = .automatic
    @State private var lastCameraHeading: Double = -999
    /// Escala del mapa (toques en + / −).
    @State private var distance: Double = 1_600
    private var lang: GameLanguage { .current }

    var body: some View {
        VStack(spacing: 30) {
            Spacer(minLength: 0)
            dial
                .overlay(alignment: .bottomTrailing) {
                    // Acercar o alejar el mapa de la esfera.
                    VStack(spacing: 6) {
                        Button { distance = max(400, distance / 2) } label: { Image(systemName: "plus") }
                        Button { distance = min(25_000, distance * 2) } label: { Image(systemName: "minus") }
                    }
                    .font(.headline)
                    .buttonStyle(.bordered)
                    .tint(.white)
                    .offset(x: 18, y: 10)
                }
            Text("\(Int(model.heading.rounded()) % 360)° \(CompassModel.cardinal(model.heading, lang))")
                .font(.system(size: 56, weight: .light, design: .rounded))
                .monospacedDigit()
            details
            recordControls
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
        .toolbarColorScheme(.dark, for: .navigationBar)
        .onAppear { model.start() }
        .onDisappear { model.stop() }
    }

    /// Mapa de la ciudad centrado en mí; arriba queda hacia donde miro (como la esfera).
    @ViewBuilder
    private var mapDisc: some View {
        if let location = model.location {
            Map(position: $camera, interactionModes: []) {
                // La ruta que voy recorriendo.
                if model.trail.count > 1 {
                    MapPolyline(coordinates: model.trail).stroke(Color(hex: "#FF9F0A"), lineWidth: 5)
                }
            }
                .mapStyle(.standard(elevation: .flat, pointsOfInterest: .including([.gasStation, .parking, .hospital, .police]), showsTraffic: false))
                .frame(width: 250, height: 250)
                .clipShape(Circle())
                .overlay(Circle().fill(RadialGradient(colors: [.clear, .black.opacity(0.55)], center: .center, startRadius: 90, endRadius: 128)))
                .overlay(Circle().strokeBorder(.white.opacity(0.25), lineWidth: 1))
                .overlay { positionMarker }
                .onAppear { moveCamera(location, force: true) }
                .onChange(of: model.heading) { _, _ in moveCamera(location) }
                .onChange(of: model.location) { _, new in if let new { moveCamera(new, force: true) } }
                .onChange(of: distance) { _, _ in moveCamera(location, force: true) }
                .accessibilityLabel(Text(model.place.isEmpty ? String(localized: "Mapa de tu ubicación") : model.place))
        } else {
            Circle().fill(.white.opacity(0.06)).frame(width: 250, height: 250)
        }
    }

    /// Yo, en el centro: punto azul con la flecha hacia donde miro (siempre arriba).
    private var positionMarker: some View {
        ZStack {
            Image(systemName: "location.north.fill")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(Color(hex: "#0A84FF"))
                .offset(y: -22)
                .shadow(color: .black.opacity(0.4), radius: 2)
            Circle().fill(.white).frame(width: 22, height: 22).shadow(color: .black.opacity(0.35), radius: 3)
            Circle().fill(Color(hex: "#0A84FF")).frame(width: 15, height: 15)
        }
        .accessibilityHidden(true)
    }

    /// Sigue la orientación sin recalcular el mapa por cada grado (se mueve cuando cambia más de 2°).
    private func moveCamera(_ location: CLLocation, force: Bool = false) {
        let heading = model.heading
        guard force || abs(heading - lastCameraHeading) > 2 else { return }
        lastCameraHeading = heading
        withAnimation(.linear(duration: 0.2)) {
            camera = .camera(MapCamera(centerCoordinate: location.coordinate, distance: distance, heading: heading, pitch: 0))
        }
    }

    /// El mapa queda fijo (ya gira con la cámara); encima, la esfera que gira con la orientación.
    private var dial: some View {
        ZStack {
            mapDisc
            dialMarks
        }
    }

    private var dialMarks: some View {
        ZStack {
            ForEach(0..<72, id: \.self) { i in
                Capsule()
                    .fill(.white.opacity(i % 18 == 0 ? 1 : 0.45))
                    .frame(width: i % 6 == 0 ? 3 : 1.5, height: i % 6 == 0 ? 18 : 11)
                    .offset(y: -140)
                    .rotationEffect(.degrees(Double(i) * 5))
            }
            ForEach(0..<4, id: \.self) { i in
                Text(CompassModel.cardinal(Double(i) * 90, lang))
                    .font(.title.weight(.bold))
                    .foregroundStyle(i == 0 ? Color(hex: "#FF3B30") : Color.white)
                    .rotationEffect(.degrees(-Double(i) * 90 + model.heading))
                    .offset(y: -104)
                    .rotationEffect(.degrees(Double(i) * 90))
            }
        }
        .rotationEffect(.degrees(-model.heading))
        .overlay(alignment: .top) {
            Capsule().fill(Color(hex: "#FF3B30")).frame(width: 4, height: 34).offset(y: -6)
        }
        .frame(width: 310, height: 310)
        .accessibilityHidden(true)
    }

    /// Grabar el recorrido (sigue aunque se cierre la brújula) e historial.
    private var recordControls: some View {
        VStack(spacing: 10) {
            Button {
                if model.recording {
                    let track = model.stopRecording()
                    savedMessage = track.map { lang.t("Guardado: \(MapStore.shared.unit.short($0.distance)).", "Saved: \(MapStore.shared.unit.short($0.distance)).") }
                        ?? lang.t("Recorrido muy corto: no se guardó.", "Too short: not saved.")
                } else {
                    savedMessage = nil
                    model.startRecording()
                }
            } label: {
                Label(model.recording
                      ? lang.t("Terminar · \(MapStore.shared.unit.short(model.trailDistance))", "Stop · \(MapStore.shared.unit.short(model.trailDistance))")
                      : lang.t("Grabar recorrido", "Record route"),
                      systemImage: model.recording ? "stop.circle.fill" : "record.circle")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.borderedProminent)
            .tint(model.recording ? Color(hex: "#FF453A") : Color(hex: "#FF9F0A"))
            if let savedMessage { Text(savedMessage).font(.footnote).foregroundStyle(.white.opacity(0.8)) }
            NavigationLink {
                CompassTracksView()
            } label: {
                Label(lang.t("Mis recorridos (\(tracks.tracks.count))", "My routes (\(tracks.tracks.count))"), systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                    .font(.subheadline.weight(.semibold))
            }
            .tint(.white)
        }
        .padding(.horizontal, 24)
    }

    @ViewBuilder
    private var details: some View {
        if model.denied {
            Text("Activa la ubicación en Ajustes para ver tus coordenadas.").multilineTextAlignment(.center)
        } else if let location = model.location {
            VStack(spacing: 8) {
                Text(CompassModel.degrees(location.coordinate.latitude, positive: "N", negative: "S") + "   "
                     + CompassModel.degrees(location.coordinate.longitude, positive: lang.t("E", "E"), negative: lang.t("O", "W")))
                    .font(.title3.monospacedDigit())
                if !model.place.isEmpty { Text(model.place).font(.headline).multilineTextAlignment(.center) }
                if location.verticalAccuracy > 0 {
                    Label(altitude(location.altitude), systemImage: "mountain.2.fill").font(.headline)
                }
            }
        } else {
            ProgressView().tint(.white)
        }
    }

    private func altitude(_ meters: Double) -> String {
        let value = MapStore.shared.unit == .imperial ? "\(Int((meters * 3.28084).rounded())) ft" : "\(Int(meters.rounded())) m"
        return String(localized: "Altitud: \(value)")
    }
}
