import SwiftUI
import LocalAuthentication

/// Pide Face ID / código antes de mostrar el módulo de administración.
struct AdminGate<Content: View>: View {
    @ViewBuilder var content: Content
    @State private var unlocked = false
    @State private var error: String?

    var body: some View {
        Group {
            if unlocked {
                content
            } else {
                ContentUnavailableView {
                    Label("Administración", systemImage: "lock.fill")
                } description: {
                    Text(error ?? String(localized: "Desbloquea para administrar las apps vinculadas."))
                } actions: {
                    Button("Desbloquear") { Task { await authenticate() } }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .task { await authenticate() }
    }

    private func authenticate() async {
        let context = LAContext()
        var policyError: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &policyError) else {
            unlocked = true // dispositivo sin código (p. ej. simulador)
            return
        }
        do {
            unlocked = try await context.evaluatePolicy(.deviceOwnerAuthentication,
                                                        localizedReason: String(localized: "Administrar apps de My Tube"))
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct AdminAppsView: View {
    @EnvironmentObject private var catalog: AppCatalogStore
    @State private var editing: LinkedApp?
    @State private var creating = false
    @State private var confirmReset = false

    var body: some View {
        List {
            Section {
                ForEach(catalog.apps) { app in
                    HStack(spacing: 14) {
                        AppIconView(app: app, size: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.displayName).font(.body.weight(.medium))
                            Text(app.host).font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { app.isEnabled },
                            set: { catalog.setEnabled($0, for: app.id) }
                        ))
                        .labelsHidden()
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { editing = app }
                }
                .onDelete { catalog.delete(at: $0) }
                .onMove { catalog.move(from: $0, to: $1) }
            } header: {
                Text("Apps vinculadas")
            } footer: {
                Text("Las apps activas aparecen en el Home del iPhone y de CarPlay, en este orden.")
            }

            Section {
                Button("Restablecer catálogo", role: .destructive) { confirmReset = true }
            }
        }
        .navigationTitle("Administrar apps")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { EditButton() }
            ToolbarItem(placement: .topBarTrailing) {
                Button { creating = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel(Text("Agregar app"))
            }
        }
        .sheet(item: $editing) { app in AppEditorView(app: app) }
        .sheet(isPresented: $creating) { AppEditorView(app: nil) }
        .confirmationDialog("¿Restablecer el catálogo a los valores iniciales?", isPresented: $confirmReset,
                            titleVisibility: .visible) {
            Button("Restablecer", role: .destructive) { catalog.resetToDefaults() }
        }
    }
}
