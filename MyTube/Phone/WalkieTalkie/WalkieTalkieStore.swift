import Combine
import CoreLocation
import SwiftUI

/// Sesión única del Radioteléfono. Vive fuera de las pantallas: abrir o cerrar el mapa, la lista de
/// conductores o Lets Go Maps no la reinicia.
///
/// FASE 2: todo es simulado (conductores, turnos, reportes y conexión). No se abre el micrófono,
/// no se envía la ubicación y no se usa el backend. Ver docs/RADIOTELEFONO.md.
@MainActor
final class WalkieTalkieStore: ObservableObject {
    static let shared = WalkieTalkieStore()

    // Ciudad
    @Published private(set) var city: RadioCity = RadioCity.all[0]
    /// true: la ciudad sigue al GPS. false: la eligió el conductor y no cambia sola.
    @Published private(set) var automaticCity = true
    @Published private(set) var connection: RadioConnection = .offline

    // Sala
    @Published private(set) var drivers: [RadioDriver] = []
    @Published private(set) var speakerId: UUID?
    @Published private(set) var reports: [VoiceReport] = []
    @Published private(set) var ptt: PTTState = .connecting
    @Published private(set) var transmittingSince: Date?
    /// Reporte recién creado al soltar: se ofrece elegir la categoría unos segundos.
    @Published var pendingCategoryReport: UUID?
    /// Momento en que se liberó la sala para quien pidió turno (la pantalla muestra «Tu turno»).
    @Published private(set) var turnGranted: Date?

    // Privacidad (local)
    @Published var sharesLocation = false {
        didSet { UserDefaults.standard.set(sharesLocation, forKey: "radio.sharesLocation"); refreshMe() }
    }
    @Published var notifyReports = true {
        didSet { UserDefaults.standard.set(notifyReports, forKey: "radio.notifyReports") }
    }
    @Published var hiddenCategories: Set<VoiceReportCategory> = []

    let myId = UUID()
    private var timers: Set<AnyCancellable> = []
    private var cityCandidate: (city: RadioCity, count: Int)?
    private var started = false

    private init() {
        sharesLocation = UserDefaults.standard.bool(forKey: "radio.sharesLocation")
        if UserDefaults.standard.object(forKey: "radio.notifyReports") != nil {
            notifyReports = UserDefaults.standard.bool(forKey: "radio.notifyReports")
        }
        if let manual = UserDefaults.standard.string(forKey: "radio.manualCity"), let saved = RadioCity.all.first(where: { $0.id == manual }) {
            city = saved
            automaticCity = false
        }
    }

    // MARK: - Ciclo de vida

    /// Se llama al abrir el módulo. Si ya estaba conectada, no hace nada (una sola sesión).
    func start() {
        guard !started else { return }
        started = true
        NavigationEngine.shared.start()
        if automaticCity, let here = NavigationEngine.shared.location?.coordinate, let detected = RadioCity.containing(here) {
            city = detected
        }
        connect()
        // Ciudad automática: se revisa con el GPS cada 10 s.
        Timer.publish(every: 10, on: .main, in: .common).autoconnect()
            .sink { [weak self] _ in self?.checkCity() }
            .store(in: &timers)
        // Conversación simulada de la sala.
        Timer.publish(every: 9, on: .main, in: .common).autoconnect()
            .sink { [weak self] _ in self?.simulateRoom() }
            .store(in: &timers)
    }

    private func connect() {
        connection = .connecting
        ptt = .connecting
        Task {
            try? await Task.sleep(for: .milliseconds(900))
            loadRoom()
            connection = .connected
            if ptt == .connecting { ptt = .idle }
        }
    }

    /// Simula una caída y reconexión (para ver el estado en la Fase 2).
    func simulateReconnect() {
        guard connection == .connected else { return }
        connection = .reconnecting
        ptt = .connecting
        Task {
            try? await Task.sleep(for: .seconds(2))
            connection = .connected
            ptt = speakerId == nil ? .idle : .busy
        }
    }

    // MARK: - Ciudad

    func selectCity(_ newCity: RadioCity) {
        automaticCity = false
        UserDefaults.standard.set(newCity.id, forKey: "radio.manualCity")
        changeCity(to: newCity)
    }

    func useAutomaticCity() {
        automaticCity = true
        UserDefaults.standard.removeObject(forKey: "radio.manualCity")
        cityCandidate = nil
        if let here = NavigationEngine.shared.location?.coordinate, let detected = RadioCity.containing(here), detected != city {
            changeCity(to: detected)
        }
    }

    /// Cambia de sala solo tras 3 lecturas seguidas en otra ciudad (evita saltos por un GPS aislado).
    private func checkCity() {
        guard automaticCity, let location = NavigationEngine.shared.location, location.horizontalAccuracy < 200,
              let detected = RadioCity.containing(location.coordinate) else { return }
        guard detected != city else { cityCandidate = nil; return }
        let count = cityCandidate?.city == detected ? (cityCandidate?.count ?? 0) + 1 : 1
        cityCandidate = (detected, count)
        if count >= 3 {
            cityCandidate = nil
            changeCity(to: detected)
        }
    }

    private func changeCity(to newCity: RadioCity) {
        guard newCity != city || drivers.isEmpty else { return }
        city = newCity
        speakerId = nil
        transmittingSince = nil
        connect()
    }

    // MARK: - Push-to-Talk

    /// Dedo sobre el botón (aún no transmite).
    func pressBegan() {
        switch ptt {
        case .idle: ptt = .pressing
        case .busy: ptt = .queued // pide turno
        default: break
        }
    }

    /// Pasó el tiempo mínimo con el dedo puesto: empieza a transmitir.
    func pressConfirmed() {
        guard ptt == .pressing, speakerId == nil, connection == .connected else { return }
        ptt = .transmitting
        speakerId = myId
        transmittingSince = Date()
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    /// Soltó o deslizó fuera: si transmitía, se crea un único reporte de esa transmisión.
    func pressEnded(cancelled: Bool = false) {
        switch ptt {
        case .pressing:
            ptt = .idle
        case .transmitting:
            let duration = Date().timeIntervalSince(transmittingSince ?? Date())
            speakerId = nil
            transmittingSince = nil
            ptt = .idle
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            if !cancelled, duration >= 0.6 { addMyReport(duration: duration) }
        default:
            break
        }
    }

    func cancelTurn() {
        if ptt == .queued { ptt = speakerId == nil ? .idle : .busy }
    }

    private func addMyReport(duration: TimeInterval) {
        let me = NavigationEngine.shared.location
        // Sin permiso o sin buena señal: se transmite igual, pero el reporte queda sin marcador.
        let coordinate = (me?.horizontalAccuracy ?? 999) < 100 ? me?.coordinate : nil
        let profile = MapStore.shared.profile
        let report = VoiceReport(id: UUID(), driverId: myId, alias: profile.nickname, avatar: profile.avatar, city: city.name,
                                 date: Date(), coordinate: coordinate, category: .info, transcript: nil, duration: duration)
        reports.insert(report, at: 0)
        pendingCategoryReport = report.id
        Task {
            try? await Task.sleep(for: .seconds(8))
            if pendingCategoryReport == report.id { pendingCategoryReport = nil }
        }
    }

    func setCategory(_ category: VoiceReportCategory, for id: UUID) {
        guard let index = reports.firstIndex(where: { $0.id == id }) else { return }
        reports[index].category = category
        pendingCategoryReport = nil
    }

    // MARK: - Reportes y conductores

    var visibleReports: [VoiceReport] {
        let blocked = MapStore.shared.blockedDrivers
        return reports.filter { !hiddenCategories.contains($0.category) && !blocked.contains($0.driverId) }
    }

    var visibleDrivers: [RadioDriver] {
        let blocked = MapStore.shared.blockedDrivers
        return drivers.filter { !blocked.contains($0.id) }
    }

    var speaker: RadioDriver? { speakerId.flatMap { id in drivers.first { $0.id == id } } }

    func confirm(_ report: VoiceReport) {
        guard let index = reports.firstIndex(where: { $0.id == report.id }), !reports[index].confirmedByMe, report.driverId != myId else { return }
        reports[index].confirmedByMe = true
        if case .confirmed(let n) = reports[index].verification {
            reports[index].verification = .confirmed(n + 1)
        } else {
            reports[index].verification = .confirmed(1)
        }
    }

    func block(_ driverId: UUID) {
        MapStore.shared.block(driverId)
        objectWillChange.send()
    }

    func toggle(_ category: VoiceReportCategory) {
        if hiddenCategories.contains(category) { hiddenCategories.remove(category) } else { hiddenCategories.insert(category) }
    }

    // MARK: - Datos simulados

    private func refreshMe() {
        guard let index = drivers.firstIndex(where: { $0.isMe }) else { return }
        drivers[index].sharesLocation = sharesLocation
        drivers[index].coordinate = sharesLocation ? NavigationEngine.shared.location?.coordinate : nil
    }

    private func loadRoom() {
        let center = city.coordinate
        var generator = SeededGenerator(seed: city.id.unicodeScalars.reduce(UInt64(1469598103934665603)) { ($0 ^ UInt64($1.value)) &* 1099511628211 })
        func near(_ km: Double) -> CLLocationCoordinate2D {
            let dLat = Double.random(in: -km...km, using: &generator) / 111
            let dLng = Double.random(in: -km...km, using: &generator) / 111
            return .init(latitude: center.latitude + dLat, longitude: center.longitude + dLng)
        }
        let people: [(String, String, String, Bool)] = [
            ("Puma22", "f:man", "Carro", true), ("LaMona", "f:woman", "Moto", true), ("Tigre_Vial", "f:beard", "Camioneta", false),
            ("Andrea.R", "f:curly", "Carro", true), ("DonJulio", "f:older", "Taxi", false), ("Camila", "f:blonde", "Carro", true),
            ("Rutero", "😎", "Moto", false), ("Pablo M", "f:white", "Bus", true),
        ]
        let me = MapStore.shared.profile
        drivers = [RadioDriver(id: myId, alias: me.nickname, avatar: me.avatar, vehicle: me.vehicle.title,
                               sharesLocation: sharesLocation, coordinate: sharesLocation ? NavigationEngine.shared.location?.coordinate : nil, isMe: true)]
            + people.map { RadioDriver(id: UUID(), alias: $0.0, avatar: $0.1, vehicle: $0.2, sharesLocation: $0.3,
                                       coordinate: $0.3 ? near(6) : nil, heading: Double.random(in: 0..<360, using: &generator)) }
        let samples: [(VoiceReportCategory, String, Int, Bool)] = [
            (.traffic, "Trancón pesado en la calle principal, mejor tomen la paralela.", 3, true),
            (.accident, "Choque entre dos carros en el carril izquierdo, ya llegó tránsito.", 9, true),
            (.hazard, "Hueco grande en el carril derecho después del puente.", 17, true),
            (.blocked, "Vía bloqueada por manifestación, desvíen por la avenida.", 26, true),
            (.info, "Buenas tardes, la vía al aeropuerto va fluida.", 34, false),
            (.closure, "Cierre por obras en la noche, solo un carril habilitado.", 48, true),
        ]
        reports = samples.enumerated().map { index, sample in
            let author = drivers[1 + index % (drivers.count - 1)]
            return VoiceReport(id: UUID(), driverId: author.id, alias: author.alias, avatar: author.avatar, city: city.name,
                               date: Date().addingTimeInterval(-Double(sample.2) * 60), coordinate: sample.3 ? near(5) : nil,
                               category: sample.0, transcript: sample.1,
                               verification: index % 3 == 0 ? .confirmed(index + 2) : .unverified, duration: Double(4 + index))
        }
    }

    /// Cada ~9 s puede hablar un conductor (unos segundos) y se mueven los que comparten ubicación.
    private func simulateRoom() {
        guard connection == .connected else { return }
        for index in drivers.indices where !drivers[index].isMe && drivers[index].sharesLocation {
            if let c = drivers[index].coordinate {
                drivers[index].coordinate = .init(latitude: c.latitude + Double.random(in: -0.002...0.002),
                                                  longitude: c.longitude + Double.random(in: -0.002...0.002))
            }
        }
        refreshMe()
        guard speakerId == nil, ptt != .transmitting, ptt != .pressing, Bool.random() else { return }
        let others = visibleDrivers.filter { !$0.isMe }
        guard let talker = others.randomElement() else { return }
        speakerId = talker.id
        if ptt == .idle { ptt = .busy }
        Task {
            try? await Task.sleep(for: .seconds(Double.random(in: 3...5)))
            guard speakerId == talker.id else { return }
            speakerId = nil
            // Si pidió turno, se le avisa que ya puede hablar (no se abre el micrófono sin su dedo).
            if ptt == .queued {
                ptt = .idle
                turnGranted = Date()
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } else if ptt == .busy {
                ptt = .idle
            }
        }
    }
}

/// Aleatorio repetible por ciudad (los mismos conductores simulados al volver).
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed == 0 ? 0x9E3779B97F4A7C15 : seed }
    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }
}
