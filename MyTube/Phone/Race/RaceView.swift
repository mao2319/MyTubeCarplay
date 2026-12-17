import SwiftUI

enum RacePalette {
    static let top = Color(hex: "#0B0B0F")
    static let accent = Color(hex: "#FF3B30")
    static let green = Color(hex: "#34C759")
    static let amber = Color(hex: "#FF9F0A")
}

struct RaceView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var timer = RaceTimer()
    @ObservedObject private var cloud = LetsGoCloud.shared
    @ObservedObject private var store = MapStore.shared
    @State private var tab = 0
    @State private var challenge: NearbyDriver?

    var body: some View {
        ZStack {
            RacePalette.top.ignoresSafeArea()
            VStack(spacing: 14) {
                picker
                if tab == 0 { timerTab } else { challengeTab }
                Spacer(minLength: 0)
                disclaimer
            }
            .padding(.top, 54)
            .padding(.horizontal, 16)
        }
        .overlay(alignment: .topLeading) {
            HStack {
                Color.clear.frame(width: 44, height: 44)
                Spacer()
                Text("Carreras").font(.headline).foregroundStyle(.white)
                Spacer()
                // Cerrar siempre arriba a la derecha, como en el resto de la app.
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.headline.weight(.bold)).foregroundStyle(.white)
                        .padding(12).background(.white.opacity(0.12), in: Circle())
                }
                .accessibilityLabel(Text("Cerrar"))
            }
            .padding(.horizontal, 16).padding(.top, 6)
        }
        .sheet(item: $challenge) { driver in
            RaceLobbyView(opponent: driver) { tab = 0; timer.distance = $0; timer.arm() }
        }
        .onAppear { HomeAssistant.shared.suspend() }
        .onDisappear { timer.cancel(); HomeAssistant.shared.resume() }
    }

    private var picker: some View {
        Picker("", selection: $tab) {
            Text("Cronómetro").tag(0)
            Text("Reto").tag(1)
        }
        .pickerStyle(.segmented)
    }

    // MARK: - Cronómetro

    private var timerTab: some View {
        VStack(spacing: 18) {
            Picker("Distancia", selection: $timer.distance) {
                ForEach(RaceDistance.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .disabled(timer.phase == .running || timer.phase == .armed)

            ZStack {
                Circle().stroke(.white.opacity(0.12), lineWidth: 14)
                Circle().trim(from: 0, to: timer.progress)
                    .stroke(RacePalette.accent, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.1), value: timer.progress)
                VStack(spacing: 2) {
                    Text(RaceTimer.format(timer.elapsed))
                        .font(.system(size: 46, weight: .bold, design: .rounded)).monospacedDigit()
                        .foregroundStyle(.white)
                    Text("\(Int(timer.currentSpeedKmh)) km/h").font(.headline).foregroundStyle(.white.opacity(0.7))
                }
            }
            .frame(width: 230, height: 230)

            statusLine

            Button { armAction() } label: {
                Text(buttonTitle)
                    .font(.headline)
                    .frame(maxWidth: .infinity).padding(.vertical, 15)
                    .background(buttonColor, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .foregroundStyle(.white)
            }

            if !timer.results.isEmpty { historyList }
        }
        .foregroundStyle(.white)
    }

    private var statusLine: some View {
        Group {
            switch timer.phase {
            case .idle: Text("Elige distancia y arranca cuando estés en la línea.")
            case .armed: Text("Armado. Acelera para iniciar…").foregroundStyle(RacePalette.amber)
            case .running: Text("¡En carrera! \(Int(timer.coveredMeters)) m")
            case .finished:
                if let r = timer.lastResult {
                    Text("¡\(r.distance.title) en \(RaceTimer.format(r.time))! Punta \(Int(r.topSpeedKmh)) km/h")
                        .foregroundStyle(RacePalette.green)
                }
            }
        }
        .font(.subheadline).multilineTextAlignment(.center).foregroundStyle(.white.opacity(0.85))
    }

    private var buttonTitle: String {
        switch timer.phase {
        case .idle, .finished: String(localized: "Armar carrera")
        case .armed, .running: String(localized: "Cancelar")
        }
    }
    private var buttonColor: Color {
        switch timer.phase {
        case .idle, .finished: RacePalette.accent
        case .armed, .running: Color.white.opacity(0.18)
        }
    }
    private func armAction() {
        switch timer.phase {
        case .idle, .finished: timer.arm()
        case .armed, .running: timer.cancel()
        }
    }

    private var historyList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Historial").font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.7))
            ForEach(timer.results.prefix(5)) { r in
                HStack {
                    Text(r.distance.title).foregroundStyle(.white.opacity(0.8))
                    Spacer()
                    Text(RaceTimer.format(r.time)).monospacedDigit().foregroundStyle(.white)
                    Text("· \(Int(r.topSpeedKmh)) km/h").foregroundStyle(.white.opacity(0.6))
                }
                .font(.footnote)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - Reto

    private var challengeTab: some View {
        VStack(spacing: 12) {
            // Mostrarse a otros conductores desde aquí, sin ir al mapa.
            Toggle(isOn: $store.shareLocation) {
                Label("Mostrarme a otros conductores", systemImage: "dot.radiowaves.left.and.right")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
            }
            .tint(RacePalette.accent)
            .padding(12)
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
            .onChange(of: store.shareLocation) { _, on in
                if on { cloud.start(); NavigationEngine.shared.start() }
            }

            if !store.shareLocation {
                Text("Actívalo para ver y retar a los conductores cerca de ti.")
                    .font(.subheadline).foregroundStyle(.white.opacity(0.7))
                    .multilineTextAlignment(.center).padding(.top, 20)
            } else if cloud.nearbyDrivers.isEmpty {
                Text("Buscando conductores cerca…")
                    .font(.subheadline).foregroundStyle(.white.opacity(0.7))
                    .multilineTextAlignment(.center).padding(.top, 20)
            } else {
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(cloud.nearbyDrivers) { driver in
                            HStack(spacing: 12) {
                                Text(DriverAvatar.emoji(driver.avatar)).font(.system(size: 30))
                                Text(driver.nickname).font(.headline).foregroundStyle(.white)
                                Spacer()
                                Button("Retar") { challenge = driver }
                                    .font(.subheadline.weight(.bold))
                                    .padding(.horizontal, 16).padding(.vertical, 8)
                                    .background(RacePalette.accent, in: Capsule())
                                    .foregroundStyle(.white)
                            }
                            .padding(12)
                            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
                        }
                    }
                }
            }
        }
    }

    private var disclaimer: some View {
        Label("Solo para pista cerrada. No corras en vía pública.", systemImage: "exclamationmark.triangle.fill")
            .font(.caption).foregroundStyle(RacePalette.amber)
            .padding(.bottom, 10)
    }
}

struct RaceCard: View {
    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: HomeIcon.size * 0.225, style: .continuous)
                    .fill(LinearGradient(colors: [Color(hex: "#3A0B0B"), RacePalette.accent], startPoint: .top, endPoint: .bottom))
                Image(systemName: "flag.checkered").font(.system(size: HomeIcon.size * 0.42, weight: .bold)).foregroundStyle(.white)
            }
            .frame(width: HomeIcon.size, height: HomeIcon.size)
            .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
            VStack(alignment: .leading, spacing: 3) {
                Text("Carreras").font(.headline).foregroundStyle(.primary)
                Text("Cronómetro de ¼ de milla por GPS y retos").font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(14)
        .background(.background, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

/// Sala de reto: muestra a los dos jugadores y una largada sincronizada (3-2-1-¡Ya!).
struct RaceLobbyView: View {
    let opponent: NearbyDriver
    /// Al terminar la cuenta, arma el cronómetro con la distancia elegida.
    let onGo: (RaceDistance) -> Void

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = MapStore.shared
    @State private var distance: RaceDistance = .quarterMile
    @State private var countdown: Int?

    var body: some View {
        ZStack {
            RacePalette.top.ignoresSafeArea()
            VStack(spacing: 22) {
                Text("Sala de reto").font(.title2.weight(.bold)).foregroundStyle(.white).padding(.top, 20)

                HStack(spacing: 10) {
                    playerCard(emoji: DriverAvatar.emoji(store.profile.avatar), name: store.profile.nickname, me: true)
                    Text("VS").font(.title.weight(.black)).foregroundStyle(RacePalette.amber)
                    playerCard(emoji: DriverAvatar.emoji(opponent.avatar), name: opponent.nickname, me: false)
                }

                Picker("Distancia", selection: $distance) {
                    ForEach(RaceDistance.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .disabled(countdown != nil)
                .padding(.horizontal)

                if let countdown {
                    Text(countdown == 0 ? "¡YA!" : "\(countdown)")
                        .font(.system(size: 90, weight: .black, design: .rounded))
                        .foregroundStyle(countdown == 0 ? RacePalette.green : .white)
                        .contentTransition(.numericText())
                } else {
                    Button { start() } label: {
                        Text("¡Listos!").font(.headline)
                            .frame(maxWidth: .infinity).padding(.vertical, 15)
                            .background(RacePalette.accent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal)
                }
                Spacer()
                Text("La largada es sincronizada; cada carro mide su propio tiempo por GPS.")
                    .font(.caption).foregroundStyle(.white.opacity(0.6))
                    .multilineTextAlignment(.center).padding(.bottom, 16).padding(.horizontal)
            }
            .padding()
        }
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: { Image(systemName: "xmark").foregroundStyle(.white).padding(12) }
        }
    }

    private func playerCard(emoji: String, name: String, me: Bool) -> some View {
        VStack(spacing: 8) {
            Text(emoji).font(.system(size: 52))
            Text(name).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
            Text(me ? "Tú" : "Rival").font(.caption).foregroundStyle(.white.opacity(0.6))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .background((me ? RacePalette.green : RacePalette.accent).opacity(0.18), in: RoundedRectangle(cornerRadius: 18))
    }

    private func start() {
        countdown = 3
        Task { @MainActor in
            while let c = countdown, c > 0 {
                try? await Task.sleep(for: .seconds(1))
                countdown = c - 1
            }
            // ¡Ya!
            try? await Task.sleep(for: .milliseconds(600))
            onGo(distance)
            dismiss()
        }
    }
}
