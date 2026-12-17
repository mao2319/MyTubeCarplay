import CoreLocation
import Foundation

/// Base de conocimiento de los juegos.
/// - Archivos JSON versionados en `Resources/Knowledge` (bilingües es/en), fáciles de ampliar sin tocar código.
/// - Generadores que combinan tablas de datos (países, capitales, monedas, continentes, elementos químicos)
///   para crear cientos de preguntas distintas en el idioma del asistente.
/// Todo se mezcla con los bancos incluidos en el código y se elige al azar en cada partida.
enum KnowledgeBase {
    // MARK: - Carga de archivos

    /// Primero la versión descargada del portal (KnowledgeSync); si no hay o no es válida, la incluida en la app.
    static func load<T: Decodable>(_ name: String, as type: T.Type) -> T? {
        if let data = try? Data(contentsOf: KnowledgeSync.localURL(name)),
           let remote = try? JSONDecoder().decode(T.self, from: data) {
            return remote
        }
        guard let url = Bundle.main.url(forResource: name, withExtension: "json", subdirectory: "Knowledge")
                ?? Bundle.main.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    /// Comprueba que un archivo descargado tenga el formato esperado antes de guardarlo.
    static func validates(_ name: String, data: Data) -> Bool {
        let decoder = JSONDecoder()
        switch name {
        case "trivia": return (try? decoder.decode(TriviaFile.self, from: data))?.questions.isEmpty == false
        case "millionaire": return (try? decoder.decode(MillionaireFile.self, from: data))?.questions.isEmpty == false
        case "hangman": return (try? decoder.decode(HangmanFile.self, from: data))?.categories.isEmpty == false
        case "genie": return (try? decoder.decode(GenieFile.self, from: data))?.characters.isEmpty == false
        case "animals": return (try? decoder.decode(AnimalFile.self, from: data))?.animals.isEmpty == false
        case "films": return (try? decoder.decode(FilmFile.self, from: data))?.films.isEmpty == false
        case "ispy": return (try? decoder.decode(ISpyFile.self, from: data))?.things.isEmpty == false
        case "jokes": return (try? decoder.decode(JokeFile.self, from: data))?.jokes.isEmpty == false
        case "audiobooks": return (try? decoder.decode(AudiobookFile.self, from: data))?.books.isEmpty == false
        case "picoyplaca": return (try? decoder.decode(PicoFile.self, from: data))?.cities.isEmpty == false
        case "tolls": return (try? decoder.decode(TollFile.self, from: data))?.tolls.isEmpty == false
        default: return false
        }
    }

    /// Versión de cada archivo (se muestra en Configuración › Acerca de).
    static var versions: [String: Int] {
        var result: [String: Int] = [:]
        for name in KnowledgeSync.files {
            if let file = load(name, as: VersionOnly.self) { result[name] = max(file.version, KnowledgeSync.cachedVersion(name)) }
        }
        return result
    }

    private struct VersionOnly: Decodable { let version: Int }

    // MARK: - Trivia

    private struct TriviaFile: Decodable {
        struct Item: Decodable { let c: String; let es: String; let en: String; let oes: [String]; let oen: [String]; let a: Int }
        let version: Int
        let questions: [Item]
    }

    static var trivia: [TriviaQuestion] {
        guard let file = load("trivia", as: TriviaFile.self) else { return [] }
        return file.questions.compactMap { item in
            guard let category = TriviaCategory(rawValue: item.c), item.oes.count == 3, item.oen.count == 3, (0..<3).contains(item.a) else { return nil }
            return TriviaQuestion(category: category, es: item.es, en: item.en, optionsES: item.oes, optionsEN: item.oen, answer: item.a)
        }
    }

    // MARK: - Camino al millón

    private struct MillionaireFile: Decodable {
        struct Item: Decodable { let t: Int; let es: String; let en: String; let oes: [String]; let oen: [String]; let a: Int }
        let version: Int
        let questions: [Item]
    }

    static var millionaire: [MillionaireQuestion] {
        guard let file = load("millionaire", as: MillionaireFile.self) else { return [] }
        return file.questions.compactMap { item in
            guard item.oes.count == 4, item.oen.count == 4, (0..<4).contains(item.a), (1...3).contains(item.t) else { return nil }
            return MillionaireQuestion(tier: item.t, es: item.es, en: item.en, optionsES: item.oes, optionsEN: item.oen, answer: item.a)
        }
    }

    // MARK: - Ahorcado

    private struct HangmanFile: Decodable {
        struct Category: Decodable { let es: String; let en: String; let wes: [String]; let wen: [String] }
        let version: Int
        let categories: [Category]
    }

    static func hangman(_ language: GameLanguage) -> [HangmanBank.Category] {
        guard let file = load("hangman", as: HangmanFile.self) else { return [] }
        return file.categories.map {
            HangmanBank.Category(name: language == .es ? $0.es : $0.en, words: language == .es ? $0.wes : $0.wen)
        }
    }

    // MARK: - Genio

    private struct GenieFile: Decodable {
        struct Item: Decodable { let n: String; let y: [String]; let m: [String]? }
        let version: Int
        let characters: [Item]
    }

    static var genie: [GenieCharacter] {
        guard let file = load("genie", as: GenieFile.self) else { return [] }
        return file.characters.map { item in
            GenieCharacter(item.n, item.y.compactMap(GenieTrait.init(rawValue:)), maybe: (item.m ?? []).compactMap(GenieTrait.init(rawValue:)))
        }
    }

    // MARK: - Animales

    private struct AnimalFile: Decodable {
        struct Item: Decodable { let e: String; let nes: [String]; let nen: [String]; let h: [String]; let f: [String]; let s: [String]; let x: [String] }
        let version: Int
        let animals: [Item]
    }

    static var animals: [Animal] {
        guard let file = load("animals", as: AnimalFile.self) else { return [] }
        return file.animals.compactMap { i in
            guard i.h.count == 2, i.f.count == 2, i.s.count == 2, i.x.count == 2, !i.nes.isEmpty, !i.nen.isEmpty else { return nil }
            return Animal(emoji: i.e, namesES: i.nes, namesEN: i.nen, habitat: (i.h[0], i.h[1]), food: (i.f[0], i.f[1]),
                          sound: (i.s[0], i.s[1]), fact: (i.x[0], i.x[1]))
        }
    }

    // MARK: - Películas

    private struct FilmFile: Decodable {
        struct Item: Decodable { let es: String; let en: String; let q: String; let e: String }
        let version: Int
        let films: [Item]
    }

    static var films: [Film] {
        guard let file = load("films", as: FilmFile.self) else { return [] }
        return file.films.map { Film(es: $0.es, en: $0.en, searchTerm: $0.q, emoji: $0.e) }
    }

    // MARK: - Chistes y audiolibros

    private struct JokeFile: Decodable {
        struct Item: Decodable { let l: String; let s: String; let p: String }
        let version: Int
        let jokes: [Item]
    }

    static func jokes(_ language: GameLanguage) -> [Joke] {
        guard let file = load("jokes", as: JokeFile.self) else { return [] }
        return file.jokes.filter { $0.l == language.rawValue }.map { Joke(setup: $0.s, punchline: $0.p) }
    }

    private struct AudiobookFile: Decodable {
        struct Item: Decodable { let l: String; let id: String; let t: String; let a: String; let e: String }
        let version: Int
        let books: [Item]
    }

    static func audiobooks(_ language: GameLanguage) -> [Audiobook] {
        guard let file = load("audiobooks", as: AudiobookFile.self) else { return [] }
        return file.books
            .filter { $0.l == language.rawValue && $0.id.range(of: "^[A-Za-z0-9._-]+$", options: .regularExpression) != nil }
            .map { Audiobook(id: $0.id, title: $0.t, author: $0.a, emoji: $0.e) }
    }

    // MARK: - Pico y placa (se administra en el portal)

    private struct PicoFile: Decodable {
        let version: Int
        let cities: [PicoYPlacaCity]
    }

    static var picoYPlaca: [PicoYPlacaCity] { load("picoyplaca", as: PicoFile.self)?.cities ?? [] }

    // MARK: - Peajes (Let's Go Maps)

    private struct TollFile: Decodable {
        struct Item: Decodable { let n: String; let lat: Double; let lng: Double; let p1: Int; let p2: Int; let p5: Int; let src: String; let d: String }
        let version: Int
        let tolls: [Item]
    }

    static var tolls: [Toll] {
        guard let file = load("tolls", as: TollFile.self) else { return [] }
        return file.tolls.map {
            Toll(name: $0.n, latitude: $0.lat, longitude: $0.lng, cars: $0.p1, buses: $0.p2, semiTrucks: $0.p5, source: $0.src, date: $0.d)
        }
    }

    // MARK: - Cámaras de velocidad incluidas en la app (OpenStreetMap, ODbL)

    private struct CameraFile: Decodable {
        struct Item: Decodable { let id: Int64; let lat: Double; let lng: Double; let max: String }
        let cameras: [Item]
    }

    static var cameras: [RoadFeatures.Feature] {
        guard let file = load("cameras", as: CameraFile.self) else { return [] }
        return file.cameras.map {
            RoadFeatures.Feature(id: $0.id, kind: .speedCamera, coordinate: CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lng),
                                 maxSpeed: $0.max.isEmpty ? nil : $0.max)
        }
    }

    // MARK: - Veo veo

    private struct ISpyFile: Decodable {
        struct Item: Decodable { let e: String; let es: [String]; let en: [String]; let c: [String]; let p: [String]; let u: [String] }
        let version: Int
        let things: [Item]
    }

    static var ispy: [ISpyThing] {
        guard let file = load("ispy", as: ISpyFile.self) else { return [] }
        return file.things.compactMap { i in
            guard i.c.count == 2, i.p.count == 2, i.u.count == 2, !i.es.isEmpty, !i.en.isEmpty else { return nil }
            return ISpyThing(emoji: i.e, es: i.es, en: i.en, colorES: i.c[0], colorEN: i.c[1], placeES: i.p[0], placeEN: i.p[1], useES: i.u[0], useEN: i.u[1])
        }
    }
}

// MARK: - Generadores

/// Tablas de datos para generar preguntas. Los nombres de países salen de iOS en el idioma del asistente.
enum FactTables {
    struct Country {
        let code: String
        let capitalES: String
        let capitalEN: String
        let continent: Continent
        let currencyES: String
        let currencyEN: String
        /// 1 = muy conocido, 2 = conocido, 3 = difícil.
        let tier: Int
    }

    enum Continent: String, CaseIterable {
        case america, europe, asia, africa, oceania

        func name(_ l: GameLanguage) -> String {
            switch self {
            case .america: l.t("América", "the Americas")
            case .europe: l.t("Europa", "Europe")
            case .asia: l.t("Asia", "Asia")
            case .africa: l.t("África", "Africa")
            case .oceania: l.t("Oceanía", "Oceania")
            }
        }
    }

    static let countries: [Country] = [
        .init(code: "CO", capitalES: "Bogotá", capitalEN: "Bogotá", continent: .america, currencyES: "peso colombiano", currencyEN: "Colombian peso", tier: 1),
        .init(code: "MX", capitalES: "Ciudad de México", capitalEN: "Mexico City", continent: .america, currencyES: "peso mexicano", currencyEN: "Mexican peso", tier: 1),
        .init(code: "AR", capitalES: "Buenos Aires", capitalEN: "Buenos Aires", continent: .america, currencyES: "peso argentino", currencyEN: "Argentine peso", tier: 1),
        .init(code: "BR", capitalES: "Brasilia", capitalEN: "Brasília", continent: .america, currencyES: "real", currencyEN: "real", tier: 2),
        .init(code: "CL", capitalES: "Santiago", capitalEN: "Santiago", continent: .america, currencyES: "peso chileno", currencyEN: "Chilean peso", tier: 1),
        .init(code: "PE", capitalES: "Lima", capitalEN: "Lima", continent: .america, currencyES: "sol", currencyEN: "sol", tier: 1),
        .init(code: "EC", capitalES: "Quito", capitalEN: "Quito", continent: .america, currencyES: "dólar estadounidense", currencyEN: "US dollar", tier: 2),
        .init(code: "VE", capitalES: "Caracas", capitalEN: "Caracas", continent: .america, currencyES: "bolívar", currencyEN: "bolívar", tier: 1),
        .init(code: "BO", capitalES: "Sucre", capitalEN: "Sucre", continent: .america, currencyES: "boliviano", currencyEN: "boliviano", tier: 3),
        .init(code: "PY", capitalES: "Asunción", capitalEN: "Asunción", continent: .america, currencyES: "guaraní", currencyEN: "guaraní", tier: 2),
        .init(code: "UY", capitalES: "Montevideo", capitalEN: "Montevideo", continent: .america, currencyES: "peso uruguayo", currencyEN: "Uruguayan peso", tier: 2),
        .init(code: "CU", capitalES: "La Habana", capitalEN: "Havana", continent: .america, currencyES: "peso cubano", currencyEN: "Cuban peso", tier: 1),
        .init(code: "DO", capitalES: "Santo Domingo", capitalEN: "Santo Domingo", continent: .america, currencyES: "peso dominicano", currencyEN: "Dominican peso", tier: 2),
        .init(code: "PA", capitalES: "Ciudad de Panamá", capitalEN: "Panama City", continent: .america, currencyES: "balboa", currencyEN: "balboa", tier: 2),
        .init(code: "CR", capitalES: "San José", capitalEN: "San José", continent: .america, currencyES: "colón", currencyEN: "colón", tier: 2),
        .init(code: "GT", capitalES: "Ciudad de Guatemala", capitalEN: "Guatemala City", continent: .america, currencyES: "quetzal", currencyEN: "quetzal", tier: 2),
        .init(code: "HN", capitalES: "Tegucigalpa", capitalEN: "Tegucigalpa", continent: .america, currencyES: "lempira", currencyEN: "lempira", tier: 3),
        .init(code: "NI", capitalES: "Managua", capitalEN: "Managua", continent: .america, currencyES: "córdoba", currencyEN: "córdoba", tier: 3),
        .init(code: "SV", capitalES: "San Salvador", capitalEN: "San Salvador", continent: .america, currencyES: "dólar estadounidense", currencyEN: "US dollar", tier: 2),
        .init(code: "US", capitalES: "Washington D. C.", capitalEN: "Washington, D.C.", continent: .america, currencyES: "dólar estadounidense", currencyEN: "US dollar", tier: 1),
        .init(code: "CA", capitalES: "Ottawa", capitalEN: "Ottawa", continent: .america, currencyES: "dólar canadiense", currencyEN: "Canadian dollar", tier: 2),
        .init(code: "JM", capitalES: "Kingston", capitalEN: "Kingston", continent: .america, currencyES: "dólar jamaicano", currencyEN: "Jamaican dollar", tier: 3),
        .init(code: "ES", capitalES: "Madrid", capitalEN: "Madrid", continent: .europe, currencyES: "euro", currencyEN: "euro", tier: 1),
        .init(code: "FR", capitalES: "París", capitalEN: "Paris", continent: .europe, currencyES: "euro", currencyEN: "euro", tier: 1),
        .init(code: "IT", capitalES: "Roma", capitalEN: "Rome", continent: .europe, currencyES: "euro", currencyEN: "euro", tier: 1),
        .init(code: "DE", capitalES: "Berlín", capitalEN: "Berlin", continent: .europe, currencyES: "euro", currencyEN: "euro", tier: 1),
        .init(code: "GB", capitalES: "Londres", capitalEN: "London", continent: .europe, currencyES: "libra esterlina", currencyEN: "pound sterling", tier: 1),
        .init(code: "PT", capitalES: "Lisboa", capitalEN: "Lisbon", continent: .europe, currencyES: "euro", currencyEN: "euro", tier: 1),
        .init(code: "NL", capitalES: "Ámsterdam", capitalEN: "Amsterdam", continent: .europe, currencyES: "euro", currencyEN: "euro", tier: 2),
        .init(code: "BE", capitalES: "Bruselas", capitalEN: "Brussels", continent: .europe, currencyES: "euro", currencyEN: "euro", tier: 2),
        .init(code: "CH", capitalES: "Berna", capitalEN: "Bern", continent: .europe, currencyES: "franco suizo", currencyEN: "Swiss franc", tier: 3),
        .init(code: "AT", capitalES: "Viena", capitalEN: "Vienna", continent: .europe, currencyES: "euro", currencyEN: "euro", tier: 2),
        .init(code: "GR", capitalES: "Atenas", capitalEN: "Athens", continent: .europe, currencyES: "euro", currencyEN: "euro", tier: 1),
        .init(code: "IE", capitalES: "Dublín", capitalEN: "Dublin", continent: .europe, currencyES: "euro", currencyEN: "euro", tier: 2),
        .init(code: "SE", capitalES: "Estocolmo", capitalEN: "Stockholm", continent: .europe, currencyES: "corona sueca", currencyEN: "Swedish krona", tier: 2),
        .init(code: "NO", capitalES: "Oslo", capitalEN: "Oslo", continent: .europe, currencyES: "corona noruega", currencyEN: "Norwegian krone", tier: 2),
        .init(code: "DK", capitalES: "Copenhague", capitalEN: "Copenhagen", continent: .europe, currencyES: "corona danesa", currencyEN: "Danish krone", tier: 2),
        .init(code: "FI", capitalES: "Helsinki", capitalEN: "Helsinki", continent: .europe, currencyES: "euro", currencyEN: "euro", tier: 2),
        .init(code: "PL", capitalES: "Varsovia", capitalEN: "Warsaw", continent: .europe, currencyES: "esloti", currencyEN: "złoty", tier: 2),
        .init(code: "RU", capitalES: "Moscú", capitalEN: "Moscow", continent: .europe, currencyES: "rublo", currencyEN: "ruble", tier: 1),
        .init(code: "UA", capitalES: "Kiev", capitalEN: "Kyiv", continent: .europe, currencyES: "grivna", currencyEN: "hryvnia", tier: 2),
        .init(code: "CZ", capitalES: "Praga", capitalEN: "Prague", continent: .europe, currencyES: "corona checa", currencyEN: "Czech koruna", tier: 2),
        .init(code: "HU", capitalES: "Budapest", capitalEN: "Budapest", continent: .europe, currencyES: "forinto", currencyEN: "forint", tier: 3),
        .init(code: "TR", capitalES: "Ankara", capitalEN: "Ankara", continent: .asia, currencyES: "lira turca", currencyEN: "Turkish lira", tier: 3),
        .init(code: "JP", capitalES: "Tokio", capitalEN: "Tokyo", continent: .asia, currencyES: "yen", currencyEN: "yen", tier: 1),
        .init(code: "CN", capitalES: "Pekín", capitalEN: "Beijing", continent: .asia, currencyES: "yuan", currencyEN: "yuan", tier: 1),
        .init(code: "KR", capitalES: "Seúl", capitalEN: "Seoul", continent: .asia, currencyES: "won", currencyEN: "won", tier: 2),
        .init(code: "IN", capitalES: "Nueva Delhi", capitalEN: "New Delhi", continent: .asia, currencyES: "rupia india", currencyEN: "Indian rupee", tier: 2),
        .init(code: "TH", capitalES: "Bangkok", capitalEN: "Bangkok", continent: .asia, currencyES: "baht", currencyEN: "baht", tier: 2),
        .init(code: "VN", capitalES: "Hanói", capitalEN: "Hanoi", continent: .asia, currencyES: "dong", currencyEN: "dong", tier: 3),
        .init(code: "ID", capitalES: "Yakarta", capitalEN: "Jakarta", continent: .asia, currencyES: "rupia indonesia", currencyEN: "Indonesian rupiah", tier: 3),
        .init(code: "PH", capitalES: "Manila", capitalEN: "Manila", continent: .asia, currencyES: "peso filipino", currencyEN: "Philippine peso", tier: 2),
        .init(code: "SA", capitalES: "Riad", capitalEN: "Riyadh", continent: .asia, currencyES: "riyal", currencyEN: "riyal", tier: 3),
        .init(code: "IL", capitalES: "Jerusalén", capitalEN: "Jerusalem", continent: .asia, currencyES: "séquel", currencyEN: "shekel", tier: 3),
        .init(code: "AE", capitalES: "Abu Dabi", capitalEN: "Abu Dhabi", continent: .asia, currencyES: "dírham", currencyEN: "dirham", tier: 3),
        .init(code: "PK", capitalES: "Islamabad", capitalEN: "Islamabad", continent: .asia, currencyES: "rupia pakistaní", currencyEN: "Pakistani rupee", tier: 3),
        .init(code: "EG", capitalES: "El Cairo", capitalEN: "Cairo", continent: .africa, currencyES: "libra egipcia", currencyEN: "Egyptian pound", tier: 1),
        .init(code: "MA", capitalES: "Rabat", capitalEN: "Rabat", continent: .africa, currencyES: "dírham marroquí", currencyEN: "Moroccan dirham", tier: 3),
        .init(code: "NG", capitalES: "Abuya", capitalEN: "Abuja", continent: .africa, currencyES: "naira", currencyEN: "naira", tier: 3),
        .init(code: "KE", capitalES: "Nairobi", capitalEN: "Nairobi", continent: .africa, currencyES: "chelín keniano", currencyEN: "Kenyan shilling", tier: 2),
        .init(code: "ZA", capitalES: "Pretoria", capitalEN: "Pretoria", continent: .africa, currencyES: "rand", currencyEN: "rand", tier: 3),
        .init(code: "ET", capitalES: "Adís Abeba", capitalEN: "Addis Ababa", continent: .africa, currencyES: "birr", currencyEN: "birr", tier: 3),
        .init(code: "SN", capitalES: "Dakar", capitalEN: "Dakar", continent: .africa, currencyES: "franco CFA", currencyEN: "CFA franc", tier: 3),
        .init(code: "GH", capitalES: "Acra", capitalEN: "Accra", continent: .africa, currencyES: "cedi", currencyEN: "cedi", tier: 3),
        .init(code: "AU", capitalES: "Canberra", capitalEN: "Canberra", continent: .oceania, currencyES: "dólar australiano", currencyEN: "Australian dollar", tier: 2),
        .init(code: "NZ", capitalES: "Wellington", capitalEN: "Wellington", continent: .oceania, currencyES: "dólar neozelandés", currencyEN: "New Zealand dollar", tier: 3),
        .init(code: "FJ", capitalES: "Suva", capitalEN: "Suva", continent: .oceania, currencyES: "dólar fiyiano", currencyEN: "Fijian dollar", tier: 3),
    ]

    struct Element { let symbol: String; let es: String; let en: String; let tier: Int }

    static let elements: [Element] = [
        .init(symbol: "H", es: "Hidrógeno", en: "Hydrogen", tier: 1), .init(symbol: "O", es: "Oxígeno", en: "Oxygen", tier: 1),
        .init(symbol: "C", es: "Carbono", en: "Carbon", tier: 1), .init(symbol: "N", es: "Nitrógeno", en: "Nitrogen", tier: 1),
        .init(symbol: "Fe", es: "Hierro", en: "Iron", tier: 2), .init(symbol: "Au", es: "Oro", en: "Gold", tier: 2),
        .init(symbol: "Ag", es: "Plata", en: "Silver", tier: 2), .init(symbol: "Cu", es: "Cobre", en: "Copper", tier: 2),
        .init(symbol: "Na", es: "Sodio", en: "Sodium", tier: 3), .init(symbol: "K", es: "Potasio", en: "Potassium", tier: 3),
        .init(symbol: "Ca", es: "Calcio", en: "Calcium", tier: 2), .init(symbol: "He", es: "Helio", en: "Helium", tier: 1),
        .init(symbol: "Pb", es: "Plomo", en: "Lead", tier: 3), .init(symbol: "Hg", es: "Mercurio", en: "Mercury", tier: 3),
        .init(symbol: "Zn", es: "Zinc", en: "Zinc", tier: 2), .init(symbol: "Al", es: "Aluminio", en: "Aluminum", tier: 2),
        .init(symbol: "Si", es: "Silicio", en: "Silicon", tier: 3), .init(symbol: "Cl", es: "Cloro", en: "Chlorine", tier: 2),
        .init(symbol: "Ne", es: "Neón", en: "Neon", tier: 2), .init(symbol: "U", es: "Uranio", en: "Uranium", tier: 3),
        .init(symbol: "Sn", es: "Estaño", en: "Tin", tier: 3), .init(symbol: "Pt", es: "Platino", en: "Platinum", tier: 3),
        .init(symbol: "S", es: "Azufre", en: "Sulfur", tier: 3), .init(symbol: "P", es: "Fósforo", en: "Phosphorus", tier: 3),
    ]
}

/// Pregunta generada con N opciones.
struct GeneratedQuestion {
    let category: TriviaCategory
    let tier: Int
    let text: String
    let options: [String]
    let answer: Int
}

enum QuestionGenerator {
    /// Genera una pregunta al azar de geografía o ciencia con `optionCount` opciones.
    static func random(language l: GameLanguage, optionCount: Int, tier: Int? = nil, category: TriviaCategory? = nil) -> GeneratedQuestion? {
        let kinds: [Int]
        switch category {
        case .geography: kinds = [0, 1, 2, 3]
        case .science: kinds = [4, 5]
        case nil: kinds = [0, 1, 2, 3, 4, 5]
        default: return nil
        }
        for _ in 0..<6 {
            if let question = make(kind: kinds.randomElement()!, l, optionCount, tier) { return question }
        }
        return nil
    }

    private static func countryName(_ code: String, _ l: GameLanguage) -> String {
        Locale(identifier: l.localeIdentifier).localizedString(forRegionCode: code) ?? code
    }

    private static func make(kind: Int, _ l: GameLanguage, _ n: Int, _ tier: Int?) -> GeneratedQuestion? {
        let countries = FactTables.countries.filter { tier == nil || $0.tier == tier }
        guard let country = countries.randomElement() else { return nil }
        let name = countryName(country.code, l)
        switch kind {
        case 0: // ¿Capital de X?
            let others = FactTables.countries.filter { $0.code != country.code }.shuffled().prefix(n - 1).map { l == .es ? $0.capitalES : $0.capitalEN }
            return build(.geography, country.tier, l.t("¿Cuál es la capital de \(name)?", "What is the capital of \(name)?"),
                         correct: l == .es ? country.capitalES : country.capitalEN, others: Array(others))
        case 1: // ¿De qué país es capital Y?
            let capital = l == .es ? country.capitalES : country.capitalEN
            let others = FactTables.countries.filter { $0.code != country.code }.shuffled().prefix(n - 1).map { countryName($0.code, l) }
            return build(.geography, country.tier, l.t("¿De qué país es capital \(capital)?", "\(capital) is the capital of which country?"),
                         correct: name, others: Array(others))
        case 2: // ¿En qué continente está X?
            let others = FactTables.Continent.allCases.filter { $0 != country.continent }.shuffled().prefix(n - 1).map { $0.name(l) }
            guard others.count == n - 1 else { return nil }
            return build(.geography, max(1, country.tier - 1), l.t("¿En qué continente está \(name)?", "On which continent is \(name)?"),
                         correct: country.continent.name(l), others: Array(others))
        case 3: // ¿Moneda de X?
            let correct = l == .es ? country.currencyES : country.currencyEN
            let pool = Set(FactTables.countries.map { l == .es ? $0.currencyES : $0.currencyEN }).subtracting([correct])
            let others = pool.shuffled().prefix(n - 1)
            return build(.geography, min(3, country.tier + 1), l.t("¿Cuál es la moneda de \(name)?", "What is the currency of \(name)?"),
                         correct: correct.capitalizedFirst, others: others.map(\.capitalizedFirst))
        case 4: // ¿Símbolo de elemento?
            let elements = FactTables.elements.filter { tier == nil || $0.tier == tier }
            guard let element = elements.randomElement() else { return nil }
            let others = FactTables.elements.filter { $0.symbol != element.symbol }.shuffled().prefix(n - 1).map(\.symbol)
            return build(.science, element.tier, l.t("¿Cuál es el símbolo químico del \(element.es.lowercased())?", "What is the chemical symbol for \(element.en.lowercased())?"),
                         correct: element.symbol, others: Array(others))
        default: // ¿Qué elemento tiene el símbolo S?
            let elements = FactTables.elements.filter { tier == nil || $0.tier == tier }
            guard let element = elements.randomElement() else { return nil }
            let others = FactTables.elements.filter { $0.symbol != element.symbol }.shuffled().prefix(n - 1).map { l == .es ? $0.es : $0.en }
            return build(.science, element.tier, l.t("¿Qué elemento químico tiene el símbolo \(element.symbol)?", "Which chemical element has the symbol \(element.symbol)?"),
                         correct: l == .es ? element.es : element.en, others: Array(others))
        }
    }

    private static func build(_ category: TriviaCategory, _ tier: Int, _ text: String, correct: String, others: [String]) -> GeneratedQuestion? {
        let unique = Array(Set(others.filter { $0 != correct }))
        let options = ([correct] + unique.prefix(others.count)).shuffled()
        guard options.count == others.count + 1, let answer = options.firstIndex(of: correct) else { return nil }
        return GeneratedQuestion(category: category, tier: tier, text: text, options: options, answer: answer)
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
