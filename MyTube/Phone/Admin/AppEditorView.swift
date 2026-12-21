import SwiftUI

struct AppEditorView: View {
    @EnvironmentObject private var catalog: AppCatalogStore
    @Environment(\.dismiss) private var dismiss

    private let original: LinkedApp?
    @State private var urlText: String
    @State private var names: [String: String]
    @State private var symbolName: String
    @State private var tint: Color
    @State private var isEnabled: Bool
    @State private var useDesktopMode: Bool
    @State private var testing: LinkedApp?

    static let languages = ["es", "en", "pt", "fr", "it", "de"]
    static let symbols = ["play.rectangle.fill", "music.note", "camera.fill", "bubble.left.fill", "tv.fill",
                          "film.fill", "headphones", "newspaper.fill", "globe", "gamecontroller.fill",
                          "sportscourt.fill", "mic.fill"]

    init(app: LinkedApp?) {
        original = app
        _urlText = State(initialValue: app?.url.absoluteString ?? "https://")
        _names = State(initialValue: app?.names ?? [:])
        _symbolName = State(initialValue: app?.symbolName ?? "globe")
        _tint = State(initialValue: app?.tint ?? Color(hex: "#5B6CFF"))
        _isEnabled = State(initialValue: app?.isEnabled ?? true)
        _useDesktopMode = State(initialValue: app?.useDesktopMode ?? false)
    }

    private var normalizedURL: URL? {
        var text = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.lowercased().hasPrefix("http") { text = "https://" + text }
        guard let url = URL(string: text), url.scheme == "https", let host = url.host, host.contains(".") else { return nil }
        return url
    }

    private var draft: LinkedApp? {
        guard let url = normalizedURL else { return nil }
        var app = original ?? LinkedApp(url: url, names: [:], symbolName: symbolName, tintHex: tint.hexString)
        app.url = url
        app.names = names.filter { !$0.value.trimmingCharacters(in: .whitespaces).isEmpty }
        app.symbolName = symbolName
        app.tintHex = tint.hexString
        app.isEnabled = isEnabled
        app.useDesktopMode = useDesktopMode
        return app
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Spacer()
                        if let draft {
                            VStack(spacing: 8) {
                                AppIconView(app: draft, size: 76)
                                Text(draft.displayName).font(.headline)
                            }
                        } else {
                            Image(systemName: "link.badge.plus")
                                .font(.system(size: 44))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .listRowBackground(Color.clear)
                }

                Section {
                    TextField("https://m.youtube.com", text: $urlText)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Link")
                } footer: {
                    if normalizedURL == nil && urlText.count > 8 {
                        Text("Ingresa un link https válido.").foregroundStyle(.primary)
                    }
                }

                Section {
                    ForEach(Self.languages, id: \.self) { code in
                        LabeledContent {
                            TextField(String(localized: "Nombre"), text: binding(for: code))
                                .multilineTextAlignment(.trailing)
                        } label: {
                            HStack(spacing: 6) {
                                Text(Locale.current.localizedString(forLanguageCode: code)?.capitalized ?? code)
                                if code == LocalizedName.deviceLanguageCode {
                                    Text("Dispositivo")
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 6).padding(.vertical, 2)
                                        .background(Color.accentColor.opacity(0.15), in: Capsule())
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                        }
                    }
                } header: {
                    Text("Nombre por idioma")
                } footer: {
                    Text("Se muestra el nombre del idioma del dispositivo; si falta, se usa inglés o el dominio.")
                }

                Section("Icono") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 12) {
                        ForEach(Self.symbols, id: \.self) { symbol in
                            Button { symbolName = symbol } label: {
                                Image(systemName: symbol)
                                    .font(.system(size: 18, weight: .semibold))
                                    .frame(width: 40, height: 40)
                                    .foregroundStyle(symbolName == symbol ? .white : .primary)
                                    .background(symbolName == symbol ? AnyShapeStyle(tint.gradient) : AnyShapeStyle(Color(.tertiarySystemFill)),
                                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                    ColorPicker("Color", selection: $tint, supportsOpacity: false)
                    Text("Si el sitio publica un icono, se usa automáticamente.")
                        .font(.footnote).foregroundStyle(.secondary)
                }

                Section {
                    Toggle("Activa", isOn: $isEnabled)
                    Toggle("Versión de escritorio", isOn: $useDesktopMode)
                }

                Section {
                    Button {
                        testing = draft
                    } label: {
                        Label("Probar", systemImage: "play.circle.fill")
                    }
                    .disabled(draft == nil)
                }
            }
            .navigationTitle(original == nil ? String(localized: "Nueva app") : String(localized: "Editar app"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        guard let draft else { return }
                        if let original, original.host != draft.host { IconProvider.shared.clearSiteIcon(for: original) }
                        catalog.upsert(draft)
                        dismiss()
                    }
                    .disabled(draft == nil)
                }
            }
            .fullScreenCover(item: $testing) { app in WebPlayerView(app: app) }
        }
    }

    private func binding(for code: String) -> Binding<String> {
        Binding(get: { names[code] ?? "" }, set: { names[code] = $0 })
    }
}
