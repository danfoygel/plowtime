import MapKit
import SwiftUI

/// Finds home: an address search biased to Placer County and Truckee, or the phone's location.
struct HomeSearchView: View {
    let onPick: (Home) -> Void

    @State private var search = LocationSearch()
    @State private var isLocating = false
    @State private var message: String?

    var body: some View {
        List {
            Section {
                Button {
                    Task { await useCurrentLocation() }
                } label: {
                    HStack {
                        Label("Use My Current Location", systemImage: "location.fill")
                        if isLocating {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(isLocating)
            } footer: {
                if let message { Text(message).foregroundStyle(.red) }
            }

            if !search.results.isEmpty {
                Section("Addresses") {
                    ForEach(search.results, id: \.self) { result in
                        Button {
                            Task { await pick(result) }
                        } label: {
                            VStack(alignment: .leading) {
                                Text(result.title).foregroundStyle(.primary)
                                Text(result.subtitle).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .searchable(text: $search.query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Street address")
    }

    private func pick(_ result: MKLocalSearchCompletion) async {
        do {
            if let home = try await LocationSearch.home(for: result) {
                onPick(home)
            } else {
                message = "Couldn't find that address."
            }
        } catch {
            message = error.localizedDescription
        }
    }

    private func useCurrentLocation() async {
        isLocating = true
        defer { isLocating = false }
        do {
            if let home = try await LocationSearch.currentHome() {
                onPick(home)
            } else {
                message = "Location access is off for Truckee Plow Time. Turn it on in Settings, or search for the address."
            }
        } catch {
            message = error.localizedDescription
        }
    }
}
