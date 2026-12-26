# Truckee Plow Time's notes for bugflow

bugflow (github.com/danfoygel/bugflow) triages bug reports, fixes approved ones and reviews PRs. Each `##` section
below goes into one of its prompts, read from main; `.github/bugflow.json` has the values. There's no CLAUDE.md:
`README.md` is the source for how the app works, and these notes only say what each step should look at.

## About

Truckee Plow Time (PlowTime in the code) is Dan's iPhone app and widget (SwiftUI, WidgetKit, iOS 26+): when your street
was last plowed by Placer County or the Town of Truckee, and the snow since. It has no server: it reads the agencies'
public plow maps and WeatherKit. This code repo is public. Reports are issues Dan files in the private
danfoygel/plowtime-bugs (the app has no bug button). The fixer writes the PRs; Dan, or the risk check, merges them.

## Triage

- A wrong or missing plow time: the agency's data first (`Shared/PlowAPI.swift` says which files, and how to fetch them
  without an account), then `Shared/PlowStatus.swift`. With several segments picked, the oldest plow time shows, on
  purpose.
- The wrong road, or "outside both": `Shared/RouteSegments.swift`, `Shared/Agency.swift` and `AppModel.setHome`.
- Snow amounts: `Shared/Snowfall.swift`. They're WeatherKit's hourly estimates, not a gauge.
- A widget that's old or says "Offline": README's "Refreshing", then `Shared/RefreshSchedule.swift` and
  `PlowTimeWidgets/PlowWidget.swift`. WidgetKit decides when a refresh really runs.
- Not bugs: plow data about 15 minutes late, about a third of Placer County's segments with no plow on record, up to 12
  hours between fetches in dry weather, and state highways, private roads and Nevada County streets missing.
- More agencies and other new features are requests: say what they'd take, and leave the call to Dan.

## Review

- `PlowTime.xcodeproj` and both `Info.plist` files are generated: project changes belong in `project.yml`.
- Logic goes in `Shared/`, with a test in `PlowTimeTests/` that fails without the fix.
- `Setup` and `PlowStatus` are saved as JSON in the app group, and read by `try?`: a new field must be optional, or an
  update silently loses the user's home and street.
- The widget only downloads the service-times file, never the routes (megabytes), and all sizes share one fetch: watch
  for a change that fetches more, or more often.
- Agency files are someone else's and change without notice: a missing or odd value must not crash or blank the app.
- `PlowTime/SampleData.swift` and its uses stay inside `#if DEBUG && targetEnvironment(simulator)`.
- Apple Weather's mark must show wherever its data does.
- A change to what the app reads, stores or sends must keep both `PrivacyInfo.xcprivacy` files, `docs/privacy.html` and
  `appstore/SUBMISSION.md`'s privacy answers true. A change to a rule README describes updates README.

## Risk

Read closely; a sound change here is still low risk:
- `Shared/Store.swift`, and the types it saves (`Setup`, `Home`, `DataSource`, `SegmentRef`, `PlowStatus`,
  `SnowReport`): what older versions wrote must still decode.
- `Shared/RefreshSchedule.swift` and `PlowTimeWidgets/PlowWidget.swift`: they run unattended, and a mistake drains the
  battery or leaves a stale time showing as fresh.
- `Shared/PlowStatus.swift`: a plow time newer than the truth is the worst thing the app can say.
- The home's location (`PlowTime/LocationSearch.swift`): it goes only to Apple (MapKit, WeatherKit), never to an agency.

Always high: `.github/`, and the bundle IDs, app group, entitlements, signing or usage descriptions in `project.yml`.

## Fix

- Build for the Simulator only. Never install on or touch a physical iPhone, archive, or upload to App Store Connect.
- Screenshots: use only the simulator named `bugflow-PlowTime`, an iPhone 17, created if missing. `-sample <screen>`
  opens a screen with made-up data and no network: `status`, `old` (plowed 30 hours ago, no weather), `unrecorded` (a
  segment with no plow on record), `welcome` or `search`. It writes `sample-ready` once the screen is up. After `verify`:

  ```bash
  ID=com.danfoygel.plowtime
  UDID=$(xcrun simctl list devices | grep -m1 'bugflow-PlowTime (' | grep -oE '[0-9A-F-]{36}')
  [ -n "$UDID" ] || UDID=$(xcrun simctl create bugflow-PlowTime "iPhone 17")
  xcrun simctl boot "$UDID" 2>/dev/null; xcrun simctl bootstatus "$UDID" -b >/dev/null
  xcrun simctl install "$UDID" build/Build/Products/Debug-iphonesimulator/PlowTime.app
  READY="$(xcrun simctl get_app_container "$UDID" $ID data)/Library/Caches/sample-ready"
  for s in status old; do
    rm -f "$READY"
    xcrun simctl launch --terminate-running-process "$UDID" $ID -sample $s
    for i in $(seq 60); do [ -e "$READY" ] && break; sleep 0.5; done
    sleep 3   # the map's tiles
    xcrun simctl io "$UDID" screenshot build/$s.png
  done
  ```

  A state none of them shows gets a new case in `PlowTime/SampleData.swift`, in the fix's PR.
- Widgets: `-sample status` also saves its data for them, and a widget shows it for 15 minutes. Putting one on the Home
  Screen takes touches; without a way to tap, say so in the PR and leave the widget for Dan to check.
- **To try it** in the "Fix ready" comment: the screen or widget size to look at, and what should now show.

## Ship

- `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in `project.yml` are App Store versions: leave them alone unless
  asked. When main moved them too, take main's.

## Privacy

The code repo is public; the reports are private. Nothing from a report goes into a commit, PR, branch name, code
comment or test: no names, home addresses, streets, segment ids, coordinates, dates, screenshots, quotes or log lines.
Describe problems in neutral terms ("a street with two segments picked") and test with Kings Beach, as the sample does.
