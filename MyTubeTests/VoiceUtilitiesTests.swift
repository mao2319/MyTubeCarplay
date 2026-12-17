import XCTest
@testable import MyTube

final class VoiceUtilitiesTests: XCTestCase {
    private func stations(_ names: [String]) -> [RadioStation] {
        names.map { RadioStation(stationUUID: $0, name: $0, url: nil) }
    }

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
    func testMirrorVoiceCommands() {
        XCTAssertEqual(MirrorView.command(in: GameText.normalize("luz cálida")), .tone(.warm))
        XCTAssertEqual(MirrorView.command(in: GameText.normalize("apaga la luz")), .tone(.off))
        XCTAssertEqual(MirrorView.command(in: GameText.normalize("luz fría")), .tone(.cool))
        XCTAssertEqual(MirrorView.command(in: GameText.normalize("más brillo")), .brighter)
        XCTAssertNil(MirrorView.command(in: GameText.normalize("hola")))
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
}
