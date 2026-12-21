import SwiftUI

/// Botón destacado con el color de acento (negro en modo claro, blanco en modo oscuro).
/// `.borderedProminent` siempre pinta el texto en blanco: en modo oscuro quedaba blanco sobre blanco.
/// Aquí el texto toma el color contrario al fondo, legible en ambos modos.
/// Con un `.tint` de color propio (verde, azul, morado) se sigue usando `.borderedProminent`.
struct AccentProminentButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        ProminentButton(configuration: configuration)
    }

    private struct ProminentButton: View {
        let configuration: PrimitiveButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            Button(role: configuration.role, action: configuration.trigger) {
                configuration.label
                    .foregroundStyle(isEnabled ? Color(.systemBackground) : Color.secondary)
            }
            .buttonStyle(.borderedProminent)
        }
    }
}

extension PrimitiveButtonStyle where Self == AccentProminentButtonStyle {
    static var accentProminent: AccentProminentButtonStyle { AccentProminentButtonStyle() }
}
