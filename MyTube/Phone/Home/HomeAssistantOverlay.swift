import MapKit
import SwiftUI

/// Capa del asistente en el inicio: borde tipo Siri al escuchar, tarjeta con la respuesta,
/// clima y "Lets Go" en espera cuando el iPhone está conectado al carro.
struct HomeAssistantOverlay: View {
    @ObservedObject var assistant: HomeAssistant

    var body: some View {
        ZStack {
            SiriEdgeGlow(voice: assistant.voice)
            VStack {
                if assistant.isWaitingForWakeWord && !assistant.showsCard {
                    WakeWordChip()
                        .padding(.top, 4)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                Spacer()
                if assistant.showsCard {
                    HomeAssistantCard(assistant: assistant)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 10)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .animation(.spring(duration: 0.4), value: assistant.showsCard)
        .animation(.easeInOut(duration: 0.3), value: assistant.isWaitingForWakeWord)
    }
}

private struct HomeAssistantCard: View {
    @ObservedObject var assistant: HomeAssistant

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                SiriOrb(voice: assistant.voice, isFinished: false, size: 34)
                    .frame(width: 54, height: 54)
                VStack(alignment: .leading, spacing: 6) {
                    if !assistant.heard.isEmpty {
                        Text("«\(assistant.heard)»")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.65))
                            .lineLimit(2)
                    }
                    if assistant.isThinking {
                        HStack(spacing: 8) {
                            ProgressView().tint(.white)
                            Text(assistant.prompt).foregroundStyle(.white.opacity(0.85))
                        }
                        .font(.body.weight(.medium))
                    } else {
                        Text(assistant.prompt)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
                Button { assistant.dismissCard() } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.white)
                }
                .accessibilityLabel(Text("Cerrar"))
            }
            if let weather = assistant.weather {
                WeatherCard(report: weather)
            }
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: "#1B1035"), Color(hex: "#0B1630")], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(IridescentBorder(cornerRadius: 28, lineWidth: 1.5).opacity(0.8))
                .shadow(color: .black.opacity(0.35), radius: 20, y: 8)
        }
        .environment(\.colorScheme, .dark)
    }
}

struct WeatherCard: View {
    let report: WeatherReport
    private var lang: GameLanguage { .current }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: WeatherReport.symbol(report.code))
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: 40))
                VStack(alignment: .leading, spacing: 2) {
                    Text(report.place).font(.headline)
                    Text(WeatherReport.description(report.code, lang).capitalizedFirst)
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(Int(report.temperature.rounded()))°")
                    .font(.system(size: 44, weight: .semibold, design: .rounded))
            }
            HStack(spacing: 14) {
                Label("\(Int(report.feelsLike.rounded()))°", systemImage: "thermometer.medium")
                Label("\(report.humidity) %", systemImage: "humidity.fill")
                Label("\(Int(report.wind.rounded())) km/h", systemImage: "wind")
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            if !report.days.isEmpty {
                HStack {
                    ForEach(Array(report.days.prefix(3).enumerated()), id: \.offset) { index, day in
                        VStack(spacing: 4) {
                            Text(index == 0 ? lang.t("Hoy", "Today") : day.date.formatted(.dateTime.weekday(.abbreviated).locale(lang.locale)).capitalizedFirst)
                                .font(.caption.weight(.semibold))
                            Image(systemName: WeatherReport.symbol(day.code)).symbolRenderingMode(.multicolor)
                            Text("\(Int(day.max.rounded()))° / \(Int(day.min.rounded()))°").font(.caption)
                            if let rain = day.rainChance, rain > 0 {
                                Text("💧 \(rain) %").font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.vertical, 8)
                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            Text("Datos: Open-Meteo.com").font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(12)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// Lugares cerca recomendados por el asistente ("recomiéndame restaurantes cerca").
struct NearbyPlacesSheet: View {
    let places: NearbyPlaces
    @ObservedObject var assistant: HomeAssistant
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(places.items.enumerated()), id: \.element.id) { index, result in
                    HStack(spacing: 12) {
                        ZStack {
                            Circle().fill(Color(hex: "#F23D5C").gradient)
                            Image(systemName: places.service?.symbol ?? "mappin").foregroundStyle(.white)
                        }
                        .frame(width: 40, height: 40)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(index + 1). \(result.item.name ?? "")").font(.headline).lineLimit(2)
                            if let address = result.item.placemark.thoroughfare {
                                Text(address).font(.caption).foregroundStyle(.secondary)
                            }
                            HStack(spacing: 10) {
                                if let distance = result.distance {
                                    Label(MapStore.shared.unit.short(distance), systemImage: "car.fill")
                                }
                                if let time = result.travelTime {
                                    Label("\(max(1, Int(time / 60))) min", systemImage: "clock")
                                }
                            }
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let phone = result.item.phoneNumber,
                           let url = URL(string: "tel://" + phone.filter { $0.isNumber || $0 == "+" }) {
                            Link(destination: url) { Image(systemName: "phone.fill") }
                                .buttonStyle(.bordered)
                                .accessibilityLabel(Text("Llamar"))
                        }
                        Button {
                            dismiss()
                            Task { await assistant.go(to: result) }
                        } label: {
                            Text("Ir").fontWeight(.semibold)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Color(hex: "#F23D5C"))
                    }
                    .padding(.vertical, 4)
                }
            }
            .navigationTitle(places.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
