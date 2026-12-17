import AVFoundation
import SwiftUI
import UIKit

/// Tonos de luz del espejo de camerino.
enum MirrorLight: String, CaseIterable, Identifiable {
    case off, warm, neutral, cool, glam

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .off: "Apagada"
        case .warm: "Cálida"
        case .neutral: "Neutra"
        case .cool: "Fría"
        case .glam: "Glam"
        }
    }

    var icon: String {
        switch self {
        case .off: "lightbulb.slash.fill"
        default: "lightbulb.fill"
        }
    }

    /// Color del bombillo.
    var bulb: Color {
        switch self {
        case .off: Color(hex: "#5A5A66")
        case .warm: Color(hex: "#FFC98A")
        case .neutral: Color(hex: "#FFF3DF")
        case .cool: Color(hex: "#CFE6FF")
        case .glam: Color(hex: "#FFC2DE")
        }
    }

    /// Color del relleno de luz sobre el rostro.
    var glow: Color {
        switch self {
        case .off: .clear
        case .warm: Color(hex: "#FFB152")
        case .neutral: Color(hex: "#FFF6E6")
        case .cool: Color(hex: "#9CCBFF")
        case .glam: Color(hex: "#FF9FC6")
        }
    }

    var isOn: Bool { self != .off }
}

/// Cámara frontal para el espejo. La sesión corre en su propia cola.
@MainActor
final class MirrorCamera: ObservableObject {
    enum State { case idle, ready, denied, failed }
    @Published private(set) var state: State = .idle
    /// Zoom de la cámara frontal (1× … el máximo del iPhone, hasta 5×), como en la Cámara de Apple.
    @Published private(set) var zoom: CGFloat = 1
    @Published private(set) var maxZoom: CGFloat = 1
    private var device: AVCaptureDevice?

    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "mirror.session")
    private var configured = false

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureAndRun()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                Task { @MainActor in granted ? self.configureAndRun() : (self.state = .denied) }
            }
        default:
            state = .denied
        }
    }

    private func configureAndRun() {
        if !configured {
            session.beginConfiguration()
            session.sessionPreset = .high
            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front),
                  let input = try? AVCaptureDeviceInput(device: device),
                  session.canAddInput(input) else {
                session.commitConfiguration()
                state = .failed
                return
            }
            session.addInput(input)
            session.commitConfiguration()
            configured = true
            self.device = device
            maxZoom = min(5, device.maxAvailableVideoZoomFactor)
        }
        state = .ready
        queue.async { [session] in if !session.isRunning { session.startRunning() } }
    }

    func stop() {
        queue.async { [session] in if session.isRunning { session.stopRunning() } }
    }

    /// `animated`: transición suave (botones 1×/2×); sin animar: sigue el pellizco al instante.
    func setZoom(_ value: CGFloat, animated: Bool = false) {
        guard let device else { return }
        let target = min(max(1, value), maxZoom)
        zoom = target
        queue.async {
            guard (try? device.lockForConfiguration()) != nil else { return }
            if animated {
                device.ramp(toVideoZoomFactor: target, withRate: 8)
            } else {
                device.cancelVideoZoomRamp()
                device.videoZoomFactor = target
            }
            device.unlockForConfiguration()
        }
    }
}

/// Espejo de camerino: cámara frontal con marco de bombillos y luz de maquillaje regulable.
struct MirrorView: View {
    @StateObject private var camera = MirrorCamera()
    @State private var light: MirrorLight = .neutral
    @State private var intensity: Double = 0.6
    @State private var previousBrightness: CGFloat = UIScreen.main.brightness
    /// Zoom al empezar el pellizco, y si se está pellizcando (muestra «1.6×» grande).
    @State private var pinchStart: CGFloat?
    /// Escucha mientras el espejo está abierto: «luz cálida», «luz fría», «apaga la luz», «más brillo»…
    @StateObject private var voice = VoiceEngine()

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            switch camera.state {
            case .ready:
                mirror
            case .denied:
                permissionMessage(
                    title: "Activa la cámara",
                    message: "El espejo necesita la cámara frontal. Puedes activarla en Ajustes.",
                    showsSettings: true)
            case .failed:
                permissionMessage(title: "Cámara no disponible",
                                  message: "No se pudo abrir la cámara frontal en este dispositivo.",
                                  showsSettings: false)
            case .idle:
                ProgressView().tint(.white)
            }
        }
        .onAppear { camera.start() }
        .task { await listenForCommands() }
        .onDisappear {
            camera.stop()
            voice.stop()
            UIScreen.main.brightness = previousBrightness
        }
        .onChange(of: light) { _, _ in applyBrightness() }
        .statusBarHidden(true)
    }

    private var mirror: some View {
        GeometryReader { geo in
            let minDim = min(geo.size.width, geo.size.height)
            ZStack {
                // Imagen de la cámara (ya viene reflejada como un espejo real).
                MirrorPreview(session: camera.session)
                    .ignoresSafeArea()

                // Relleno de luz sobre el rostro (simula la luz del camerino).
                if light.isOn {
                    RadialGradient(colors: [.clear, light.glow.opacity(intensity)],
                                   center: .center, startRadius: minDim * 0.28, endRadius: minDim * 0.78)
                        .blendMode(.screen)
                        .allowsHitTesting(false)
                        .ignoresSafeArea()
                }

                // Marco de bombillos de camerino: con la luz apagada desaparece.
                if light.isOn {
                    BulbFrame(color: light.bulb, on: true)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }

                // Zoom grande mientras se pellizca (como la Cámara).
                if pinchStart != nil {
                    Text(zoomText(camera.zoom))
                        .font(.system(size: 34, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18).padding(.vertical, 8)
                        .background(.black.opacity(0.45), in: Capsule())
                        .transition(.opacity)
                        .allowsHitTesting(false)
                }

                VStack {
                    Spacer()
                    if camera.maxZoom > 1 { zoomButtons }
                    controls
                }
                .padding(.bottom, 24)
                .padding(.horizontal, 20)
            }
            .animation(.easeInOut(duration: 0.35), value: light.isOn)
            .animation(.easeInOut(duration: 0.2), value: pinchStart != nil)
            // Pellizcar para acercar o alejar; doble toque: 1× ↔ 2×.
            .gesture(
                MagnifyGesture()
                    .onChanged { value in
                        let start = pinchStart ?? camera.zoom
                        if pinchStart == nil { pinchStart = start }
                        camera.setZoom(start * value.magnification)
                    }
                    .onEnded { _ in pinchStart = nil }
            )
            .onTapGesture(count: 2) {
                camera.setZoom(camera.zoom < 1.5 ? min(2, camera.maxZoom) : 1, animated: true)
                UISelectionFeedbackGenerator().selectionChanged()
            }
        }
    }

    /// Botones de zoom como en la Cámara: 1× y 2× (el activo muestra el valor exacto).
    private var zoomButtons: some View {
        HStack(spacing: 8) {
            ForEach([CGFloat(1), 2].filter { $0 <= camera.maxZoom }, id: \.self) { preset in
                let active = preset == 1 ? camera.zoom < 1.5 : camera.zoom >= 1.5
                Button {
                    camera.setZoom(preset, animated: true)
                    UISelectionFeedbackGenerator().selectionChanged()
                } label: {
                    Text(active ? zoomText(camera.zoom) : (preset == 1 ? "1×" : "2×"))
                        .font(.system(size: active ? 13 : 12, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(active ? Color(hex: "#FFD60A") : .white)
                        .frame(width: active ? 40 : 32, height: active ? 40 : 32)
                        .background(.black.opacity(0.45), in: Circle())
                }
                .accessibilityLabel(Text("Zoom \(Int(preset))×"))
            }
        }
        .padding(6)
        .background(.black.opacity(0.25), in: Capsule())
        .padding(.bottom, 12)
        .animation(.spring(duration: 0.25), value: camera.zoom >= 1.5)
    }

    private func zoomText(_ zoom: CGFloat) -> String {
        zoom < 1.05 ? "1×" : String(format: "%.1f×", zoom)
    }

    private var controls: some View {
        VStack(spacing: 16) {
            // Intensidad (solo con la luz encendida).
            if light.isOn {
                HStack(spacing: 12) {
                    Image(systemName: "sun.min.fill").foregroundStyle(.white.opacity(0.7))
                    Slider(value: $intensity, in: 0.2...1).tint(light.glow)
                        .onChange(of: intensity) { _, _ in applyBrightness() }
                    Image(systemName: "sun.max.fill").foregroundStyle(.white)
                }
                .padding(.horizontal, 18).padding(.vertical, 10)
                .background(.ultraThinMaterial, in: Capsule())
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            // Selector de tono de luz.
            HStack(spacing: 10) {
                ForEach(MirrorLight.allCases) { tone in
                    Button {
                        withAnimation(.spring(duration: 0.3)) { light = tone }
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: tone.icon)
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(tone == .off ? .white : tone.bulb)
                            Text(tone.title).font(.caption2.weight(.semibold)).foregroundStyle(.white)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(light == tone ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(Color.white.opacity(0.08)),
                                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(light == tone ? Color.white.opacity(0.8) : .clear, lineWidth: 1.5))
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel(Text(tone.title))
                }
            }
        }
        .animation(.spring(duration: 0.3), value: light)
    }

    private func permissionMessage(title: LocalizedStringKey, message: LocalizedStringKey, showsSettings: Bool) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "camera.fill").font(.system(size: 44)).foregroundStyle(.white.opacity(0.8))
            Text(title).font(.title3.weight(.bold)).foregroundStyle(.white)
            Text(message).font(.subheadline).foregroundStyle(.white.opacity(0.7))
                .multilineTextAlignment(.center)
            if showsSettings {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                } label: {
                    Text("Abrir ajustes").font(.headline).foregroundStyle(.black)
                        .padding(.horizontal, 22).padding(.vertical, 12)
                        .background(.white, in: Capsule())
                }
            }
        }
        .padding(40)
    }

    private func listenForCommands() async {
        let lang = GameLanguage.current
        await voice.prepare(language: lang)
        guard voice.speechAvailable else { return }
        while !Task.isCancelled {
            guard let heard = await voice.listen(timeout: 30), !Task.isCancelled else { continue }
            if let reply = apply(MirrorView.command(in: GameText.normalize(heard)), lang) {
                await voice.speak(reply)
            }
        }
    }

    enum Command: Equatable { case tone(MirrorLight), brighter, dimmer, zoomIn, zoomOut }

    /// «Luz cálida», «luz fría», «luz neutra», «glam», «apaga la luz», «enciende la luz», «más/menos brillo».
    static func command(in text: String) -> Command? {
        let padded = " \(text) "
        func has(_ words: [String]) -> Bool { words.contains { padded.contains(" \($0) ") } }
        if has(["apaga", "apagar", "sin luz", "turn off", "lights off"]) { return .tone(.off) }
        if has(["calida", "calido", "amarilla", "warm"]) { return .tone(.warm) }
        if has(["fria", "frio", "azul", "cool", "cold"]) { return .tone(.cool) }
        if has(["neutra", "neutral", "natural", "blanca"]) { return .tone(.neutral) }
        if has(["glam", "rosa", "pink"]) { return .tone(.glam) }
        if has(["enciende", "prende", "encender", "turn on", "lights on"]) { return .tone(.neutral) }
        if has(["acerca", "acercar", "zoom", "mas cerca", "agranda", "zoom in", "closer"]) && !has(["aleja", "zoom out"]) { return .zoomIn }
        if has(["aleja", "alejar", "mas lejos", "zoom out", "farther"]) { return .zoomOut }
        if has(["mas brillo", "mas luz", "sube", "brighter", "more light"]) { return .brighter }
        if has(["menos brillo", "menos luz", "baja", "dimmer", "less light"]) { return .dimmer }
        return nil
    }

    private func apply(_ command: Command?, _ lang: GameLanguage) -> String? {
        switch command {
        case .tone(let tone):
            withAnimation(.spring(duration: 0.3)) { light = tone }
            switch tone {
            case .off: return lang.t("Luz apagada.", "Light off.")
            case .warm: return lang.t("Luz cálida.", "Warm light.")
            case .neutral: return lang.t("Luz neutra.", "Neutral light.")
            case .cool: return lang.t("Luz fría.", "Cool light.")
            case .glam: return lang.t("Luz glam.", "Glam light.")
            }
        case .brighter:
            if !light.isOn { withAnimation { light = .neutral } }
            intensity = min(1, intensity + 0.2)
            applyBrightness()
            return lang.t("Más brillo.", "Brighter.")
        case .dimmer:
            intensity = max(0.2, intensity - 0.2)
            applyBrightness()
            return lang.t("Menos brillo.", "Dimmer.")
        case .zoomIn:
            camera.setZoom(min(camera.maxZoom, camera.zoom + 1), animated: true)
            return lang.t("Acerqué.", "Zoomed in.")
        case .zoomOut:
            camera.setZoom(1, animated: true)
            return lang.t("Alejé.", "Zoomed out.")
        case nil:
            return nil
        }
    }

    /// Con la luz encendida, sube el brillo de la pantalla para iluminar mejor el rostro.
    private func applyBrightness() {
        UIScreen.main.brightness = light.isOn ? min(1, 0.6 + intensity * 0.4) : previousBrightness
    }
}

/// Bombillos alrededor del marco, como un espejo de camerino.
private struct BulbFrame: View {
    let color: Color
    let on: Bool

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let countX = max(5, Int(w / 46))
            let countY = max(6, Int(h / 56))
            ZStack {
                // Arriba y abajo.
                ForEach(0..<countX, id: \.self) { i in
                    let x = w * (Double(i) + 0.5) / Double(countX)
                    bulb.position(x: x, y: 16)
                    bulb.position(x: x, y: h - 16)
                }
                // Lados.
                ForEach(0..<countY, id: \.self) { i in
                    let y = h * (Double(i) + 0.5) / Double(countY)
                    bulb.position(x: 16, y: y)
                    bulb.position(x: w - 16, y: y)
                }
            }
        }
    }

    private var bulb: some View {
        Circle()
            .fill(color)
            .frame(width: 14, height: 14)
            .overlay(Circle().strokeBorder(.white.opacity(0.25), lineWidth: 0.5))
            .shadow(color: on ? color.opacity(0.9) : .clear, radius: on ? 7 : 0)
    }
}

/// Vista de la cámara con capa de previsualización.
private struct MirrorPreview: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.videoPreviewLayer.session = session
        view.videoPreviewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var videoPreviewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}
