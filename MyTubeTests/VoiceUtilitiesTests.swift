import XCTest
@testable import MyTube

final class VoiceUtilitiesTests: XCTestCase {
    private func stations(_ names: [String]) -> [RadioStation] {
        names.map { RadioStation(stationUUID: $0, name: $0, url: nil) }
    }

    @MainActor
    func testStationFuzzyRanking() {
        let list = stations(["Olímpica Stéreo", "Caracol Radio", "Tropicana", "La Mega", "Radio Uno"])
        // Nombre incompleto: «olímpica» encuentra «Olímpica Stéreo» con confianza.
        let olimpica = RadioAssistant.ranked("olímpica", in: list)
        XCTAssertEqual(olimpica.first?.station.name, "Olímpica Stéreo")
        XCTAssertGreaterThanOrEqual(olimpica.first?.score ?? 0, 0.85)
        // Mal transcrito: «karakol» sugiere «Caracol Radio» (sin ponerla sola).
        let caracol = RadioAssistant.ranked("karakol", in: list)
        XCTAssertEqual(caracol.first?.station.name, "Caracol Radio")
        XCTAssertGreaterThan(caracol.first?.score ?? 0, 0.45)
        XCTAssertLessThan(caracol.first?.score ?? 1, 0.85)
        XCTAssertEqual(RadioAssistant.ranked("mega", in: list).first?.station.name, "La Mega")
        XCTAssertEqual(RadioAssistant.levenshtein("caracol", "karakol"), 2)
    }

    @MainActor
    func testSOSByVoice() {
        XCTAssertTrue(MapAssistant.isSOSRequest(GameText.normalize("SOS")))
        XCTAssertTrue(MapAssistant.isSOSRequest(GameText.normalize("activa el SOS")))
        XCTAssertTrue(MapAssistant.isSOSRequest(GameText.normalize("¡auxilio!")))
        XCTAssertFalse(MapAssistant.isSOSRequest(GameText.normalize("llama a emergencias")))
        XCTAssertEqual(LaunchCommand.parse("SOS", apps: []), .sos)
        XCTAssertEqual(LaunchCommand.parse("ayuda SOS", apps: []), .sos)
    }

    @MainActor
    func testUtilityVoiceParsing() {
        XCTAssertEqual(UtilityVoice.worldTimePlace(GameText.normalize("¿Qué hora es en Tokio?")), "tokio")
        XCTAssertNil(UtilityVoice.worldTimePlace(GameText.normalize("¿qué hora es?")))
        XCTAssertEqual(UtilityVoice.reminderText("Recuérdame comprar leche en 20 minutos"), "comprar leche en 20 minutos")
        XCTAssertEqual(UtilityVoice.agendaDay(GameText.normalize("¿Qué tengo mañana?")), 1)
        XCTAssertEqual(UtilityVoice.agendaDay(GameText.normalize("qué tengo hoy en el calendario")), 0)
        XCTAssertNil(UtilityVoice.agendaDay(GameText.normalize("pon la radio")))
        XCTAssertTrue(UtilityVoice.isHeadingQuestion(GameText.normalize("¿Hacia dónde voy?")))
    }

    @MainActor
    func testUtilityOpeningCommand() {
        // «Inicia el cronómetro»: el cronómetro recibe la orden al abrirse.
        UtilityInbox.store("inicia el cronómetro", for: .stopwatch)
        XCTAssertEqual(UtilityInbox.take(.stopwatch), "inicia el cronómetro")
        XCTAssertNil(UtilityInbox.take(.stopwatch))
        // «Abre recordatorios» solo abre: no se guarda como recordatorio.
        UtilityInbox.store("abre recordatorios", for: .reminders)
        XCTAssertNil(UtilityInbox.take(.reminders))
        // La orden es solo para la utilidad que se abrió.
        UtilityInbox.store("calcula 25 por 4", for: .calculator)
        XCTAssertNil(UtilityInbox.take(.reminders))
        XCTAssertEqual(UtilityInbox.take(.calculator), "calcula 25 por 4")
    }

    func testSOSVoiceUnderstanding() {
        let police = GameText.normalize("Solicita ayuda y asistencia de policía")
        XCTAssertEqual(HelpService.requested(in: police), .police)
        let crash = GameText.normalize("Tuve un accidente, necesito una ambulancia")
        XCTAssertEqual(HelpService.situation(in: crash), "accident")
        XCTAssertEqual(HelpService.requested(in: crash), .ambulance)
        XCTAssertEqual(HelpService.situation(in: GameText.normalize("me quedé varado, mándame una grúa")), "stranded")
        XCTAssertEqual(HelpService.situation(in: GameText.normalize("se pinchó la llanta")), "flatTire")
        XCTAssertEqual(HelpService.situation(in: GameText.normalize("hay un herido")), "medical")
        // Actividad sospechosa: la policía es el servicio sugerido.
        XCTAssertEqual(HelpService.situation(in: GameText.normalize("hay alguien sospechoso, me están siguiendo")), "suspicious")
        XCTAssertEqual(HelpService.suggested(for: "suspicious", vehicle: .car), .police)
    }

    @MainActor
    func testWeatherCityCommands() {
        XCTAssertEqual(WeatherVoice.command(in: GameText.normalize("Agrega Medellín al clima")), .add("medellin"))
        XCTAssertEqual(WeatherVoice.command(in: GameText.normalize("añade la ciudad de Cali a mis ciudades")), .add("cali"))
        XCTAssertEqual(WeatherVoice.command(in: GameText.normalize("quita Bogotá del tiempo")), .remove("bogota"))
        // Sin mencionar el clima no es de aquí (p. ej. un gasto).
        XCTAssertNil(WeatherVoice.command(in: GameText.normalize("agrega peaje por 16 mil")))
    }

    @MainActor
    func testRouteAndClockCommands() {
        XCTAssertEqual(UtilityVoice.routeCommand(GameText.normalize("graba mi recorrido")), .start)
        XCTAssertEqual(UtilityVoice.routeCommand(GameText.normalize("termina el recorrido")), .stop)
        XCTAssertEqual(UtilityVoice.routeCommand(GameText.normalize("¿cuánto llevo de recorrido?")), .status)
        // «Ruta» es de la navegación, no del recorrido de la brújula.
        XCTAssertNil(UtilityVoice.routeCommand(GameText.normalize("inicia la ruta a Medellín")))
        XCTAssertEqual(UtilityVoice.addClockPlace(GameText.normalize("Agrega el reloj de Tokio")), "tokio")
        XCTAssertNil(UtilityVoice.addClockPlace(GameText.normalize("qué hora es en Tokio")))
    }

    @MainActor
    func testWakeWordWithApostrophe() {
        // La app ahora se escribe «Let's Go»: el dictado puede traer el apóstrofo.
        XCTAssertEqual(MapAssistant.wakeCommand("Let's Go, llévame a casa"), "llévame a casa")
        XCTAssertEqual(LaunchCommand.parse("Let's Go, abre el mapa", apps: []), .map)
    }

    @MainActor
    func testGuideYesNo() {
        XCTAssertTrue(HomeAssistant.isYes("Sí, léelos"))
        XCTAssertTrue(HomeAssistant.isYes("dale"))
        XCTAssertFalse(HomeAssistant.isYes("no gracias"))
        XCTAssertTrue(HomeAssistant.isNo("no, gracias"))
    }

    @MainActor
    func testMirrorVoiceCommands() {
        XCTAssertEqual(MirrorView.command(in: GameText.normalize("luz cálida")), .tone(.warm))
        XCTAssertEqual(MirrorView.command(in: GameText.normalize("apaga la luz")), .tone(.off))
        XCTAssertEqual(MirrorView.command(in: GameText.normalize("luz fría")), .tone(.cool))
        XCTAssertEqual(MirrorView.command(in: GameText.normalize("más brillo")), .brighter)
        XCTAssertNil(MirrorView.command(in: GameText.normalize("hola")))
        XCTAssertEqual(MirrorView.command(in: GameText.normalize("acerca")), .zoomIn)
        XCTAssertEqual(MirrorView.command(in: GameText.normalize("aleja el zoom")), .zoomOut)
        XCTAssertEqual(MirrorView.command(in: GameText.normalize("toma una foto")), .photo)
        XCTAssertEqual(MirrorView.command(in: GameText.normalize("graba un video")), .startVideo)
        XCTAssertEqual(MirrorView.command(in: GameText.normalize("detén el video")), .stopVideo)
    }

    @MainActor
    func testHomeLayoutMergeAndDefaults() {
        // Fe y celebraciones al final, después de Carreras.
        let defaults = HomeLayout.defaultSections
        XCTAssertEqual(defaults.last, .faith)
        XCTAssertLessThan(defaults.firstIndex(of: .race) ?? 99, defaults.firstIndex(of: .faith) ?? 0)
        // Orden guardado viejo (sin secciones nuevas): se respeta y lo nuevo cae en su lugar.
        let merged = HomeLayout.merge([.apps, .navigation], defaults: defaults)
        XCTAssertEqual(merged.count, defaults.count)
        XCTAssertEqual(merged.first, .apps)
        XCTAssertEqual(Set(merged), Set(defaults))
    }

    /// Cerrar el asistente mientras habla: la conversación cancelada no debe volver a abrir el micrófono.
    @MainActor
    func testCancelledConversationDoesNotListen() async {
        let voice = VoiceEngine()
        let task = Task { @MainActor () -> String? in
            while !Task.isCancelled { await Task.yield() }
            await voice.speak("hola")
            return await voice.listen(timeout: 5)
        }
        task.cancel()
        let heard = await task.value
        XCTAssertNil(heard)
        XCTAssertEqual(voice.activity, .idle)
    }

    @MainActor
    func testPulseIsBoundedAndRestarts() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        XCTAssertEqual(PulseHalo.progress(at: start, period: 2), 0, accuracy: 0.001)
        XCTAssertEqual(PulseHalo.progress(at: start.addingTimeInterval(1), period: 2), 0.75, accuracy: 0.001)
        XCTAssertEqual(PulseHalo.progress(at: start.addingTimeInterval(2), period: 2), 0, accuracy: 0.001)
    }
}
