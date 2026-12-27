import SwiftUI
import WeatherKit

struct RootView: View {
    @State private var model = AppModel()
    @State private var isPickingHome = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            Group {
                if let setup = model.setup {
                    StatusScreen(model: model, setup: setup, onChangeHome: { isPickingHome = true })
                } else {
                    welcome
                }
            }
            .navigationTitle("Truckee Plow Time")
        }
        .sheet(isPresented: $isPickingHome) {
            NavigationStack {
                HomeSearchView { home in
                    isPickingHome = false
                    Task { await model.setHome(home) }
                }
                .navigationTitle("Home")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", role: .cancel) { isPickingHome = false }
                    }
                }
            }
        }
        .overlay {
            if model.isLoading && model.status == nil {
                ProgressView("Loading the plow map…")
                    .padding()
                    .background(.regularMaterial, in: .rect(cornerRadius: 12))
            }
        }
        .alert("Couldn't load", isPresented: Binding(
            get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await model.refresh() } }
        }
        #if DEBUG && targetEnvironment(simulator)
        .task {
            guard let sample = SampleData.launched else { return }
            isPickingHome = sample == .search
            await model.refresh()
            // Past the sheet's animation.
            try? await Task.sleep(for: .seconds(1))
            SampleData.markReady()
        }
        #endif
    }

    private var welcome: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "snowflake.road.lane")
                .font(.system(size: 64))
                .foregroundStyle(.tint)
            Text("When was my street plowed?")
                .font(.title2.bold())
            Text("Truckee Plow Time watches the Placer County and Town of Truckee snow plow maps for your street and "
                + "tallies the snow that's fallen since the plow came by.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button("Find My Street") { isPickingHome = true }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            Spacer()
            AppleWeatherCredit()
        }
        .padding()
    }
}

struct StatusScreen: View {
    let model: AppModel
    let setup: Setup
    let onChangeHome: () -> Void

    private var credit: String {
        let agencies = model.agencies
        let maps = agencies.map { "\($0.name)'s \($0.mapName) map" }.formatted(.list(type: .and))
        let names = agencies.map(\.name).formatted(.list(type: .or))
        return [
            agencies.isEmpty ? nil : "Plow data from \(maps), delayed about 15 minutes.",
            agencies.compactMap(\.note).first,
            "A plowed road can fill in again quickly.",
            agencies.isEmpty ? nil : "Truckee Plow Time isn't affiliated with \(names).",
        ].compactMap(\.self).joined(separator: " ")
    }

    var body: some View {
        List {
            Section {
                if let status = model.status {
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        StatusCard(status: status, now: context.date)
                    }
                } else {
                    Text("Loading…").foregroundStyle(.secondary)
                }
            }

            Section {
                SegmentMapView(
                    home: setup.home, segments: model.segments, serviceTimes: model.serviceTimes,
                    vehicles: model.vehicles, selected: setup.segments, onToggle: model.toggle,
                    onMove: { area in Task { await model.showRoads(in: area) } }
                )
                .id(setup.home)
                .frame(height: 380)
                .listRowInsets(EdgeInsets())
                MapLegend()
            } header: {
                Text("Your street")
            } footer: {
                Text((setup.segments.isEmpty
                    ? "Tap the road in front of your home to pick it."
                    : "Tap road segments to add or remove them. With several picked, you see the one "
                    + "plowed longest ago, so everything picked has been plowed since then.")
                    + (model.vehicles.isEmpty
                        ? "" : "\n\nPlows show where they were about 15 minutes ago. Tap one to see what it is."))
            }

            Section {
                LabeledContent("Home", value: setup.home.label)
                Button("Change Home", action: onChangeHome)
            } footer: {
                Text(credit)
            }

            Section {
                AppleWeatherCredit()
                    .frame(maxWidth: .infinity)
            }
            .listRowBackground(Color.clear)
        }
        .refreshable { await model.refresh() }
        .task { await model.refresh() }
    }
}

/// The widget's numbers, larger.
struct StatusCard: View {
    let status: PlowStatus
    let now: Date

    var body: some View {
        let band = status.band(at: now)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Circle().fill(band.color).frame(width: 14, height: 14)
                if let lastPlowed = status.lastPlowed {
                    Text("Plowed \(Format.age(since: lastPlowed, at: now)) ago")
                        .font(.title.bold())
                } else {
                    Text(status.segmentCount == 0 ? "No street picked" : "No plow on record")
                        .font(.title.bold())
                }
            }
            if let lastPlowed = status.lastPlowed {
                Text(Format.plowTime(lastPlowed, now: now))
                    .foregroundStyle(.secondary)
            }
            if let snow = Format.snowSince(status) {
                Label(snow, systemImage: "snowflake")
                    .font(.title3.weight(.semibold))
            } else if status.lastPlowed != nil {
                Label("Snowfall unavailable", systemImage: "snowflake.slash")
                    .foregroundStyle(.secondary)
            }
            if let note = Format.leftOutNote(status) {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let asOf = status.dataAsOf {
                Text("Plow data as of \(asOf.formatted(date: .omitted, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 6)
    }
}

/// Apple Weather's mark and legal link, which WeatherKit requires wherever its data shows.
struct AppleWeatherCredit: View {
    @State private var attribution: AppleWeatherCredit.Info?
    @Environment(\.colorScheme) private var colorScheme

    struct Info {
        var lightMark: URL
        var darkMark: URL
        var legalPage: URL
    }

    var body: some View {
        VStack(spacing: 4) {
            if let attribution {
                AsyncImage(url: colorScheme == .dark ? attribution.darkMark : attribution.lightMark) { image in
                    image.resizable().scaledToFit()
                } placeholder: {
                    Text("\u{F8FF} Weather")
                }
                .frame(height: 14)
                Link("Weather data sources", destination: attribution.legalPage)
                    .font(.caption2)
            }
        }
        .task {
            if let info = try? await WeatherService.shared.attribution {
                attribution = Info(
                    lightMark: info.combinedMarkLightURL, darkMark: info.combinedMarkDarkURL,
                    legalPage: info.legalPageURL
                )
            }
        }
    }
}
