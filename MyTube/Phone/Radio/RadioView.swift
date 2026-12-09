import SwiftUI

struct RadioView: View {
    @EnvironmentObject private var directory: RadioDirectory
    @EnvironmentObject private var radio: RadioPlayer
    @State private var query = ""
    @State private var showLocation = false
    @ObservedObject private var assistant = RadioAssistant.shared

    private var filtered: [RadioRanking.Ranked] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return directory.stations }
        return directory.stations.filter {
            $0.station.name.localizedCaseInsensitiveContains(q) || ($0.station.tags ?? "").localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        List {
            Section {
                Button { showLocation = true } label: {
                    HStack(spacing: 12) {
                        Image(systemName: directory.isUsingCurrentLocation ? "location.fill" : "mappin.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.tint)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(directory.place?.title ?? String(localized: "Buscando tu ubicación…"))
                                .font(.headline)
                                .foregroundStyle(Color.primary)
                            if let detail = directory.place?.detail, !detail.isEmpty {
                                Text(detail).font(.subheadline).foregroundStyle(Color.primary)
                            }
                        }
                        Spacer()
                        Text("Cambiar").font(.subheadline.weight(.medium)).foregroundStyle(Color.primary)
                    }
                }
            }

            switch directory.phase {
            case .idle, .locating, .loading:
                if directory.stations.isEmpty {
                    HStack {
                        Spacer()
                        ProgressView(directory.phase == .locating
                                     ? String(localized: "Buscando tu ubicación…")
                                     : String(localized: "Cargando estaciones…"))
                        Spacer()
                    }
                    .listRowBackground(Color.clear)
                    .padding(.vertical, 40)
                } else {
                    stationsSection
                }
            case .loaded:
                stationsSection
            case .failed(let message):
                ContentUnavailableView {
                    Label("Sin estaciones", systemImage: "antenna.radiowaves.left.and.right.slash")
                } description: {
                    Text(message)
                } actions: {
                    Button("Reintentar") { Task { await directory.reload() } }
                }
                .listRowBackground(Color.clear)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Emisoras")
        .searchable(text: $query, prompt: Text("Buscar estación o género"))
        .refreshable { await directory.reload() }
        .task { await directory.loadIfNeeded() }
        .sheet(isPresented: $showLocation) { RadioLocationView(asSheet: true) }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                if assistant.isActive {
                    RadioAssistantBar(assistant: assistant)
                } else {
                    SiriWakePill(title: radio.isPlaying ? "Toca y habla" : "Di «Go» o toca") { assistant.toggle() }
                }
                if radio.current != nil { MiniPlayerBar() }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 4)
        }
        .overlay { SiriEdgeGlow(voice: assistant.voice) }
        .onAppear { assistant.appear() }
        .onDisappear { assistant.disappear() }
    }

    private var stationsSection: some View {
        Section {
            ForEach(filtered, id: \.station.id) { ranked in
                Button {
                    assistant.releaseMicrophone()
                    radio.play(ranked.station)
                } label: {
                    StationRow(station: ranked.station, distance: ranked.distance,
                               isCurrent: radio.current?.id == ranked.station.id,
                               isPlaying: radio.isPlaying)
                }
            }
        } header: {
            Text(directory.isUsingCurrentLocation ? String(localized: "Cerca de ti") : String(localized: "Estaciones"))
        } footer: {
            Text("Directorio: radio-browser.info")
        }
    }
}

/// Lo que el asistente de la radio dice o entiende.
private struct RadioAssistantBar: View {
    @ObservedObject var assistant: RadioAssistant

    var body: some View {
        HStack(spacing: 12) {
            SiriOrb(voice: assistant.voice, isFinished: false, size: 28).frame(width: 46, height: 46)
            RadioTranscript(voice: assistant.voice, message: assistant.message)
            Spacer(minLength: 0)
            Button { assistant.cancel() } label: {
                Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(Color.secondary)
            }
            .accessibilityLabel(Text("Cancelar"))
        }
        .padding(12)
        .liquidGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

private struct RadioTranscript: View {
    @ObservedObject var voice: VoiceEngine
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(voice.activity == .listening && !voice.partialTranscript.isEmpty ? "“\(voice.partialTranscript)”" : message)
                .font(.headline)
                .foregroundStyle(Color.primary)
                .lineLimit(3)
            Text("«Pon Blue Radio», «emisoras de México», «cambia a Medellín», «siguiente»")
                .font(.caption)
                .foregroundStyle(Color.secondary)
                .lineLimit(2)
        }
    }
}

struct StationRow: View {
    let station: RadioStation
    var distance: Double?
    var isCurrent = false
    var isPlaying = false

    var body: some View {
        HStack(spacing: 12) {
            StationArtwork(url: station.faviconURL, size: 48)
            VStack(alignment: .leading, spacing: 3) {
                Text(station.name)
                    .font(.body.weight(.medium))
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    if let distance {
                        Text(Measurement(value: distance / 1000, unit: UnitLength.kilometers),
                             format: .measurement(width: .abbreviated, usage: .road, numberFormatStyle: .number.precision(.fractionLength(0))))
                    }
                    if !station.subtitle.isEmpty {
                        Text(station.subtitle).lineLimit(1)
                    }
                }
                .font(.footnote)
                .foregroundStyle(Color.primary)
            }
            Spacer(minLength: 0)
            if isCurrent {
                Image(systemName: "waveform")
                    .foregroundStyle(Color.accentColor)
                    .symbolEffect(.variableColor.iterative, isActive: isPlaying)
            }
        }
        .contentShape(Rectangle())
    }
}

struct StationArtwork: View {
    let url: URL?
    var size: CGFloat = 48
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Color.white
                Image(uiImage: image).resizable().scaledToFit().padding(size * 0.08)
            } else {
                LinearGradient(colors: [Color(hex: "#FF7A45"), Color(hex: "#C2187A")],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: "radio.fill")
                    .font(.system(size: size * 0.4, weight: .semibold))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
        .task(id: url) { image = await IconProvider.shared.image(from: url) }
    }
}

struct MiniPlayerBar: View {
    @EnvironmentObject private var radio: RadioPlayer

    var body: some View {
        if let station = radio.current {
            HStack(spacing: 12) {
                StationArtwork(url: station.faviconURL, size: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text(station.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(radio.isBuffering ? String(localized: "Conectando…") : String(localized: "En vivo"))
                        .font(.caption).foregroundStyle(Color.secondary)
                }
                Spacer()
                Button { radio.togglePlayPause() } label: {
                    Image(systemName: radio.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title3)
                        .frame(width: 44, height: 44)
                        .contentTransition(.symbolEffect(.replace))
                }
                .accessibilityLabel(Text(radio.isPlaying ? "Pausar" : "Reproducir"))
                Button { radio.stop() } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                        .frame(width: 36, height: 44)
                }
                .accessibilityLabel(Text("Detener"))
            }
            .foregroundStyle(Color.primary)
            .padding(.leading, 10)
            .padding(.trailing, 6)
            .padding(.vertical, 8)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        }
    }
}
