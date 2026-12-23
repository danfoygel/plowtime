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
    /// How often to ask for a new timeline. The county refreshes about every 15 minutes; every 30 keeps well within
    /// WidgetKit's daily budget.
    static let reloadInterval: TimeInterval = 30 * 60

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
            let previous = Store.lastStatus
            var status = previous
            var state = PlowEntry.State.stale
            if let fresh = try? await StatusLoader.load(for: setup, previous: previous, now: now) {
                status = fresh
                state = .ready
                Store.lastStatus = fresh
            }
            // One entry every 15 minutes until the next reload, so the age keeps counting up between fetches.
            let entries = stride(from: 0, through: Self.reloadInterval * 2, by: 15 * 60).map {
                PlowEntry(date: now.addingTimeInterval($0), status: status, state: state)
            }
            let retry = state == .ready ? Self.reloadInterval : 10 * 60
            completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(retry))))
        }
    }
}
