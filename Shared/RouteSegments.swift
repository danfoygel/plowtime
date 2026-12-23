import Foundation

struct Coordinate: Codable, Hashable, Sendable {
    var latitude: Double
    var longitude: Double
}

/// A road segment on the plow map: its layer (the county's service group) and its id there.
struct SegmentRef: Codable, Hashable, Sendable {
    var layer: String
    var id: String
}

/// One road segment from a routes file. The county draws each segment as a thin polygon around the road; only the
/// outer rings are kept, since holes don't matter at that width.
struct RouteSegment: Identifiable, Sendable {
    let ref: SegmentRef
    let rings: [[Coordinate]]
    let minLatitude, maxLatitude, minLongitude, maxLongitude: Double

    var id: SegmentRef { ref }

    init(ref: SegmentRef, rings: [[Coordinate]]) {
        self.ref = ref
        self.rings = rings
        let points = rings.joined()
        minLatitude = points.map(\.latitude).min() ?? 0
        maxLatitude = points.map(\.latitude).max() ?? 0
        minLongitude = points.map(\.longitude).min() ?? 0
        maxLongitude = points.map(\.longitude).max() ?? 0
    }

    var center: Coordinate {
        Coordinate(latitude: (minLatitude + maxLatitude) / 2, longitude: (minLongitude + maxLongitude) / 2)
    }

    /// Metres from the point to the segment's outline, or 0 inside it. A flat-earth approximation, which is well
    /// within a metre over the few hundred metres this is used at.
    func distance(to point: Coordinate) -> Double {
        let metresPerLongitude = 111_320 * cos(point.latitude * .pi / 180)
        let metresPerLatitude = 110_540.0
        var best = Double.infinity
        for ring in rings where ring.count > 1 {
            if Self.contains(ring, point) { return 0 }
            for (a, b) in zip(ring, ring.dropFirst()) {
                let ax = (a.longitude - point.longitude) * metresPerLongitude
                let ay = (a.latitude - point.latitude) * metresPerLatitude
                let dx = (b.longitude - a.longitude) * metresPerLongitude
                let dy = (b.latitude - a.latitude) * metresPerLatitude
                let lengthSquared = dx * dx + dy * dy
                let t = lengthSquared == 0 ? 0 : max(0, min(1, -(ax * dx + ay * dy) / lengthSquared))
                best = min(best, hypot(ax + t * dx, ay + t * dy))
            }
        }
        return best
    }

    /// Whether the segment's bounding box, grown by `metres`, holds the point: a cheap filter before `distance`.
    func isRoughlyWithin(_ metres: Double, of point: Coordinate) -> Bool {
        let latitudeSlack = metres / 110_540
        let longitudeSlack = metres / (111_320 * cos(point.latitude * .pi / 180))
        return point.latitude >= minLatitude - latitudeSlack && point.latitude <= maxLatitude + latitudeSlack
            && point.longitude >= minLongitude - longitudeSlack && point.longitude <= maxLongitude + longitudeSlack
    }

    /// Even-odd point-in-polygon.
    private static func contains(_ ring: [Coordinate], _ point: Coordinate) -> Bool {
        var inside = false
        for (a, b) in zip(ring, ring.dropFirst()) where (a.latitude > point.latitude) != (b.latitude > point.latitude) {
            let crossing = (b.longitude - a.longitude) * (point.latitude - a.latitude) / (b.latitude - a.latitude)
                + a.longitude
            if point.longitude < crossing { inside.toggle() }
        }
        return inside
    }
}

extension [RouteSegment] {
    /// The segments within `metres` of the point, nearest first.
    func nearest(to point: Coordinate, within metres: Double) -> [(segment: RouteSegment, metres: Double)] {
        lazy.filter { $0.isRoughlyWithin(metres, of: point) }
            .map { (segment: $0, metres: $0.distance(to: point)) }
            .filter { $0.metres <= metres }
            .sorted { $0.metres < $1.metres }
    }
}

enum RouteSegments {
    /// Decodes a routes file: a GeoJSON FeatureCollection of Polygon (or MultiPolygon) features with an `id` property.
    static func decode(_ data: Data, layer: String) throws -> [RouteSegment] {
        try JSONDecoder().decode(FeatureCollection.self, from: data).features.compactMap { feature in
            guard let polygons = feature.geometry?.polygons, !polygons.isEmpty else { return nil }
            let rings = polygons.compactMap(\.first).map { ring in
                ring.compactMap { $0.count >= 2 ? Coordinate(latitude: $0[1], longitude: $0[0]) : nil }
            }
            return RouteSegment(ref: SegmentRef(layer: layer, id: feature.properties.id), rings: rings)
        }
    }

    private struct FeatureCollection: Decodable {
        var features: [Feature]
    }

    private struct Feature: Decodable {
        struct Properties: Decodable { var id: String }
        var geometry: Geometry?
        var properties: Properties
    }

    private struct Geometry: Decodable {
        /// Polygons, each a list of rings, each a list of [longitude, latitude].
        var polygons: [[[[Double]]]]

        enum CodingKeys: String, CodingKey { case type, coordinates }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            switch try container.decode(String.self, forKey: .type) {
            case "Polygon": polygons = [try container.decode([[[Double]]].self, forKey: .coordinates)]
            case "MultiPolygon": polygons = try container.decode([[[[Double]]]].self, forKey: .coordinates)
            default: polygons = []
            }
        }
    }
}
