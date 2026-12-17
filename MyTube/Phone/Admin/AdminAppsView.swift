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
        do {
            unlocked = try await AdminAuth.shared.authenticate()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Autenticación compartida (Face ID o código) para administrar apps desde Configuración o desde el Home.
/// Tras desbloquear, la administración queda abierta unos minutos para no pedir Face ID en cada acción.
@MainActor
final class AdminAuth {
    static let shared = AdminAuth()
    private var unlockedUntil: Date = .distantPast
    private let window: TimeInterval = 5 * 60

    var isUnlocked: Bool { Date() < unlockedUntil }

    /// `always`: pide Face ID aunque la administración siga desbloqueada (p. ej. para ver las apps ocultas).
    @discardableResult
    func authenticate(always: Bool = false, reason: String? = nil) async throws -> Bool {
        if isUnlocked && !always { return true }
        let context = LAContext()
        var policyError: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &policyError) else {
            unlockedUntil = Date().addingTimeInterval(window) // dispositivo sin código (p. ej. simulador)
            return true
        }
        let ok = try await context.evaluatePolicy(.deviceOwnerAuthentication,
                                                  localizedReason: reason ?? String(localized: "Administrar apps de Let's Go MyCar"))
        if ok { unlockedUntil = Date().addingTimeInterval(window) }
        return ok
    }

    /// Ejecuta la acción solo si el usuario se autentica.
    func perform(always: Bool = false, reason: String? = nil, _ action: @escaping @MainActor () -> Void) {
        Task {
            if (try? await authenticate(always: always, reason: reason)) == true { action() }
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
