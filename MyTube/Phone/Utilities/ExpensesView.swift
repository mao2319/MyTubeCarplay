import SwiftUI

/// Historial de gastos: se registran con la voz (inicio, mapa, CarPlay o aquí) o a mano, y se eliminan deslizando.
struct ExpensesView: View {
    @ObservedObject private var store = ExpenseStore.shared
    @StateObject private var dictation = ExpenseDictation()
    @State private var adding = false
    @State private var confirmDelete: Expense?

    private struct Group: Identifiable {
        let id: String
        let title: String
        let items: [Expense]
        var total: Double { items.reduce(0) { $0 + $1.amount } }
    }

    /// Un grupo por viaje; los gastos sin viaje se agrupan por mes.
    private var groups: [Group] {
        var order: [String] = []
        var byKey: [String: [Expense]] = [:]
        for expense in store.expenses.sorted(by: { $0.date > $1.date }) {
            let key = expense.tripId?.uuidString ?? expense.date.formatted(.dateTime.year().month(.wide)).capitalizedFirst
            if byKey[key] == nil { order.append(key) }
            byKey[key, default: []].append(expense)
        }
        return order.map { key in Group(id: key, title: title(for: key), items: byKey[key] ?? []) }
    }

    private func title(for key: String) -> String {
        guard let id = UUID(uuidString: key) else { return key }
        if let trip = MapStore.shared.trips.first(where: { $0.id == id }) {
            return "\(trip.startName) → \(trip.endName ?? "…") · \(trip.startedAt.formatted(date: .abbreviated, time: .omitted))"
        }
        return NavigationEngine.shared.trip?.id == id ? String(localized: "Viaje en curso") : String(localized: "Viaje")
    }

    var body: some View {
        List {
            Section {
                Button { dictation.toggle() } label: {
                    HStack(spacing: 12) {
                        SiriOrb(voice: dictation.voice, isFinished: !dictation.active, size: 26).frame(width: 44, height: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(dictation.message.isEmpty ? String(localized: "Toca y di tu gasto") : dictation.message)
                                .font(.headline)
                                .foregroundStyle(Color.primary)
                            Text("«Registra peaje de Chinauta por 16.100 pesos»")
                                .font(.caption)
                                .foregroundStyle(Color.secondary)
                        }
                    }
                }
            }
            if store.expenses.isEmpty {
                ContentUnavailableView("Sin gastos", systemImage: "creditcard", description: Text("Regístralos con la voz o con el botón +."))
                    .listRowBackground(Color.clear)
            }
            ForEach(groups) { group in
                Section {
                    ForEach(group.items) { expense in
                        ExpenseRow(expense: expense)
                            .swipeActions {
                                Button(role: .destructive) { confirmDelete = expense } label: { Label("Eliminar", systemImage: "trash") }
                            }
                            .contextMenu {
                                Button(role: .destructive) { confirmDelete = expense } label: { Label("Eliminar", systemImage: "trash") }
                            }
                    }
                } header: {
                    HStack {
                        Text(group.title).lineLimit(2)
                        Spacer()
                        Text(ExpenseStore.format(group.total)).monospacedDigit()
                    }
                }
            }
        }
        .overlay { SiriEdgeGlow(voice: dictation.voice) }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { adding = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel(Text("Agregar gasto"))
            }
        }
        .sheet(isPresented: $adding) { ExpenseForm() }
        .confirmationDialog("¿Eliminar este gasto?", isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }),
                            titleVisibility: .visible, presenting: confirmDelete) { expense in
            Button("Eliminar", role: .destructive) { store.delete(expense.id) }
        } message: { expense in
            Text("\(expense.concept) · \(ExpenseStore.format(expense.amount))")
        }
        .onDisappear { dictation.stop() }
    }
}

private struct ExpenseRow: View {
    let expense: Expense

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: expense.category.symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(Color(hex: expense.category.colorHex).gradient, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(expense.concept).font(.headline).lineLimit(2)
                Text(expense.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(Color.secondary)
            }
            Spacer(minLength: 0)
            Text(ExpenseStore.format(expense.amount)).font(.headline).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

private struct ExpenseForm: View {
    @Environment(\.dismiss) private var dismiss
    @State private var concept = ""
    @State private var amount: Double?
    @State private var category = ExpenseCategory.toll
    @State private var date = Date()

    var body: some View {
        NavigationStack {
            Form {
                Picker("Categoría", selection: $category) {
                    ForEach(ExpenseCategory.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                }
                TextField("Concepto", text: $concept)
                TextField("Valor", value: $amount, format: .number)
                    .keyboardType(.decimalPad)
                DatePicker("Fecha", selection: $date)
            }
            .navigationTitle("Agregar gasto")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar", action: save).disabled((amount ?? 0) <= 0)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        guard let amount, amount > 0 else { return }
        let text = concept.trimmingCharacters(in: .whitespacesAndNewlines)
        ExpenseStore.shared.add(Expense(date: date, concept: text.isEmpty ? category.title : String(text.prefix(80)),
                                        category: category, amount: amount, tripId: NavigationEngine.shared.trip?.id))
        dismiss()
    }
}

/// Escucha un gasto y responde en voz alta.
@MainActor
final class ExpenseDictation: ObservableObject {
    let voice = VoiceEngine()
    @Published private(set) var active = false
    @Published private(set) var message = ""
    private var task: Task<Void, Never>?

    func toggle() {
        if active { stop() } else { start() }
    }

    func stop() {
        guard active else { return }
        task?.cancel()
        active = false
        voice.stop()
    }

    private func start() {
        active = true
        message = String(localized: "Te escucho…")
        task = Task { [weak self] in
            guard let self else { return }
            let lang = GameLanguage.current
            await self.voice.prepare(language: lang)
            let heard = await self.voice.listen(timeout: 8)
            guard !Task.isCancelled else { return }
            let reply = heard.flatMap { ExpenseAssistant.respond(to: $0, lang) ?? ExpenseAssistant.respond(to: lang.t("registra ", "log ") + $0, lang) }
                ?? lang.t("No te entendí. Di el gasto y su valor.", "I didn't get that. Say the expense and its amount.")
            self.message = reply
            await self.voice.speak(reply)
            guard !Task.isCancelled else { return }
            self.voice.stop()
            self.active = false
        }
    }
}
