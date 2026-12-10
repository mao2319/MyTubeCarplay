import Combine
import CoreLocation
import Foundation

/// Distancias de carrera.
enum RaceDistance: String, CaseIterable, Identifiable, Codable, Sendable {
    case eighthMile, quarterMile, hundredMeters, oneKilometer

    var id: String { rawValue }
    var meters: Double {
        switch self {
        case .eighthMile: 201.168
        case .quarterMile: 402.336
        case .hundredMeters: 100
        case .oneKilometer: 1_000
        }
    }
    var title: String {
        switch self {
        case .eighthMile: String(localized: "⅛ milla")
        case .quarterMile: String(localized: "¼ milla")
        case .hundredMeters: "100 m"
        case .oneKilometer: "1 km"
        }
    }
}

/// Resultado guardado de una corrida.
struct RaceResult: Identifiable, Codable, Equatable {
    var id = UUID()
    var date = Date()
    var distance: RaceDistance
    var time: TimeInterval
    var topSpeedKmh: Double
    var zeroToHundred: TimeInterval?
}

/// Cronómetro de carrera por GPS: se arma, arranca solo al acelerar desde cero y
/// se detiene al cubrir la distancia elegida. Mide tiempo, velocidad punta y 0–100 km/h.
/// Pensado para uso en pista cerrada.
@MainActor
final class RaceTimer: ObservableObject {
    enum Phase: Equatable { case idle, armed, running, finished }

    @Published private(set) var phase: Phase = .idle
    @Published var distance: RaceDistance = .quarterMile
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var coveredMeters: Double = 0
    @Published private(set) var currentSpeedKmh: Double = 0
    @Published private(set) var topSpeedKmh: Double = 0
    @Published private(set) var zeroToHundred: TimeInterval?
    @Published private(set) var lastResult: RaceResult?
    @Published private(set) var results: [RaceResult]

    private let engine = NavigationEngine.shared
    private var ticker: Task<Void, Never>?
    private var startDate: Date?
    private var lastLocation: CLLocation?
    private let key = "race.results"

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([RaceResult].self, from: data) {
            results = saved
        } else {
            results = []
        }
    }

    var progress: Double { min(1, coveredMeters / distance.meters) }

    /// Arma el cronómetro: empieza a seguir la ubicación y espera el lanzamiento.
    func arm() {
        reset(keepPhase: false)
        engine.start()
        phase = .armed
        startTicker()
    }

    func cancel() {
        ticker?.cancel(); ticker = nil
        phase = .idle
        reset(keepPhase: true)
    }

    private func reset(keepPhase: Bool) {
        elapsed = 0; coveredMeters = 0; topSpeedKmh = 0; currentSpeedKmh = 0
        zeroToHundred = nil; startDate = nil; lastLocation = nil
        if !keepPhase { phase = .idle }
    }

    private func startTicker() {
        ticker?.cancel()
        ticker = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self else { return }
                self.tick()
            }
        }
    }

    private func tick() {
        let speedKmh = max(0, engine.speed * 3.6)
        currentSpeedKmh = speedKmh

        switch phase {
        case .armed:
            // Lanzamiento: pasa de casi detenido a moverse.
            if speedKmh > 8 {
                phase = .running
                startDate = Date()
                lastLocation = engine.location
                topSpeedKmh = speedKmh
            }
        case .running:
            if let start = startDate { elapsed = Date().timeIntervalSince(start) }
            if let current = engine.location {
                if let last = lastLocation {
                    let step = current.distance(from: last)
                    if step.isFinite, step < 500 { coveredMeters += step }
                }
                lastLocation = current
            }
            topSpeedKmh = max(topSpeedKmh, speedKmh)
            if zeroToHundred == nil, speedKmh >= 100 { zeroToHundred = elapsed }
            if coveredMeters >= distance.meters { finish() }
        default:
            break
        }
    }

    private func finish() {
        ticker?.cancel(); ticker = nil
        phase = .finished
        let result = RaceResult(distance: distance, time: elapsed, topSpeedKmh: topSpeedKmh, zeroToHundred: zeroToHundred)
        lastResult = result
        results.insert(result, at: 0)
        if results.count > 50 { results = Array(results.prefix(50)) }
        if let data = try? JSONEncoder().encode(results) { UserDefaults.standard.set(data, forKey: key) }
        engine.stopIfIdle()
    }

    func clearHistory() {
        results = []
        UserDefaults.standard.removeObject(forKey: key)
    }

    static func format(_ t: TimeInterval) -> String {
        String(format: "%.2f s", t)
    }
}
