import SwiftUI

/// Iniciar o cerrar sesión en cada app vinculada antes de subir al auto.
/// La sesión queda guardada en el iPhone y se usa también en CarPlay.
struct SessionsView: View {
    @EnvironmentObject private var catalog: AppCatalogStore
    @State private var states: [UUID: SessionVault.SessionState] = [:]
    @State private var signingIn: SignIn?
    @State private var confirmSignOut: LinkedApp?

    struct SignIn: Identifiable {
        let app: LinkedApp
        var id: UUID { app.id }
    }

    var body: some View {
        List {
            Section {
                ForEach(catalog.apps) { app in
                    HStack(spacing: 14) {
                        AppIconView(app: app, size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.displayName).font(.body.weight(.medium))
                            stateLabel(states[app.id])
                        }
                        Spacer()
                        if states[app.id] == .signedIn {
                            Button("Cerrar sesión", role: .destructive) { confirmSignOut = app }
                                .buttonStyle(.borderless)
                        } else {
                            Button("Iniciar sesión") { signingIn = SignIn(app: app) }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                        }
                    }
                }
            } footer: {
                Text("La sesión se guarda cifrada solo en este iPhone (Llavero, sin iCloud) y se usa al conectar CarPlay, incluso con el iPhone bloqueado.")
            }
        }
        .navigationTitle("Sesiones")
        .task { await refresh() }
        .fullScreenCover(item: $signingIn, onDismiss: { Task { await refresh() } }) { signIn in
            WebPlayerView(app: signIn.app, startURL: signIn.app.effectiveLoginURL)
        }
        .confirmationDialog("¿Cerrar sesión?", isPresented: Binding(
            get: { confirmSignOut != nil }, set: { if !$0 { confirmSignOut = nil } }
        ), titleVisibility: .visible, presenting: confirmSignOut) { app in
            Button("Cerrar sesión en \(app.displayName)", role: .destructive) {
                Task {
                    await SessionVault.shared.signOut(of: app)
                    await refresh()
                }
            }
        }
    }

    @ViewBuilder
    private func stateLabel(_ state: SessionVault.SessionState?) -> some View {
        switch state {
        case .signedIn:
            Label("Sesión guardada", systemImage: "checkmark.seal.fill")
                .font(.footnote).foregroundStyle(.green)
        case .siteData:
            Label("Sin sesión iniciada", systemImage: "person.crop.circle.badge.questionmark")
                .font(.footnote).foregroundStyle(.secondary)
        case .empty, nil:
            Label("Sin datos", systemImage: "person.crop.circle")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func refresh() async {
        for app in catalog.apps {
            states[app.id] = await SessionVault.shared.state(for: app)
        }
    }
}
