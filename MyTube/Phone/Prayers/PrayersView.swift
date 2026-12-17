import SwiftUI

// MARK: - Paleta de la sección (amanecer sereno: índigo de noche → ámbar de vela)

enum PrayerPalette {
    static let top = Color(hex: "#1B1538")      // índigo profundo
    static let mid = Color(hex: "#3A2A63")      // violeta
    static let bottom = Color(hex: "#C9772E")   // ámbar cálido
    static let glow = Color(hex: "#FFD98A")     // halo / vela
    static let ink = Color.white

    static var sky: LinearGradient {
        LinearGradient(colors: [top, mid, bottom], startPoint: .top, endPoint: .bottom)
    }
}

/// Una cruz dibujada a mano (SF Symbols no trae una), con esquinas suaves.
struct CrossGlyph: Shape {
    /// Grosor del brazo respecto al alto (0…1).
    var thickness: CGFloat = 0.26
    /// Altura de la barra horizontal desde arriba (0…1).
    var crossbar: CGFloat = 0.34

    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        let armW = w * thickness
        let armH = h * thickness
        let cx = rect.midX
        let barY = rect.minY + h * crossbar
        var p = Path()
        // Vertical.
        p.addRoundedRect(in: CGRect(x: cx - armW / 2, y: rect.minY, width: armW, height: h),
                         cornerSize: CGSize(width: armW / 2, height: armW / 2))
        // Horizontal.
        p.addRoundedRect(in: CGRect(x: rect.minX, y: barY - armH / 2, width: w, height: armH),
                         cornerSize: CGSize(width: armH / 2, height: armH / 2))
        return p
    }
}

/// Cruz con halo, el emblema de la sección.
struct PrayerHero: View {
    var size: CGFloat = 92

    var body: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [PrayerPalette.glow.opacity(0.55), .clear],
                                     center: .center, startRadius: 2, endRadius: size * 0.85))
                .frame(width: size * 1.9, height: size * 1.9)
            CrossGlyph()
                .fill(LinearGradient(colors: [.white, PrayerPalette.glow],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: size * 0.62, height: size)
                .shadow(color: PrayerPalette.glow.opacity(0.7), radius: 12)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Pantalla principal: lista de oraciones

struct PrayersView: View {
    /// Oración a abrir de una vez (pedida por voz: "reza el padre nuestro").
    var startKey: String?

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var speaker = PrayerSpeaker.shared
    @State private var reader: Prayer?

    var body: some View {
        ZStack {
            PrayerPalette.sky.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 22) {
                    PrayerHero(size: 78)
                        .padding(.top, 10)
                    VStack(spacing: 6) {
                        Text("Oraciones")
                            .font(.largeTitle.weight(.bold))
                            .foregroundStyle(PrayerPalette.ink)
                        Text("Reza mientras conduces. Toca una oración y escúchala en voz alta.")
                            .font(.subheadline)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(PrayerPalette.ink.opacity(0.75))
                            .padding(.horizontal, 32)
                    }

                    VStack(spacing: 12) {
                        ForEach(PrayerLibrary.all) { prayer in
                            Button {
                                open(prayer)
                            } label: {
                                PrayerRow(prayer: prayer, playing: speaker.isPlaying(prayer))
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }
                    .padding(.horizontal, 18)

                    Text("También por voz: «Let's Go, reza el Padre Nuestro».")
                        .font(.footnote)
                        .foregroundStyle(PrayerPalette.ink.opacity(0.6))
                        .padding(.top, 2)
                        .padding(.bottom, 28)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(PrayerPalette.ink)
                    .padding(12)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .padding(.trailing, 18)
            .padding(.top, 6)
            .accessibilityLabel(Text("Cerrar"))
        }
        .fullScreenCover(item: $reader) { prayer in
            PrayerReaderView(prayer: prayer)
        }
        .onAppear {
            HomeAssistant.shared.suspend()
            if let startKey, let prayer = PrayerLibrary.prayer(key: startKey) {
                open(prayer)
            }
        }
        .onDisappear {
            speaker.stop()
            HomeAssistant.shared.resume()
        }
    }

    private func open(_ prayer: Prayer) {
        speaker.play(prayer)
        reader = prayer
    }
}

// MARK: - Fila de una oración

struct PrayerRow: View {
    let prayer: Prayer
    let playing: Bool

    var body: some View {
        HStack(spacing: 14) {
            // Letra (A, B, C…).
            Text(prayer.letter)
                .font(.title3.weight(.heavy))
                .foregroundStyle(PrayerPalette.ink.opacity(0.9))
                .frame(width: 30)

            // Ícono religioso de la oración.
            ZStack {
                Circle().fill(Color(hex: prayer.tintHex).opacity(0.9))
                Image(systemName: prayer.symbol)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 50, height: 50)
            .shadow(color: .black.opacity(0.25), radius: 5, y: 2)

            VStack(alignment: .leading, spacing: 2) {
                Text(prayer.title)
                    .font(.headline)
                    .foregroundStyle(PrayerPalette.ink)
                    .lineLimit(1).minimumScaleFactor(0.85)
                Text(prayer.subtitle)
                    .font(.subheadline)
                    .foregroundStyle(PrayerPalette.ink.opacity(0.7))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)

            Image(systemName: playing ? "pause.circle.fill" : "play.circle.fill")
                .font(.system(size: 38))
                .foregroundStyle(PrayerPalette.glow, PrayerPalette.ink.opacity(0.18))
                .symbolRenderingMode(.palette)
        }
        .padding(14)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(PrayerPalette.glow.opacity(playing ? 0.8 : 0.0), lineWidth: 1.5)
        )
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("\(prayer.title). \(prayer.subtitle)"))
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Lector: texto grande, línea resaltada y auto-scroll

struct PrayerReaderView: View {
    let prayer: Prayer

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var speaker = PrayerSpeaker.shared

    private var lines: [String] { prayer.lines }
    private var isThis: Bool { speaker.current?.key == prayer.key }
    private var activeLine: Int { isThis ? min(speaker.lineIndex, lines.count - 1) : 0 }

    var body: some View {
        ZStack {
            PrayerPalette.sky.ignoresSafeArea()
            RadialGradient(colors: [PrayerPalette.glow.opacity(0.18), .clear],
                           center: .top, startRadius: 10, endRadius: 420)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                header
                Divider().overlay(PrayerPalette.ink.opacity(0.15))

                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                                Text(line)
                                    .font(.system(size: 27, weight: index == activeLine ? .bold : .regular, design: .serif))
                                    .foregroundStyle(index == activeLine
                                                     ? PrayerPalette.ink
                                                     : PrayerPalette.ink.opacity(0.42))
                                    .shadow(color: index == activeLine ? PrayerPalette.glow.opacity(0.4) : .clear, radius: 8)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .id(index)
                                    .animation(.easeInOut(duration: 0.3), value: activeLine)
                            }
                        }
                        .padding(.horizontal, 28)
                        .padding(.vertical, 28)
                    }
                    .onChange(of: speaker.lineIndex) { _, _ in
                        withAnimation(.easeInOut(duration: 0.4)) {
                            proxy.scrollTo(activeLine, anchor: .center)
                        }
                    }
                }

                controls
            }
        }
        .onDisappear {
            // Al salir del lector no se corta la oración: sigue sonando si estaba rezando.
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Button { dismiss() } label: {
                Label("Lista", systemImage: "chevron.left")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(PrayerPalette.ink)
            }
            Spacer()
            ZStack {
                Circle().fill(Color(hex: prayer.tintHex))
                Image(systemName: prayer.symbol).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
            }
            .frame(width: 34, height: 34)
            Text(prayer.title)
                .font(.headline)
                .foregroundStyle(PrayerPalette.ink)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    private var controls: some View {
        HStack(spacing: 28) {
            Button { speaker.stop(); dismiss() } label: {
                Image(systemName: "stop.fill")
                    .font(.title2)
                    .foregroundStyle(PrayerPalette.ink.opacity(0.85))
                    .frame(width: 60, height: 60)
                    .background(.white.opacity(0.1), in: Circle())
            }
            .accessibilityLabel(Text("Detener"))

            Button {
                speaker.toggle(prayer)
            } label: {
                Image(systemName: speaker.isPlaying(prayer) ? "pause.fill" : "play.fill")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(PrayerPalette.top)
                    .frame(width: 84, height: 84)
                    .background(
                        LinearGradient(colors: [.white, PrayerPalette.glow], startPoint: .top, endPoint: .bottom),
                        in: Circle())
                    .shadow(color: PrayerPalette.glow.opacity(0.6), radius: 14)
            }
            .accessibilityLabel(Text(speaker.isPlaying(prayer) ? "Pausar" : "Reproducir"))

            Button { speaker.play(prayer) } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.title2)
                    .foregroundStyle(PrayerPalette.ink.opacity(0.85))
                    .frame(width: 60, height: 60)
                    .background(.white.opacity(0.1), in: Circle())
            }
            .accessibilityLabel(Text("Desde el inicio"))
        }
        .padding(.vertical, 20)
        .padding(.bottom, 8)
    }
}

// MARK: - Tarjeta del inicio

struct PrayersCard: View {
    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: HomeIcon.size * 0.225, style: .continuous)
                    .fill(PrayerPalette.sky)
                PrayerHero(size: 30)
            }
            .frame(width: HomeIcon.size, height: HomeIcon.size)
            .clipShape(RoundedRectangle(cornerRadius: HomeIcon.size * 0.225, style: .continuous))
            .shadow(color: .black.opacity(0.12), radius: 6, y: 3)

            VStack(alignment: .leading, spacing: 3) {
                Text("Oraciones").font(.headline).foregroundStyle(.primary)
                Text("Reza en voz alta mientras conduces").font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(14)
        .background(.background, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}
