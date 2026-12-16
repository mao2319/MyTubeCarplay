import SwiftUI

/// Alarmas al estilo del Reloj de Apple: hora grande, nombre y repetición, interruptor; crear con la rueda de hora.
/// También por voz: «pon una alarma a las 6 y media», «quita la alarma de las 6», «¿qué alarmas tengo?».
struct AlarmsView: View {
    @ObservedObject private var store = AlarmStore.shared
    @StateObject private var voice = VoiceEngine()
    @State private var editing: Alarm?
    @State private var listening = false
    @State private var reply = ""
    private var lang: GameLanguage { .current }

    var body: some View {
        List {
            if let next = store.next {
                Section {
                    Label(lang.t("Próxima: \(next.alarm.timeText(lang)) · \(AlarmAssistant.until(next.alarm, lang))",
                                 "Next: \(next.alarm.timeText(lang)) · \(AlarmAssistant.until(next.alarm, lang))"),
                          systemImage: "alarm.waves.left.and.right.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color(hex: "#FF9F0A"))
                }
            }
            if store.permissionDenied {
                Section {
                    Label("Las alarmas no pueden sonar: activa las notificaciones de la app en Ajustes.", systemImage: "bell.slash.fill")
                        .foregroundStyle(Color(hex: "#FF453A"))
                }
            }
            Section {
                if store.alarms.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "alarm").font(.system(size: 40)).foregroundStyle(.secondary)
                        Text("Sin alarmas").font(.headline)
                        Text("Toca + o di «pon una alarma a las 6 y media».").font(.subheadline).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 24)
                }
                ForEach(store.sorted) { alarm in row(alarm) }
                    .onDelete { offsets in
                        let ids = offsets.map { store.sorted[$0].id }
                        Task { for id in ids { await store.delete(id) } }
                    }
            } footer: {
                Text("Suena con notificación, aunque la app esté cerrada. Con el iPhone en silencio, solo vibra.")
            }
            Section {
                Button { listen() } label: {
                    HStack(spacing: 12) {
                        SiriOrb(voice: voice, isFinished: !listening, size: 22).frame(width: 36, height: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(listening ? "Te escucho…" : "Toca para hablar").font(.subheadline.weight(.semibold))
                            Text(reply.isEmpty ? String(localized: "«Despiértame a las 5 de la mañana entre semana»") : reply)
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .disabled(listening)
            }
        }
        .environment(\.colorScheme, .dark)
        .scrollContentBackground(.hidden)
        .background(Color.black.ignoresSafeArea())
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { editing = Alarm(hour: 7, minute: 0) } label: { Image(systemName: "plus") }
                    .tint(Color(hex: "#FF9F0A"))
                    .accessibilityLabel(Text("Nueva alarma"))
            }
        }
        .sheet(item: $editing) { alarm in
            AlarmEditor(alarm: alarm, isNew: !store.alarms.contains { $0.id == alarm.id })
        }
        // Al abrir: apaga las de una sola vez que ya sonaron y vuelve a programar las activas.
        .task { await store.reschedule() }
        .onDisappear { voice.stop() }
    }

    private func row(_ alarm: Alarm) -> some View {
        HStack {
            Button { editing = alarm } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(alarm.timeText(lang))
                        .font(.system(size: 46, weight: .light, design: .rounded))
                        .monospacedDigit()
                    Text([alarm.label, alarm.repeatText(lang)].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.subheadline)
                }
                .foregroundStyle(alarm.enabled ? Color.primary : Color.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Toggle("", isOn: Binding(get: { alarm.enabled }, set: { on in Task { await store.toggle(alarm.id, on: on) } }))
                .labelsHidden()
                .tint(Color(hex: "#30D158"))
        }
        .accessibilityElement(children: .combine)
    }

    private func listen() {
        listening = true
        reply = ""
        Task {
            await voice.prepare(language: lang)
            if let heard = await voice.listen(timeout: 10), !heard.isEmpty {
                // Aquí todo es de alarmas: «6 y media» basta.
                let text = AlarmCommand.parse(heard) != nil ? heard : lang.t("pon una alarma a las ", "set an alarm for ") + heard
                reply = await AlarmAssistant.respond(to: text, lang)
                    ?? lang.t("Di la hora, por ejemplo «6 y media de la mañana».", "Say the time, like “6:30 am”.")
            } else {
                reply = lang.t("No te escuché. Toca otra vez.", "I didn't hear you. Tap again.")
            }
            listening = false
            await voice.speak(reply)
        }
    }
}

/// Crear o editar una alarma: rueda de hora, repetición, nombre.
struct AlarmEditor: View {
    @State var alarm: Alarm
    let isNew: Bool
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = AlarmStore.shared
    private var lang: GameLanguage { .current }

    private var time: Binding<Date> {
        Binding(get: { Calendar.current.date(from: DateComponents(year: 2000, month: 1, day: 1, hour: alarm.hour, minute: alarm.minute)) ?? Date() },
                set: { date in
                    let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                    alarm.hour = parts.hour ?? 0
                    alarm.minute = parts.minute ?? 0
                })
    }

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("", selection: time, displayedComponents: .hourAndMinute)
                    .datePickerStyle(.wheel)
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
                    .environment(\.locale, lang.locale)
                Section("Repetir") {
                    weekdayPicker
                    HStack {
                        presetButton(lang.t("Todos", "Every day"), Set(1...7))
                        presetButton(lang.t("Entre semana", "Weekdays"), [2, 3, 4, 5, 6])
                        presetButton(lang.t("Una vez", "Once"), [])
                    }
                }
                Section("Nombre") {
                    TextField("Alarma", text: $alarm.label)
                }
                if !isNew {
                    Section {
                        Button("Eliminar alarma", role: .destructive) {
                            Task { await store.delete(alarm.id); dismiss() }
                        }
                    }
                }
            }
            .navigationTitle(isNew ? String(localized: "Nueva alarma") : String(localized: "Editar alarma"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        var saved = alarm
                        saved.enabled = true
                        Task { await store.add(saved); dismiss() }
                    }
                    .bold()
                }
            }
        }
        .tint(Color(hex: "#FF9F0A"))
        .presentationDetents([.large])
    }

    /// L M M J V S D, empezando el lunes.
    private var weekdayPicker: some View {
        var calendar = Calendar.current
        calendar.locale = lang.locale
        let symbols = calendar.veryShortWeekdaySymbols
        return HStack(spacing: 6) {
            ForEach([2, 3, 4, 5, 6, 7, 1], id: \.self) { day in
                let on = alarm.weekdays.contains(day)
                Button {
                    if on { alarm.weekdays.remove(day) } else { alarm.weekdays.insert(day) }
                } label: {
                    Text(symbols[day - 1])
                        .font(.subheadline.weight(.bold))
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(on ? Color(hex: "#FF9F0A") : Color.secondary.opacity(0.2), in: Circle())
                        .foregroundStyle(on ? .black : .primary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(calendar.weekdaySymbols[day - 1]))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    private func presetButton(_ title: String, _ days: Set<Int>) -> some View {
        Button(title) { alarm.weekdays = days }
            .buttonStyle(.bordered)
            .font(.caption.weight(.semibold))
            .tint(alarm.weekdays == days ? Color(hex: "#FF9F0A") : .secondary)
    }
}
