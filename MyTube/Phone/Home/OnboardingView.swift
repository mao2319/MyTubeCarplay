import SwiftUI

/// Presentación de la primera vez: qué hace la app antes de pedir nada (sin cobro).
struct OnboardingView: View {
    let finish: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var page = 0

    private struct Page {
        let image: String
        let systemImage: String?
        let title: LocalizedStringKey
        let text: LocalizedStringKey
    }

    private let pages: [Page] = [
        Page(image: "radio-mic", systemImage: nil, title: "Di «Go» y pide lo que necesites",
             text: "«Go, llévame a casa», «Go, pon la radio», «Go, busca una gasolinera». Manejas con las manos en el volante."),
        Page(image: "", systemImage: "map.fill", title: "Let's Go Maps",
             text: "Rutas con voz, tráfico en vivo, peajes, pico y placa y reportes de la comunidad. Pide ayuda en la vía con SOS."),
        Page(image: "radio-walkie", systemImage: nil, title: "Radio de conductores",
             text: "Habla con los conductores de tu ciudad como en un walkie-talkie. Di «Go, habla en la radio» sin tocar la pantalla."),
    ]

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                ForEach(pages.indices, id: \.self) { index in
                    let item = pages[index]
                    VStack(spacing: 22) {
                        Spacer()
                        Group {
                            if let symbol = item.systemImage {
                                MapAppIcon(size: 150).clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
                                    .accessibilityLabel(Text(symbol == "map.fill" ? "Let's Go Maps" : ""))
                            } else {
                                Image(item.image).resizable().scaledToFit().frame(width: 150, height: 150)
                            }
                        }
                        .shadow(color: .black.opacity(0.18), radius: 16, y: 8)
                        Text(item.title).font(.title.weight(.bold)).multilineTextAlignment(.center)
                        Text(item.text).font(.title3).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        Spacer()
                    }
                    .padding(.horizontal, 30)
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))

            Button {
                if page < pages.count - 1 {
                    withAnimation { page += 1 }
                } else {
                    finish()
                    dismiss()
                }
            } label: {
                Text(page < pages.count - 1 ? "Siguiente" : "Empezar")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 56)
            }
            .buttonStyle(.borderedProminent)
            .padding(.horizontal, 24)
            .padding(.bottom, 12)
            if page < pages.count - 1 {
                Button("Saltar") {
                    finish()
                    dismiss()
                }
                .font(.subheadline.weight(.semibold))
                .padding(.bottom, 16)
            } else {
                Text("Sin pagos para empezar. Puedes probar la versión completa más adelante.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .padding(.horizontal, 30).padding(.bottom, 16)
            }
        }
        .interactiveDismissDisabled()
    }
}
