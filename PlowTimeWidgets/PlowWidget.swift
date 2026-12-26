import SwiftUI
import WidgetKit

@main
struct PlowTimeWidgetBundle: WidgetBundle {
    var body: some Widget {
        PlowWidget()
    }
}

struct PlowWidget: Widget {
    static let kind = "PlowWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: PlowProvider()) { entry in
            PlowWidgetView(entry: entry)
        }
        .configurationDisplayName("Street Plowed")
        .description("When your street was last plowed, and the snow since.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

struct PlowEntry: TimelineEntry {
    enum State { case ready, notSetUp, stale }

    let date: Date
    let status: PlowStatus?
    let state: State

    static let sample = PlowEntry(
        date: .now,
        status: PlowStatus(
            lastPlowed: .now.addingTimeInterval(-5.4 * 3600), dataAsOf: .now.addingTimeInterval(-15 * 60),
            fetchedAt: .now, segmentCount: 1, unrecordedCount: 0,
            snow: SnowReport(
                hours: (0 ..< 24).map { hour in
                    SnowHour(
                        start: .now.addingTimeInterval(Double(hour - 23) * 3600),
                        millimeters: [0, 0, 2, 6, 12, 18, 22, 15, 9, 4, 2, 0, 0, 3, 8, 11, 9, 6, 4, 3, 2, 1, 0, 0][hour]
                    )
                },
                asOf: .now
            )
        ),
        state: .ready
    )
}

struct PlowProvider: TimelineProvider {
    func placeholder(in context: Context) -> PlowEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (PlowEntry) -> Void) {
        if context.isPreview, Store.setup == nil {
            completion(.sample)
        } else {
            completion(PlowEntry(date: .now, status: Store.lastStatus, state: Store.setup == nil ? .notSetUp : .ready))
        }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<PlowEntry>) -> Void) {
        Task {
            let now = Date.now
            guard let setup = Store.setup else {
                completion(Timeline(entries: [PlowEntry(date: now, status: nil, state: .notSetUp)], policy: .never))
                return
            }
            var status = Store.lastStatus
            var state = PlowEntry.State.stale
            // Counted from the fetch, not from now, so sizes that share a status also reload together.
            var reload = now.addingTimeInterval(RefreshSchedule.retryInterval(lastFetched: status?.fetchedAt, now: now))
            if let fresh = try? await SharedStatus.shared.load(for: setup, now: now) {
                status = fresh
                state = .ready
                reload = fresh.fetchedAt.addingTimeInterval(RefreshSchedule.interval(after: fresh))
            }
            // One entry every 15 minutes (hourly over a long dry spell, when the age is in hours or days) until well past the next reload, which WidgetKit may delay, so the age keeps
            // counting up between fetches.
            let span = max(reload.timeIntervalSince(now) * 2, 3600)
            let step: TimeInterval = span > 6 * 3600 ? 3600 : 15 * 60
            let entries = stride(from: 0, through: span, by: step).map {
                PlowEntry(date: now.addingTimeInterval($0), status: status, state: state)
            }
            completion(Timeline(entries: entries, policy: .after(reload)))
        }
    }
}
