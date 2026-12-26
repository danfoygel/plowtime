import Foundation
import Observation
import WidgetKit

@MainActor @Observable
final class AppModel {
    private(set) var setup: Setup? = Store.setup
    private(set) var status: PlowStatus? = Store.lastStatus
    /// Segments near home, for the map.
    private(set) var nearbySegments: [RouteSegment] = []
    private(set) var serviceTimes: [SegmentRef: Date] = [:]
    private(set) var isLoading = false
    var errorMessage: String?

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

    /// Starts over at a new home: fetches the road segments of the agencies plowing around there and picks
    /// the one nearest home.
    func setHome(_ home: Home) async {
        isLoading = true
        defer { isLoading = false }
        do {
            let maps = try await Self.plowMaps(around: home.coordinate)
            // One agency per street: the one plowing the road nearest home.
            guard let map = maps.best(for: home.coordinate, within: Self.mapRadius) else {
                errorMessage = "Truckee Plow Time only covers roads plowed by Placer County and the Town of Truckee, "
                    + "and that spot is outside both."
                return
            }
            let segments = map.segments
            nearbySegments = segments.nearest(to: home.coordinate, within: Self.mapRadius).map(\.segment)
            let nearest = segments.nearest(to: home.coordinate, within: Self.autoPickRadius).first
            save(Setup(home: home, source: map.source, segments: nearest.map { [$0.segment.ref] } ?? []))
            if nearest == nil {
                errorMessage = "No road on the plow map is within \(Int(Self.autoPickRadius)) m of that spot. "
                    + "Tap a road on the map to pick it, or try another address."
            }
            await refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private static func plowMaps(around point: Coordinate) async throws -> [PlowMap] {
        var maps: [PlowMap] = []
        for agency in Agency.candidates(for: point) {
            let source = try await PlowAPI.fetchSource(for: agency)
            maps.append(PlowMap(source: source, segments: try await RoutesCache.segments(in: source)))
        }
        return maps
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
            nearbySegments = SampleData.segments
            serviceTimes = sample.serviceTimes()
            await recomputeStatus()
            return
        }
        #endif
        isLoading = true
        defer { isLoading = false }
        do {
            if nearbySegments.isEmpty {
                nearbySegments = try await RoutesCache.segments(in: setup.source)
                    .nearest(to: setup.home.coordinate, within: Self.mapRadius).map(\.segment)
            }
            let (times, asOf) = try await StatusLoader.serviceTimes(
                layers: Set(setup.source.layers), in: setup.source
            )
            serviceTimes = times
            dataAsOf = asOf
            await recomputeStatus()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private var dataAsOf: Date?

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
