import AVFoundation
import SwiftUI

/// Lee en voz alta el resumen del día.
@MainActor
final class DaySpeaker: ObservableObject {
    @Published private(set) var speaking = false
    private let synth = AVSpeechSynthesizer()

    func toggle(_ text: String) {
        if speaking {
            synth.stopSpeaking(at: .immediate)
            speaking = false
            return
        }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        let u = AVSpeechUtterance(string: text)
        u.voice = VoiceCatalog.voice(for: GameLanguage.current)
        u.rate = AVSpeechUtteranceDefaultSpeechRate
        speaking = true
        synth.speak(u)
        // Se marca como terminado tras un tiempo prudente (no bloquea la UI).
        Task { @MainActor in
            while synth.isSpeaking { try? await Task.sleep(for: .milliseconds(400)) }
            speaking = false
        }
    }

    func stop() { synth.stopSpeaking(at: .immediate); speaking = false }
}

struct OnThisDayView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var remote = RemoteConfigStore.shared
    @ObservedObject private var feed = OnThisDayFeed.shared
    @StateObject private var speaker = DaySpeaker()
    @State private var loading = true

    private var items: [Ephemeris] { EphemeridesLibrary.items(config: remote.config) }
    private var dateText: String {
        Date().formatted(.dateTime.weekday(.wide).day().month(.wide).locale(GameLanguage.current.locale)).capitalized
    }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            ScrollView {
                VStack(spacing: 18) {
                    header
                    if items.isEmpty && loading {
                        ProgressView("Buscando qué pasó un día como hoy…").padding(.top, 40)
                    } else if items.isEmpty {
                        ContentUnavailableView("Sin efemérides para hoy",
                                               systemImage: "calendar.badge.exclamationmark",
                                               description: Text("Revisa tu conexión a internet e inténtalo otra vez."))
                            .padding(.top, 40)
                    } else {
                        LazyVStack(spacing: 12) {
                            ForEach(items) { item in EphemerisRow(item: item) }
                        }
                        .padding(.horizontal, 18)
                    }
                    if items.contains(where: { $0.kind == .evento }) {
                        Text("Hechos históricos: Wikipedia (CC BY-SA).").font(.caption2).foregroundStyle(.secondary)
                    }
                    Text("También por voz: «Let's Go, ¿qué pasó un día como hoy?».")
                        .font(.footnote).foregroundStyle(.secondary).padding(.bottom, 28)
                }
            }
        }
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.headline.weight(.bold)).foregroundStyle(.white)
                    .padding(12).background(.ultraThinMaterial, in: Circle())
            }
            .padding(.trailing, 18).padding(.top, 8)
            .accessibilityLabel(Text("Cerrar"))
        }
        .onAppear { HomeAssistant.shared.suspend() }
        .task {
            await feed.load()
            loading = false
        }
        .onDisappear { speaker.stop(); HomeAssistant.shared.resume() }
    }

    private var header: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: [Color(hex: "#1D3B6E"), Color(hex: "#2E8B9E")], startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(alignment: .leading, spacing: 6) {
                Text("Un día como hoy").font(.title.weight(.bold)).foregroundStyle(.white)
                Text(dateText).font(.subheadline).foregroundStyle(.white.opacity(0.85))
                if !items.isEmpty {
                    Button {
                        speaker.toggle(EphemeridesLibrary.spokenSummary(config: remote.config, lang: GameLanguage.current))
                    } label: {
                        Label(speaker.speaking ? "Detener" : "Escuchar",
                              systemImage: speaker.speaking ? "stop.fill" : "speaker.wave.2.fill")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(.white.opacity(0.2), in: Capsule())
                            .foregroundStyle(.white)
                    }
                    .padding(.top, 4)
                }
            }
            .padding(20)
        }
        .frame(height: 150)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }
}

struct EphemerisRow: View {
    let item: Ephemeris

    var body: some View {
        HStack(spacing: 14) {
            Text(item.emoji).font(.system(size: 30))
                .frame(width: 48, height: 48)
                .background(Color(hex: "#2E8B9E").opacity(0.15), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.headline).foregroundStyle(.primary)
                HStack(spacing: 8) {
                    if let year = item.year { Text(String(year)).font(.subheadline.weight(.semibold)).foregroundStyle(Color(hex: "#2E8B9E")) }
                    if let country = item.country { Text(country).font(.subheadline).foregroundStyle(.secondary) }
                }
            }
            Spacer()
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

struct OnThisDayCard: View {
    @ObservedObject private var remote = RemoteConfigStore.shared
    @ObservedObject private var feed = OnThisDayFeed.shared
    private var count: Int { EphemeridesLibrary.items(config: remote.config).count }

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: HomeIcon.size * 0.225, style: .continuous)
                    .fill(LinearGradient(colors: [Color(hex: "#1D3B6E"), Color(hex: "#2E8B9E")], startPoint: .top, endPoint: .bottom))
                Image(systemName: "calendar").font(.system(size: HomeIcon.size * 0.42, weight: .semibold)).foregroundStyle(.white)
            }
            .frame(width: HomeIcon.size, height: HomeIcon.size)
            .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
            VStack(alignment: .leading, spacing: 3) {
                Text("Un día como hoy").font(.headline).foregroundStyle(.primary)
                Text(count > 0 ? "\(count) efeméride(s) hoy" : "Eventos y celebraciones del día")
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(14)
        .background(.background, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}
