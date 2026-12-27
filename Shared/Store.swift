import Foundation

struct Home: Codable, Hashable, Sendable {
    var coordinate: Coordinate
    var label: String
}

/// What the app sets up and the widget reads: where home is, where the files of the agencies plowing around it are, and
/// which road segments count as the street. The segments can be a mix of agencies'.
struct Setup: Codable, Equatable, Sendable {
    var home: Home
    var sources: [DataSource]
    var segments: [SegmentRef]

    /// Whether any of the street is on this source's map.
    func picks(from source: DataSource) -> Bool {
        segments.contains { source.layers.contains($0.layer) }
    }
}

extension Setup {
    private enum LegacyKeys: String, CodingKey { case source }

    /// Also reads setups saved when a home had a single agency, as `source`.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        home = try container.decode(Home.self, forKey: .home)
        segments = try container.decode([SegmentRef].self, forKey: .segments)
        sources = try container.decodeIfPresent([DataSource].self, forKey: .sources)
            ?? [decoder.container(keyedBy: LegacyKeys.self).decode(DataSource.self, forKey: .source)]
    }
}

/// The app group's defaults, shared by the app and the widgets. Small JSON values only.
enum Store {
    static let appGroup = "group.com.danfoygel.plowtime"

    static var defaults: UserDefaults { UserDefaults(suiteName: appGroup) ?? .standard }

    static var setup: Setup? {
        get { read("setup") }
        set { write(newValue, "setup") }
    }

    /// The last status either the app or a widget loaded, shown when a fetch fails.
    static var lastStatus: PlowStatus? {
        get { read("lastStatus") }
        set { write(newValue, "lastStatus") }
    }

    private static func read<T: Decodable>(_ key: String) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private static func write<T: Encodable>(_ value: T?, _ key: String) {
        if let value, let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }
}
