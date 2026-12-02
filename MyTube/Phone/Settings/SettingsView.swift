import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var directory: RadioDirectory
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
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

                Section("Sonido") {
                    NavigationLink {
                        EqualizerView()
                    } label: {
                        HStack {
                            SettingsRow(title: "Ecualizador", systemImage: "slider.vertical.3", tint: .pink)
                            Spacer()
                            Text(settings.equalizer.isEnabled ? currentPresetName : String(localized: "Desactivado"))
                                .foregroundStyle(.secondary)
                        }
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

                Section {
                    Picker(selection: $settings.gameLanguage) {
                        Text("Automático (\(GameLanguage.device.displayName))").tag(GameLanguage?.none)
                        ForEach(GameLanguage.allCases) { language in
                            Text(language.displayName).tag(GameLanguage?.some(language))
                        }
                    } label: {
                        SettingsRow(title: "Idioma de los juegos", systemImage: "character.bubble.fill", tint: .green)
                    }
                } header: {
                    Text("Juegos")
                } footer: {
                    Text("Voz, reconocimiento y preguntas de los juegos. Por defecto, el idioma del iPhone.")
                }

                Section("Radio") {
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
                    Text("Vertical muestra la web como en el iPhone, en una columna centrada. Automática usa toda la pantalla y sigue su orientación si rota. iOS solo muestra My Tube en el auto si la app se firmó con el permiso de CarPlay; las firmas con Apple ID gratuito, Sideloadly o AltStore lo eliminan.")
                }

                Section {
                    LabeledContent("Versión", value: Bundle.main.versionString)
                }
            }
            .navigationTitle("Configuración")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                }
            }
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
struct SettingsRow: View {
    let title: LocalizedStringKey
    let systemImage: String
    let tint: Color

    var body: some View {
        Label {
            Text(title)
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
