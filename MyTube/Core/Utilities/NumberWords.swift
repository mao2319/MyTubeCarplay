import Foundation

/// Números dichos con palabras ("dos millones quinientos mil", "one hundred twenty") y lectura natural de cifras.
enum NumberWords {
    private static let units: [String: Double] = [
        "cero": 0, "un": 1, "uno": 1, "una": 1, "dos": 2, "tres": 3, "cuatro": 4, "cinco": 5, "seis": 6, "siete": 7, "ocho": 8, "nueve": 9,
        "diez": 10, "once": 11, "doce": 12, "trece": 13, "catorce": 14, "quince": 15, "dieciseis": 16, "diecisiete": 17, "dieciocho": 18,
        "diecinueve": 19, "veinte": 20, "veintiun": 21, "veintiuno": 21, "veintiuna": 21, "veintidos": 22, "veintitres": 23, "veinticuatro": 24,
        "veinticinco": 25, "veintiseis": 26, "veintisiete": 27, "veintiocho": 28, "veintinueve": 29, "treinta": 30, "cuarenta": 40,
        "cincuenta": 50, "sesenta": 60, "setenta": 70, "ochenta": 80, "noventa": 90,
        "cien": 100, "ciento": 100, "doscientos": 200, "doscientas": 200, "trescientos": 300, "trescientas": 300, "cuatrocientos": 400,
        "cuatrocientas": 400, "quinientos": 500, "quinientas": 500, "seiscientos": 600, "seiscientas": 600, "setecientos": 700,
        "setecientas": 700, "ochocientos": 800, "ochocientas": 800, "novecientos": 900, "novecientas": 900,
        "zero": 0, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10,
        "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15, "sixteen": 16, "seventeen": 17, "eighteen": 18,
        "nineteen": 19, "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90,
    ]
    private static let thousand: Set<String> = ["mil", "thousand"]
    private static let hundredEN: Set<String> = ["hundred"]
    private static let millions: [String: Double] = ["millon": 1e6, "millones": 1e6, "million": 1e6, "millions": 1e6,
                                                     "billon": 1e12, "billones": 1e12, "billion": 1e9, "billions": 1e9]

    /// ¿Esta palabra forma parte de un número?
    static func isNumberWord(_ word: String) -> Bool {
        units[word] != nil || thousand.contains(word) || hundredEN.contains(word) || millions[word] != nil
    }

    /// Valor de una secuencia ya normalizada (sin tildes). Admite dígitos: "2 millones", "1.5 mil".
    static func value(of words: [String]) -> Double? {
        var big = 0.0, total = 0.0, current = 0.0
        var any = false
        for word in words {
            if word == "y" || word == "and" { continue }
            if let unit = units[word] {
                current += unit
            } else if let number = Double(word) {
                current += number
            } else if hundredEN.contains(word) {
                current = max(current, 1) * 100
            } else if thousand.contains(word) {
                total += max(current, 1) * 1_000
                current = 0
            } else if let scale = millions[word] {
                big += max(total + current, 1) * scale
                total = 0
                current = 0
            } else {
                return nil
            }
            any = true
        }
        return any ? big + total + current : nil
    }

    /// "1000" → "mil", "1250000" → "un millón doscientos cincuenta mil", "12,5" → "doce coma cinco".
    static func spoken(_ value: Double, _ language: GameLanguage) -> String {
        guard value.isFinite, abs(value) < 1e15 else { return VoiceCalculator.format(value, language: language) }
        let formatter = NumberFormatter()
        formatter.locale = language.locale
        formatter.numberStyle = .spellOut
        formatter.maximumFractionDigits = 4
        return formatter.string(from: NSNumber(value: (value * 10_000).rounded() / 10_000)) ?? VoiceCalculator.format(value, language: language)
    }
}
