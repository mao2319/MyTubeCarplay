import SwiftUI

/// Ventana dedicada de Juegos: se abre desde el botón flotante del inicio.
/// Agrupa todos los juegos en un solo lugar para no alargar la pantalla principal.
/// Al elegir uno, se cierra y el inicio lo arranca (respetando plan de pago y modo pasajero).
struct GamesView: View {
    /// El inicio recibe el juego elegido y lo arranca tras cerrar esta ventana.
    let onPick: (GameKind) -> Void
    @ObservedObject private var store = PurchaseStore.shared
    @Environment(\.dismiss) private var dismiss

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 14, alignment: .top)]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(GameKind.games) { kind in
                        Button { onPick(kind) } label: { GameCard(kind: kind, locked: !store.canPlay(kind)) }
                            .buttonStyle(PressableStyle())
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)

                Text("Se juegan con la voz, sin mirar la pantalla. También: «Oye Siri, Let's Go abre ahorcado».")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
                    .padding(.bottom, 24)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Juegos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel(Text("Cerrar"))
                }
            }
        }
    }
}

/// Botón flotante del inicio que abre la ventana de Juegos.
struct GamesFloatingButton: View {
    let action: () -> Void
    @State private var pulse = false

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(LinearGradient(colors: [Color(hex: "#7C5CFF"), Color(hex: "#5B2ED4")],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: "gamecontroller.fill")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 60, height: 60)
            .shadow(color: Color(hex: "#5B2ED4").opacity(0.45), radius: 12, y: 6)
            .overlay(Circle().strokeBorder(.white.opacity(0.25), lineWidth: 1))
            .scaleEffect(pulse ? 1.04 : 1)
        }
        .buttonStyle(PressableStyle())
        .padding(.trailing, 20)
        .padding(.bottom, 16)
        .accessibilityLabel(Text("Juegos"))
        .onAppear {
            withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) { pulse = true }
        }
    }
}

/// Botón flotante de ayuda: abre un chat de WhatsApp con soporte (número del portal).
/// Ícono oficial de WhatsApp (silueta de Simple Icons, CC0; marca de Meta) sobre su verde.
struct HelpFloatingButton: View {
    let url: URL?
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button {
            if let url { openURL(url) }
        } label: {
            ZStack {
                Circle().fill(Color(hex: "#25D366"))
                Image("whatsapp-logo")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 32, height: 32)
                    .foregroundStyle(.white)
            }
            // Mismo tamaño que el botón de Juegos.
            .frame(width: 60, height: 60)
            .shadow(color: Color(hex: "#25D366").opacity(0.45), radius: 12, y: 6)
            .overlay(Circle().strokeBorder(.white.opacity(0.25), lineWidth: 1))
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(Text("Ayuda por WhatsApp"))
        .accessibilityHint(Text("Abre un chat con soporte de Let's Go MyCar"))
    }
}
