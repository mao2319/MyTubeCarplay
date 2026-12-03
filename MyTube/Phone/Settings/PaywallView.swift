import StoreKit
import SwiftUI

/// Pantalla de planes: prueba de 30 días, anual (recomendado), mensual y de por vida.
/// Incluye lo que exige Apple para suscripciones: precio y periodo claros, renovación automática,
/// cómo cancelar, Restaurar compras y enlaces a Términos y Privacidad.
struct PaywallView: View {
    @ObservedObject private var store = PurchaseStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var selected: String = PurchaseStore.ProductID.yearly
    @State private var showRedeem = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    hero
                    benefits
                    if !store.trialUsed, store.access == .free || store.access == .developer {
                        trialButton
                    }
                    plans
                    purchaseButton
                    footer
                }
                .padding(20)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Ahora no") { dismiss() }
                }
            }
            .offerCodeRedemption(isPresented: $showRedeem)
            .alert("No se pudo completar", isPresented: Binding(get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(store.errorMessage ?? "")
            }
            .onChange(of: store.access) { _, access in
                if case .premium = access { dismiss() }
            }
        }
    }

    private var hero: some View {
        VStack(spacing: 12) {
            Image("AppIconPreview")
                .resizable()
                .frame(width: 92, height: 92)
                .clipShape(RoundedRectangle(cornerRadius: 21, style: .continuous))
                .shadow(color: .black.opacity(0.2), radius: 12, y: 6)
            Text("Lets Go MyCar Premium")
                .font(.title.weight(.bold))
            Text("Todo tu auto en una app: videos, radio, karaoke y juegos de voz.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 8)
    }

    private var benefits: some View {
        VStack(alignment: .leading, spacing: 14) {
            benefit("play.rectangle.on.rectangle.fill", .red, "Apps ilimitadas", "YouTube, TikTok, Instagram y las que quieras")
            benefit("gamecontroller.fill", .purple, "Los 14 juegos de voz", "Genio adivino, Rumbo al billón, Adivina la película y más")
            benefit("music.mic", .pink, "Karaoke", "Cualquier canción del catálogo de Apple Music")
            benefit("slider.vertical.3", .orange, "Ecualizador de 10 bandas", "Ajustes y estilos para tu auto")
            benefit("waveform", .indigo, "Asistente Lets Go", "Abre apps y juegos con tu voz")
        }
        .padding(18)
        .background(.background, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func benefit(_ symbol: String, _ color: Color, _ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(color.gradient, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var trialButton: some View {
        Button {
            Task { await store.startTrial() }
        } label: {
            VStack(spacing: 2) {
                Text("Empieza 30 días gratis").font(.headline)
                Text("Todo incluido. Sin cobros automáticos.").font(.caption)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(store.isPurchasing)
    }

    @ViewBuilder
    private var plans: some View {
        if store.plans.isEmpty {
            // Sin conexión con el App Store (p. ej. instalada con Sideloadly): precios de referencia, igual se pueden elegir.
            VStack(spacing: 8) {
                Button { selected = PurchaseStore.ProductID.yearly } label: {
                    PlanRow(title: "Anual", price: "US$19,99", detail: "US$1,67 al mes · Ahorra 44 %", badge: "Recomendado",
                            isSelected: selected == PurchaseStore.ProductID.yearly)
                }
                .buttonStyle(.plain)
                Button { selected = PurchaseStore.ProductID.monthly } label: {
                    PlanRow(title: "Mensual", price: "US$2,99", detail: "Se renueva cada mes", badge: nil,
                            isSelected: selected == PurchaseStore.ProductID.monthly)
                }
                .buttonStyle(.plain)
                Button { selected = PurchaseStore.ProductID.lifetime } label: {
                    PlanRow(title: "De por vida", price: "US$39,99", detail: "Un solo pago", badge: nil,
                            isSelected: selected == PurchaseStore.ProductID.lifetime)
                }
                .buttonStyle(.plain)
                Text("Los precios finales los muestra el App Store en tu moneda.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        } else {
            VStack(spacing: 8) {
                ForEach(store.plans, id: \.id) { product in
                    Button { selected = product.id } label: {
                        PlanRow(title: LocalizedStringKey(title(for: product)), price: product.displayPrice,
                                detail: LocalizedStringKey(detail(for: product)),
                                badge: product.id == PurchaseStore.ProductID.yearly ? "Recomendado" : nil,
                                isSelected: selected == product.id)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var purchaseButton: some View {
        Button {
            guard let product = store.product(selected) else {
                store.errorMessage = String(localized: "Las compras estarán disponibles en la versión del App Store. Esta copia de la app no está conectada a la tienda.")
                return
            }
            Task { await store.purchase(product) }
        } label: {
            Group {
                if store.isPurchasing { ProgressView() } else { Text("Continuar").font(.headline) }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .disabled(store.isPurchasing)
    }

    private var footer: some View {
        VStack(spacing: 12) {
            HStack(spacing: 18) {
                Button("Restaurar compras") { Task { await store.restore() } }
                Button("Canjear código") { showRedeem = true }
            }
            .font(.footnote.weight(.semibold))
            Text("El pago se carga a tu Apple ID. Las suscripciones se renuevan automáticamente al mismo precio, salvo que las canceles al menos 24 horas antes de que termine el periodo. Puedes gestionarlas o cancelarlas en Ajustes › tu nombre › Suscripciones. La prueba gratis no se renueva ni genera cobros.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 16) {
                NavigationLink("Términos de uso") { LegalDocumentView(document: .terms) }
                NavigationLink("Privacidad") { LegalDocumentView(document: .privacy) }
            }
            .font(.caption.weight(.medium))
        }
    }

    private func title(for product: Product) -> String {
        switch product.id {
        case PurchaseStore.ProductID.yearly: String(localized: "Anual")
        case PurchaseStore.ProductID.monthly: String(localized: "Mensual")
        default: String(localized: "De por vida")
        }
    }

    private func detail(for product: Product) -> String {
        switch product.id {
        case PurchaseStore.ProductID.yearly:
            let monthly = (product.price / 12).formatted(product.priceFormatStyle)
            return String(localized: "\(monthly) al mes · Ahorra 44 %")
        case PurchaseStore.ProductID.monthly:
            return String(localized: "Se renueva cada mes")
        default:
            return String(localized: "Un solo pago, para siempre")
        }
    }
}

struct PlanRow: View {
    let title: LocalizedStringKey
    let price: String
    let detail: LocalizedStringKey
    let badge: LocalizedStringKey?
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundStyle(isSelected ? Color.accentColor : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title).font(.headline)
                    if let badge {
                        Text(badge)
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color.accentColor, in: Capsule())
                            .foregroundStyle(.white)
                    }
                }
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(price).font(.headline).monospacedDigit()
        }
        .padding(16)
        .background(.background, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 2))
    }
}
