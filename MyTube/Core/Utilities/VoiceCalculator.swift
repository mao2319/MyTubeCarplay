import Foundation

/// Utilidades del inicio.
enum UtilityKind: String, CaseIterable, Identifiable, Sendable {
    case calculator, calendar, weather, compass, expenses

    var id: String { rawValue }

    var title: String {
        switch self {
        case .calculator: String(localized: "Calculadora")
        case .calendar: String(localized: "Calendario")
        case .weather: String(localized: "Tiempo")
        case .compass: String(localized: "Brújula")
        case .expenses: String(localized: "Gastos")
        }
    }

    var aliases: [String] {
        switch self {
        case .calculator: ["calculadora", "calculator"]
        case .calendar: ["calendario", "calendar"]
        case .weather: ["el tiempo", "clima", "weather"]
        case .compass: ["brujula", "compass"]
        case .expenses: ["gastos", "expenses"]
        }
    }
}

/// Calcula operaciones dichas en español o inglés: "25 por 4", "raíz cuadrada de 81",
/// "20 por ciento de 150", "más 5" (sigue con el resultado anterior).
enum VoiceCalculator {
    enum Token: Equatable {
        case number(Double), add, subtract, multiply, divide, power, root, percent, percentOf, open, close
    }

    /// nil si no se entiende o no tiene resultado (por ejemplo, dividir entre cero).
    static func evaluate(_ spoken: String, previous: Double? = nil, language: GameLanguage) -> Double? {
        guard var tokens = tokenize(spoken, language: language), !tokens.isEmpty else { return nil }
        if let first = tokens.first, [.add, .multiply, .divide, .power, .subtract].contains(first), let previous {
            tokens.insert(.number(previous), at: 0)
        }
        var parser = Parser(tokens: tokens)
        guard let value = parser.sum(), parser.isAtEnd, value.isFinite else { return nil }
        return value
    }

    /// ¿Tiene al menos una operación? (para distinguir "25 por 4" de una frase cualquiera con un número)
    static func isOperation(_ spoken: String, language: GameLanguage) -> Bool {
        guard let tokens = tokenize(spoken, language: language) else { return false }
        return tokens.contains { token in
            switch token {
            case .number, .open, .close: false
            default: true
            }
        }
    }

    static func format(_ value: Double, language: GameLanguage) -> String {
        let formatter = NumberFormatter()
        formatter.locale = language.locale
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 8
        if abs(value) >= 1e15 || (value != 0 && abs(value) < 1e-8) {
            formatter.numberStyle = .scientific
            formatter.maximumFractionDigits = 6
        }
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    // MARK: - Palabras

    private static let phrases: [(String, String)] = [
        ("cuanto es", " "), ("cuanto da", " "), ("calcula", " "), ("cual es", " "), ("resultado de", " "), ("igual a", " "), ("es igual", " "),
        ("what is", " "), ("what's", " "), ("how much is", " "), ("calculate", " "), ("equals", " "),
        ("raiz cuadrada de", " √ "), ("raiz de", " √ "), ("square root of", " √ "), ("root of", " √ "),
        ("por ciento de", " pctof "), ("porciento de", " pctof "), ("percent of", " pctof "), ("% de", " pctof "), ("% of", " pctof "),
        ("por ciento", " % "), ("porciento", " % "), ("percent", " % "),
        ("multiplicado por", " * "), ("multiplied by", " * "), ("dividido entre", " / "), ("dividido por", " / "), ("dividido", " / "),
        ("divided by", " / "), ("elevado a la", " ^ "), ("elevado al", " ^ "), ("elevado a", " ^ "), ("to the power of", " ^ "),
        ("al cuadrado", " ^ 2 "), ("al cubo", " ^ 3 "), ("squared", " ^ 2 "), ("cubed", " ^ 3 "),
        ("abre parentesis", " ( "), ("cierra parentesis", " ) "), ("open parenthesis", " ( "), ("close parenthesis", " ) "),
    ]

    private static let words: [String: String] = [
        "mas": "+", "plus": "+", "menos": "-", "minus": "-", "por": "*", "times": "*", "x": "*", "entre": "/", "over": "/",
        "cero": "0", "uno": "1", "un": "1", "una": "1", "dos": "2", "tres": "3", "cuatro": "4", "cinco": "5", "seis": "6", "siete": "7",
        "ocho": "8", "nueve": "9", "diez": "10", "once": "11", "doce": "12", "trece": "13", "catorce": "14", "quince": "15",
        "veinte": "20", "treinta": "30", "cuarenta": "40", "cincuenta": "50", "cien": "100", "mil": "1000",
        "zero": "0", "one": "1", "two": "2", "three": "3", "four": "4", "five": "5", "six": "6", "seven": "7", "eight": "8", "nine": "9",
        "ten": "10", "eleven": "11", "twelve": "12", "twenty": "20", "thirty": "30", "forty": "40", "fifty": "50", "hundred": "100",
    ]

    static func tokenize(_ spoken: String, language: GameLanguage) -> [Token]? {
        var text = " " + spoken.lowercased().folding(options: .diacriticInsensitive, locale: nil) + " "
        for mark in ["¿", "?", "¡", "!", "="] { text = text.replacingOccurrences(of: mark, with: " ") }
        text = text.replacingOccurrences(of: "%", with: " % ")
        while text.contains("  ") { text = text.replacingOccurrences(of: "  ", with: " ") }
        for (phrase, symbol) in phrases {
            text = text.replacingOccurrences(of: " \(phrase) ", with: " \(symbol) ")
        }
        for (symbol, plain) in [("×", "*"), ("÷", "/"), ("−", "-"), ("–", "-")] {
            text = text.replacingOccurrences(of: symbol, with: plain)
        }
        for symbol in ["+", "*", "/", "^", "(", ")", "√", "-"] {
            text = text.replacingOccurrences(of: symbol, with: " \(symbol) ")
        }
        var tokens: [Token] = []
        for piece in text.split(separator: " ").map(String.init) {
            switch words[piece] ?? piece {
            case "+": tokens.append(.add)
            case "-": tokens.append(.subtract)
            case "*": tokens.append(.multiply)
            case "/": tokens.append(.divide)
            case "^": tokens.append(.power)
            case "√": tokens.append(.root)
            case "%": tokens.append(.percent)
            case "pctof": tokens.append(.percentOf)
            case "(": tokens.append(.open)
            case ")": tokens.append(.close)
            case "el", "la", "de", "y", "a", "the", "and", "of": continue
            case let other:
                guard let value = number(other, language: language) else { return nil }
                tokens.append(.number(value))
            }
        }
        return tokens
    }

    /// Español: "1.500,5". Inglés: "1,500.5".
    static func number(_ text: String, language: GameLanguage) -> Double? {
        let clean = text.trimmingCharacters(in: CharacterSet(charactersIn: ".,"))
        guard !clean.isEmpty, clean.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == "." || $0 == ",") }) else { return nil }
        let grouping = language == .es ? "." : ","
        let decimal = language == .es ? "," : "."
        let grouped = "^[0-9]{1,3}(\\\(grouping)[0-9]{3})+(\\\(decimal)[0-9]+)?$"
        var plain = clean
        if clean.range(of: grouped, options: .regularExpression) != nil {
            plain = plain.replacingOccurrences(of: grouping, with: "")
        }
        return Double(plain.replacingOccurrences(of: ",", with: "."))
    }

    // MARK: - Cálculo (respeta el orden de las operaciones)

    private struct Parser {
        let tokens: [Token]
        var index = 0

        var isAtEnd: Bool { index >= tokens.count }
        private var current: Token? { index < tokens.count ? tokens[index] : nil }

        private mutating func take(_ token: Token) -> Bool {
            guard current == token else { return false }
            index += 1
            return true
        }

        mutating func sum() -> Double? {
            guard var value = product() else { return nil }
            while true {
                let sign: Double
                if take(.add) { sign = 1 } else if take(.subtract) { sign = -1 } else { return value }
                let start = index
                guard let right = product() else { return nil }
                // "150 menos 10 %" = 150 − 15
                let isPercent = index == start + 2 && tokens[index - 1] == .percent
                value += sign * (isPercent ? value * right : right)
            }
        }

        private mutating func product() -> Double? {
            guard var value = power() else { return nil }
            while true {
                if take(.multiply) {
                    guard let right = power() else { return nil }
                    value *= right
                } else if take(.divide) {
                    guard let right = power(), right != 0 else { return nil }
                    value /= right
                } else if take(.percentOf) {
                    guard let right = power() else { return nil }
                    value = value / 100 * right
                } else {
                    return value
                }
            }
        }

        private mutating func power() -> Double? {
            guard let base = unary() else { return nil }
            guard take(.power) else { return base }
            guard let exponent = power() else { return nil }
            return pow(base, exponent)
        }

        private mutating func unary() -> Double? {
            if take(.subtract) { return unary().map { -$0 } }
            if take(.root) {
                guard let value = unary(), value >= 0 else { return nil }
                return value.squareRoot()
            }
            guard var value = primary() else { return nil }
            while take(.percent) { value /= 100 }
            return value
        }

        private mutating func primary() -> Double? {
            if take(.open) {
                guard let value = sum(), take(.close) else { return nil }
                return value
            }
            guard case .number(let value)? = current else { return nil }
            index += 1
            return value
        }
    }
}
