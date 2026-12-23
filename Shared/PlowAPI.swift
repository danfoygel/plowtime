import Foundation

/// Placer County's "Find My Plow" map (citizeninsights.geotab.com/#/placercounty) runs on Geotab Citizen Insights.
/// Its data is public JSON, one set of files per service group, fetched through short-lived signed Google Cloud
/// Storage URLs:
/// - `<publicURL>-<category>-<group>-routes.json`: GeoJSON polygons, one per road segment, labelled only by id. Changes
///   about daily. Around 3 MB, so only the app fetches it, when the street is picked.
/// - `<publicURL>-<category>-<group>-service-times.json`: when each segment was last serviced. Around 40 KB, refreshed
///   about every 15 minutes, with plow data held back 15 minutes by the county.
/// Nothing needs an account. The category and group ids come from the agency's config, since they change if the
/// county republishes the map.
enum PlowAPI {
    static let baseURL = URL(string: "https://citizeninsights.geotab.com")!
    static let agency = "placercounty"

    /// Long enough for a slow cell connection, short enough to finish within a widget's time to return its timeline.
    static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 30
        return URLSession(configuration: configuration)
    }()

    enum Failure: LocalizedError {
        case http(Int, String)
        case noServiceGroups

        var errorDescription: String? {
            switch self {
            case .http(let code, let what): "The plow map answered \(code) for \(what)."
            case .noServiceGroups: "The plow map has no active snow removal layer right now."
            }
        }
    }

    /// The agency's config, reduced to what names the data files.
    struct Config: Decodable, Sendable {
        var cacheLocation: String
        var publicURL: String
        var serviceCategories: [Category]

        struct Category: Decodable, Sendable {
            var id: String
            var active: Bool?
            var serviceGroups: [Group]
        }

        struct Group: Decodable, Sendable {
            var id: String
            var active: Bool?
        }

        var source: DataSource {
            let layers = serviceCategories.filter { $0.active != false }.flatMap { category in
                category.serviceGroups.filter { $0.active != false }.map { "\(category.id)-\($0.id)" }
            }
            return DataSource(cacheLocation: cacheLocation, publicURL: publicURL, layers: layers)
        }
    }

    static func fetchSource() async throws -> DataSource {
        let data = try await get(baseURL.appending(path: "config").appending(path: agency), what: "its settings")
        let source = try JSONDecoder().decode(Config.self, from: data).source
        guard !source.layers.isEmpty else { throw Failure.noServiceGroups }
        return source
    }

    static func serviceTimes(layer: String, in source: DataSource) async throws -> ServiceTimes {
        let data = try await file(source.fileName(layer: layer, kind: "service-times"), in: source)
        return try ServiceTimes.decode(data)
    }

    static func routes(layer: String, in source: DataSource) async throws -> Data {
        try await file(source.fileName(layer: layer, kind: "routes"), in: source)
    }

    /// A data file: first its signed URL from Citizen Insights (valid about 30 minutes), then the file itself.
    static func file(_ name: String, in source: DataSource) async throws -> Data {
        struct Signed: Decodable { var url: URL }
        let signer = baseURL.appending(path: "urlForFileFromBucket").appending(path: source.cacheLocation)
            .appending(path: name)
        let signed = try JSONDecoder().decode(Signed.self, from: try await get(signer, what: name))
        return try await get(signed.url, what: name)
    }

    private static func get(_ url: URL, what: String) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        if let http = response as? HTTPURLResponse, !(200 ..< 300).contains(http.statusCode) {
            throw Failure.http(http.statusCode, what)
        }
        return data
    }
}

/// Where an agency's files are: the bucket region, the agency's name in file names, and one layer per active
/// category and service group (`mjiz4q9j-b2A25` for Placer County's snow removal).
struct DataSource: Codable, Hashable, Sendable {
    var cacheLocation: String
    var publicURL: String
    var layers: [String]

    func fileName(layer: String, kind: String) -> String { "\(publicURL)-\(layer)-\(kind).json" }
}

/// When each segment was last serviced, and when the county generated the file.
struct ServiceTimes: Sendable {
    var asOf: Date?
    var times: [String: Date]

    static func decode(_ data: Data) throws -> ServiceTimes {
        struct File: Decodable {
            struct Metadata: Decodable { var dateTime: String? }
            var metadata: Metadata?
            var serviceTimes: [String: String]
        }
        let file = try JSONDecoder().decode(File.self, from: data)
        return ServiceTimes(
            asOf: file.metadata?.dateTime.flatMap(parseDate),
            times: file.serviceTimes.compactMapValues(parseDate)
        )
    }

    /// The files' timestamps are ISO 8601 in UTC, usually with milliseconds (`2026-12-22T19:06:54.813Z`).
    static func parseDate(_ string: String) -> Date? {
        (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(string))
            ?? (try? Date.ISO8601FormatStyle().parse(string))
    }
}
