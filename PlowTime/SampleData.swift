#if DEBUG && targetEnvironment(simulator)
import Foundation

/// Opens a screen with made-up data and no network, for screenshots: launch with `-sample <screen>`. Simulator only,
/// since it replaces the saved home. The home is a block of Kings Beach, and the roads around it have the plow map's
/// own ids, so a later launch without the argument shows live data for them.
enum SampleData: String {
    /// Plowed 5 hours ago, with snow since.
    case status
    /// Plowed 30 hours ago, without weather.
    case old
    /// Two segments picked, one without a plow on record.
    case unrecorded
    /// The first launch.
    case welcome
    /// The address search, over the welcome screen.
    case search

    static let launched = UserDefaults.standard.string(forKey: "sample").flatMap(SampleData.init)

    /// Written once the screen is up (the map's tiles take a few seconds more).
    private static let readyFile = URL.cachesDirectory.appending(path: "sample-ready")

    static func clearReady() { try? FileManager.default.removeItem(at: readyFile) }
    static func markReady() { try? Data().write(to: readyFile) }

    static let layer = "mjiz4q9j-b2A25"

    var setup: Setup? {
        let picked: [String]
        switch self {
        case .status, .old: picked = ["b106"]
        case .unrecorded: picked = ["b106", "b9C"]
        case .welcome, .search: return nil
        }
        return Setup(
            home: Home(coordinate: Coordinate(latitude: 39.23832, longitude: -120.0259), label: "Kings Beach, CA"),
            sources: [DataSource(cacheLocation: "United States", publicURL: "placercounty", layers: [Self.layer])],
            segments: picked.map { SegmentRef(layer: Self.layer, id: $0) }
        )
    }

    /// The streets around the home: west, east, south and north edges, and hours since the plow.
    private static let roads: [(id: String, edges: (Double, Double, Double, Double), hours: Double?)] = [
        ("b10C", (-120.02686, -120.02470, 39.23764, 39.23785), 2),
        ("b10E", (-120.02450, -120.02193, 39.23764, 39.23785), 2.2),
        ("b104", (-120.02960, -120.02705, 39.23844, 39.23862), 9),
        ("b106", (-120.02690, -120.02478, 39.23844, 39.23862), 5.4),
        ("b108", (-120.02440, -120.02193, 39.23844, 39.23862), 5.6),
        ("bFE", (-120.02960, -120.02714, 39.23922, 39.23944), 16),
        ("b100", (-120.02680, -120.02470, 39.23922, 39.23944), 15),
        ("b96", (-120.02440, -120.02198, 39.23922, 39.23944), 40),
        ("b9C", (-120.02711, -120.02682, 39.23787, 39.23850), nil),
        ("b154", (-120.02711, -120.02682, 39.23860, 39.23921), 28),
        ("b148", (-120.02474, -120.02446, 39.23788, 39.23846), 3),
        ("b146", (-120.02474, -120.02446, 39.23867, 39.23926), 20),
    ]

    static let segments = roads.map { road in
        let (west, east, south, north) = road.edges
        let corners = [(south, west), (south, east), (north, east), (north, west), (south, west)]
        return RouteSegment(
            ref: SegmentRef(layer: layer, id: road.id),
            rings: [corners.map { Coordinate(latitude: $0.0, longitude: $0.1) }]
        )
    }

    /// One of each kind.
    static func vehicles(now: Date = .now) -> [Vehicle] {
        let positions: [(VehicleKind, Double, Double)] = [
            (.truck, 39.23775, -120.02330), (.grader, 39.23853, -120.02860), (.loader, 39.23933, -120.02590),
            (.blower, 39.23933, -120.02840), (.other, 39.23853, -120.02280),
        ]
        return positions.map { kind, latitude, longitude in
            Vehicle(
                id: "sample-\(kind.rawValue)", kind: kind,
                coordinate: Coordinate(latitude: latitude, longitude: longitude), asOf: now.addingTimeInterval(-15 * 60)
            )
        }
    }

    func serviceTimes(now: Date = .now) -> [SegmentRef: Date] {
        var times: [SegmentRef: Date] = [:]
        for road in Self.roads {
            guard let hours = road.hours else { continue }
            let isOldStreet = self == .old && road.id == "b106"
            let age = (isOldStreet ? 30 : hours) * 3600
            times[SegmentRef(layer: Self.layer, id: road.id)] = now.addingTimeInterval(-age)
        }
        return times
    }

    func status(for setup: Setup, times: [SegmentRef: Date], now: Date = .now) -> PlowStatus {
        let picked = setup.segments.compactMap { times[$0] }
        let start = Calendar.current.dateInterval(of: .hour, for: now)?.start ?? now
        let amounts: [Double] = [0, 0, 2, 6, 12, 18, 22, 15, 9, 4, 2, 0, 0, 3, 8, 11, 9, 6, 4, 3, 2, 1, 0, 0]
        let hours = amounts.enumerated().map { index, amount in
            SnowHour(start: start.addingTimeInterval(Double(index - 23) * 3600), millimeters: amount)
        }
        return PlowStatus(
            lastPlowed: picked.min(), dataAsOf: now.addingTimeInterval(-15 * 60), fetchedAt: now,
            segmentCount: setup.segments.count, unrecordedCount: setup.segments.count - picked.count,
            snow: self == .old ? nil : SnowReport(hours: hours, asOf: now), setup: setup
        )
    }
}
#endif
