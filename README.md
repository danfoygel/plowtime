# Truckee Plow Time

An iPhone app and widget that show when your street was last plowed by Placer County or the Town of Truckee, California,
and how much snow has fallen since.

- **Plow data**: Placer County's Find My Plow map and Truckee's Where's My Plow map (both Geotab Citizen Insights).
  `Shared/PlowAPI.swift` describes the public files they use, and `Shared/Agency.swift` lists the agencies. The app
  downloads the road segments (1 to 3 MB per agency, cached for a day) to match your street, and shows every
  agency's roads on one map, adding an agency when the map reaches its area. The widget only downloads the ~40 KB service-times file of each agency whose
  segments are picked.
- **Vehicles**: the map also shows where the agencies' plows were about 15 minutes ago, with an icon per kind
  (`Shared/Vehicle.swift`). Truckee's map only numbers its vehicles, so their kinds are listed there by fleet number.
- **Snowfall**: WeatherKit hourly `snowfallAmount`, summed from the plow time to now (`Shared/Snowfall.swift`).
- **Refreshing**: widgets fetch every 30 minutes within a day of snow or a plow, or when snow is forecast in the next
  few hours. Otherwise they fetch every 2 hours, or every 12 when each hour's chance of precipitation is under 10% until
  after the next fetch. All widget sizes share one fetch (`Shared/RefreshSchedule.swift`).
- **Sharing**: the app saves your home, the agencies' file names and your picked segments in the app group
  `group.com.danfoygel.plowtime`. The widget reads them there.

## Build

```bash
xcodegen generate
open PlowTime.xcodeproj
```

In the simulator, a Debug build launched with `-sample status` (or `old`, `unrecorded`, `welcome`, `search`) opens that
screen with made-up data (`PlowTime/SampleData.swift`).

WeatherKit needs the WeatherKit **App Service** enabled for the App ID `com.danfoygel.plowtime` (and for
`com.danfoygel.plowtime.widgets`) at developer.apple.com, under Certificates, Identifiers & Profiles.
