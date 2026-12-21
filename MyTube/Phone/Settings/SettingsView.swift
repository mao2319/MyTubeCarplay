import AVFoundation
import StoreKit
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var directory: RadioDirectory
    @ObservedObject private var store = PurchaseStore.shared
    @ObservedObject private var knowledge = KnowledgeSync.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.requestReview) private var requestReview
    @State private var showPaywall = false
    @State private var manageSubscriptions = false
    @State private var showRedeem = false
    @State private var storeNotice: String?
    @Environment(\.openURL) private var openURL
    @ObservedObject private var map = MapStore.shared

    var body: some View {
        NavigationStack {
            Form {
                premiumSection

                Section {
                    NavigationLink { AccountView() } label: {
                        SettingsRow(title: "Cuenta de conductor", systemImage: "person.crop.circle.fill", tint: .blue)
                    }
                } footer: {
                    Text("Asocia tu correo con un código de seguridad para conservar tu perfil y tus estrellas.")
                }

                Section {
                    NavigationLink {
                        AdminGate { AdminAppsView() }
                    } label: {
                        SettingsRow(title: "Administrar apps", systemImage: "square.grid.2x2.fill", tint: .blue)
                    }
                    NavigationLink {
                        AdminGate { SessionsView() }
                    } label: {
                        SettingsRow(title: "Sesiones", systemImage: "person.badge.key.fill", tint: .indigo)
                    }
                } header: {
                    Text("Administración")
                } footer: {
                    Text("Protegido con Face ID o el código del iPhone.")
                }

                assistantSection

                Section("Sonido") {
                    NavigationLink {
                        if store.canUseEqualizer { EqualizerView() } else { PaywallView() }
                    } label: {
                        HStack {
                            SettingsRow(title: "Ecualizador", systemImage: "slider.vertical.3", tint: .pink)
                            Spacer()
                            if store.canUseEqualizer {
                                Text(settings.equalizer.isEnabled ? currentPresetName : String(localized: "Desactivado"))
                                    .foregroundStyle(.secondary)
                            } else {
                                Image(systemName: "lock.fill").foregroundStyle(.secondary)
                            }
                        }
                    }
                    Toggle(isOn: $settings.soundEffects) {
                        SettingsRow(title: "Efectos de sonido en juegos", systemImage: "speaker.wave.2.fill", tint: .orange)
                    }
                }

                Section {
                    Toggle(isOn: $settings.iridescentBorder) {
                        SettingsRow(title: "Borde tornasol", systemImage: "sparkles", tint: .purple)
                    }
                    if settings.iridescentBorder {
                        IridescentFrame(enabled: true) {
                            LinearGradient(colors: [.black, Color(white: 0.15)], startPoint: .top, endPoint: .bottom)
                                .overlay(Image(systemName: "play.fill").font(.title).foregroundStyle(.white.opacity(0.9)))
                        }
                        .frame(height: 140)
                        .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
                    }
                } header: {
                    Text("Apariencia")
                } footer: {
                    Text("Efecto de luz animada, como el de Siri, alrededor del video.")
                }

                Section("Let's Go Maps") {
                    NavigationLink { MapSettingsSheet() } label: {
                        SettingsRow(title: "Ajustes del mapa", systemImage: "map.fill", tint: Color(hex: "#1A5CFF"))
                    }
                    NavigationLink { GarageSheet() } label: {
                        SettingsRow(title: "Garaje y conductor", systemImage: "car.side.fill", tint: Color(hex: "#F23D5C"))
                    }
                }

                Section("Emisoras") {
                    NavigationLink {
                        RadioLocationView()
                    } label: {
                        HStack {
                            SettingsRow(title: "Ubicación de la radio", systemImage: "location.fill", tint: .orange)
                            Spacer()
                            Text(directory.isUsingCurrentLocation ? String(localized: "Automática") : (directory.place?.title ?? ""))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }

                Section {
                    Toggle(isOn: $settings.pauseWhileDriving) {
                        SettingsRow(title: "Pausar video en movimiento", systemImage: "car.side.fill", tint: .green)
                    }
                } header: {
                    Text("Seguridad")
                } footer: {
                    Text("En CarPlay el video se pausa cuando el vehículo está en movimiento. El audio continúa.")
                }

                Section {
                    Picker(selection: $settings.carLayout) {
                        Text("Vertical").tag(CarLayout.vertical)
                        Text("Horizontal").tag(CarLayout.horizontal)
                        Text("Automática").tag(CarLayout.automatic)
                    } label: {
                        SettingsRow(title: "Pantalla del vehículo", systemImage: "rectangle.portrait.on.rectangle.portrait.fill", tint: .teal)
                    }
                    carPlayStatusRow
                } header: {
                    Text("CarPlay")
                } footer: {
                    Text("Vertical muestra la web como en el iPhone, en una columna centrada. Automática usa toda la pantalla y sigue su orientación si rota. iOS solo muestra la app en el auto si se firmó con el permiso de CarPlay; las firmas con Apple ID gratuito, Sideloadly o AltStore lo eliminan.")
                }

                Section {
                    NavigationLink { PrivacyDataView() } label: {
                        SettingsRow(title: "Privacidad y datos", systemImage: "hand.raised.fill", tint: .blue)
                    }
                } header: {
                    Text("Privacidad")
                } footer: {
                    Text("Política de privacidad, términos, permisos, notificaciones y eliminar tus datos.")
                }

                Section {
                    LabeledContent("Versión", value: Bundle.main.versionString)
                    NavigationLink { CreditsView() } label: {
                        SettingsRow(title: "Créditos", systemImage: "person.crop.circle.badge.checkmark", tint: .pink)
                    }
                    Button {
                        Task {
                            await knowledge.sync()
                            await RemoteConfigStore.shared.sync()
                        }
                    } label: {
                        HStack {
                            SettingsRow(title: "Actualizar contenido de juegos", systemImage: "arrow.triangle.2.circlepath", tint: .cyan)
                            Spacer()
                            if knowledge.isSyncing { ProgressView() }
                        }
                    }
                    .foregroundStyle(.primary)
                    if let lastSync = knowledge.lastSync {
                        LabeledContent("Última actualización", value: lastSync.formatted(date: .abbreviated, time: .shortened))
                    }
                    // Correo administrable en el portal (Configuración › Soporte).
                    Link(destination: RemoteConfigStore.shared.config.support.emailURL ?? URL(string: "mailto:\(AppInfo.supportEmail)")!) {
                        SettingsRow(title: "Soporte y sugerencias", systemImage: "envelope.fill", tint: .blue)
                    }
                    Button(action: rate) {
                        SettingsRow(title: "Calificar la app", systemImage: "star.fill", tint: .yellow)
                    }
                    .foregroundStyle(.primary)
                } header: {
                    Text("Acerca de")
                } footer: {
                    Text("Emisoras: Radio Browser (directorio abierto). Canciones y bandas sonoras: avances de Apple Music. Audiolibros: LibriVox (dominio público). Iconos de servicios: Microsoft Fluent Emoji (MIT). Los juegos se actualizan desde el portal de Let's Go MyCar sin nuevas versiones de la app.")
                }
            }
            .navigationTitle("Configuración")
            // Textos y enlaces en negro o blanco (no en el rojo de acento); interruptores verdes como en iOS.
            .tint(.primary)
            .toggleStyle(GreenSwitchStyle())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                }
            }
            .sheet(isPresented: $showPaywall) { PaywallView() }
            .manageSubscriptionsSheet(isPresented: $manageSubscriptions)
            .offerCodeRedemption(isPresented: $showRedeem) { result in
                if case .failure = result {
                    storeNotice = String(localized: "No se pudo abrir el canje. Revisa tu conexión e inténtalo de nuevo.")
                }
            }
            .alert("App Store", isPresented: Binding(get: { storeNotice != nil }, set: { if !$0 { storeNotice = nil } })) {
                Button("Entendido", role: .cancel) {}
            } message: {
                Text(storeNotice ?? "")
            }
        }
    }

    /// Abre la página para escribir la reseña. La ventana de iOS (requestReview) no garantiza mostrarse
    /// al tocar un botón, por eso solo se usa mientras la app no tenga página en el App Store.
    private func rate() {
        if let url = AppInfo.writeReviewURL {
            openURL(url)
        } else if store.access == .developer {
            storeNotice = String(localized: "Podrás calificar la app cuando esté publicada en el App Store.")
        } else {
            requestReview()
        }
    }

    /// Los códigos solo existen en la versión instalada desde el App Store.
    private func redeem() {
        if store.access == .developer {
            storeNotice = String(localized: "Los códigos de oferta se canjean en la versión del App Store. Esta copia de la app no está conectada a la tienda.")
        } else {
            showRedeem = true
        }
    }

    private var premiumSection: some View {
        Section {
            Button { showPaywall = true } label: {
                HStack(spacing: 14) {
                    Image(systemName: "crown.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(LinearGradient(colors: [Color(hex: "#FFB340"), Color(hex: "#F23D5C")], startPoint: .topLeading, endPoint: .bottomTrailing),
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Let's Go MyCar Premium").font(.headline)
                        Text(store.statusText).font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
            }
            .foregroundStyle(.primary)
            if case .premium = store.access {
                Button("Gestionar suscripción") { manageSubscriptions = true }
            }
            Button("Restaurar compras") { Task { await store.restore() } }
            Button("Canjear código de oferta", action: redeem)
        }
    }

    private var assistantSection: some View {
        Section {
            Picker(selection: $settings.gameLanguage) {
                Text("Automático (\(GameLanguage.device.displayName))").tag(GameLanguage?.none)
                ForEach(GameLanguage.allCases) { language in
                    Text(language.displayName).tag(GameLanguage?.some(language))
                }
            } label: {
                SettingsRow(title: "Idioma del asistente", systemImage: "character.bubble.fill", tint: .green)
            }
            Picker(selection: $settings.voiceGender) {
                Text("Mujer").tag(VoiceGender.female)
                Text("Hombre").tag(VoiceGender.male)
            } label: {
                SettingsRow(title: "Voz", systemImage: "person.wave.2.fill", tint: .indigo)
            }
            NavigationLink {
                VoicePickerView(language: GameLanguage.current)
            } label: {
                HStack {
                    SettingsRow(title: "Elegir voz", systemImage: "waveform", tint: .purple)
                    Spacer()
                    Text(VoiceCatalog.voice(for: GameLanguage.current)?.name ?? "").foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Toggle(isOn: $map.handsFree) {
                SettingsRow(title: "Escuchar «Go» o «Let's Go»", systemImage: "mic.fill", tint: .red)
            }
            .onChange(of: map.handsFree) { _, _ in HomeAssistant.shared.handsFreeChanged() }
            VStack(alignment: .leading) {
                SettingsRow(title: "Velocidad de la voz", systemImage: "gauge.with.dots.needle.67percent", tint: .teal)
                Slider(value: $settings.voiceRate, in: 0.8...1.2, step: 0.05) {
                    Text("Velocidad de la voz")
                } minimumValueLabel: {
                    Image(systemName: "tortoise.fill")
                } maximumValueLabel: {
                    Image(systemName: "hare.fill")
                }
            }
        } header: {
            Text("Asistente de voz")
        } footer: {
            Text("Idioma, voz y preguntas del asistente y los juegos. Por defecto, el idioma del iPhone. Para voces más naturales, descarga voces «Mejorada» o «Premium» en Ajustes › Accesibilidad › Contenido leído › Voces.")
        }
    }

    @ViewBuilder
    private var carPlayStatusRow: some View {
        switch CarPlayDiagnostics.status {
        case .granted(let keys):
            LabeledContent {
                Text(keys.joined(separator: ", ")).foregroundStyle(.secondary)
            } label: {
                SettingsRow(title: "Permiso de CarPlay", systemImage: "checkmark.seal.fill", tint: .green)
            }
        case .missing:
            SettingsRow(title: "Sin permiso de CarPlay en esta firma", systemImage: "exclamationmark.triangle.fill", tint: .red)
        case .unknown:
            SettingsRow(title: "Permiso de CarPlay no verificable", systemImage: "questionmark.circle.fill", tint: .gray)
        }
    }

    private var currentPresetName: String {
        EqualizerPreset.all.first { $0.id == settings.equalizer.presetID }?.localizedName
            ?? String(localized: "Personalizado")
    }
}

/// Fila al estilo de la app Configuración de iOS: icono blanco en cuadro de color.
/// Interruptor verde de iOS aunque el acento de la pantalla sea negro o blanco.
struct GreenSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Toggle(configuration).tint(Color(.systemGreen))
    }
}

struct SettingsRow: View {
    let title: LocalizedStringKey
    let systemImage: String
    let tint: Color

    var body: some View {
        Label {
            Text(title).foregroundStyle(.primary)
        } icon: {
            Image(systemName: systemImage)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 29, height: 29)
                .background(tint.gradient, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
    }
}

extension Bundle {
    var versionString: String {
        let version = infoDictionary?["CFBundleShortVersionString"] as? String ?? "–"
        let build = infoDictionary?["CFBundleVersion"] as? String ?? "–"
        return "\(version) (\(build))"
    }
}

/// Lista de voces del idioma con vista previa. "Automática" usa la mejor voz del género elegido.
struct VoicePickerView: View {
    let language: GameLanguage
    @EnvironmentObject private var settings: AppSettings
    @State private var synthesizer = AVSpeechSynthesizer()

    var body: some View {
        List {
            Section {
                row(title: String(localized: "Automática (la más natural)"), subtitle: nil, selected: settings.voiceIdentifiers[language.rawValue] == nil) {
                    settings.voiceIdentifiers[language.rawValue] = nil
                    preview(VoiceCatalog.best(for: language, gender: settings.voiceGender))
                }
            }
            Section {
                ForEach(VoiceCatalog.voices(for: language), id: \.identifier) { voice in
                    row(title: voice.name,
                        subtitle: [VoiceCatalog.genderLabel(voice), VoiceCatalog.regionLabel(voice), VoiceCatalog.qualityLabel(voice)]
                            .filter { !$0.isEmpty }.joined(separator: " · "),
                        selected: settings.voiceIdentifiers[language.rawValue] == voice.identifier) {
                        settings.voiceIdentifiers[language.rawValue] = voice.identifier
                        preview(voice)
                    }
                }
            } header: {
                Text("Voces instaladas")
            } footer: {
                Text("Descarga más voces en Ajustes › Accesibilidad › Contenido leído › Voces. Las voces de Siri no están disponibles para otras apps.")
            }
        }
        .navigationTitle("Elegir voz")
        .scrollContentBackground(.hidden)
        .background(LinearGradient(colors: [Color(hex: "#1C1C2E"), Color(hex: "#07070C")], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
        .environment(\.colorScheme, .dark)
    }

    private func row(title: String, subtitle: String?, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(.white)
                    if let subtitle { Text(subtitle).font(.caption).foregroundStyle(.white.opacity(0.7)) }
                }
                Spacer()
                Image(systemName: "play.circle").foregroundStyle(.white.opacity(0.8))
                if selected { Image(systemName: "checkmark").foregroundStyle(.white) }
            }
        }
        .listRowBackground(Color.white.opacity(selected ? 0.16 : 0.08))
    }

    private func preview(_ voice: AVSpeechSynthesisVoice?) {
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: language.t("¡Hola! Soy tu asistente. ¿Listos para jugar?", "Hi! I'm your assistant. Ready to play?"))
        utterance.voice = voice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * Float(settings.voiceRate)
        synthesizer.speak(utterance)
    }
}
