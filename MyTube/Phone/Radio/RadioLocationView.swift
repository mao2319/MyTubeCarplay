import SwiftUI

/// Cambiar la ciudad o el país de la radio (por defecto: ubicación actual).
struct RadioLocationView: View {
    var asSheet = false

    @EnvironmentObject private var directory: RadioDirectory
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var cityResults: [RadioPlace] = []
    @State private var searching = false

    private var filteredCountries: [RadioCountry] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return directory.countries }
        return directory.countries.filter {
            $0.localizedName.localizedCaseInsensitiveContains(q) || $0.name.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        let content = List {
            Section {
                Button {
                    select { await directory.useCurrentLocation() }
                } label: {
                    HStack {
                        Label("Usar mi ubicación actual", systemImage: "location.fill")
                            .foregroundStyle(Color.primary)
                        Spacer()
                        if directory.isUsingCurrentLocation {
                            Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                        }
                    }
                }
            } footer: {
                Text("Por defecto la radio muestra las estaciones de tu ciudad.")
            }

            if !query.isEmpty {
                Section("Ciudades") {
                    if searching {
                        ProgressView()
                    } else if cityResults.isEmpty {
                        Text("Sin resultados").foregroundStyle(Color.secondary)
                    }
                    ForEach(cityResults, id: \.self) { place in
                        Button { select { await directory.choose(place) } } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(place.title).foregroundStyle(Color.primary)
                                if !place.detail.isEmpty {
                                    Text(place.detail).font(.footnote).foregroundStyle(Color.secondary)
                                }
                            }
                        }
                    }
                }
            }

            Section("Países") {
                if directory.countries.isEmpty {
                    ProgressView()
                }
                ForEach(filteredCountries) { country in
                    Button { select { await directory.choose(country) } } label: {
                        HStack {
                            Text(country.flag)
                            Text(country.localizedName).foregroundStyle(Color.primary)
                            Spacer()
                            Text("\(country.stationCount)")
                                .font(.footnote.monospacedDigit())
                                .foregroundStyle(Color.secondary)
                            if !directory.isUsingCurrentLocation,
                               directory.place?.countryCode == country.code,
                               directory.place?.city == nil {
                                Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Ubicación de la radio")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: Text("Ciudad o país"))
        .task { await directory.loadCountries() }
        .task(id: query) {
            guard !query.isEmpty else { cityResults = []; return }
            searching = true
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            cityResults = await LocationProvider.shared.searchPlaces(query)
            searching = false
        }

        if asSheet {
            NavigationStack {
                content.toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } }
                }
            }
        } else {
            content
        }
    }

    private func select(_ action: @escaping () async -> Void) {
        Task { await action() }
        dismiss()
    }
}
