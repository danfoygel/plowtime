import Foundation
import os
import SwiftUI

let log = Logger(subsystem: "com.danfoygel.plowtime", category: "status")

/// What the widget shows: when the picked street was last plowed, and how much snow has fallen there since.
struct PlowStatus: Codable, Equatable, Sendable {
    /// The oldest service time among the picked segments that have one, so that everything picked has been plowed
    /// at least since then. Nil when none has a service time on record.
    var lastPlowed: Date?
    /// When the agency generated its service times.
    var dataAsOf: Date?
    var fetchedAt: Date
    var segmentCount: Int
    /// Picked segments the agency has no service time for (Placer County has none for about a third of its segments).
    var unrecordedCount: Int
    var snow: SnowReport?
    /// What this is the status of, so it's only used again for the same street.
    var setup: Setup?

    /// Millimetres of snow since the plow; nil without a plow time or weather.
    var snowSincePlow: Double? {
        guard let lastPlowed, let snow else { return nil }
        return snow.millimeters(from: lastPlowed, to: snow.asOf)
    }

    /// Whether the weather reaches back to the plow; when not, `snowSincePlow` is a lower bound.
    var snowCoversPlow: Bool {
        guard let lastPlowed, let snow else { return false }
        return snow.covers(lastPlowed)
    }

    func band(at date: Date = .now) -> ServiceBand { ServiceBand(lastPlowed: lastPlowed, at: date) }
}

/// The plow map's legend: how long ago a segment was serviced, with the map's colours.
enum ServiceBand: CaseIterable, Sendable {
    case within4Hours, within12Hours, within24Hours, older, unknown

    init(lastPlowed: Date?, at date: Date) {
        guard let lastPlowed else { self = .unknown; return }
        let hours = date.timeIntervalSince(lastPlowed) / 3600
        self = hours < 4 ? .within4Hours : hours < 12 ? .within12Hours : hours < 24 ? .within24Hours : .older
    }

    /// The map's dark-style colours.
    var color: Color {
        switch self {
        case .within4Hours: Color(red: 0x5F / 255, green: 0xD3 / 255, blue: 0x5F / 255)
        case .within12Hours: Color(red: 0xF5 / 255, green: 0xC0 / 255, blue: 0x43 / 255)
        case .within24Hours: Color(red: 0xEA / 255, green: 0x60 / 255, blue: 0x5B / 255)
        case .older: Color(red: 0x51 / 255, green: 0xA6 / 255, blue: 0xE1 / 255)
        case .unknown: .gray
        }
    }

    var label: String {
        switch self {
        case .within4Hours: "< 4h"
        case .within12Hours: "4–12h"
        case .within24Hours: "12–24h"
        case .older: "> 24h"
        case .unknown: "No record"
        }
    }
}

enum StatusLoader {
    /// Service times for every layer the picked segments are on, keyed by segment.
    static func serviceTimes(layers: Set<String>, in source: DataSource) async throws
        -> (times: [SegmentRef: Date], asOf: Date?)
    {
        try await withThrowingTaskGroup(of: (String, ServiceTimes).self) { group in
            for layer in layers {
                group.addTask { (layer, try await PlowAPI.serviceTimes(layer: layer, in: source)) }
            }
            var times: [SegmentRef: Date] = [:]
            var asOf: Date?
            for try await (layer, file) in group {
                for (id, date) in file.times { times[SegmentRef(layer: layer, id: id)] = date }
                if let fileDate = file.asOf { asOf = min(asOf ?? fileDate, fileDate) }
            }
            return (times, asOf)
        }
    }

    /// The status from service times already fetched, plus the weather. When the weather fails, the previous
    /// status's weather is kept if it was for the same plow, so a widget doesn't lose its snowfall to a blip.
    static func status(
        for setup: Setup, times: [SegmentRef: Date], asOf: Date?, previous: PlowStatus?, now: Date = .now
    ) async -> PlowStatus {
        let picked = setup.segments.compactMap { times[$0] }
        var status = PlowStatus(
            lastPlowed: picked.min(), dataAsOf: asOf, fetchedAt: now, segmentCount: setup.segments.count,
            unrecordedCount: setup.segments.count - picked.count, setup: setup
        )
        do {
            status.snow = try await Snowfall.fetch(at: setup.home.coordinate, since: status.lastPlowed, now: now)
        } catch {
            log.error("Snowfall failed: \(error, privacy: .public)")
            if let previous, previous.lastPlowed == status.lastPlowed, let snow = previous.snow,
               now.timeIntervalSince(snow.asOf) < 6 * 3600
            {
                status.snow = snow
            }
        }
        return status
    }

    static func load(for setup: Setup, previous: PlowStatus?, now: Date = .now) async throws -> PlowStatus {
        let (times, asOf) = try await serviceTimes(layers: Set(setup.segments.map(\.layer)), in: setup.source)
        return await status(for: setup, times: times, asOf: asOf, previous: previous, now: now)
    }
}
