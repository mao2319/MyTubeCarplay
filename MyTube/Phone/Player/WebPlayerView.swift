import SwiftUI
import WebKit

/// Reproductor a pantalla completa en horizontal, con borde tornasol y botón para volver al Home.
struct WebPlayerView: View {
    let app: LinkedApp
    /// Karaoke: enlace a la canción en Apple Music (allí se puede activar Apple Music Sing).
    var appleMusicURL: URL?

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var carPlay: CarPlayCoordinator
    @Environment(\.dismiss) private var dismiss
    @StateObject private var session: WebSession
    @State private var controlsVisible = true
    @State private var hideTask: Task<Void, Never>?

    init(app: LinkedApp, startURL: URL? = nil, appleMusicURL: URL? = nil) {
        self.app = app
        self.appleMusicURL = appleMusicURL
        _session = StateObject(wrappedValue: WebSession(app: app, startURL: startURL))
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()

            IridescentFrame(enabled: settings.iridescentBorder) {
                WebViewContainer(webView: session.webView)
            }
            .ignoresSafeArea()

            if session.isLoading {
                ProgressView()
                    .tint(.white)
                    .controlSize(.large)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)
            }

            controls
                .opacity(controlsVisible ? 1 : 0)
                .allowsHitTesting(controlsVisible)
                .accessibilityHidden(!controlsVisible)
                .animation(.easeInOut(duration: 0.25), value: controlsVisible)

            showControlsButton
                .opacity(controlsVisible ? 0 : 1)
                .allowsHitTesting(!controlsVisible)
                .accessibilityHidden(controlsVisible)
                .animation(.easeInOut(duration: 0.25), value: controlsVisible)
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onAppear {
            OrientationController.lock(.allButUpsideDown) // sigue la rotación del iPhone
            RadioPlayer.shared.pause()
            session.onUserInteraction = { showControls() }
            scheduleHide()
        }
        .onDisappear {
            session.tearDown()
            OrientationController.lock(.portrait)
        }
    }

    /// Todos los controles en una barra de vidrio líquido; si no caben (vertical), se desliza a los lados.
    private var controls: some View {
        HStack(spacing: 0) {
            GlassButton(systemImage: "xmark", label: "Salir de pantalla completa") { dismiss() }
            Divider().frame(height: 24).padding(.horizontal, 4)
            ViewThatFits(in: .horizontal) {
                actionButtons
                ScrollView(.horizontal, showsIndicators: false) { actionButtons }
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .environment(\.colorScheme, .dark)
        .background(Color.black.opacity(0.35), in: Capsule())
        .liquidGlass(in: Capsule())
        .clipShape(Capsule())
        .frame(maxWidth: 620)
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .simultaneousGesture(DragGesture(minimumDistance: 1).onChanged { _ in scheduleHide() })
    }

    private var actionButtons: some View {
        HStack(spacing: 2) {
            GlassButton(systemImage: "chevron.backward", label: "Atrás") { session.goBack() }
                .disabled(!session.canGoBack)
                .opacity(session.canGoBack ? 1 : 0.4)
            GlassButton(systemImage: "arrow.clockwise", label: "Recargar") { session.reload() }
            GlassButton(systemImage: "gobackward.10", label: "Retroceder 10 segundos") { session.seek(by: -10) }
            GlassButton(systemImage: "playpause.fill", label: "Reproducir o pausar") { session.togglePlayback() }
            GlassButton(systemImage: "goforward.10", label: "Adelantar 10 segundos") { session.seek(by: 10) }
            if let url = session.currentURL {
                ShareLink(item: url) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(Text("Compartir"))
            }
            if let appleMusicURL {
                GlassButton(systemImage: "music.note", label: "Abrir en Apple Music") {
                    session.pauseMedia()
                    UIApplication.shared.open(appleMusicURL)
                }
            }
            if carPlay.isConnected {
                GlassButton(systemImage: "car.fill", label: "Ver en CarPlay") {
                    carPlay.open(app, url: session.currentURL, karaoke: appleMusicURL != nil)
                    session.pauseMedia()
                    dismiss()
                }
            }
        }
    }

    /// Cuando la barra se oculta queda este botón para volver a mostrarla.
    private var showControlsButton: some View {
        Button { showControls() } label: {
            Image(systemName: "chevron.down")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 56, height: 30)
                .background(Color.black.opacity(0.35), in: Capsule())
                .liquidGlass(in: Capsule())
                .contentShape(Capsule())
        }
        .environment(\.colorScheme, .dark)
        .padding(.top, 6)
        .accessibilityLabel(Text("Mostrar controles"))
    }

    private func showControls() {
        controlsVisible = true
        scheduleHide()
    }

    private func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            controlsVisible = false
        }
    }
}

struct GlassButton: View {
    let systemImage: String
    let label: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(Text(label))
    }
}

struct WebViewContainer: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
