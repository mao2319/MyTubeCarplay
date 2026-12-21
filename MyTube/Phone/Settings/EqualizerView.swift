import SwiftUI

struct EqualizerView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var radio: RadioPlayer

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $settings.equalizer.isEnabled.animation()) {
                    SettingsRow(title: "Ecualizador", systemImage: "slider.vertical.3", tint: .pink)
                }
            } footer: {
                Text("Se aplica a la radio y, cuando el sitio lo permite, al audio de los videos.")
            }

            Section("Preajustes") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(EqualizerPreset.all) { preset in
                            PresetChip(preset: preset, selected: settings.equalizer.presetID == preset.id) {
                                withAnimation(.spring(duration: 0.4)) { settings.equalizer.apply(preset) }
                                settings.equalizer.isEnabled = true
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
            }

            Section {
                VStack(spacing: 12) {
                    EqualizerCurve(gains: settings.equalizer.gains)
                        .frame(height: 70)
                    HStack(alignment: .bottom, spacing: 0) {
                        ForEach(EqualizerSettings.frequencies.indices, id: \.self) { index in
                            VStack(spacing: 6) {
                                Text(String(format: "%+.0f", settings.equalizer.gains[index]))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                VerticalSlider(value: bandBinding(index), range: EqualizerSettings.gainRange)
                                    .frame(height: 180)
                                    .accessibilityLabel(Text("\(EqualizerSettings.label(for: EqualizerSettings.frequencies[index])) Hz"))
                                Text(EqualizerSettings.label(for: EqualizerSettings.frequencies[index]))
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
                .padding(.vertical, 8)
                .disabled(!settings.equalizer.isEnabled)
                .opacity(settings.equalizer.isEnabled ? 1 : 0.4)
            } header: {
                Text("Bandas (dB)")
            }

            if radio.current != nil && settings.equalizer.isEnabled && !radio.equalizerActive {
                Section {
                    Label("Esta estación usa un formato (HLS) que no permite ecualizar.", systemImage: "info.circle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Button("Restablecer", role: .destructive) {
                    withAnimation { settings.equalizer.apply(.flat) }
                }
            }
        }
        .navigationTitle("Ecualizador")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func bandBinding(_ index: Int) -> Binding<Float> {
        Binding(
            get: { settings.equalizer.gains[index] },
            set: { newValue in
                settings.equalizer.gains[index] = (newValue * 2).rounded() / 2
                settings.equalizer.presetID = EqualizerPreset.customID
            }
        )
    }
}

private struct PresetChip: View {
    let preset: EqualizerPreset
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(preset.localizedName, systemImage: preset.symbol)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .foregroundStyle(selected ? Color(.systemBackground) : Color.primary)
                .background(selected ? AnyShapeStyle(Color.accentColor.gradient) : AnyShapeStyle(Color(.tertiarySystemFill)),
                            in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Deslizador vertical estilo iOS (pista + relleno desde 0 dB + perilla).
struct VerticalSlider: View {
    @Binding var value: Float
    let range: ClosedRange<Float>

    var body: some View {
        GeometryReader { geo in
            let height = geo.size.height
            let span = range.upperBound - range.lowerBound
            let fraction = CGFloat((value - range.lowerBound) / span)
            let zero = CGFloat((0 - range.lowerBound) / span)
            let knobY = height * (1 - fraction)
            let zeroY = height * (1 - zero)

            ZStack(alignment: .top) {
                Capsule().fill(.fill.tertiary).frame(width: 6)
                Capsule()
                    .fill(Color.accentColor.gradient)
                    .frame(width: 6, height: abs(knobY - zeroY))
                    .offset(y: min(knobY, zeroY))
                Circle()
                    .fill(.white)
                    .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
                    .frame(width: 24, height: 24)
                    .offset(y: knobY - 12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                let f = 1 - min(max(drag.location.y / height, 0), 1)
                value = range.lowerBound + Float(f) * span
            })
        }
        .accessibilityValue(Text(String(format: "%+.1f dB", value)))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = min(range.upperBound, value + 1)
            case .decrement: value = max(range.lowerBound, value - 1)
            @unknown default: break
            }
        }
    }
}

/// Curva de respuesta suavizada que se dibuja sobre los deslizadores.
struct EqualizerCurve: View {
    let gains: [Float]

    var body: some View {
        GeometryReader { geo in
            let points = gains.enumerated().map { index, gain in
                CGPoint(
                    x: geo.size.width * (CGFloat(index) + 0.5) / CGFloat(gains.count),
                    y: geo.size.height * (0.5 - CGFloat(gain) / 30)
                )
            }
            ZStack {
                Path { p in
                    p.move(to: CGPoint(x: 0, y: geo.size.height / 2))
                    p.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height / 2))
                }
                .stroke(.quaternary, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

                Path { p in
                    guard let first = points.first else { return }
                    p.move(to: first)
                    for i in 1..<points.count {
                        let prev = points[i - 1], cur = points[i]
                        let mid = CGPoint(x: (prev.x + cur.x) / 2, y: (prev.y + cur.y) / 2)
                        p.addQuadCurve(to: mid, control: prev)
                        if i == points.count - 1 { p.addQuadCurve(to: cur, control: cur) }
                    }
                }
                .stroke(LinearGradient(colors: IridescentBorder.palette, startPoint: .leading, endPoint: .trailing),
                        style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            }
        }
        .animation(.spring(duration: 0.4), value: gains)
        .accessibilityHidden(true)
    }
}
