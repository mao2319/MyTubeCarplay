import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var catalog: AppCatalogStore
    @EnvironmentObject private var radio: RadioPlayer
    @EnvironmentObject private var directory: RadioDirectory

    @State private var openedApp: LinkedApp?
    @State private var showSettings = false

    private let columns = [GridItem(.adaptive(minimum: 84, maximum: 110), spacing: 18, alignment: .top)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    appsSection
                    radioSection
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("My Tube")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel(Text("Configuración"))
                }
            }
            .safeAreaInset(edge: .bottom) {
                if radio.current != nil {
                    MiniPlayerBar()
                        .padding(.horizontal, 12)
                        .padding(.bottom, 4)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.spring(duration: 0.35), value: radio.current?.id)
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .fullScreenCover(item: $openedApp) { app in WebPlayerView(app: app) }
        .onAppear { OrientationController.lock(.portrait) }
    }

    private var appsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Apps", systemImage: "square.grid.2x2.fill")
            if catalog.enabledApps.isEmpty {
                ContentUnavailableView {
                    Label("Sin apps", systemImage: "square.dashed")
                } description: {
                    Text("Activa o agrega apps en Configuración › Administrar apps.")
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .background(.background, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            } else {
                LazyVGrid(columns: columns, spacing: 22) {
                    ForEach(catalog.enabledApps) { app in
                        Button { openedApp = app } label: { AppTile(app: app) }
                            .buttonStyle(PressableStyle())
                    }
                }
            }
        }
    }

    private var radioSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Radio", systemImage: "dot.radiowaves.left.and.right")
            NavigationLink {
                RadioView()
            } label: {
                RadioCard(place: directory.place)
            }
            .buttonStyle(PressableStyle())
        }
    }
}

struct SectionHeader: View {
    let title: LocalizedStringKey
    let systemImage: String

    var body: some View {
        Label(title, systemImage: systemImage)
            .font(.title3.weight(.semibold))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(.primary)
    }
}

struct AppTile: View {
    let app: LinkedApp

    var body: some View {
        VStack(spacing: 8) {
            AppIconView(app: app, size: 72)
            Text(app.displayName)
                .font(.footnote.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// Icono con forma squircle de iOS: icono del sitio si está disponible, si no un SF Symbol sobre el color de la app.
struct AppIconView: View {
    let app: LinkedApp
    var size: CGFloat = 60

    @State private var siteIcon: UIImage?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
        ZStack {
            if let siteIcon {
                Color.white
                Image(uiImage: siteIcon)
                    .resizable()
                    .scaledToFit()
            } else {
                LinearGradient(colors: [app.tint.opacity(0.85), app.tint],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: app.symbolName)
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
        .task(id: app.host) {
            siteIcon = IconProvider.shared.cachedSiteIcon(for: app)
            if siteIcon == nil { siteIcon = await IconProvider.shared.siteIcon(for: app) }
        }
    }
}

struct RadioCard: View {
    let place: RadioPlace?

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                LinearGradient(colors: [Color(hex: "#FF7A45"), Color(hex: "#C2187A")],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: "dot.radiowaves.left.and.right")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text("Radio en vivo")
                    .font(.headline)
                    .foregroundStyle(.primary)
                Label {
                    Text(place?.title ?? String(localized: "Estaciones cerca de ti"))
                } icon: {
                    Image(systemName: "location.fill")
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .labelStyle(.titleAndIcon)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(14)
        .background(.background, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}
