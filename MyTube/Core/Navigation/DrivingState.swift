import Combine
import CoreLocation
import SwiftUI

/// ¿El carro va en movimiento? Lo usan el reproductor (video bloqueado, solo audio) y los juegos
/// (modo pasajero). Comparte el GPS de NavigationEngine: no crea otro CLLocationManager.
///
/// En movimiento: más de 10 km/h en dos lecturas seguidas. Detenido: menos de 5 km/h durante 15 s.
@MainActor
final class DrivingState: ObservableObject {
    static let shared = DrivingState()

    @Published private(set) var isMoving = false
    /// El usuario confirmó que va de pasajero (dura hasta cerrar la app o detenerse 5 min).
    @Published private(set) var passengerConfirmed = false

    static let movingSpeed: CLLocationSpeed = 10 / 3.6
    static let stoppedSpeed: CLLocationSpeed = 5 / 3.6

    private var fastReadings = 0
    private var slowSince: Date?
    private var cancellable: AnyCancellable?
    private var watchers = 0

    private init() {
        cancellable = NavigationEngine.shared.$speed
            .receive(on: RunLoop.main)
            .sink { [weak self] speed in self?.update(speed) }
    }

    /// Pantallas que necesitan saber si el carro se mueve (encienden el GPS mientras están abiertas).
    func beginWatching() {
        watchers += 1
        NavigationEngine.shared.start()
    }

    func endWatching() {
        watchers = max(0, watchers - 1)
        if watchers == 0 { NavigationEngine.shared.stopIfIdle() }
    }

    func confirmPassenger() {
        passengerConfirmed = true
    }

    /// Para las pruebas: decide con una velocidad dada (m/s) y una hora.
    func update(_ speed: CLLocationSpeed, at now: Date = Date()) {
        if speed >= Self.movingSpeed {
            fastReadings += 1
            slowSince = nil
            if fastReadings >= 2 { isMoving = true }
        } else {
            fastReadings = 0
            if speed < Self.stoppedSpeed {
                let since = slowSince ?? now
                slowSince = since
                if now.timeIntervalSince(since) >= 15 { isMoving = false }
                // Detenido un buen rato: se vuelve a preguntar si va de pasajero.
                if now.timeIntervalSince(since) >= 300 { passengerConfirmed = false }
            }
        }
    }

    /// Mientras se conduce no se permite lo táctil que distrae (video, juegos con pantalla).
    var restrictsTouch: Bool { isMoving && !passengerConfirmed }
}

/// Pantalla que tapa el video cuando el carro se mueve: el audio sigue sonando.
struct DrivingVideoShield: View {
    @ObservedObject var driving: DrivingState
    let minimize: () -> Void
    @State private var askPassenger = false

    var body: some View {
        ZStack {
            Color.black.opacity(0.94).ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: "car.side.fill")
                    .font(.system(size: 54, weight: .semibold))
                    .foregroundStyle(.white)
                Text("Video disponible al detenerte")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                Text("Por tu seguridad, mientras el carro se mueve solo suena el audio.")
                    .font(.body)
                    .foregroundStyle(.white.opacity(0.75))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 30)
                HStack(spacing: 12) {
                    Button { askPassenger = true } label: {
                        Label("Soy pasajero", systemImage: "person.fill.checkmark").frame(minWidth: 150, minHeight: 52)
                    }
                    .buttonStyle(.bordered).tint(.white)
                    Button(action: minimize) {
                        Label("Seguir con audio", systemImage: "chevron.down").frame(minWidth: 150, minHeight: 52)
                    }
                    .buttonStyle(.accentProminent)
                    // Fondo siempre negro: el botón va en blanco aunque el teléfono esté en modo claro.
                    .environment(\.colorScheme, .dark)
                }
                .font(.headline)
            }
        }
        .confirmationDialog("¿Vas de pasajero?", isPresented: $askPassenger, titleVisibility: .visible) {
            Button("Sí, no voy conduciendo") { driving.confirmPassenger() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Confirma que no eres quien maneja. Mirar video al conducir es peligroso y está prohibido.")
        }
    }
}
