import SwiftUI

// MARK: - Paleta festiva

enum CelebrationPalette {
    static let navidadTop = Color(hex: "#0E6B3D")
    static let navidadBottom = Color(hex: "#C4302B")
    static let cumpleTop = Color(hex: "#7A3FF2")
    static let cumpleBottom = Color(hex: "#FF4D8D")

    static func gradient(_ kind: CelebrationKind) -> LinearGradient {
        switch kind {
        case .villancico: LinearGradient(colors: [navidadTop, navidadBottom], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .cumpleanos: LinearGradient(colors: [cumpleTop, cumpleBottom], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}

private struct CelebrationPlay: Identifiable {
    let id = UUID()
    let app: LinkedApp
    let url: URL
}

struct CelebrationsView: View {
    /// Al abrir: "villancicos"/"cumpleanos" (pestaña) o el id de una canción (la pone).
    var startID: String?

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var remote = RemoteConfigStore.shared
    @ObservedObject private var router = LaunchRouter.shared
    @State private var tab: CelebrationKind
    /// País seleccionado en cumpleaños (nil = Todos).
    @State private var country: String?
    @State private var resolving: String?
    @State private var play: CelebrationPlay?

    init(startID: String? = nil) {
        self.startID = startID
        let december = Calendar.current.component(.month, from: Date()) == 12
        let initial: CelebrationKind
        if startID == "cumpleanos" { initial = .cumpleanos }
        else if startID == "villancicos" { initial = .villancico }
        else { initial = december ? .villancico : .cumpleanos }
        _tab = State(initialValue: initial)
    }

    private var villancicos: [Celebration] { CelebrationLibrary.villancicos(from: remote.config) }
    private var birthdays: [Celebration] { CelebrationLibrary.birthdays(from: remote.config) }
    private var countries: [String] { CelebrationLibrary.countries(from: remote.config) }
    private var shownBirthdays: [Celebration] {
        guard let country else { return birthdays }
        return birthdays.filter { $0.country == country }
    }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            ScrollView {
                VStack(spacing: 18) {
                    header
                    picker
                    if tab == .cumpleanos { countryFilter }
                    LazyVStack(spacing: 12) {
                        ForEach(tab == .villancico ? villancicos : shownBirthdays) { item in
                            Button { start(item) } label: {
                                CelebrationRow(item: item, loading: resolving == item.id)
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }
                    .padding(.horizontal, 18)

                    Text(tab == .villancico
                         ? "También por voz: «Let's Go, pon villancicos»."
                         : "También por voz: «Let's Go, pon Las Mañanitas».")
                        .font(.footnote).foregroundStyle(.secondary)
                        .padding(.bottom, 28)
                }
            }
        }
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.headline.weight(.bold)).foregroundStyle(.white)
                    .padding(12).background(.ultraThinMaterial, in: Circle())
            }
            .padding(.trailing, 18).padding(.top, 8)
            .accessibilityLabel(Text("Cerrar"))
        }
        .fullScreenCover(item: $play) { item in
            WebPlayerView(app: item.app, startURL: item.url)
                .environmentObject(AppSettings.shared)
                .environmentObject(CarPlayCoordinator.shared)
        }
        .onAppear {
            HomeAssistant.shared.suspend()
            if let startID, let item = CelebrationLibrary.items(from: remote.config).first(where: { $0.id == startID }) {
                tab = item.kind
                start(item)
            }
        }
        // El asistente sigue guiando con la pantalla abierta: «villancicos», «Noche de paz»…
        .onChange(of: router.celebrationRequest) { _, request in
            guard let request else { return }
            router.celebrationRequest = nil
            withAnimation {
                if request == "villancicos" { tab = .villancico }
                else if request == "cumpleanos" { tab = .cumpleanos }
                else if let item = CelebrationLibrary.items(from: remote.config).first(where: { $0.id == request }) {
                    tab = item.kind
                    start(item)
                }
            }
        }
        .onDisappear { HomeAssistant.shared.resume() }
    }

    private var header: some View {
        ZStack {
            CelebrationPalette.gradient(tab)
            HStack(spacing: 14) {
                Text(tab == .villancico ? "🎄" : "🎂").font(.system(size: 40))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Celebraciones").font(.title.weight(.bold)).foregroundStyle(.white)
                    Text(tab == .villancico
                         ? "Villancicos para la temporada de diciembre"
                         : "El cumpleaños que se canta en cada país")
                        .font(.subheadline).foregroundStyle(.white.opacity(0.85))
                }
                Spacer()
            }
            .padding(20)
        }
        .frame(height: 124)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }

    private var picker: some View {
        HStack(spacing: 10) {
            tabButton(.villancico, "🎄", "Villancicos")
            tabButton(.cumpleanos, "🎂", "Cumpleaños")
        }
        .padding(.horizontal, 18)
    }

    private func tabButton(_ kind: CelebrationKind, _ emoji: String, _ title: LocalizedStringKey) -> some View {
        Button { withAnimation(.spring(duration: 0.3)) { tab = kind } } label: {
            HStack(spacing: 6) {
                Text(emoji)
                Text(title).font(.subheadline.weight(.semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .background(tab == kind ? AnyShapeStyle(CelebrationPalette.gradient(kind)) : AnyShapeStyle(Color(.secondarySystemGroupedBackground)),
                        in: Capsule())
            .foregroundStyle(tab == kind ? .white : .primary)
        }
        .buttonStyle(PressableStyle())
    }

    private var countryFilter: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(flag: "🌎", name: "Todos", selected: country == nil) { country = nil }
                ForEach(countries, id: \.self) { c in
                    let flag = birthdays.first { $0.country == c }?.flag ?? "🏳️"
                    chip(flag: flag, name: c, selected: country == c) { country = c }
                }
            }
            .padding(.horizontal, 18)
        }
    }

    private func chip(flag: String, name: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(flag)
                Text(name).font(.footnote.weight(.medium))
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(selected ? AnyShapeStyle(CelebrationPalette.cumpleBottom) : AnyShapeStyle(Color(.secondarySystemGroupedBackground)),
                        in: Capsule())
            .foregroundStyle(selected ? .white : .primary)
        }
        .buttonStyle(PressableStyle())
    }

    // MARK: - Reproducir

    private func start(_ celebration: Celebration) {
        guard resolving == nil else { return }
        resolving = celebration.id
        let direct = celebration.url
        let query = celebration.searchQuery
        Task { @MainActor in
            let url: URL
            if let direct {
                url = direct
            } else if let id = await KaraokeVideoFinder.firstVideoID(query: query) {
                url = URL(string: "https://m.youtube.com/watch?v=\(id)")!
            } else {
                url = KaraokeVideoFinder.resultsURL(query: query)
            }
            resolving = nil
            play = CelebrationPlay(app: CatalogYouTube.app, url: url)
        }
    }
}

/// App de YouTube para reproducir las canciones (la del catálogo si existe).
enum CatalogYouTube {
    @MainActor static var app: LinkedApp {
        AppCatalogStore.shared.apps.first(where: { $0.host.contains("youtube") })
            ?? LinkedApp(url: URL(string: "https://m.youtube.com")!, names: ["es": "YouTube", "en": "YouTube"],
                         symbolName: "play.rectangle.fill", tintHex: "#F23D5C")
    }
}

// MARK: - Fila

struct CelebrationRow: View {
    let item: Celebration
    let loading: Bool

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().fill(CelebrationPalette.gradient(item.kind))
                if item.kind == .cumpleanos, let flag = item.flag {
                    Text(flag).font(.system(size: 24))
                } else {
                    Image(systemName: item.kind == .villancico ? "music.note" : "birthday.cake.fill")
                        .font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
                }
            }
            .frame(width: 48, height: 48)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.headline).foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.85)
                Text(item.kind == .villancico ? String(localized: "Villancico") : (item.country ?? ""))
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)

            if loading {
                ProgressView()
            } else {
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(item.kind == .villancico ? CelebrationPalette.navidadBottom : CelebrationPalette.cumpleBottom)
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Tarjeta del inicio

struct CelebrationsCard: View {
    private var december: Bool { Calendar.current.component(.month, from: Date()) == 12 }

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: HomeIcon.size * 0.225, style: .continuous)
                    .fill(CelebrationPalette.gradient(december ? .villancico : .cumpleanos))
                Text(december ? "🎄" : "🎉").font(.system(size: 30))
            }
            .frame(width: HomeIcon.size, height: HomeIcon.size)
            .shadow(color: .black.opacity(0.12), radius: 6, y: 3)

            VStack(alignment: .leading, spacing: 3) {
                Text("Celebraciones").font(.headline).foregroundStyle(.primary)
                Text(december ? "Villancicos y cumpleaños del mundo" : "El cumpleaños de cada país y villancicos")
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(14)
        .background(.background, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}
