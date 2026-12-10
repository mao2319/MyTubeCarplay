import Foundation

/// Una oración para rezar manejando: se escucha en voz alta y se sigue en pantalla,
/// línea por línea. Los textos son tradicionales (dominio público).
struct Prayer: Identifiable, Equatable, Sendable {
    /// Clave estable para Siri/Atajos y para abrir una oración por voz.
    let key: String
    /// Letra que la identifica en la lista (A, B, C…), como pidió el conductor.
    let letter: String
    let titleES: String
    let titleEN: String
    /// Frase corta bajo el título.
    let subtitleES: String
    let subtitleEN: String
    /// Ícono SF Symbol de la fila.
    let symbol: String
    /// Color de acento del ícono (hex).
    let tintHex: String
    /// El texto, línea por línea (se resalta la línea que se está rezando).
    let linesES: [String]
    let linesEN: [String]
    /// Otras formas de nombrarla por voz ("dios te salve maria", "ave maria").
    let aliases: [String]

    var id: String { key }

    @MainActor var title: String { GameLanguage.current == .en ? titleEN : titleES }
    @MainActor var subtitle: String { GameLanguage.current == .en ? subtitleEN : subtitleES }
    @MainActor var lines: [String] {
        let l = GameLanguage.current == .en ? linesEN : linesES
        return l.isEmpty ? linesES : l
    }

    /// El texto completo que se lee en voz alta (una sola emisión, con pausas entre líneas).
    @MainActor var spokenText: String { lines.joined(separator: "\n") }
}

/// Catálogo de oraciones. Orden = letra en la lista.
enum PrayerLibrary {
    /// Nombres con los que el conductor abre la sección entera.
    static let sectionAliases: [String] = [
        "oracion", "oraciones", "religion", "religiosas", "rezar", "rezo", "rezos", "orar",
        "reza conmigo", "quiero rezar", "quiero orar", "seccion de oraciones", "modo oracion",
        "prayers", "prayer", "pray", "let s pray", "lets pray", "religion mode", "pray with me",
    ]

    static let all: [Prayer] = [
        Prayer(
            key: "senal-cruz", letter: "A",
            titleES: "La Señal de la Cruz", titleEN: "The Sign of the Cross",
            subtitleES: "Para empezar a orar", subtitleEN: "To begin praying",
            symbol: "plus", tintHex: "#C9A227",
            linesES: [
                "Por la señal de la Santa Cruz,",
                "de nuestros enemigos líbranos, Señor, Dios nuestro.",
                "En el nombre del Padre, y del Hijo, y del Espíritu Santo.",
                "Amén.",
            ],
            linesEN: [
                "By the sign of the Holy Cross,",
                "deliver us from our enemies, O Lord our God.",
                "In the name of the Father, and of the Son, and of the Holy Spirit.",
                "Amen.",
            ],
            aliases: ["senal de la cruz", "la cruz", "persignarse", "sign of the cross"]),

        Prayer(
            key: "padre-nuestro", letter: "B",
            titleES: "El Padre Nuestro", titleEN: "The Our Father",
            subtitleES: "La oración que enseñó Jesús", subtitleEN: "The prayer Jesus taught",
            symbol: "hands.and.sparkles.fill", tintHex: "#E0A64B", // praying hands
            linesES: [
                "Padre nuestro, que estás en el cielo,",
                "santificado sea tu Nombre;",
                "venga a nosotros tu reino;",
                "hágase tu voluntad en la tierra como en el cielo.",
                "Danos hoy nuestro pan de cada día;",
                "perdona nuestras ofensas,",
                "como también nosotros perdonamos a los que nos ofenden;",
                "no nos dejes caer en la tentación,",
                "y líbranos del mal.",
                "Amén.",
            ],
            linesEN: [
                "Our Father, who art in heaven,",
                "hallowed be thy name;",
                "thy kingdom come,",
                "thy will be done on earth as it is in heaven.",
                "Give us this day our daily bread,",
                "and forgive us our trespasses,",
                "as we forgive those who trespass against us;",
                "and lead us not into temptation,",
                "but deliver us from evil.",
                "Amen.",
            ],
            aliases: ["padrenuestro", "padre nuestro", "our father", "the lord s prayer", "lord s prayer"]),

        Prayer(
            key: "ave-maria", letter: "C",
            titleES: "El Ave María", titleEN: "The Hail Mary",
            subtitleES: "Dios te salve, María", subtitleEN: "Hail Mary, full of grace",
            symbol: "sparkles", tintHex: "#4F8FE0",
            linesES: [
                "Dios te salve, María, llena eres de gracia;",
                "el Señor es contigo;",
                "bendita tú eres entre todas las mujeres,",
                "y bendito es el fruto de tu vientre, Jesús.",
                "Santa María, Madre de Dios,",
                "ruega por nosotros, pecadores,",
                "ahora y en la hora de nuestra muerte.",
                "Amén.",
            ],
            linesEN: [
                "Hail Mary, full of grace,",
                "the Lord is with thee;",
                "blessed art thou amongst women,",
                "and blessed is the fruit of thy womb, Jesus.",
                "Holy Mary, Mother of God,",
                "pray for us sinners,",
                "now and at the hour of our death.",
                "Amen.",
            ],
            aliases: ["ave maria", "dios te salve maria", "dios te salve", "hail mary"]),

        Prayer(
            key: "gloria", letter: "D",
            titleES: "El Gloria", titleEN: "The Glory Be",
            subtitleES: "Gloria al Padre", subtitleEN: "Glory to the Father",
            symbol: "sun.max.fill", tintHex: "#E08A2B",
            linesES: [
                "Gloria al Padre, y al Hijo, y al Espíritu Santo.",
                "Como era en el principio, ahora y siempre,",
                "por los siglos de los siglos.",
                "Amén.",
            ],
            linesEN: [
                "Glory be to the Father, and to the Son, and to the Holy Spirit.",
                "As it was in the beginning, is now, and ever shall be,",
                "world without end.",
                "Amen.",
            ],
            aliases: ["gloria al padre", "el gloria", "glory be", "gloria"]),

        Prayer(
            key: "credo", letter: "E",
            titleES: "El Credo", titleEN: "The Apostles' Creed",
            subtitleES: "Lo que creemos", subtitleEN: "What we believe",
            symbol: "book.closed.fill", tintHex: "#8E6FE0",
            linesES: [
                "Creo en Dios, Padre todopoderoso,",
                "Creador del cielo y de la tierra.",
                "Creo en Jesucristo, su único Hijo, nuestro Señor,",
                "que fue concebido por obra y gracia del Espíritu Santo,",
                "nació de santa María Virgen,",
                "padeció bajo el poder de Poncio Pilato,",
                "fue crucificado, muerto y sepultado,",
                "descendió a los infiernos,",
                "al tercer día resucitó de entre los muertos,",
                "subió a los cielos",
                "y está sentado a la derecha de Dios, Padre todopoderoso.",
                "Desde allí ha de venir a juzgar a vivos y muertos.",
                "Creo en el Espíritu Santo,",
                "la santa Iglesia católica,",
                "la comunión de los santos,",
                "el perdón de los pecados,",
                "la resurrección de la carne",
                "y la vida eterna.",
                "Amén.",
            ],
            linesEN: [
                "I believe in God, the Father almighty,",
                "Creator of heaven and earth,",
                "and in Jesus Christ, his only Son, our Lord,",
                "who was conceived by the Holy Spirit,",
                "born of the Virgin Mary,",
                "suffered under Pontius Pilate,",
                "was crucified, died and was buried;",
                "he descended into hell;",
                "on the third day he rose again from the dead;",
                "he ascended into heaven,",
                "and is seated at the right hand of God the Father almighty;",
                "from there he will come to judge the living and the dead.",
                "I believe in the Holy Spirit,",
                "the holy catholic Church,",
                "the communion of saints,",
                "the forgiveness of sins,",
                "the resurrection of the body,",
                "and life everlasting.",
                "Amen.",
            ],
            aliases: ["el credo", "credo", "credo de los apostoles", "apostles creed", "the creed", "creed"]),

        Prayer(
            key: "angel-guarda", letter: "F",
            titleES: "Ángel de la Guarda", titleEN: "Guardian Angel",
            subtitleES: "Por tu cuidado en el camino", subtitleEN: "For protection on the road",
            symbol: "sparkle", tintHex: "#45B6C2",
            linesES: [
                "Ángel de mi guarda, dulce compañía,",
                "no me desampares ni de noche ni de día.",
                "No me dejes solo, que me perdería.",
                "Guíame en el camino y guárdame hoy.",
                "Amén.",
            ],
            linesEN: [
                "Angel of God, my guardian dear,",
                "to whom God's love commits me here,",
                "ever this day be at my side,",
                "to light and guard, to rule and guide.",
                "Amen.",
            ],
            aliases: ["angel de la guarda", "mi angel", "guardian angel", "angel of god"]),

        Prayer(
            key: "contricion", letter: "G",
            titleES: "Acto de Contrición", titleEN: "Act of Contrition",
            subtitleES: "Para pedir perdón", subtitleEN: "To ask forgiveness",
            symbol: "heart.fill", tintHex: "#D45C7A",
            linesES: [
                "Señor mío Jesucristo,",
                "Dios y hombre verdadero,",
                "me pesa de todo corazón haberte ofendido,",
                "porque eres infinitamente bueno",
                "y porque el pecado te desagrada.",
                "Propongo firmemente enmendarme,",
                "confiar en tu misericordia",
                "y amarte sobre todas las cosas.",
                "Amén.",
            ],
            linesEN: [
                "O my God, I am heartily sorry",
                "for having offended thee,",
                "and I detest all my sins,",
                "because I dread the loss of heaven,",
                "but most of all because they offend thee, my God,",
                "who art all good and deserving of all my love.",
                "I firmly resolve, with the help of thy grace,",
                "to sin no more and to avoid the near occasion of sin.",
                "Amen.",
            ],
            aliases: ["acto de contricion", "contricion", "pedir perdon", "act of contrition"]),

        Prayer(
            key: "conductor", letter: "H",
            titleES: "Oración del Conductor", titleEN: "The Driver's Prayer",
            subtitleES: "Para un viaje seguro", subtitleEN: "For a safe journey",
            symbol: "car.fill", tintHex: "#34B37A",
            linesES: [
                "Señor, dame firme la mano y despierta la mirada,",
                "para que no haga a nadie daño al ir por la carretera.",
                "A ti, Señor, que das la vida, te pido en este viaje",
                "que llegue a mi destino sano y salvo.",
                "Enséñame a usar mi vehículo para el bien de los demás,",
                "sin dejarme vencer por la prisa ni por la rabia.",
                "Que la Virgen me acompañe y tu ángel me proteja,",
                "a mí y a quienes viajan conmigo.",
                "Amén.",
            ],
            linesEN: [
                "Lord, give me a steady hand and a watchful eye,",
                "that no one shall be hurt as I pass by.",
                "You, Lord, who gives life, I ask on this journey",
                "to reach my destination safe and sound.",
                "Teach me to use my car for others' good,",
                "never overcome by haste or anger.",
                "May our Lady be with me and your angel protect",
                "me and all who travel with me.",
                "Amen.",
            ],
            aliases: ["oracion del conductor", "oracion del automovilista", "oracion del chofer",
                      "oracion para manejar", "oracion para conducir", "oracion del viaje",
                      "driver s prayer", "drivers prayer", "prayer for driving", "safe journey prayer"]),

        Prayer(
            key: "rosario", letter: "I",
            titleES: "El Santo Rosario (guía)", titleEN: "The Holy Rosary (guide)",
            subtitleES: "Cómo rezarlo, paso a paso", subtitleEN: "How to pray it, step by step",
            symbol: "circle.hexagongrid.fill", tintHex: "#B07CE0",
            linesES: [
                "Comencemos el Santo Rosario.",
                "Primero, la Señal de la Cruz.",
                "Luego reza el Credo.",
                "En la primera cuenta, un Padre Nuestro.",
                "En las tres siguientes, tres Ave Marías.",
                "Y un Gloria.",
                "Se anuncia el primer misterio.",
                "Se reza un Padre Nuestro,",
                "diez Ave Marías",
                "y un Gloria.",
                "Así se reza cada uno de los cinco misterios.",
                "Los misterios gozosos se rezan lunes y sábado.",
                "Los dolorosos, martes y viernes.",
                "Los gloriosos, miércoles y domingo.",
                "Los luminosos, el jueves.",
                "Al terminar, reza la Salve.",
                "Dios te salve, Reina y Madre de misericordia.",
                "Ruega por nosotros, Santa Madre de Dios.",
                "Amén.",
            ],
            linesEN: [
                "Let us begin the Holy Rosary.",
                "First, the Sign of the Cross.",
                "Then pray the Creed.",
                "On the first bead, one Our Father.",
                "On the next three, three Hail Marys.",
                "And one Glory Be.",
                "Announce the first mystery.",
                "Pray one Our Father,",
                "ten Hail Marys",
                "and one Glory Be.",
                "Pray each of the five mysteries this way.",
                "The Joyful Mysteries are prayed on Monday and Saturday.",
                "The Sorrowful, on Tuesday and Friday.",
                "The Glorious, on Wednesday and Sunday.",
                "The Luminous, on Thursday.",
                "To finish, pray the Hail Holy Queen.",
                "Hail, Holy Queen, Mother of mercy.",
                "Pray for us, O Holy Mother of God.",
                "Amen.",
            ],
            aliases: ["rosario", "santo rosario", "el rosario", "rezar el rosario", "holy rosary", "the rosary"]),
    ]

    static func prayer(key: String) -> Prayer? { all.first { $0.key == key } }

    /// Encuentra una oración por su nombre dicho en voz ("padre nuestro", "oración del conductor").
    /// `text` ya viene normalizado (sin tildes, en minúsculas).
    static func match(_ text: String) -> Prayer? {
        let padded = " \(text) "
        var best: (Prayer, Int)?
        for prayer in all {
            // Solo por título y alias; la clave ("conductor") es un identificador y haría falsos positivos
            // con frases como "radio de conductores".
            let names = ([GameText.normalize(prayer.titleES), GameText.normalize(prayer.titleEN)] + prayer.aliases.map(GameText.normalize))
                .filter { !$0.isEmpty }
            for name in names {
                if text == name { return prayer }
                if name.count >= 4, padded.contains(" \(name) ") || text.contains(name) {
                    if name.count > (best?.1 ?? 0) { best = (prayer, name.count) }
                }
            }
        }
        return best?.0
    }
}
