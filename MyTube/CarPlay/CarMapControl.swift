import Foundation

/// Órdenes de CarPlay al mapa (perilla, touchpad o botones, para autos sin pantalla táctil):
/// mover, acercar, alejar y volver a seguir el vehículo. El mapa del auto las escucha y mueve su cámara.
@MainActor
final class CarMapControl: ObservableObject {
    static let shared = CarMapControl()

    enum Command: Equatable {
        /// Desplazamiento en fracciones de pantalla (x a la derecha, y hacia abajo).
        case pan(dx: Double, dy: Double)
        case zoomIn, zoomOut, recenter
    }

    struct Request: Equatable {
        let id = UUID()
        let command: Command
    }

    @Published private(set) var request: Request?

    func send(_ command: Command) { request = Request(command: command) }
}
