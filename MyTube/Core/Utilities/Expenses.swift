import Foundation

enum ExpenseCategory: String, CaseIterable, Codable, Identifiable, Sendable {
    case toll, fuel, food, lodging, parking, repair, other
    var id: String { rawValue }

    var title: String {
        switch self {
        case .toll: String(localized: "Peaje")
        case .fuel: String(localized: "Combustible")
        case .food: String(localized: "Comida")
        case .lodging: String(localized: "Hospedaje")
        case .parking: String(localized: "Parqueadero")
        case .repair: String(localized: "Taller")
        case .other: String(localized: "Otro")
        }
    }

    var symbol: String {
        switch self {
        case .toll: "road.lanes"
        case .fuel: "fuelpump.fill"
        case .food: "fork.knife"
        case .lodging: "bed.double.fill"
        case .parking: "parkingsign"
        case .repair: "wrench.and.screwdriver.fill"
        case .other: "tag.fill"
        }
    }

    var colorHex: String {
        switch self {
        case .toll: "#0A84FF"
        case .fuel: "#FF9F0A"
        case .food: "#FF375F"
        case .lodging: "#BF5AF2"
        case .parking: "#30B0C7"
        case .repair: "#8E8E93"
        case .other: "#34C759"
        }
    }

    static func match(_ text: String) -> ExpenseCategory {
        let t = GameText.normalize(text)
        let table: [(ExpenseCategory, [String])] = [
            (.toll, ["peaje", "toll"]),
            (.fuel, ["tanque", "gasolin", "combustible", "acpm", "diesel", "terpel", "texaco", "primax", "biomax", "fuel", "gas station", "recarga electrica"]),
            (.lodging, ["hotel", "hospedaje", "hostal", "motel", "lodging"]),
            (.parking, ["parqueadero", "parqueo", "estacionamiento", "parking"]),
            (.repair, ["taller", "llanta", "montallanta", "mecanic", "aceite", "repuesto", "repair", "tire"]),
            (.food, ["comida", "almuerzo", "desayuno", "cena", "restaurante", "cafe", "snack", "helado", "lunch", "dinner", "breakfast", "food"]),
        ]
        return table.first { entry in entry.1.contains { t.contains($0) } }?.0 ?? .other
    }
}

struct Expense: Codable, Identifiable, Equatable {
    var id = UUID()
    var date = Date()
    var concept: String
    var category: ExpenseCategory
    var amount: Double
    /// Viaje en curso al registrarlo (nil = sin viaje).
    var tripId: UUID?
}

/// Historial de gastos, guardado solo en este iPhone.
@MainActor
final class ExpenseStore: ObservableObject {
    static let shared = ExpenseStore()

    @Published private(set) var expenses: [Expense] = []
    private let fileURL: URL

    init(fileURL: URL? = nil) {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        self.fileURL = fileURL ?? support.appendingPathComponent("expenses.json")
        if let data = try? Data(contentsOf: self.fileURL), let saved = try? JSONDecoder().decode([Expense].self, from: data) {
            expenses = saved
        }
    }

    func add(_ expense: Expense) {
        expenses.insert(expense, at: 0)
        save()
    }

    func delete(_ id: UUID) {
        expenses.removeAll { $0.id == id }
        save()
    }

    func clear() {
        expenses = []
        try? FileManager.default.removeItem(at: fileURL)
    }

    func ofTrip(_ id: UUID) -> [Expense] { expenses.filter { $0.tripId == id } }

    private func save() {
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(expenses) { try? data.write(to: fileURL, options: .atomic) }
    }

    // MARK: - Textos

    /// Moneda de la región del iPhone (COP en Colombia).
    nonisolated static var currency: String { Locale.current.currency?.identifier ?? "COP" }

    nonisolated static func format(_ amount: Double) -> String {
        amount.formatted(.currency(code: currency).precision(.fractionLength(0...2)))
    }

    /// Para la voz: "diecinueve mil pesos".
    static func spoken(_ amount: Double, _ lang: GameLanguage) -> String {
        let words = NumberWords.spoken(amount, lang)
        switch currency {
        case "COP", "MXN", "ARS", "CLP": return words + lang.t(" pesos", " pesos")
        case "USD": return words + lang.t(" dólares", " dollars")
        case "EUR": return words + " euros"
        default: return words + " " + currency
        }
    }

    static func summary(_ list: [Expense], _ lang: GameLanguage) -> String {
        guard !list.isEmpty else { return lang.t("No hay gastos registrados.", "There are no expenses.") }
        let total = spoken(list.reduce(0) { $0 + $1.amount }, lang)
        let items = list.reversed().prefix(8).map { "\($0.concept), \(spoken($0.amount, lang))" }.joined(separator: "; ")
        let count = list.count == 1 ? lang.t("un gasto", "one expense") : lang.t("\(list.count) gastos", "\(list.count) expenses")
        return lang.t("Registraste \(count) por \(total): \(items).", "You logged \(count) for \(total): \(items).")
    }
}

/// Órdenes de voz de gastos: registrar, consultar y borrar el último.
enum ExpenseCommand: Equatable {
    case add(concept: String, category: ExpenseCategory, amount: Double)
    /// Pidió registrar, pero no se entendió el valor.
    case missingAmount
    case summary
    case deleteLast

    private static let verbs = ["registra", "registrar", "registre", "anota", "anotar", "apunta", "apuntar", "gaste", "pague", "log", "record", "i spent", "i paid"]

    static func parse(_ spoken: String, _ lang: GameLanguage) -> ExpenseCommand? {
        let text = GameText.normalize(spoken)
        let mentions = ["gasto", "gastos", "gastado", "expense", "expenses", "spent"].contains { " \(text) ".contains(" \($0) ") }
        if mentions, ["borra", "elimina", "quita", "delete", "remove"].contains(where: { text.contains($0) }), ["ultimo", "last"].contains(where: { text.contains($0) }) {
            return .deleteLast
        }
        if mentions, ["cuanto", "cuales", "resumen", "total", "how much", "summary", "what are"].contains(where: { text.contains($0) }) { return .summary }

        let wantsToAdd = verbs.contains { " \(text) ".contains(" \($0) ") }
            || (mentions && ["agrega", "agregar", "anade", "guarda", "add"].contains { text.hasPrefix($0) })
        guard wantsToAdd else { return nil }
        guard let found = amount(in: spoken) else {
            // "registra…" sin valor solo se toma como gasto si lo menciona o es una categoría conocida.
            return mentions || ExpenseCategory.match(text) != .other ? .missingAmount : nil
        }
        let concept = concept(from: spoken, removing: found.range)
        return .add(concept: concept.isEmpty ? ExpenseCategory.match(text).title : concept, category: ExpenseCategory.match(text), amount: found.value)
    }

    /// "19.000 pesos", "$19,000", "100 mil", "cien mil pesos", "1,5 millones".
    static func amount(in spoken: String) -> (value: Double, range: Range<String.Index>)? {
        let pattern = #"(?:(\$)\s*)?(\b[0-9][0-9.,]*|\b(?:diez|doce|quince|diecinueve|veinte|treinta|cuarenta|cincuenta|sesenta|setenta|ochenta|noventa|cien|doscientos|trescientos|quinientos)(?=\s+mil\b))(?:\s*(mil|k|thousand|millones|millón|millon|million)\b)?(?:\s*(?:de\s+)?(pesos|cop|dólares|dolares|dollars|usd|euros))?"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let matches = regex.matches(in: spoken, range: NSRange(spoken.startIndex..., in: spoken))
        // Se prefiere el que tenga moneda; si no, el último número ("por 19000").
        func has(_ match: NSTextCheckingResult, _ group: Int) -> Bool { match.range(at: group).location != NSNotFound }
        guard let match = matches.last(where: { has($0, 4) || has($0, 1) }) ?? matches.last(where: { has($0, 3) }) ?? matches.last,
              let whole = Range(match.range, in: spoken), let digits = Range(match.range(at: 2), in: spoken) else { return nil }
        guard var value = number(String(spoken[digits]).lowercased()) else { return nil }
        if let unit = Range(match.range(at: 3), in: spoken) {
            value *= spoken[unit].lowercased().hasPrefix("mill") ? 1_000_000 : 1_000
        }
        guard value > 0, value < 1_000_000_000 else { return nil }
        return (value, whole)
    }

    private static func number(_ raw: String) -> Double? {
        let words: [String: Double] = ["diez": 10, "doce": 12, "quince": 15, "diecinueve": 19, "veinte": 20, "treinta": 30, "cuarenta": 40, "cincuenta": 50,
                                       "sesenta": 60, "setenta": 70, "ochenta": 80, "noventa": 90, "cien": 100, "doscientos": 200,
                                       "trescientos": 300, "quinientos": 500]
        if let word = words[raw] { return word }
        let clean = raw.trimmingCharacters(in: CharacterSet(charactersIn: ".,"))
        // Separador de miles con punto o coma, sin importar el idioma: "19.000", "19,000", "1.250.000".
        if clean.range(of: #"^[0-9]{1,3}([.,][0-9]{3})+$"#, options: .regularExpression) != nil {
            return Double(clean.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ""))
        }
        return Double(clean.replacingOccurrences(of: ",", with: "."))
    }

    /// "registra el costo del peaje de chinauta por" → "Peaje de chinauta"
    private static func concept(from spoken: String, removing range: Range<String.Index>) -> String {
        var text = spoken
        text.removeSubrange(range)
        text = " " + text.lowercased().replacingOccurrences(of: "$", with: " ") + " "
        let fillers = ["el costo del", "el costo de la", "el costo de", "el valor del", "el valor de la", "el valor de", "el gasto del", "el gasto de", "un gasto de",
                       "gasto de", "un gasto", "gasto", "por favor", "lets go", "hey go", "i spent", "i paid", "an expense for", "expense", "the cost of"] + verbs
            + ["registré", "gasté", "pagué", "agrega", "agregar", "añade", "guarda", "add"]
        for filler in fillers.sorted(by: { $0.count > $1.count }) {
            text = text.replacingOccurrences(of: " \(filler) ", with: " ")
        }
        var words = text.split(separator: " ").map { $0.trimmingCharacters(in: .punctuationCharacters) }.filter { !$0.isEmpty }
        let edges: Set<String> = ["por", "de", "del", "en", "el", "la", "un", "una", "a", "for", "the", "of", "on", "in", "go", "pesos", "y"]
        while let last = words.last, edges.contains(last) { words.removeLast() }
        while let first = words.first, edges.contains(first) { words.removeFirst() }
        return words.joined(separator: " ").capitalizedFirst
    }
}

/// Ejecuta la orden y devuelve lo que dice el asistente (nil = no era sobre gastos).
@MainActor
enum ExpenseAssistant {
    static func respond(to spoken: String, _ lang: GameLanguage) -> String? {
        guard let command = ExpenseCommand.parse(spoken, lang) else { return nil }
        let store = ExpenseStore.shared
        let trip = NavigationEngine.shared.trip?.id
        switch command {
        case .add(let concept, let category, let amount):
            store.add(Expense(concept: concept, category: category, amount: amount, tripId: trip))
            return lang.t("Registré \(concept) por \(ExpenseStore.spoken(amount, lang)).", "Logged \(concept) for \(ExpenseStore.spoken(amount, lang)).")
        case .missingAmount:
            return lang.t("No entendí el valor. Dilo así: registra peaje de Chinauta por 16.100 pesos.",
                          "I didn't get the amount. Say it like this: log toll for 16,100 pesos.")
        case .deleteLast:
            guard let last = store.expenses.first else { return lang.t("No hay gastos registrados.", "There are no expenses.") }
            store.delete(last.id)
            return lang.t("Eliminé \(last.concept) por \(ExpenseStore.spoken(last.amount, lang)).", "Deleted \(last.concept) for \(ExpenseStore.spoken(last.amount, lang)).")
        case .summary:
            if let trip { return ExpenseStore.summary(store.ofTrip(trip), lang) }
            let month = store.expenses.filter { Calendar.current.isDate($0.date, equalTo: Date(), toGranularity: .month) }
            return lang.t("Este mes: ", "This month: ") + ExpenseStore.summary(month, lang)
        }
    }
}
