import CoreLocation
import MapKit
import Observation

/// Address suggestions as the user types, biased to Placer County and Truckee.
@MainActor @Observable
final class LocationSearch: NSObject, @preconcurrency MKLocalSearchCompleterDelegate {
    var query = "" {
        didSet { completer.queryFragment = query }
    }

    private(set) var results: [MKLocalSearchCompletion] = []

    private let completer = MKLocalSearchCompleter()

    /// Placer County and Truckee, from Roseville up to Lake Tahoe.
    static let region = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 39.06, longitude: -120.75),
        span: MKCoordinateSpan(latitudeDelta: 0.8, longitudeDelta: 1.6)
    )

    override init() {
        super.init()
        completer.delegate = self
        completer.region = Self.region
        completer.resultTypes = .address
    }

    // The completer calls back on the main thread.
    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        results = completer.results
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: any Error) {
        results = []
    }

    /// The suggestion's location.
    static func home(for completion: MKLocalSearchCompletion) async throws -> Home? {
        let response = try await MKLocalSearch(request: MKLocalSearch.Request(completion: completion)).start()
        guard let item = response.mapItems.first else { return nil }
        let coordinate = item.location.coordinate
        return Home(
            coordinate: Coordinate(latitude: coordinate.latitude, longitude: coordinate.longitude),
            label: completion.title
        )
    }

    /// The phone's current location, asking for permission if needed.
    static func currentHome() async throws -> Home? {
        let session = CLServiceSession(authorization: .whenInUse)
        defer { session.invalidate() }
        for try await update in CLLocationUpdate.liveUpdates() {
            if update.authorizationDenied || update.authorizationDeniedGlobally { return nil }
            if let location = update.location, location.horizontalAccuracy < 100 {
                return Home(
                    coordinate: Coordinate(
                        latitude: location.coordinate.latitude, longitude: location.coordinate.longitude
                    ),
                    label: "Current Location"
                )
            }
        }
        return nil
    }
}
