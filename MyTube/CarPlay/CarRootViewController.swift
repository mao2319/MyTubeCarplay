import Combine
import SwiftUI
import UIKit
import WebKit

/// Contenido de la CPWindow: pantalla de bienvenida o el WebView a pantalla completa con borde tornasol.
@MainActor
final class CarRootViewController: UIViewController {
    private(set) var session: WebSession?

    private let idleHost = UIHostingController(rootView: CarIdleView())
    private var borderHost: UIHostingController<IridescentBorder>?
    private let cursor = UIView()
    private let drivingOverlay = UIHostingController(rootView: CarDrivingLockView())
    private var drivingLocked = false
    /// Karaoke: en movimiento se oculta la imagen pero la música sigue.
    private var audioOnlyWhileDriving = false
    private var layoutObserver: AnyCancellable?
    private var gameHost: UIHostingController<CarGameView>?
    private var mapHost: UIHostingController<LetsGoMapView>?
    /// El mapa está en pantalla (la perilla lo mueve a él, no a la web).
    var isShowingMap: Bool { mapHost != nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        embed(idleHost.view)
        idleHost.view.backgroundColor = .clear

        cursor.bounds = CGRect(x: 0, y: 0, width: 22, height: 22)
        cursor.layer.cornerRadius = 11
        cursor.layer.borderWidth = 2.5
        cursor.layer.borderColor = UIColor.white.cgColor
        cursor.backgroundColor = UIColor.white.withAlphaComponent(0.2)
        cursor.layer.shadowColor = UIColor.black.cgColor
        cursor.layer.shadowOpacity = 0.5
        cursor.layer.shadowRadius = 4
        cursor.isUserInteractionEnabled = false
        cursor.isHidden = true

        layoutObserver = AppSettings.shared.$carLayout
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.view.setNeedsLayout()
                UIView.animate(withDuration: 0.3) { self.view.layoutIfNeeded() }
            }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        layoutWeb()
    }

    func showWeb(app: LinkedApp, url: URL?, audioOnlyWhileDriving: Bool = false) {
        stopWeb()
        self.audioOnlyWhileDriving = audioOnlyWhileDriving
        drivingOverlay.rootView = CarDrivingLockView(audioOnly: audioOnlyWhileDriving)
        WebPlayback.shared.pause()
        let session = WebSession(app: app, startURL: url)
        self.session = session
        idleHost.view.isHidden = true

        view.addSubview(session.webView)
        if AppSettings.shared.iridescentBorder {
            let host = UIHostingController(rootView: IridescentBorder(cornerRadius: 22, lineWidth: 3))
            host.view.backgroundColor = .clear
            host.view.isUserInteractionEnabled = false
            view.addSubview(host.view)
            borderHost = host
        }
        view.addSubview(cursor)
        cursor.isHidden = false
        layoutWeb()
        if drivingLocked { setDrivingLock(true) }
    }

    func stopWeb() {
        session?.tearDown()
        session?.webView.removeFromSuperview()
        session = nil
        borderHost?.view.removeFromSuperview()
        borderHost = nil
        cursor.isHidden = true
        drivingOverlay.view.removeFromSuperview()
        idleHost.view.isHidden = false
    }

    // MARK: - Juegos

    // MARK: - Let's Go Maps

    func showMap() {
        stopMap()
        let host = UIHostingController(rootView: LetsGoMapView(isCar: true))
        host.view.backgroundColor = .black
        embed(host.view)
        mapHost = host
        idleHost.view.isHidden = true
    }

    func stopMap() {
        guard let mapHost else { return }
        mapHost.view.removeFromSuperview()
        self.mapHost = nil
        idleHost.view.isHidden = session != nil
    }

    func showGame(_ session: GameSession) {
        stopGame()
        let host = UIHostingController(rootView: CarGameView(session: session))
        host.view.backgroundColor = .black
        embed(host.view)
        gameHost = host
        idleHost.view.isHidden = true
    }

    func stopGame() {
        guard let gameHost else { return }
        gameHost.view.removeFromSuperview()
        self.gameHost = nil
        idleHost.view.isHidden = session != nil
    }

    func clickCenter() {
        guard let session else { return }
        UIView.animate(withDuration: 0.12, animations: { self.cursor.transform = CGAffineTransform(scaleX: 0.7, y: 0.7) }) { _ in
            UIView.animate(withDuration: 0.12) { self.cursor.transform = .identity }
        }
        session.clickCenter()
    }

    /// Con el vehículo en movimiento: se pausa el video y se cubre la pantalla. El audio de la radio sigue.
    func setDrivingLock(_ locked: Bool) {
        drivingLocked = locked
        guard session != nil else { return }
        if locked {
            if !audioOnlyWhileDriving { session?.pauseMedia() }
            drivingOverlay.view.backgroundColor = .clear
            embed(drivingOverlay.view)
            view.bringSubviewToFront(drivingOverlay.view)
        } else {
            drivingOverlay.view.removeFromSuperview()
        }
    }

    private func layoutWeb() {
        let bounds = AppSettings.shared.carLayout.webFrame(in: view.bounds)
        let inset: CGFloat = borderHost == nil ? 0 : 7
        if let webView = session?.webView {
            webView.frame = bounds.insetBy(dx: inset, dy: inset)
            webView.layer.cornerRadius = borderHost == nil ? 0 : 20
            webView.layer.cornerCurve = .continuous
            webView.clipsToBounds = true
        }
        borderHost?.view.frame = bounds.insetBy(dx: 2, dy: 2)
        cursor.center = CGPoint(x: bounds.midX, y: bounds.midY)
    }

    private func embed(_ subview: UIView) {
        subview.translatesAutoresizingMaskIntoConstraints = true
        subview.frame = view.bounds
        subview.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(subview)
    }
}

/// Juego de voz en la pantalla del auto: textos grandes, sin necesidad de tocar.
struct CarGameView: View {
    @ObservedObject var session: GameSession

    var body: some View {
        ZStack {
            GameBackdrop(kind: session.kind)
            GameStageView(session: session, voice: session.voice, isCar: true)
                .padding(.horizontal, 28)
                .padding(.vertical, 14)
            SiriEdgeGlow(voice: session.voice)
        }
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
    }
}

/// Pantalla de bienvenida en el auto cuando no hay video.
struct CarIdleView: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: "#1C1C1E"), .black], startPoint: .top, endPoint: .bottom)
            VStack(spacing: 14) {
                Image(systemName: "play.rectangle.fill")
                    .font(.system(size: 56, weight: .semibold))
                    .foregroundStyle(LinearGradient(colors: [Color(hex: "#FF7A45"), Color(hex: "#C2187A")],
                                                    startPoint: .topLeading, endPoint: .bottomTrailing))
                Text("Let's Go MyCar")
                    .font(.largeTitle.weight(.bold))
                    .foregroundStyle(.white)
                Text("Toca Apps para elegir")
                    .font(.headline)
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
        .ignoresSafeArea()
    }
}

struct CarDrivingLockView: View {
    var audioOnly = false

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial).environment(\.colorScheme, .dark)
            VStack(spacing: 10) {
                Image(systemName: "car.side.fill").font(.system(size: 44))
                Text(audioOnly ? "Karaoke en modo audio mientras conduces" : "Video disponible solo con el vehículo detenido")
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)
                Text(audioOnly ? "La letra se ve en el iPhone de un pasajero" : "El audio continúa")
                    .font(.subheadline).opacity(0.7)
            }
            .foregroundStyle(.white)
            .padding()
        }
        .ignoresSafeArea()
    }
}
