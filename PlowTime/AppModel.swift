import Foundation
import Observation
import WidgetKit

@MainActor @Observable
final class AppModel {
    private(set) var setup: Setup? = Store.setup
    private(set) var status: PlowStatus? = Store.lastStatus
    /// Every segment on each agency's map.
    private var roads: [DataSource: [RouteSegment]] = [:]
    private(set) var serviceTimes: [SegmentRef: Date] = [:]
    /// When each layer's service times were generated.
    private var dataAsOf: [String: Date] = [:]
    private var vehiclesBySource: [DataSource: [Vehicle]] = [:]
    /// The agencies' names for their vehicles, fetched once per launch.
    private var vehicleNames: [DataSource: [String: String]] = [:]
    private(set) var isLoading = false
    var errorMessage: String?

    /// Every agency's segments, for the map.
    var segments: [RouteSegment] { setup?.sources.flatMap { roads[$0] ?? [] } ?? [] }

    /// Every agency's vehicles, for the map.
    var vehicles: [Vehicle] { setup?.sources.flatMap { vehiclesBySource[$0] ?? [] } ?? [] }

    /// The agencies whose roads the map shows.
    var agencies: [Agency] { setup?.sources.compactMap(Agency.init(source:)) ?? [] }

    /// How close to home a segment must be to be picked automatically.
    static let autoPickRadius = 80.0

    #if DEBUG && targetEnvironment(simulator)
    init() {
        guard let sample = SampleData.launched else { return }
        SampleData.clearReady()
        setup = sample.setup
        status = nil
        Store.setup = setup
        Store.lastStatus = nil
    }
    #endif

    /// Starts over at a new home: fetches the road segments of all the agencies plowing around there and picks
    /// the one nearest home.
    func setHome(_ home: Home) async {
        isLoading = true
        defer { isLoading = false }
        do {
            var roads: [DataSource: [RouteSegment]] = [:]
            var sources: [DataSource] = []
            for agency in Agency.candidates(for: home.coordinate) {
                let source = try await PlowAPI.fetchSource(for: agency)
                sources.append(source)
                roads[source] = try await RoutesCache.segments(in: source)
            }
            guard !sources.isEmpty else {
                errorMessage = "Truckee Plow Time only covers roads plowed by Placer County and the Town of Truckee, "
                    + "and that spot is outside both."
                return
            }
            let nearest = sources.flatMap { roads[$0] ?? [] }
                .nearest(to: home.coordinate, within: Self.autoPickRadius).first
            self.roads = roads
            save(Setup(home: home, sources: sources, segments: nearest.map { [$0.segment.ref] } ?? []))
            await refresh()
            if nearest == nil {
                errorMessage = "No road on the plow map is within \(Int(Self.autoPickRadius)) m of that spot. "
                    + "Tap a road on the map to pick it, or try another address."
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Adds or removes a segment from the street.
    func toggle(_ ref: SegmentRef) {
        guard var setup else { return }
        if let index = setup.segments.firstIndex(of: ref) {
            setup.segments.remove(at: index)
        } else {
            setup.segments.append(ref)
        }
        save(setup)
        Task { await recomputeStatus() }
    }

    func refresh() async {
        guard let setup else { return }
        #if DEBUG && targetEnvironment(simulator)
        if let sample = SampleData.launched {
            roads = Dictionary(uniqueKeysWithValues: setup.sources.map { ($0, SampleData.segments) })
            serviceTimes = sample.serviceTimes()
            vehiclesBySource = Dictionary(uniqueKeysWithValues: setup.sources.map { ($0, SampleData.vehicles()) })
            await recomputeStatus()
            return
        }
        #endif
        isLoading = true
        defer { isLoading = false }
        var failure: (any Error)?
        // The street's own agencies first, so trouble with another's map can't hold up the status.
        let picked = setup.sources.filter(setup.picks)
        do {
            for source in picked { try await load(source) }
            if !picked.isEmpty { await recomputeStatus() }
        } catch {
            failure = error
        }
        await add(Agency.candidates(for: setup.home.coordinate))
        for source in self.setup?.sources ?? [] where !picked.contains(source) {
            do {
                try await load(source)
            } catch {
                failure = failure ?? error
            }
        }
        // Without a street, the status only has the age of whatever loaded.
        if picked.isEmpty { await recomputeStatus() }
        errorMessage = failure?.localizedDescription
        for source in self.setup?.sources ?? [] { await loadVehicles(in: source) }
    }

    /// Adds the roads of agencies that plow somewhere in the area, when the map moves there.
    func showRoads(in area: MapArea) async {
        #if DEBUG && targetEnvironment(simulator)
        if SampleData.launched != nil { return }
        #endif
        for source in await add(Agency.all.filter { $0.plows(in: area) }) {
            do {
                try await load(source)
                await loadVehicles(in: source)
            } catch {
                log.error("Loading \(source.publicURL, privacy: .public) failed: \(error, privacy: .public)")
            }
        }
    }

    /// Fetches the source's service times, and its segments unless they're already here.
    private func load(_ source: DataSource) async throws {
        if roads[source] == nil { roads[source] = try await RoutesCache.segments(in: source) }
        let (times, asOf) = try await StatusLoader.serviceTimes(layers: Set(source.layers), in: source)
        serviceTimes = serviceTimes.filter { !source.layers.contains($0.key.layer) }.merging(times) { $1 }
        dataAsOf.merge(asOf) { $1 }
    }

    /// Fetches where the source's vehicles are, after its service times, which say as of when. They're an extra on the map,
    /// so a failure only leaves them off it.
    private func loadVehicles(in source: DataSource) async {
        var vehicles: [Vehicle] = []
        do {
            if vehicleNames[source] == nil {
                vehicleNames[source] = try await PlowAPI.config(publicURL: source.publicURL).vehicleNames
            }
        } catch {
            // Without names, they show as unlabelled vehicles.
            log.error("Naming \(source.publicURL, privacy: .public) vehicles failed: \(error, privacy: .public)")
        }
        do {
            for layer in source.layers {
                guard let asOf = dataAsOf[layer], Date.now.timeIntervalSince(asOf) < Vehicle.maxAge else { continue }
                vehicles += try await PlowAPI.vehicles(
                    layer: layer, in: source, names: vehicleNames[source] ?? [:], asOf: asOf
                )
            }
        } catch {
            log.error("Loading \(source.publicURL, privacy: .public) vehicles failed: \(error, privacy: .public)")
        }
        vehiclesBySource[source] = vehicles
    }

    /// Adds the agencies the setup doesn't have yet, and returns the new ones' sources. A failure only leaves the map as
    /// it was, so it's tried again at the next refresh or move of the map rather than shown.
    @discardableResult
    private func add(_ agencies: [Agency]) async -> [DataSource] {
        guard let home = setup?.home else { return [] }
        var added: [DataSource] = []
        for agency in agencies where !hasSource(for: agency) {
            do {
                let source = try await PlowAPI.fetchSource(for: agency)
                // Home may have changed, or another call added it, meanwhile.
                guard var setup, setup.home == home, !hasSource(for: agency) else { continue }
                setup.sources.append(source)
                save(setup)
                added.append(source)
            } catch {
                log.error("Adding \(agency.id, privacy: .public) failed: \(error, privacy: .public)")
            }
        }
        return added
    }

    private func hasSource(for agency: Agency) -> Bool {
        setup?.sources.contains { $0.publicURL == agency.id } == true
    }

    private func recomputeStatus() async {
        guard let setup else { return }
        var status = await loadStatus(for: setup)
        // The street may have changed while the weather loaded. An agency added for the map doesn't matter.
        guard let current = self.setup, current.home == setup.home, current.segments == setup.segments else { return }
        status.setup = current
        self.status = status
        Store.lastStatus = status
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func loadStatus(for setup: Setup) async -> PlowStatus {
        #if DEBUG && targetEnvironment(simulator)
        if let sample = SampleData.launched { return sample.status(for: setup, times: serviceTimes) }
        #endif
        return await StatusLoader.status(for: setup, times: serviceTimes, asOf: dataAsOf, previous: status)
    }

    private func save(_ setup: Setup) {
        self.setup = setup
        Store.setup = setup
        WidgetCenter.shared.reloadAllTimelines()
    }
}

/// The agencies' routes files, kept in Caches for a day: they're megabytes and change about daily.
enum RoutesCache {
    static let maxAge: TimeInterval = 24 * 3600

    static func segments(in source: DataSource) async throws -> [RouteSegment] {
        var all: [RouteSegment] = []
        for layer in source.layers {
            let data = try await data(layer: layer, in: source)
            all += try await Task.detached(priority: .userInitiated) {
                try RouteSegments.decode(data, layer: layer)
            }.value
        }
        return all
    }

    private static func data(layer: String, in source: DataSource) async throws -> Data {
        let directory = URL.cachesDirectory
        let url = directory.appending(path: source.fileName(layer: layer, kind: "routes"))
        let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        if let modified, Date.now.timeIntervalSince(modified) < maxAge, let data = try? Data(contentsOf: url) {
            return data
        }
        do {
            let data = try await PlowAPI.routes(layer: layer, in: source)
            try? data.write(to: url, options: .atomic)
            return data
        } catch {
            // A stale copy beats none: segments rarely change.
            if let data = try? Data(contentsOf: url) { return data }
            throw error
        }
    }
}
