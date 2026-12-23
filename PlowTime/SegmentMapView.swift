import MapKit
import SwiftUI

/// The county's road segments around home, coloured like the plow map. Tapping a segment adds it to or removes it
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

    var body: some View {
        MapReader { proxy in
            Map(position: $position) {
                ForEach(segments) { segment in
                    let isSelected = selected.contains(segment.ref)
                    let color = ServiceBand(lastPlowed: serviceTimes[segment.ref], at: .now).color
                    ForEach(segment.rings.indices, id: \.self) { index in
                        let coordinates = segment.rings[index].map(\.clLocation)
                        // The county's polygons are already road-width, so no stroke except on picked segments.
                        if isSelected {
                            MapPolygon(coordinates: coordinates)
                                .foregroundStyle(color)
                                .stroke(.black.opacity(0.85), lineWidth: 2.5)
                        } else {
                            MapPolygon(coordinates: coordinates)
                                .foregroundStyle(color.opacity(0.45))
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
                if let hit = segments.nearest(to: point, within: tolerance).first {
                    onToggle(hit.segment.ref)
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
