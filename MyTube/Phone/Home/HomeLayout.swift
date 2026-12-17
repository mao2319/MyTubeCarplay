import SwiftUI

/// Secciones del inicio que se pueden reordenar.
enum HomeSectionID: String, CaseIterable, Identifiable, Codable {
    case navigation, radio, apps, utilities, karaoke, onThisDay, race, faith
    var id: String { rawValue }
}

/// Tarjetas de la sección Navegación.
enum NavItemID: String, CaseIterable, Identifiable, Codable {
    case map, radioPhone, sos
    var id: String { rawValue }
}

/// Orden del inicio elegido por el conductor (como organizar la pantalla de inicio del iPhone).
/// Lo que la app agregue en versiones nuevas aparece en su lugar por defecto sin desordenar lo elegido.
@MainActor
final class HomeLayout: ObservableObject {
    static let shared = HomeLayout()

    /// Por defecto: lo que se usa manejando primero; Fe y celebraciones al final, después de Carreras.
    static let defaultSections: [HomeSectionID] = [.navigation, .radio, .apps, .utilities, .karaoke, .onThisDay, .race, .faith]

    @Published private(set) var sections: [HomeSectionID]
    @Published private(set) var utilities: [UtilityKind]
    @Published private(set) var navigation: [NavItemID]
    /// Modo organizar: los íconos tiemblan y se pueden arrastrar.
    @Published var editing = false

    private init() {
        sections = Self.load("home.sections", defaults: Self.defaultSections)
        utilities = Self.load("home.utilities", defaults: UtilityKind.allCases)
        navigation = Self.load("home.navigation", defaults: NavItemID.allCases)
    }

    var isCustomized: Bool {
        sections != Self.defaultSections || utilities != UtilityKind.allCases || navigation != NavItemID.allCases
    }

    func setSections(_ order: [HomeSectionID]) { sections = order; Self.save(order, "home.sections") }
    func setUtilities(_ order: [UtilityKind]) { utilities = order; Self.save(order, "home.utilities") }
    func setNavigation(_ order: [NavItemID]) { navigation = order; Self.save(order, "home.navigation") }

    func reset() {
        setSections(Self.defaultSections)
        setUtilities(UtilityKind.allCases)
        setNavigation(NavItemID.allCases)
    }

    /// Orden guardado + lo nuevo en su posición por defecto (y sin lo que ya no existe).
    static func merge<T: Equatable>(_ saved: [T], defaults: [T]) -> [T] {
        var result = saved.filter { defaults.contains($0) }
        var seen: [T] = []
        result = result.filter { item in
            guard !seen.contains(item) else { return false }
            seen.append(item)
            return true
        }
        for (index, item) in defaults.enumerated() where !result.contains(item) {
            result.insert(item, at: min(index, result.count))
        }
        return result
    }

    private static func load<T: RawRepresentable & Equatable>(_ key: String, defaults: [T]) -> [T] where T.RawValue == String {
        guard let raw = UserDefaults.standard.stringArray(forKey: key) else { return defaults }
        return merge(raw.compactMap(T.init(rawValue:)), defaults: defaults)
    }

    private static func save<T: RawRepresentable>(_ order: [T], _ key: String) where T.RawValue == String {
        UserDefaults.standard.set(order.map(\.rawValue), forKey: key)
    }
}

/// Reordena en vivo al pasar lo arrastrado sobre otro elemento (secciones, utilidades, navegación).
struct ReorderDropDelegate<Item: Equatable>: DropDelegate {
    let target: Item
    @Binding var order: [Item]?
    @Binding var dragging: Item?
    let commit: () -> Void

    func dropEntered(info: DropInfo) {
        guard let dragging, dragging != target, var current = order,
              let from = current.firstIndex(of: dragging),
              let to = current.firstIndex(of: target) else { return }
        current.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
        withAnimation(.spring(duration: 0.3)) { order = current }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        commit()
        return true
    }
}

/// Temblor del modo organizar (como los íconos del iPhone al mantenerlos presionados).
struct Jiggle: ViewModifier {
    let active: Bool
    @State private var phase = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let amount = Double.random(in: 1.2...2.0)
    private let speed = Double.random(in: 0.12...0.16)

    func body(content: Content) -> some View {
        content
            .rotationEffect(.degrees(active && !reduceMotion ? (phase ? amount : -amount) : 0))
            .animation(active && !reduceMotion ? .easeInOut(duration: speed).repeatForever(autoreverses: true) : .default, value: phase)
            .onChange(of: active, initial: true) { _, on in phase = on }
    }
}

extension View {
    func jiggle(_ active: Bool) -> some View { modifier(Jiggle(active: active)) }
}

/// Apps ocultas del inicio (se abre solo después de Face ID): mostrar de nuevo las que se quieran.
struct HiddenAppsSheet: View {
    @EnvironmentObject private var catalog: AppCatalogStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if catalog.hiddenApps.isEmpty {
                        Text("No hay apps ocultas.").foregroundStyle(.secondary)
                    }
                    ForEach(catalog.hiddenApps) { app in
                        HStack(spacing: 12) {
                            AppIconView(app: app, size: 40)
                            Text(app.displayName).font(.headline)
                            Spacer()
                            Button("Mostrar") { withAnimation { catalog.setEnabled(true, for: app.id) } }
                                .buttonStyle(.bordered)
                        }
                    }
                } footer: {
                    Text("Las apps ocultas no aparecen en el inicio ni en CarPlay. Para verlas se pide Face ID.")
                }
            }
            .navigationTitle("Apps ocultas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Cerrar") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}
