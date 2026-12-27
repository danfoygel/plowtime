import MapKit
import SwiftUI

/// All of the agencies' road segments, starting around home, coloured like their plow maps. Tapping a segment adds it to
/// or removes it from the street.
///
/// MapKit's own view rather than SwiftUI's `Map`, which makes a shape per segment and stalls for seconds with the
/// thousands here. This one draws a single shape per colour.
struct SegmentMapView: UIViewRepresentable {
    let home: Home
    let segments: [RouteSegment]
    let serviceTimes: [SegmentRef: Date]
    let vehicles: [Vehicle]
    let selected: [SegmentRef]
    let onToggle: (SegmentRef) -> Void
    /// Called with the area shown each time the map comes to rest.
    let onMove: (MapArea) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        let configuration = MKStandardMapConfiguration(emphasisStyle: .muted)
        configuration.pointOfInterestFilter = .excludingAll
        map.preferredConfiguration = configuration
        map.delegate = context.coordinator
        map.region = MKCoordinateRegion(
            center: home.coordinate.clLocation, latitudinalMeters: 700, longitudinalMeters: 700
        )
        let marker = MKPointAnnotation()
        marker.coordinate = home.coordinate.clLocation
        marker.title = home.label
        map.addAnnotation(marker)
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped))
        // MapKit zooms on a double tap, which shouldn't also pick a road. This one does nothing but hold back `tap`.
        let doubleTap = UITapGestureRecognizer()
        doubleTap.numberOfTapsRequired = 2
        doubleTap.delegate = context.coordinator
        tap.require(toFail: doubleTap)
        map.addGestureRecognizer(doubleTap)
        map.addGestureRecognizer(tap)
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        context.coordinator.view = self
        context.coordinator.draw(on: map, colorScheme: context.environment.colorScheme)
        context.coordinator.drawVehicles(on: map)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: MKMapView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }

    /// The segment nearest the point. Where several overlap, one already picked, or else the latest plowed.
    private func segment(at point: Coordinate, within metres: Double) -> RouteSegment? {
        let hits = segments.nearest(to: point, within: metres)
        let tied = hits.prefix { $0.metres == hits[0].metres }.map(\.segment)
        return tied.first { selected.contains($0.ref) }
            ?? tied.max { (serviceTimes[$0.ref] ?? .distantPast) < (serviceTimes[$1.ref] ?? .distantPast) }
    }

    /// Segments drawn as one shape in one colour.
    private final class Roads: MKMultiPolygon {
        var fill = UIColor.gray
        var isPicked = false

        convenience init(_ segments: [RouteSegment], fill: UIColor, isPicked: Bool = false) {
            self.init(segments.flatMap(\.rings).map { ring in
                MKPolygon(coordinates: ring.map(\.clLocation), count: ring.count)
            })
            self.fill = fill
            self.isPicked = isPicked
        }
    }

    private final class VehicleAnnotation: NSObject, MKAnnotation {
        private(set) var vehicle: Vehicle
        // MapKit observes these, so a vehicle can move with its label open.
        @objc dynamic private(set) var coordinate: CLLocationCoordinate2D
        @objc dynamic private(set) var subtitle: String?
        var title: String? { vehicle.kind.label }

        init(_ vehicle: Vehicle) {
            self.vehicle = vehicle
            coordinate = vehicle.coordinate.clLocation
            subtitle = Self.subtitle(for: vehicle)
        }

        func update(to vehicle: Vehicle) {
            self.vehicle = vehicle
            coordinate = vehicle.coordinate.clLocation
            subtitle = Self.subtitle(for: vehicle)
        }

        private static func subtitle(for vehicle: Vehicle) -> String {
            "Here at \(vehicle.asOf.formatted(date: .omitted, time: .shortened))"
        }
    }

    @MainActor
    final class Coordinator: NSObject, MKMapViewDelegate, UIGestureRecognizerDelegate {
        var view: SegmentMapView

        /// What an overlay shows, to replace only those that change.
        private struct Drawn: Equatable {
            var refs: [SegmentRef]
            var band: ServiceBand
            var colorScheme: ColorScheme
        }

        /// Two agencies can plow the same road along the town line, so the latest pass goes on top.
        private static let bottomToTop: [ServiceBand] = [
            .unknown, .older, .within24Hours, .within12Hours, .within4Hours,
        ]
        private var roads: [ServiceBand: (drawn: Drawn, overlay: Roads)] = [:]
        private var picked: (drawn: [Drawn], overlays: [Roads]) = ([], [])

        init(_ view: SegmentMapView) { self.view = view }

        func draw(on map: MKMapView, colorScheme: ColorScheme) {
            let now = Date.now
            func band(of segment: RouteSegment) -> ServiceBand {
                ServiceBand(lastPlowed: view.serviceTimes[segment.ref], at: now)
            }
            let byBand = Dictionary(grouping: view.segments, by: band)
            var index = 0
            for band in Self.bottomToTop {
                let old = roads[band]
                let segments = byBand[band] ?? []
                let drawn = Drawn(refs: segments.map(\.ref), band: band, colorScheme: colorScheme)
                if old?.drawn != drawn {
                    roads[band] = nil
                    if !segments.isEmpty {
                        // Muted but opaque: overlapping colours would blend into one the legend doesn't have.
                        let color = band.color.mix(with: Color(.systemBackground), by: 0.4)
                        let overlay = Roads(segments, fill: color.resolved(in: colorScheme))
                        map.insertOverlay(overlay, at: index, level: .aboveRoads)
                        roads[band] = (drawn, overlay)
                    }
                    if let old { map.removeOverlay(old.overlay) }
                }
                if roads[band] != nil { index += 1 }
            }

            let selected = Set(view.selected)
            let segments = view.segments.filter { selected.contains($0.ref) }
            let drawn = segments.map { Drawn(refs: [$0.ref], band: band(of: $0), colorScheme: colorScheme) }
            if picked.drawn != drawn {
                let overlays = segments.map {
                    Roads([$0], fill: band(of: $0).color.resolved(in: colorScheme), isPicked: true)
                }
                map.addOverlays(overlays, level: .aboveRoads)
                map.removeOverlays(picked.overlays)
                picked = (drawn, overlays)
            }
        }

        func drawVehicles(on map: MKMapView) {
            var new = Dictionary(view.vehicles.map { ($0.id, $0) }) { $1 }
            var gone: [VehicleAnnotation] = []
            for annotation in map.annotations.compactMap({ $0 as? VehicleAnnotation }) {
                // A new kind needs a new icon, so it's added afresh.
                if let vehicle = new[annotation.vehicle.id], vehicle.kind == annotation.vehicle.kind {
                    if vehicle != annotation.vehicle { annotation.update(to: vehicle) }
                    new[vehicle.id] = nil
                } else {
                    gone.append(annotation)
                }
            }
            if !gone.isEmpty { map.removeAnnotations(gone) }
            if !new.isEmpty { map.addAnnotations(new.values.map(VehicleAnnotation.init)) }
        }

        func mapView(_ map: MKMapView, rendererFor overlay: any MKOverlay) -> MKOverlayRenderer {
            guard let roads = overlay as? Roads else { return MKOverlayRenderer(overlay: overlay) }
            // The agencies' polygons are road-width, so a thin stroke in the same colour keeps them visible from afar.
            let renderer = MKMultiPolygonRenderer(multiPolygon: roads)
            renderer.fillColor = roads.fill
            renderer.strokeColor = roads.isPicked ? .black.withAlphaComponent(0.85) : roads.fill
            renderer.lineWidth = roads.isPicked ? 2.5 : 1.5
            return renderer
        }

        func mapView(_ map: MKMapView, viewFor annotation: any MKAnnotation) -> MKAnnotationView? {
            if let vehicle = (annotation as? VehicleAnnotation)?.vehicle {
                let icon = MKAnnotationView(annotation: annotation, reuseIdentifier: nil)
                icon.image = UIImage(named: vehicle.kind.imageName)
                icon.canShowCallout = true
                return icon
            }
            let marker = MKMarkerAnnotationView(annotation: annotation, reuseIdentifier: nil)
            marker.glyphImage = UIImage(systemName: "house.fill")
            marker.markerTintColor = .systemIndigo
            marker.titleVisibility = .visible
            // Leaves taps on it to the roads underneath.
            marker.isEnabled = false
            return marker
        }

        func mapView(_ map: MKMapView, regionDidChangeAnimated animated: Bool) {
            let (center, span) = (map.region.center, map.region.span)
            view.onMove(MapArea(
                latitudes: center.latitude - span.latitudeDelta / 2 ... center.latitude + span.latitudeDelta / 2,
                longitudes: center.longitude - span.longitudeDelta / 2 ... center.longitude + span.longitudeDelta / 2
            ))
        }

        /// Lets MapKit's own double tap work alongside.
        func gestureRecognizer(
            _ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool { true }

        @objc func tapped(_ tap: UITapGestureRecognizer) {
            guard let map = tap.view as? MKMapView else { return }
            let point = tap.location(in: map)
            // A tap on a vehicle shows what it is, rather than picking the road under it.
            var hit = map.hitTest(point, with: nil)
            while let current = hit {
                if (current as? MKAnnotationView)?.annotation is VehicleAnnotation { return }
                hit = current.superview
            }
            let tapped = map.convert(point, toCoordinateFrom: map)
            let nearby = map.convert(CGPoint(x: point.x + 24, y: point.y), toCoordinateFrom: map)
            // Within a fingertip of the tap, however far the map is zoomed.
            let tolerance = CLLocation(latitude: tapped.latitude, longitude: tapped.longitude)
                .distance(from: CLLocation(latitude: nearby.latitude, longitude: nearby.longitude))
            let coordinate = Coordinate(latitude: tapped.latitude, longitude: tapped.longitude)
            if let hit = view.segment(at: coordinate, within: tolerance) { view.onToggle(hit.ref) }
        }
    }
}

private extension Color {
    func resolved(in colorScheme: ColorScheme) -> UIColor {
        var environment = EnvironmentValues()
        environment.colorScheme = colorScheme
        return UIColor(cgColor: resolve(in: environment).cgColor)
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
