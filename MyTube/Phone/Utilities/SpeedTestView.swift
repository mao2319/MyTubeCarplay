import SwiftUI

/// Mide la calidad de la conexión: latencia, bajada y subida (usando el servicio
/// público de medición de Cloudflare). No envía ningún dato personal, solo bytes de prueba.
@MainActor
final class SpeedTestModel: ObservableObject {
    enum Phase: Equatable { case idle, ping, download, upload, done, failed }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var latencyMs: Double?
    @Published private(set) var downloadMbps: Double?
    @Published private(set) var uploadMbps: Double?

    private var lang: GameLanguage { .current }

    var running: Bool { phase == .ping || phase == .download || phase == .upload }

    var statusText: String {
        switch phase {
        case .idle: return lang.t("Toca para medir tu conexión", "Tap to test your connection")
        case .ping: return lang.t("Midiendo latencia…", "Measuring latency…")
        case .download: return lang.t("Midiendo bajada…", "Measuring download…")
        case .upload: return lang.t("Midiendo subida…", "Measuring upload…")
        case .done: return lang.t("Listo", "Done")
        case .failed: return lang.t("No se pudo medir. Revisa tu conexión.", "Couldn't measure. Check your connection.")
        }
    }

    func start() {
        guard !running else { return }
        latencyMs = nil; downloadMbps = nil; uploadMbps = nil
        Task { await run() }
    }

    private func run() async {
        phase = .ping
        latencyMs = await measureLatency()
        phase = .download
        downloadMbps = await measureDownload(bytes: 20_000_000)
        phase = .upload
        uploadMbps = await measureUpload(bytes: 8_000_000)
        phase = (downloadMbps == nil && uploadMbps == nil) ? .failed : .done
    }

    private func measureLatency() async -> Double? {
        guard let url = URL(string: "https://speed.cloudflare.com/__down?bytes=0") else { return nil }
        var best: Double?
        for _ in 0..<3 {
            let start = Date()
            guard (try? await URLSession.shared.data(from: url)) != nil else { continue }
            let ms = Date().timeIntervalSince(start) * 1000
            best = min(best ?? ms, ms)
        }
        return best
    }

    private func measureDownload(bytes: Int) async -> Double? {
        guard let url = URL(string: "https://speed.cloudflare.com/__down?bytes=\(bytes)") else { return nil }
        let start = Date()
        guard let (data, _) = try? await URLSession.shared.data(from: url), !data.isEmpty else { return nil }
        let seconds = Date().timeIntervalSince(start)
        guard seconds > 0 else { return nil }
        return Double(data.count) * 8 / seconds / 1_000_000
    }

    private func measureUpload(bytes: Int) async -> Double? {
        guard let url = URL(string: "https://speed.cloudflare.com/__up") else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        let payload = Data(count: bytes)
        let start = Date()
        guard (try? await URLSession.shared.upload(for: request, from: payload)) != nil else { return nil }
        let seconds = Date().timeIntervalSince(start)
        guard seconds > 0 else { return nil }
        return Double(bytes) * 8 / seconds / 1_000_000
    }
}

struct SpeedTestView: View {
    @StateObject private var model = SpeedTestModel()

    var body: some View {
        VStack(spacing: 28) {
            ZStack {
                Circle().stroke(Color(.secondarySystemFill), lineWidth: 14).frame(width: 190, height: 190)
                VStack(spacing: 2) {
                    Text(model.downloadMbps.map { String(format: "%.1f", $0) } ?? "—")
                        .font(.system(size: 52, weight: .bold, design: .rounded)).monospacedDigit()
                    Text("Mbps bajada").font(.caption).foregroundStyle(.secondary)
                }
                if model.running { ProgressView().offset(y: 70) }
            }
            .padding(.top, 10)

            HStack(spacing: 14) {
                metric("Bajada", model.downloadMbps.map { String(format: "%.1f", $0) }, "Mbps", "arrow.down.circle.fill", Color(hex: "#0A84FF"))
                metric("Subida", model.uploadMbps.map { String(format: "%.1f", $0) }, "Mbps", "arrow.up.circle.fill", Color(hex: "#30D158"))
                metric("Latencia", model.latencyMs.map { String(format: "%.0f", $0) }, "ms", "bolt.fill", Color(hex: "#FF9F0A"))
            }

            Text(model.statusText).font(.subheadline).foregroundStyle(.secondary)

            Button { model.start() } label: {
                Text(model.running ? "Midiendo…" : "Medir velocidad")
                    .font(.headline)
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .foregroundStyle(Color(.systemBackground))
            }
            .disabled(model.running)
            .padding(.horizontal)

            Text("Mide bajada, subida y latencia con el servicio público de Cloudflare.")
                .font(.caption).foregroundStyle(.tertiary).multilineTextAlignment(.center).padding(.horizontal)
            Spacer()
        }
        .padding()
        // Abierta por voz o a mano: mide de una vez y dice el resultado (manejando no hay que mirar la pantalla).
        .onAppear { if model.phase == .idle { model.start() } }
        .onChange(of: model.phase) { _, phase in
            let lang = GameLanguage.current
            switch phase {
            case .done:
                let down = model.downloadMbps.map { String(format: "%.0f", $0) } ?? "—"
                let up = model.uploadMbps.map { String(format: "%.0f", $0) } ?? "—"
                NavigationEngine.shared.say(lang.t("Tu internet: \(down) megas de bajada y \(up) de subida.",
                                                   "Your internet: \(down) megabits down and \(up) up."))
            case .failed:
                NavigationEngine.shared.say(model.statusText)
            default: break
            }
        }
    }

    private func metric(_ title: LocalizedStringKey, _ value: String?, _ unit: String, _ symbol: String, _ color: Color) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).foregroundStyle(color).font(.title3)
            Text(value ?? "—").font(.headline).monospacedDigit()
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
