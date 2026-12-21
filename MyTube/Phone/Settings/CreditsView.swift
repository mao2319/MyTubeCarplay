import SwiftUI

/// Créditos de la app, con el estilo de «Información» de Apple: ícono, autor y contacto.
struct CreditsView: View {
    private enum Credits {
        static let author = "Mauricio Campos"
        static let company = "Capital Games Colombia"
        static let phoneDisplay = "+57 301 622 6348"
        static let phoneDigits = "573016226348"
        static let email = "mauricio.campos.oviedo@gmail.com"
    }

    @Environment(\.openURL) private var openURL
    @State private var copied: String?

    var body: some View {
        List {
            Section {
                VStack(spacing: 12) {
                    Image("AppIconPreview")
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 108, height: 108)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .shadow(color: .black.opacity(0.18), radius: 14, y: 8)
                        .accessibilityHidden(true)
                    Text("Let's Go MyCar").font(.title2.weight(.bold))
                    Text("Versión \(Bundle.main.versionString)").font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
                .listRowBackground(Color.clear)
            }

            Section {
                HStack(spacing: 14) {
                    Text("MC")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 56, height: 56)
                        .background(LinearGradient(colors: [Color(hex: "#FF2D55"), Color(hex: "#AF52DE"), Color(hex: "#0A84FF")],
                                                   startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(Credits.author).font(.headline)
                        Text(Credits.company).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 6)
            } header: {
                Text("Diseño y desarrollo")
            }

            Section {
                contactRow(title: "WhatsApp", value: Credits.phoneDisplay, symbol: "message.fill", tint: Color(hex: "#25B65D"),
                           url: URL(string: "https://wa.me/\(Credits.phoneDigits)"), copy: Credits.phoneDisplay)
                contactRow(title: "Llamar", value: Credits.phoneDisplay, symbol: "phone.fill", tint: Color(hex: "#30D158"),
                           url: URL(string: "tel://\(Credits.phoneDigits)"), copy: Credits.phoneDisplay)
                contactRow(title: "Correo", value: Credits.email, symbol: "envelope.fill", tint: Color(hex: "#0A84FF"),
                           url: URL(string: "mailto:\(Credits.email)"), copy: Credits.email)
            } header: {
                Text("Contacto")
            } footer: {
                if let copied {
                    Text("Copiado: \(copied)")
                } else {
                    Text("Mantén presionado un dato para copiarlo.")
                }
            }

            Section {
                VStack(spacing: 4) {
                    Text("Hecho en Colombia 🇨🇴").font(.footnote.weight(.semibold))
                    Text("© \(String(Calendar.current.component(.year, from: Date()))) \(Credits.company)")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
        }
        .listStyle(.insetGrouped)
        // Textos en negro o blanco según el modo (no en el rojo de acento).
        .tint(.primary)
        .foregroundStyle(.primary)
        .navigationTitle("Créditos")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func contactRow(title: LocalizedStringKey, value: String, symbol: String, tint: Color, url: URL?, copy: String) -> some View {
        Button {
            if let url { openURL(url) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(tint.gradient, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).foregroundStyle(.primary)
                    Text(value).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer()
                Image(systemName: "arrow.up.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
        }
        .contextMenu {
            Button {
                UIPasteboard.general.string = copy
                copied = copy
            } label: { Label("Copiar", systemImage: "doc.on.doc") }
        }
    }
}
