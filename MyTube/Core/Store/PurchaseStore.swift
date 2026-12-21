import Foundation
import StoreKit

/// Monetización con StoreKit 2 (compras dentro de la app; el usuario paga con su Apple ID:
/// tarjeta, Apple Pay o saldo). Apple no permite cobrar funciones digitales con Apple Pay directo.
///
/// Modelo (ver docs/MONETIZACION.md):
/// - Prueba de 30 días con todo incluido: compra de US$0 "Prueba de 30 días" (guía 3.1.1 de Apple
///   para pruebas en apps sin suscripción); queda ligada al Apple ID, así que no se repite al reinstalar.
/// - Premium: suscripción mensual o anual (grupo "Premium"), o pago único de por vida.
/// - Plan gratis al terminar la prueba: radio, 1 app web y 3 juegos.
@MainActor
final class PurchaseStore: ObservableObject {
    static let shared = PurchaseStore()

    enum ProductID {
        static let monthly = "com.mao2319.mytube.premium.monthly"
        static let yearly = "com.mao2319.mytube.premium.yearly"
        static let lifetime = "com.mao2319.mytube.premium.lifetime"
        static let trial = "com.mao2319.mytube.trial30"
        static let all = [monthly, yearly, lifetime, trial]
    }

    enum Plan: String { case monthly, yearly, lifetime }

    enum Access: Equatable {
        /// Compilación de desarrollo o instalada fuera del App Store (Xcode, Sideloadly): todo desbloqueado.
        case developer
        case premium(Plan)
        case trial(daysLeft: Int)
        case free
    }

    static let trialDays = 30
    /// Juegos incluidos en el plan gratis.
    static let freeGames: Set<GameKind> = [.trivia, .hangman, .rps, .assistant]

    @Published private(set) var products: [Product] = []
    @Published private(set) var access: Access = .free
    @Published private(set) var trialUsed = false

    /// Licencia en texto corto para el portal: free, trial, premium_monthly, premium_yearly, premium_lifetime, developer.
    var planLabel: String {
        switch access {
        case .developer: "developer"
        case .premium(let plan): "premium_\(plan.rawValue)"
        case .trial: "trial"
        case .free: "free"
        }
    }
    @Published private(set) var isPurchasing = false
    @Published var errorMessage: String?

    private var updates: Task<Void, Never>?

    private init() {
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let transaction) = result { await transaction.finish() }
                await self?.refresh()
            }
        }
        Task { await load() }
    }

    // MARK: - Permisos de uso

    var hasFullAccess: Bool { access != .free }

    func canPlay(_ kind: GameKind) -> Bool {
        hasFullAccess || Self.freeGames.contains(kind)
    }

    /// En el plan gratis solo se puede abrir la primera app activa del catálogo.
    func canUse(app: LinkedApp) -> Bool {
        hasFullAccess || AppCatalogStore.shared.visibleApps.first?.id == app.id
    }

    var canUseEqualizer: Bool { hasFullAccess }

    // MARK: - Productos

    func product(_ id: String) -> Product? { products.first { $0.id == id } }

    /// Planes que se ofrecen. El de por vida ya no se vende (quien lo compró lo conserva: se sigue reconociendo).
    var plans: [Product] {
        [ProductID.yearly, ProductID.monthly].compactMap(product)
    }

    func load() async {
        if let loaded = try? await Product.products(for: ProductID.all) {
            products = loaded
        }
        await refresh()
    }

    func refresh() async {
        if await Self.isDeveloperBuild() {
            access = .developer
            return
        }
        var plan: Plan?
        var trialStart: Date?
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result, transaction.revocationDate == nil else { continue }
            switch transaction.productID {
            case ProductID.lifetime: plan = .lifetime
            case ProductID.yearly: plan = plan == .lifetime ? plan : .yearly
            case ProductID.monthly: plan = plan == nil ? .monthly : plan
            case ProductID.trial: trialStart = transaction.purchaseDate
            default: break
            }
        }
        trialUsed = trialStart != nil
        if let plan {
            access = .premium(plan)
        } else if let trialStart, let end = Calendar.current.date(byAdding: .day, value: Self.trialDays, to: trialStart), end > Date() {
            let days = Calendar.current.dateComponents([.day], from: Date(), to: end).day ?? 0
            access = .trial(daysLeft: max(1, days + 1))
        } else {
            access = .free
        }
    }

    // MARK: - Compras

    func purchase(_ product: Product) async {
        isPurchasing = true
        defer { isPurchasing = false }
        do {
            switch try await product.purchase() {
            case .success(let verification):
                if case .verified(let transaction) = verification { await transaction.finish() }
                await refresh()
            case .pending, .userCancelled:
                break
            @unknown default:
                break
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func startTrial() async {
        guard let trial = product(ProductID.trial) else {
            errorMessage = String(localized: "La prueba gratis estará disponible en la versión del App Store.")
            return
        }
        await purchase(trial)
    }

    /// "Restaurar compras" (obligatorio para Apple).
    func restore() async {
        do {
            try await AppStore.sync()
        } catch {
            errorMessage = error.localizedDescription
        }
        await refresh()
    }

    /// Sin recibo del App Store (Xcode, simulador o instalación por Sideloadly) se considera desarrollo.
    static func isDeveloperBuild() async -> Bool {
        #if targetEnvironment(simulator)
        return true
        #else
        do {
            let result = try await AppTransaction.shared
            if case .verified(let transaction) = result { return transaction.environment == .xcode }
            return false
        } catch {
            return true
        }
        #endif
    }

    /// Texto del estado para Configuración.
    var statusText: String {
        switch access {
        case .developer: String(localized: "Modo desarrollador: todo desbloqueado")
        case .premium(.lifetime): String(localized: "Premium de por vida")
        case .premium(.yearly): String(localized: "Premium anual")
        case .premium(.monthly): String(localized: "Premium mensual")
        case .trial(let days): String(localized: "Prueba gratis: quedan \(days) días")
        case .free: String(localized: "Plan gratis")
        }
    }
}
