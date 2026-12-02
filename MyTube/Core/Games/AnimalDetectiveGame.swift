import Foundation

/// Detective de animales: 10 animales al azar. Para cada uno el asistente da pistas
/// (dónde vive → qué come → qué sonido hace → un dato curioso). Menos pistas = más puntos.
struct AnimalDetectiveGame: VoiceGame {
    static let rounds = 10

    func play(_ s: GameSession) async throws {
        let lang = s.language
        let animals = Array(AnimalBank.all.shuffled().prefix(Self.rounds))
        var guessed = 0
        var points = 0

        s.visual = .animalCase(clues: [], reveal: nil)
        try await s.say(s.pick(
            ["¡Detective, tenemos un caso! Te daré pistas de \(Self.rounds) animales misteriosos. Mientras menos pistas uses, más puntos ganas. Puedes decir: otra pista, o me rindo.",
             "Detective de animales: \(Self.rounds) animales, cuatro pistas cada uno. Adivina con la menor cantidad de pistas. Di otra pista o me rindo cuando quieras."],
            ["Detective, we have a case! I'll give you clues about \(Self.rounds) mystery animals. Fewer clues means more points. You can say: another clue, or I give up.",
             "Animal detective: \(Self.rounds) animals, four clues each. Guess with as few clues as possible. Say another clue or I give up anytime."]))

        for (round, animal) in animals.enumerated() {
            let clues = animal.clues(lang)
            var shown: [String] = []
            s.headline = s.t("Animal \(round + 1) de \(Self.rounds)", "Animal \(round + 1) of \(Self.rounds)")
            s.detail = ""
            var solved = false
            var clueIndex = 0

            clueLoop: while clueIndex < clues.count {
                let clue = clues[clueIndex]
                shown.append(clue)
                s.visual = .animalCase(clues: shown, reveal: nil)
                if clueIndex > 0 { try await s.sfx(.reveal) }
                let prompt = (clueIndex == 0 ? s.t("Primera pista: ", "First clue: ") : s.t("Pista \(clueIndex + 1): ", "Clue \(clueIndex + 1): ")) + clue
                var attempts = 0
                while attempts < 2 {
                    guard let answer = try await s.ask(attempts == 0 ? prompt : s.t("¿Qué animal es?", "Which animal is it?"), timeout: 9) else {
                        break
                    }
                    let text = GameText.normalize(answer)
                    if Self.wantsClue(text) { break }
                    if Self.givesUp(text) { break clueLoop }
                    if animal.matches(text, lang) {
                        let earned = max(1, 4 - clueIndex)
                        points += earned
                        guessed += 1
                        solved = true
                        s.visual = .animalCase(clues: shown, reveal: animal.emoji)
                        try await s.cheer(s.t("¡Es \(animal.name(lang))! Ganas \(earned) puntos.", "It's a \(animal.name(lang))! You earn \(earned) points."))
                        break clueLoop
                    }
                    attempts += 1
                    try await s.sfx(.wrong)
                    if attempts < 2 { try await s.say(s.pick(["No es ese. Intenta otra vez.", "Mmm, no. ¿Otro?"], ["Not that one. Try again.", "Hmm, no. Another guess?"])) }
                }
                clueIndex += 1
            }

            if !solved {
                s.visual = .animalCase(clues: clues, reveal: animal.emoji)
                try await s.say(s.t("¡Era \(animal.name(lang))! \(animal.sound(lang))", "It was a \(animal.name(lang))! \(animal.sound(lang))"))
            }
            s.score = s.t("Adivinados: \(guessed)/\(round + 1) · \(points) pts", "Guessed: \(guessed)/\(round + 1) · \(points) pts")
        }

        s.visual = .emoji(guessed >= 7 ? "🕵️" : "🐾")
        s.headline = s.t("\(guessed) de \(Self.rounds)", "\(guessed) of \(Self.rounds)")
        s.detail = s.t("\(points) puntos", "\(points) points")
        try await s.sfx(.fanfare)
        let rank = guessed >= 9 ? s.t("¡Eres un detective legendario!", "You're a legendary detective!")
            : guessed >= 6 ? s.t("¡Muy buen olfato!", "Great instincts!") : s.t("¡Sigue entrenando, detective!", "Keep training, detective!")
        try await s.say(s.t("Caso cerrado. Adivinaste \(guessed) de \(Self.rounds) animales, con \(points) puntos. ", "Case closed. You guessed \(guessed) of \(Self.rounds) animals, with \(points) points. ") + rank)
    }

    static func wantsClue(_ text: String) -> Bool {
        ["otra pista", "pista", "siguiente pista", "dame otra", "another clue", "clue", "next clue", "hint", "give me a hint"].contains(text)
    }

    static func givesUp(_ text: String) -> Bool {
        ["me rindo", "no se", "paso", "siguiente", "i give up", "give up", "pass", "next", "i don t know"].contains(text)
    }
}

struct Animal {
    let emoji: String
    let namesES: [String]
    let namesEN: [String]
    let habitat: (es: String, en: String)
    let food: (es: String, en: String)
    let sound: (es: String, en: String)
    let fact: (es: String, en: String)

    func name(_ language: GameLanguage) -> String { (language == .es ? namesES : namesEN)[0] }
    func sound(_ language: GameLanguage) -> String { language == .es ? sound.es : sound.en }

    func clues(_ language: GameLanguage) -> [String] {
        language == .es ? [habitat.es, food.es, sound.es, fact.es] : [habitat.en, food.en, sound.en, fact.en]
    }

    /// Acepta el nombre, sus variantes y "un/una/el/la …".
    func matches(_ text: String, _ language: GameLanguage) -> Bool {
        let names = (namesES + namesEN).map(GameText.normalize)
        let words = Set(text.split(separator: " ").map(String.init))
        return names.contains { name in text == name || words.contains(name) || text.hasSuffix(" " + name) || (name.contains(" ") && text.contains(name)) }
    }
}

enum AnimalBank {
    /// Banco del código + archivo `animals.json` (sin duplicados).
    static var all: [Animal] {
        var seen = Set<String>()
        return (animals + KnowledgeBase.animals).filter { seen.insert(GameText.normalize($0.namesES[0])).inserted }
    }

    static let animals: [Animal] = [
        Animal(emoji: "🐄", namesES: ["vaca", "toro"], namesEN: ["cow", "bull"],
               habitat: ("Vive en granjas y potreros.", "It lives on farms and pastures."),
               food: ("Come pasto todo el día.", "It eats grass all day."),
               sound: ("Hace: muuuu.", "It says: moooo."), fact: ("Nos da leche.", "It gives us milk.")),
        Animal(emoji: "🐶", namesES: ["perro", "perrito"], namesEN: ["dog", "puppy"],
               habitat: ("Vive en las casas con las familias.", "It lives in homes with families."),
               food: ("Le encantan los huesos.", "It loves bones."),
               sound: ("Hace: guau, guau.", "It says: woof, woof."), fact: ("Es el mejor amigo del ser humano.", "It's man's best friend.")),
        Animal(emoji: "🐱", namesES: ["gato", "gatito"], namesEN: ["cat", "kitten"],
               habitat: ("Vive en casas y le encanta dormir al sol.", "It lives in homes and loves napping in the sun."),
               food: ("Caza ratones y le gusta el pescado.", "It hunts mice and likes fish."),
               sound: ("Hace: miau.", "It says: meow."), fact: ("Ronronea cuando está feliz.", "It purrs when it's happy.")),
        Animal(emoji: "🦁", namesES: ["leon", "leona"], namesEN: ["lion", "lioness"],
               habitat: ("Vive en la sabana africana.", "It lives on the African savanna."),
               food: ("Es carnívoro y caza en grupo.", "It's a carnivore that hunts in groups."),
               sound: ("Hace un rugido enorme: ¡grrroar!", "It makes a huge roar!"), fact: ("Le dicen el rey de la selva y tiene melena.", "It's called the king of the jungle and has a mane.")),
        Animal(emoji: "🐘", namesES: ["elefante"], namesEN: ["elephant"],
               habitat: ("Vive en África y Asia.", "It lives in Africa and Asia."),
               food: ("Come hojas, frutas y mucha hierba.", "It eats leaves, fruit and lots of grass."),
               sound: ("Barrita como una trompeta.", "It trumpets loudly."), fact: ("Tiene trompa y orejas gigantes.", "It has a trunk and giant ears.")),
        Animal(emoji: "🐒", namesES: ["mono", "chango", "chimpance"], namesEN: ["monkey", "chimpanzee", "ape"],
               habitat: ("Vive en la selva, en lo alto de los árboles.", "It lives in the jungle, high in the trees."),
               food: ("Le encantan los plátanos.", "It loves bananas."),
               sound: ("Hace: u u a a.", "It says: ooh ooh ah ah."), fact: ("Se cuelga de las ramas con mucha agilidad.", "It swings from branch to branch.")),
        Animal(emoji: "🐸", namesES: ["rana", "sapo"], namesEN: ["frog", "toad"],
               habitat: ("Vive cerca de charcos y ríos.", "It lives near ponds and rivers."),
               food: ("Atrapa insectos con su lengua.", "It catches insects with its tongue."),
               sound: ("Hace: croac, croac.", "It says: ribbit, ribbit."), fact: ("De pequeña es un renacuajo.", "It starts life as a tadpole.")),
        Animal(emoji: "🦆", namesES: ["pato"], namesEN: ["duck"],
               habitat: ("Vive en lagos y lagunas.", "It lives on lakes and ponds."),
               food: ("Come plantas acuáticas e insectos.", "It eats water plants and insects."),
               sound: ("Hace: cuac, cuac.", "It says: quack, quack."), fact: ("Tiene patas palmeadas para nadar.", "It has webbed feet for swimming.")),
        Animal(emoji: "🐓", namesES: ["gallo", "gallina", "pollo"], namesEN: ["rooster", "chicken", "hen"],
               habitat: ("Vive en las granjas.", "It lives on farms."),
               food: ("Come granos y maíz.", "It eats grains and corn."),
               sound: ("Canta: ¡quiquiriquí!", "It crows: cock-a-doodle-doo!"), fact: ("Despierta a todos al amanecer.", "It wakes everyone at dawn.")),
        Animal(emoji: "🐑", namesES: ["oveja", "cordero"], namesEN: ["sheep", "lamb"],
               habitat: ("Vive en el campo, en rebaños.", "It lives in the countryside, in flocks."),
               food: ("Come pasto.", "It eats grass."),
               sound: ("Hace: beee.", "It says: baa."), fact: ("Con su lana se hacen suéteres.", "Its wool is used for sweaters.")),
        Animal(emoji: "🐷", namesES: ["cerdo", "chancho", "puerco", "marrano", "cochino"], namesEN: ["pig", "hog"],
               habitat: ("Vive en las granjas.", "It lives on farms."),
               food: ("Come casi de todo.", "It eats almost anything."),
               sound: ("Hace: oinc, oinc.", "It says: oink, oink."), fact: ("Le encanta revolcarse en el barro.", "It loves rolling in the mud.")),
        Animal(emoji: "🐴", namesES: ["caballo", "yegua"], namesEN: ["horse", "pony"],
               habitat: ("Vive en granjas y praderas.", "It lives on farms and prairies."),
               food: ("Come pasto, heno y zanahorias.", "It eats grass, hay and carrots."),
               sound: ("Relincha: ¡hiiiii!", "It neighs!"), fact: ("Las personas lo montan y usa herraduras.", "People ride it and it wears horseshoes.")),
        Animal(emoji: "🦉", namesES: ["buho", "lechuza"], namesEN: ["owl"],
               habitat: ("Vive en los bosques.", "It lives in forests."),
               food: ("Caza ratones de noche.", "It hunts mice at night."),
               sound: ("Hace: uuh, uuh.", "It says: hoo, hoo."), fact: ("Puede girar mucho la cabeza.", "It can turn its head very far.")),
        Animal(emoji: "🐍", namesES: ["serpiente", "culebra", "vibora"], namesEN: ["snake", "serpent"],
               habitat: ("Vive en selvas, bosques y desiertos.", "It lives in jungles, forests and deserts."),
               food: ("Se traga ratones y huevos enteros.", "It swallows mice and eggs whole."),
               sound: ("Hace: sssss.", "It hisses: sssss."), fact: ("No tiene patas.", "It has no legs.")),
        Animal(emoji: "🐝", namesES: ["abeja"], namesEN: ["bee", "honeybee"],
               habitat: ("Vive en una colmena.", "It lives in a hive."),
               food: ("Toma el néctar de las flores.", "It drinks nectar from flowers."),
               sound: ("Hace: bzzzz.", "It goes: bzzzz."), fact: ("Produce miel.", "It makes honey.")),
        Animal(emoji: "🐺", namesES: ["lobo"], namesEN: ["wolf"],
               habitat: ("Vive en bosques y montañas.", "It lives in forests and mountains."),
               food: ("Es carnívoro y caza en manada.", "It's a carnivore that hunts in packs."),
               sound: ("Aúlla a la luna: auuuuu.", "It howls at the moon: awooo."), fact: ("Es pariente salvaje del perro.", "It's the dog's wild relative.")),
        Animal(emoji: "🐧", namesES: ["pinguino"], namesEN: ["penguin"],
               habitat: ("Vive en el hielo, sobre todo en la Antártida.", "It lives on the ice, mostly in Antarctica."),
               food: ("Come peces y calamares.", "It eats fish and squid."),
               sound: ("Hace un sonido parecido a una trompeta.", "It makes a trumpet-like call."), fact: ("Es un ave que no vuela, pero nada muy rápido.", "It's a bird that can't fly but swims fast.")),
        Animal(emoji: "🐬", namesES: ["delfin"], namesEN: ["dolphin"],
               habitat: ("Vive en el océano.", "It lives in the ocean."),
               food: ("Come peces.", "It eats fish."),
               sound: ("Se comunica con clics y silbidos.", "It talks with clicks and whistles."), fact: ("Es muy inteligente y salta fuera del agua.", "It's very smart and jumps out of the water.")),
        Animal(emoji: "🦒", namesES: ["jirafa"], namesEN: ["giraffe"],
               habitat: ("Vive en la sabana africana.", "It lives on the African savanna."),
               food: ("Come hojas de los árboles más altos.", "It eats leaves from the tallest trees."),
               sound: ("Es casi silenciosa; a veces tararea de noche.", "It's almost silent; sometimes it hums at night."), fact: ("Tiene el cuello más largo de todos los animales.", "It has the longest neck of any animal.")),
        Animal(emoji: "🐻", namesES: ["oso"], namesEN: ["bear"],
               habitat: ("Vive en bosques y montañas.", "It lives in forests and mountains."),
               food: ("Le encantan la miel, los peces y las bayas.", "It loves honey, fish and berries."),
               sound: ("Gruñe: grrrr.", "It growls: grrrr."), fact: ("Duerme todo el invierno.", "It sleeps through the winter.")),
        Animal(emoji: "🐰", namesES: ["conejo", "conejito"], namesEN: ["rabbit", "bunny"],
               habitat: ("Vive en madrigueras bajo tierra.", "It lives in burrows underground."),
               food: ("Come zanahorias y hierba.", "It eats carrots and grass."),
               sound: ("Es muy silencioso.", "It's very quiet."), fact: ("Tiene orejas largas y salta.", "It has long ears and hops.")),
        Animal(emoji: "🦜", namesES: ["loro", "perico", "guacamaya", "papagayo"], namesEN: ["parrot", "macaw"],
               habitat: ("Vive en selvas tropicales.", "It lives in tropical rainforests."),
               food: ("Come semillas y frutas.", "It eats seeds and fruit."),
               sound: ("Puede imitar palabras: ¡hola, hola!", "It can copy words: hello, hello!"), fact: ("Tiene plumas de colores brillantes.", "It has bright colorful feathers.")),
        Animal(emoji: "🐊", namesES: ["cocodrilo", "caiman", "lagarto"], namesEN: ["crocodile", "alligator"],
               habitat: ("Vive en ríos y pantanos tropicales.", "It lives in tropical rivers and swamps."),
               food: ("Come peces y animales que se acercan al agua.", "It eats fish and animals that come to the water."),
               sound: ("Hace un gruñido grave.", "It makes a deep rumbling growl."), fact: ("Es un reptil con dientes enormes.", "It's a reptile with huge teeth.")),
        Animal(emoji: "🦈", namesES: ["tiburon"], namesEN: ["shark"],
               habitat: ("Vive en el océano.", "It lives in the ocean."),
               food: ("Come peces y focas.", "It eats fish and seals."),
               sound: ("No hace ningún sonido.", "It makes no sound at all."), fact: ("Su aleta sale del agua.", "Its fin sticks out of the water.")),
        Animal(emoji: "🐢", namesES: ["tortuga"], namesEN: ["turtle", "tortoise"],
               habitat: ("Vive en el mar o en la tierra.", "It lives in the sea or on land."),
               food: ("Come plantas, y algunas, medusas.", "It eats plants, and some eat jellyfish."),
               sound: ("Es muy silenciosa.", "It's very quiet."), fact: ("Lleva su casa en la espalda y es muy lenta.", "It carries its home on its back and is very slow.")),
        Animal(emoji: "🦓", namesES: ["cebra"], namesEN: ["zebra"],
               habitat: ("Vive en la sabana africana.", "It lives on the African savanna."),
               food: ("Come pasto.", "It eats grass."),
               sound: ("Ladra y relincha.", "It barks and neighs."), fact: ("Tiene rayas blancas y negras.", "It has black and white stripes.")),
        Animal(emoji: "🐨", namesES: ["koala"], namesEN: ["koala"],
               habitat: ("Vive en los árboles de Australia.", "It lives in Australian trees."),
               food: ("Solo come hojas de eucalipto.", "It only eats eucalyptus leaves."),
               sound: ("Hace un ronquido grave.", "It makes a deep snoring bellow."), fact: ("Duerme casi todo el día.", "It sleeps most of the day.")),
        Animal(emoji: "🦘", namesES: ["canguro"], namesEN: ["kangaroo"],
               habitat: ("Vive en Australia.", "It lives in Australia."),
               food: ("Come pasto.", "It eats grass."),
               sound: ("Gruñe y tose.", "It grunts and coughs."), fact: ("Salta y lleva a su cría en una bolsa.", "It hops and carries its baby in a pouch.")),
        Animal(emoji: "🐼", namesES: ["panda", "oso panda"], namesEN: ["panda", "giant panda"],
               habitat: ("Vive en los bosques de bambú de China.", "It lives in China's bamboo forests."),
               food: ("Come bambú casi todo el día.", "It eats bamboo almost all day."),
               sound: ("Bala como una cabra.", "It bleats like a goat."), fact: ("Es blanco y negro.", "It's black and white.")),
        Animal(emoji: "🦇", namesES: ["murcielago"], namesEN: ["bat"],
               habitat: ("Vive en cuevas.", "It lives in caves."),
               food: ("Come insectos o frutas.", "It eats insects or fruit."),
               sound: ("Hace chillidos muy agudos.", "It makes very high squeaks."), fact: ("Vuela de noche y duerme cabeza abajo.", "It flies at night and sleeps upside down.")),
    ]
}
