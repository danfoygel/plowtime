import MapKit
import SwiftUI

/// The agencies' road segments around home, coloured like their plow maps. Tapping a segment adds it to or removes it
/// from the street.
struct SegmentMapView: View {
    let home: Home
    let segments: [RouteSegment]
    let serviceTimes: [SegmentRef: Date]
    let selected: [SegmentRef]
    let onToggle: (SegmentRef) -> Void

    @State private var position: MapCameraPosition

    init(
        home: Home, segments: [RouteSegment], serviceTimes: [SegmentRef: Date], selected: [SegmentRef],
        onToggle: @escaping (SegmentRef) -> Void
    ) {
        self.home = home
        self.segments = segments
        self.serviceTimes = serviceTimes
        self.selected = selected
        self.onToggle = onToggle
        _position = State(initialValue: .region(MKCoordinateRegion(
            center: home.coordinate.clLocation, latitudinalMeters: 700, longitudinalMeters: 700
        )))
    }

    /// Two agencies can plow the same road along the town line, so the latest pass is drawn on top, below only the
    /// picked segments.
    private var drawingOrder: [DrawnSegment] {
        let byTime = segments.sorted {
            (serviceTimes[$0.ref] ?? .distantPast) < (serviceTimes[$1.ref] ?? .distantPast)
        }
        let ordered = byTime.filter { !selected.contains($0.ref) } + byTime.filter { selected.contains($0.ref) }
        let order = ordered.map(\.ref).hashValue
        return ordered.map { DrawnSegment(id: .init(ref: $0.ref, order: order), segment: $0) }
    }

    /// MapKit stacks polygons in the order they were added, and ignores later moves. With the order in their identity,
    /// a new order adds them all again.
    private struct DrawnSegment: Identifiable {
        struct ID: Hashable {
            var ref: SegmentRef
            var order: Int
        }

        let id: ID
        let segment: RouteSegment
    }

    /// The segment nearest the point. Where several overlap, one already picked, or else the one drawn on top.
    private func segment(at point: Coordinate, within metres: Double) -> RouteSegment? {
        let hits = segments.nearest(to: point, within: metres)
        let tied = hits.prefix { $0.metres == hits[0].metres }.map(\.segment)
        return tied.first { selected.contains($0.ref) }
            ?? tied.max { (serviceTimes[$0.ref] ?? .distantPast) < (serviceTimes[$1.ref] ?? .distantPast) }
    }

    var body: some View {
        MapReader { proxy in
            Map(position: $position) {
                ForEach(drawingOrder) { drawn in
                    let segment = drawn.segment
                    let isSelected = selected.contains(segment.ref)
                    let color = ServiceBand(lastPlowed: serviceTimes[segment.ref], at: .now).color
                    ForEach(segment.rings.indices, id: \.self) { index in
                        let coordinates = segment.rings[index].map(\.clLocation)
                        // The map's polygons are already road-width, so no stroke except on picked segments.
                        if isSelected {
                            MapPolygon(coordinates: coordinates)
                                .foregroundStyle(color)
                                .stroke(.black.opacity(0.85), lineWidth: 2.5)
                        } else {
                            // Muted but opaque: overlapping colours would blend into one the legend doesn't have.
                            MapPolygon(coordinates: coordinates)
                                .foregroundStyle(color.mix(with: Color(.systemBackground), by: 0.4))
                        }
                    }
                }
                Marker(home.label, systemImage: "house.fill", coordinate: home.coordinate.clLocation)
                    .tint(.indigo)
            }
            .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
            .onTapGesture { point in
                guard let tapped = proxy.convert(point, from: .local),
                      let nearby = proxy.convert(CGPoint(x: point.x + 24, y: point.y), from: .local)
                else { return }
                // Within a fingertip of the tap, however far the map is zoomed.
                let tolerance = CLLocation(latitude: tapped.latitude, longitude: tapped.longitude)
                    .distance(from: CLLocation(latitude: nearby.latitude, longitude: nearby.longitude))
                let point = Coordinate(latitude: tapped.latitude, longitude: tapped.longitude)
                if let hit = segment(at: point, within: tolerance) {
                    onToggle(hit.ref)
                }
            }
        }
    }
}

struct MapLegend: View {
    var body: some View {
        HStack(spacing: 12) {
            ForEach([ServiceBand.within4Hours, .within12Hours, .within24Hours, .older, .unknown], id: \.self) { band in
                HStack(spacing: 4) {
                    Circle().fill(band.color).frame(width: 8, height: 8)
                    Text(band.label)
                }
            }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

extension Coordinate {
    var clLocation: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}
