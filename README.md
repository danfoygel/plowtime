# PlowTime

An iPhone app and widget that show when your street was last plowed by Placer County, and how much snow has fallen
since.

- **Plow data**: Placer County's Find My Plow map (Geotab Citizen Insights). `Shared/PlowAPI.swift` describes the
  public files it uses. The app downloads the road segments (~3 MB, cached for a day) to match your street. The widget
  only downloads the ~40 KB service-times file.
- **Snowfall**: WeatherKit hourly `snowfallAmount`, summed from the plow time to now (`Shared/Snowfall.swift`).
- **Refreshing**: widgets fetch every 30 minutes within a day of snow or a plow, or when snow is forecast in the next
  few hours. Otherwise they fetch every 2 hours, or every 12 when each hour's chance of precipitation is under 10% until
  after the next fetch. All widget sizes share one fetch (`Shared/RefreshSchedule.swift`).
- **Sharing**: the app saves your home, the county's file names and your picked segments in the app group
  `group.com.danfoygel.plowtime`. The widget reads them there.

## Build

```bash
xcodegen generate
open PlowTime.xcodeproj
```

WeatherKit needs the WeatherKit **App Service** enabled for the App ID `com.danfoygel.plowtime` (and for
`com.danfoygel.plowtime.widgets`) at developer.apple.com, under Certificates, Identifiers & Profiles.
