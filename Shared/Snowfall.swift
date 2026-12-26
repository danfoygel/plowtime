import CoreLocation
import Foundation
import WeatherKit

/// One hour of snowfall, as snow depth (not its water), from WeatherKit's hourly history and forecast.
struct SnowHour: Codable, Hashable, Sendable {
    var start: Date
    var millimeters: Double
    /// The chance of any precipitation, 0 to 1. Nil in statuses saved before this was kept.
    var precipitationChance: Double?

    var end: Date { start.addingTimeInterval(3600) }
}

/// Hourly snowfall at home, from far enough back to cover the last plow and the last day, to half a day ahead.
struct SnowReport: Codable, Equatable, Sendable {
    var hours: [SnowHour]
    var asOf: Date

    /// Where the hours start; snow before this isn't known.
    var coverageStart: Date? { hours.first?.start }

    /// Millimetres of snow between the two times. Hours that straddle either end count in proportion, so the hour the
    /// plow came through counts only after it, and the current hour (whose amount is WeatherKit's estimate for the
    /// whole hour) only up to now.
    func millimeters(from start: Date, to end: Date) -> Double {
        hours.reduce(0) { total, hour in
            let overlap = min(hour.end, end).timeIntervalSince(max(hour.start, start))
            return overlap > 0 ? total + hour.millimeters * overlap / 3600 : total
        }
    }

    /// Whether the hours reach back to the time; when they don't, an amount since then is a lower bound.
    func covers(_ date: Date) -> Bool { coverageStart.map { $0 <= date } ?? false }
}

enum Snowfall {
    /// How far back to ask for. A street not plowed in a week reads as "a week or more", and the cap keeps the
    /// request small.
    static let maxLookback: TimeInterval = 7 * 24 * 3600

    /// At least the last day, for the widget's chart, even when the plow came more recently.
    static let minLookback: TimeInterval = 24 * 3600

    /// How far ahead to ask for, so widgets can tell whether snow is coming before their next refresh.
    /// Beyond the longest interval, since WidgetKit may refresh late.
    static let lookahead: TimeInterval = 14 * 3600

    static func fetch(at home: Coordinate, since: Date?, now: Date = .now) async throws -> SnowReport {
        let calendar = Calendar(identifier: .gregorian)
        let wanted = min(since ?? now, now.addingTimeInterval(-minLookback))
        let earliest = max(wanted, now.addingTimeInterval(-maxLookback))
        let start = calendar.dateInterval(of: .hour, for: earliest)?.start ?? earliest
        let latest = now.addingTimeInterval(lookahead)
        let end = calendar.dateInterval(of: .hour, for: latest)?.end ?? latest
        let hourly = try await WeatherService.shared.weather(
            for: CLLocation(latitude: home.latitude, longitude: home.longitude),
            including: .hourly(startDate: start, endDate: end)
        )
        let hours = hourly.forecast.map {
            SnowHour(
                start: $0.date, millimeters: max(0, $0.snowfallAmount.converted(to: .millimeters).value),
                precipitationChance: $0.precipitationChance
            )
        }
        return SnowReport(hours: hours, asOf: now)
    }
}
