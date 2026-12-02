import CoreMotion
import Foundation

/// Detecta si el vehículo está en movimiento (Core Motion: actividad "automotive" no estacionaria).
@MainActor
final class DrivingMonitor: ObservableObject {
    static let shared = DrivingMonitor()

    @Published private(set) var isDriving = false

    private let manager = CMMotionActivityManager()
    private var running = false

    func start() {
        guard !running, CMMotionActivityManager.isActivityAvailable() else { return }
        running = true
        manager.startActivityUpdates(to: .main) { [weak self] activity in
            guard let activity else { return }
            let driving = activity.automotive && !activity.stationary && activity.confidence != .low
            Task { @MainActor in self?.isDriving = driving }
        }
    }

    func stop() {
        guard running else { return }
        manager.stopActivityUpdates()
        running = false
        isDriving = false
    }
}
