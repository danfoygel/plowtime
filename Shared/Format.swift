import Foundation

enum Format {
    /// A compact age: "45m", "3h 20m", "20h", "3d".
    static func age(_ interval: TimeInterval) -> String {
        let minutes = max(0, Int(interval / 60))
        switch minutes {
        case ..<60: return "\(minutes)m"
        case ..<600: return minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(minutes % 60)m"
        case ..<(48 * 60): return "\(minutes / 60)h"
        default: return "\(minutes / (24 * 60))d"
        }
    }

    /// A coarser age for tight spaces: "45m", "5h", "3d".
    static func shortAge(_ interval: TimeInterval) -> String {
        let minutes = max(0, Int(interval / 60))
        switch minutes {
        case ..<60: return "\(minutes)m"
        case ..<(48 * 60): return "\(minutes / 60)h"
        default: return "\(minutes / (24 * 60))d"
        }
    }

    static func shortAge(since date: Date?, at now: Date) -> String {
        date.map { shortAge(now.timeIntervalSince($0)) } ?? "—"
    }

    static func age(since date: Date?, at now: Date) -> String {
        date.map { age(now.timeIntervalSince($0)) } ?? "—"
    }

    /// Below this, call it no new snow: under 0.05 in, which would round to 0.0 in.
    static let traceMillimeters = 1.27

    /// Snow in the locale's snowfall unit (inches in the US, centimetres elsewhere), to a tenth.
    static func snow(_ millimeters: Double) -> String {
        Measurement(value: millimeters, unit: UnitLength.millimeters).formatted(
            .measurement(width: .abbreviated, usage: .snowfall, numberFormatStyle: .number.precision(.fractionLength(0 ... 1)))
        )
    }

    /// Which picked segments the status leaves out for lack of a plow on record. Nil when none are, or all are:
    /// then the status itself says there's no plow on record.
    static func leftOutNote(_ status: PlowStatus) -> String? {
        let count = status.unrecordedCount
        guard count > 0, count < status.segmentCount else { return nil }
        return "\(count) of the \(status.segmentCount) segments picked "
            + (count == 1 ? "has no plow on record, so it's left out." : "have no plow on record, so they're left out.")
    }

    /// "4.2 in since", "No new snow", "4.2+ in since" when the weather doesn't reach back to the plow.
    static func snowSince(_ status: PlowStatus) -> String? {
        guard let millimeters = status.snowSincePlow else { return nil }
        if millimeters < traceMillimeters { return status.snowCoversPlow ? "No new snow" : "No snow this week" }
        let amount = snow(millimeters)
        return status.snowCoversPlow ? "\(amount) since" : "\(amount)+ since"
    }

    /// "Tue 11:06 AM" this week, "Dec 12, 11:06 AM" before.
    static func plowTime(_ date: Date, now: Date = .now) -> String {
        if now.timeIntervalSince(date) < 6 * 24 * 3600 {
            return date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
        }
        return date.formatted(.dateTime.month(.abbreviated).day().hour().minute())
    }
}
