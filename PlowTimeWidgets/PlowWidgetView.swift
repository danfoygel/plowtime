import Charts
import SwiftUI
import WidgetKit

struct PlowWidgetView: View {
    let entry: PlowEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if entry.state == .notSetUp {
                notSetUp
            } else {
                switch family {
                case .systemMedium: MediumView(entry: entry)
                case .accessoryRectangular: RectangularView(entry: entry)
                case .accessoryCircular: CircularView(entry: entry)
                case .accessoryInline: InlineView(entry: entry)
                default: SmallView(entry: entry)
                }
            }
        }
        .containerBackground(for: .widget) { background }
    }

    @ViewBuilder private var background: some View {
        if family == .systemSmall || family == .systemMedium {
            LinearGradient(
                colors: [Color(red: 0.10, green: 0.16, blue: 0.30), Color(red: 0.16, green: 0.30, blue: 0.50)],
                startPoint: .top, endPoint: .bottom
            )
        } else {
            Color.clear
        }
    }

    @ViewBuilder private var notSetUp: some View {
        switch family {
        case .accessoryInline: Label("Set up Plow Time", systemImage: "snowflake.road.lane")
        case .accessoryCircular: Image(systemName: "snowflake.road.lane").font(.title2)
        default:
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: "snowflake.road.lane").font(.title2)
                Text("Open Truckee Plow Time to pick your street.").font(.callout.weight(.medium))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

/// "Plowed" over a big coloured age.
private struct AgeBlock: View {
    let entry: PlowEntry
    var size: CGFloat = 34

    var body: some View {
        let status = entry.status
        VStack(alignment: .leading, spacing: 0) {
            Label("Plowed", systemImage: "snowflake.road.lane")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.75))
            if let lastPlowed = status?.lastPlowed {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(Format.age(since: lastPlowed, at: entry.date))
                        .font(.system(size: size, weight: .bold, design: .rounded))
                        .foregroundStyle(status?.band(at: entry.date).color ?? .white)
                    Text("ago").font(.callout.weight(.semibold)).foregroundStyle(.white.opacity(0.75))
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            } else {
                Text(status == nil ? "—" : "No record")
                    .font(.system(size: size * 0.7, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
            }
        }
    }
}

private struct SnowLine: View {
    let status: PlowStatus?

    var body: some View {
        if let status, let text = Format.snowSince(status) {
            Label(text, systemImage: "snowflake")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }
}

/// Apple Weather's mark (its logo character, then "Weather"), which WeatherKit requires where its data shows.
private let appleWeather = "\u{F8FF} Weather"

private struct Footnote: View {
    let entry: PlowEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let time = entry.status?.fetchedAt.formatted(date: .omitted, time: .shortened) ?? ""
        let isStale = entry.state == .stale
        // The medium widget credits Apple Weather under its chart; the small one has only this line for it.
        Text(family == .systemSmall
            ? "\(appleWeather) · \(isStale ? "Offline " : "")\(time)"
            : isStale ? "Offline · \(time)" : "Updated \(time)")
            .font(.caption2)
            .foregroundStyle(.white.opacity(0.55))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

private struct SmallView: View {
    let entry: PlowEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            AgeBlock(entry: entry)
            if let lastPlowed = entry.status?.lastPlowed {
                Text(Format.plowTime(lastPlowed, now: entry.date))
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.75))
            }
            Spacer(minLength: 0)
            SnowLine(status: entry.status)
            Footnote(entry: entry)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

private struct MediumView: View {
    let entry: PlowEntry

    var body: some View {
        HStack(spacing: 14) {
            SmallView(entry: entry)
                .frame(maxWidth: 150)
            VStack(alignment: .leading, spacing: 4) {
                Text("Snow, last 24 hrs")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.75))
                SnowChart(entry: entry)
                Text(appleWeather)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
    }
}

/// Hourly snowfall over the last day, with a line where the plow came through.
private struct SnowChart: View {
    let entry: PlowEntry

    var body: some View {
        let start = entry.date.addingTimeInterval(-24 * 3600)
        let hours = (entry.status?.snow?.hours ?? []).filter { $0.end > start && $0.start <= entry.date }
        Chart {
            ForEach(hours, id: \.start) { hour in
                BarMark(
                    x: .value("Hour", hour.start, unit: .hour),
                    y: .value("Snow", hour.millimeters)
                )
                .foregroundStyle(.white.opacity(0.85))
            }
            if let lastPlowed = entry.status?.lastPlowed, lastPlowed > start {
                RuleMark(x: .value("Plowed", lastPlowed))
                    .foregroundStyle(entry.status?.band(at: entry.date).color ?? .white)
                    .lineStyle(StrokeStyle(lineWidth: 2))
                    .annotation(position: .top, alignment: .leading, spacing: 0) {
                        Image(systemName: "snowflake.road.lane")
                            .font(.system(size: 9))
                            .foregroundStyle(.white)
                    }
            }
        }
        .chartXScale(domain: start ... entry.date)
        .chartYScale(domain: 0 ... max(5, hours.map(\.millimeters).max() ?? 0))
        .chartXAxis {
            AxisMarks(values: .stride(by: .hour, count: 6)) { _ in
                AxisGridLine().foregroundStyle(.white.opacity(0.15))
                AxisValueLabel(format: .dateTime.hour(.defaultDigits(amPM: .narrow)))
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
        .chartYAxis(.hidden)
        .overlay {
            if hours.isEmpty {
                Text("No weather yet").font(.caption).foregroundStyle(.white.opacity(0.6))
            } else if hours.allSatisfy({ $0.millimeters < 0.5 }) {
                Text("No snow").font(.caption).foregroundStyle(.white.opacity(0.6))
            }
        }
    }
}

private struct RectangularView: View {
    let entry: PlowEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Label {
                Text(entry.status?.lastPlowed.map { "Plowed \(Format.shortAge(since: $0, at: entry.date)) ago" } ?? "No plow record")
            } icon: {
                Image(systemName: "snowflake.road.lane")
            }
            .font(.headline)
            .widgetAccentable()
            if let status = entry.status, let snow = Format.snowSince(status) {
                Text(snow)
            }
            if let lastPlowed = entry.status?.lastPlowed {
                Text(Format.plowTime(lastPlowed, now: entry.date)).foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct CircularView: View {
    let entry: PlowEntry

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Image(systemName: "snowflake.road.lane").font(.system(size: 13)).widgetAccentable()
                Text(Format.shortAge(since: entry.status?.lastPlowed, at: entry.date))
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
            }
            .padding(4)
        }
    }
}

private struct InlineView: View {
    let entry: PlowEntry

    var body: some View {
        let age = entry.status?.lastPlowed.map { "Plowed \(Format.shortAge(since: $0, at: entry.date)) ago" } ?? "No plow record"
        let snow = entry.status?.snowSincePlow.map { $0 >= Format.traceMillimeters ? " · \(Format.snow($0))" : "" } ?? ""
        Label(age + snow, systemImage: "snowflake.road.lane")
    }
}

#Preview("Small", as: .systemSmall) {
    PlowWidget()
} timeline: {
    PlowEntry.sample
}

#Preview("Medium", as: .systemMedium) {
    PlowWidget()
} timeline: {
    PlowEntry.sample
}

#Preview("Rectangular", as: .accessoryRectangular) {
    PlowWidget()
} timeline: {
    PlowEntry.sample
}
