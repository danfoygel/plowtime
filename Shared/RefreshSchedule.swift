import Foundation

/// When widgets fetch again. Waking the radio is nearly all of a refresh's battery cost, so they fetch as rarely as the
/// weather allows and share what's fetched.
enum RefreshSchedule {
    /// Around snow or plowing. The county refreshes about every 15 minutes; every 30 keeps well within WidgetKit's
    /// daily budget.
    static let activeInterval: TimeInterval = 30 * 60
    /// When no snow has fallen or is expected, and the plow hasn't been by.
    static let quietInterval: TimeInterval = 2 * 3600
    /// When, besides, precipitation is unlikely until the refresh after.
    static let dryInterval: TimeInterval = 12 * 3600
    /// How far ahead snow in the forecast calls for the active pace: past the next quiet fetch, which may run late.
    static let snowLookahead: TimeInterval = 3 * 3600
    /// Precipitation is unlikely when every hour's chance is below this. Low, as a miss can go unnoticed for 12 hours.
    static let lowChance = 0.1
    /// How long after snow or a plow to keep checking at the active pace.
    static let activeWindow: TimeInterval = 24 * 3600
    /// A status this recent is used again rather than fetched again, by another widget size or after the app's fetch.
    static let reuseWindow: TimeInterval = 15 * 60

    /// How long after it was fetched a status should be replaced. Without current weather, assumes it may be snowing.
    static func interval(after status: PlowStatus) -> TimeInterval {
        let fetched = status.fetchedAt
        if let lastPlowed = status.lastPlowed, fetched.timeIntervalSince(lastPlowed) < activeWindow {
            return activeInterval
        }
        // Weather kept from an earlier fetch doesn't count, nor does a forecast that ends before the next fetch.
        guard let snow = status.snow, snow.asOf == fetched, let forecastEnd = snow.hours.last?.end,
              forecastEnd >= fetched.addingTimeInterval(quietInterval)
        else { return activeInterval }
        let amount = snow.millimeters(
            from: fetched.addingTimeInterval(-activeWindow), to: fetched.addingTimeInterval(snowLookahead)
        )
        guard amount < Format.traceMillimeters else { return activeInterval }

        let staysDry = forecastEnd >= fetched.addingTimeInterval(dryInterval)
            && snow.hours.filter { $0.end > fetched }.allSatisfy { ($0.precipitationChance ?? 1) < lowChance }
        return staysDry ? dryInterval : quietInterval
    }

    /// How long to wait after a failed fetch: briefly at first, then at the active pace, so an outage or a dead spot
    /// doesn't cost more than normal running.
    static func retryInterval(lastFetched: Date?, now: Date) -> TimeInterval {
        guard let lastFetched, now.timeIntervalSince(lastFetched) < 3600 else { return activeInterval }
        return 10 * 60
    }

    static func canReuse(_ status: PlowStatus, for setup: Setup, at now: Date) -> Bool {
        status.setup == setup && status.snow != nil && abs(now.timeIntervalSince(status.fetchedAt)) < reuseWindow
    }
}

/// One fetch for all the widget sizes, which each ask for their own timeline, often at the same moment.
actor SharedStatus {
    static let shared = SharedStatus()

    private var inFlight: (setup: Setup, task: Task<PlowStatus, any Error>)?

    func load(for setup: Setup, now: Date) async throws -> PlowStatus {
        let previous = Store.lastStatus
        if let previous, RefreshSchedule.canReuse(previous, for: setup, at: now) { return previous }
        if let inFlight, inFlight.setup == setup { return try await inFlight.task.value }

        let task = Task {
            let fresh = try await StatusLoader.load(for: setup, previous: previous, now: now)
            // The street may have changed in the app meanwhile.
            if Store.setup == setup { Store.lastStatus = fresh }
            return fresh
        }
        inFlight = (setup, task)
        defer { if inFlight?.setup == setup { inFlight = nil } }
        return try await task.value
    }
}
