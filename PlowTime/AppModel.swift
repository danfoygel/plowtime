import Foundation
import Observation
import WidgetKit

@MainActor @Observable
final class AppModel {
    private(set) var setup: Setup? = Store.setup
    private(set) var status: PlowStatus? = Store.lastStatus
    /// Segments near home on each agency's map.
    private var nearby: [DataSource: [RouteSegment]] = [:]
    private(set) var serviceTimes: [SegmentRef: Date] = [:]
    /// When each layer's service times were generated.
    private var dataAsOf: [String: Date] = [:]
    private(set) var isLoading = false
    var errorMessage: String?

    /// Every agency's segments near home, for the map.
    var nearbySegments: [RouteSegment] { setup?.sources.flatMap { nearby[$0] ?? [] } ?? [] }

    /// The agencies with roads on the map, or that might have some while it loads.
    var agencies: [Agency] {
        guard let setup else { return [] }
        return setup.sources.filter { nearby[$0]?.isEmpty != true || setup.picks(from: $0) }
            .compactMap(Agency.init(source:))
    }

    /// How far around home the map shows segments, and how close a segment must be to be picked automatically.
    static let mapRadius = 1_500.0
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
            var nearby: [DataSource: [RouteSegment]] = [:]
            var sources: [DataSource] = []
            for agency in Agency.candidates(for: home.coordinate) {
                let source = try await PlowAPI.fetchSource(for: agency)
                sources.append(source)
                nearby[source] = try await Self.segments(in: source, near: home)
            }
            guard !sources.isEmpty else {
                errorMessage = "Truckee Plow Time only covers roads plowed by Placer County and the Town of Truckee, "
                    + "and that spot is outside both."
                return
            }
            let nearest = sources.flatMap { nearby[$0] ?? [] }
                .nearest(to: home.coordinate, within: Self.autoPickRadius).first
            self.nearby = nearby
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

    private static func segments(in source: DataSource, near home: Home) async throws -> [RouteSegment] {
        try await RoutesCache.segments(in: source).nearest(to: home.coordinate, within: mapRadius).map(\.segment)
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
            nearby = Dictionary(uniqueKeysWithValues: setup.sources.map { ($0, SampleData.segments) })
            serviceTimes = sample.serviceTimes()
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
            for source in picked { try await load(source, near: setup.home) }
            if !picked.isEmpty { await recomputeStatus() }
        } catch {
            failure = error
        }
        await addMissingAgencies()
        for source in self.setup?.sources ?? [] where !picked.contains(source) {
            do {
                try await load(source, near: setup.home)
            } catch {
                failure = failure ?? error
            }
        }
        // Without a street, the status only has the age of whatever loaded.
        if picked.isEmpty { await recomputeStatus() }
        errorMessage = failure?.localizedDescription
    }

    /// Fetches the source's service times, and its segments near home unless they're already here.
    private func load(_ source: DataSource, near home: Home) async throws {
        if nearby[source] == nil {
            let segments = try await Self.segments(in: source, near: home)
            // Home may have changed while they loaded.
            guard setup?.home == home else { return }
            nearby[source] = segments
        }
        // Nothing to colour when the agency has no roads around here.
        guard nearby[source]?.isEmpty != true || setup?.picks(from: source) == true else { return }
        let (times, asOf) = try await StatusLoader.serviceTimes(layers: Set(source.layers), in: source)
        serviceTimes = serviceTimes.filter { !source.layers.contains($0.key.layer) }.merging(times) { $1 }
        dataAsOf.merge(asOf) { $1 }
    }

    /// Homes saved when only one agency was kept get the others around them. A failure only leaves the map as it was,
    /// so it's tried again at the next refresh rather than shown.
    private func addMissingAgencies() async {
        guard let home = setup?.home else { return }
        for agency in Agency.candidates(for: home.coordinate) where !hasSource(for: agency) {
            do {
                let source = try await PlowAPI.fetchSource(for: agency)
                guard var setup, setup.home == home, !hasSource(for: agency) else { continue }
                setup.sources.append(source)
                save(setup)
            } catch {
                log.error("Adding \(agency.id, privacy: .public) failed: \(error, privacy: .public)")
            }
        }
    }

    private func hasSource(for agency: Agency) -> Bool {
        setup?.sources.contains { $0.publicURL == agency.id } == true
    }

    private func recomputeStatus() async {
        guard let setup else { return }
        let status = await loadStatus(for: setup)
        // The setup may have changed while the weather loaded.
        guard setup == self.setup else { return }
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
