import CarPlay
import UIKit

/// Escena de CarPlay. Con el entitlement de navegación recibe una CPWindow donde se dibuja el WebView.
@MainActor
final class CarPlaySceneDelegate: UIResponder, @preconcurrency CPTemplateApplicationSceneDelegate {
    // Apps de navegación (carplay-maps): ventana propia para el video.
    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didConnect interfaceController: CPInterfaceController,
                                  to window: CPWindow) {
        CarPlayCoordinator.shared.connect(interfaceController, window: window)
    }

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didDisconnect interfaceController: CPInterfaceController,
                                  from window: CPWindow) {
        CarPlayCoordinator.shared.disconnect()
    }

    // Apps solo de audio: sin ventana, únicamente plantillas (radio).
    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didConnect interfaceController: CPInterfaceController) {
        CarPlayCoordinator.shared.connect(interfaceController, window: nil)
    }

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didDisconnectInterfaceController interfaceController: CPInterfaceController) {
        CarPlayCoordinator.shared.disconnect()
    }
}
