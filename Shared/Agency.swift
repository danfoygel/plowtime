import Foundation

/// A public works agency whose plow map PlowTime reads. They all run on Geotab Citizen Insights, so only the names and
/// the area differ.
struct Agency: Hashable, Sendable {
    /// The agency's name on Citizen Insights: its config's path and the start of its file names.
    let id: String
    let name: String
    /// What the agency calls its map.
    let mapName: String
    /// Caveats that only apply to this agency's data.
    let note: String?
    /// Generously around everything the agency plows, so a home only downloads maps that might have its street.
    let latitudes: ClosedRange<Double>
    let longitudes: ClosedRange<Double>

    static let placerCounty = Agency(
        id: "placercounty", name: "Placer County", mapName: "Find My Plow",
        note: "Not every county vehicle reports yet.",
        latitudes: 38.70 ... 39.35, longitudes: -121.50 ... -119.98
    )
    static let truckee = Agency(
        id: "truckee", name: "the Town of Truckee", mapName: "Where's My Plow", note: nil,
        latitudes: 39.27 ... 39.43, longitudes: -120.36 ... -120.02
    )
    static let all = [placerCounty, truckee]

    /// The agency a saved setup's files came from.
    init?(source: DataSource) {
        guard let agency = Self.all.first(where: { $0.id == source.publicURL }) else { return nil }
        self = agency
    }

    private init(
        id: String, name: String, mapName: String, note: String?, latitudes: ClosedRange<Double>,
        longitudes: ClosedRange<Double>
    ) {
        self.id = id
        self.name = name
        self.mapName = mapName
        self.note = note
        self.latitudes = latitudes
        self.longitudes = longitudes
    }

    /// The agencies that might plow the point. Several near the Truckee town line, which is also the county line.
    static func candidates(for point: Coordinate) -> [Agency] {
        all.filter { $0.latitudes.contains(point.latitude) && $0.longitudes.contains(point.longitude) }
    }
}

/// One agency's road segments.
struct PlowMap: Sendable {
    var source: DataSource
    var segments: [RouteSegment]
}

extension [PlowMap] {
    /// The map with the road nearest the point, or the first map when none has a road within `metres`.
    func best(for point: Coordinate, within metres: Double) -> PlowMap? {
        let nearest = compactMap { map in
            map.segments.nearest(to: point, within: metres).first.map { (map: map, metres: $0.metres) }
        }
        return nearest.min { $0.metres < $1.metres }?.map ?? first
    }
}
