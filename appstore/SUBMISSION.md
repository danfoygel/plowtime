# App Store submission: Truckee Plow Time 1.1

Every App Store Connect field, in the order the site asks for it. Items marked **☐ you** need something only you can
supply.

## 0. Before you start
- Support and privacy pages: <https://danfoygel.github.io/plowtime/> and
  <https://danfoygel.github.io/plowtime/privacy.html>, served by GitHub Pages from `docs/` on `main`.
- WeatherKit has to be enabled for `com.danfoygel.plowtime` and `com.danfoygel.plowtime.widgets` in Certificates,
  Identifiers & Profiles (see README).

## 1. New App
| Field | Value |
| --- | --- |
| Platforms | iOS |
| Name | `Truckee Plow Time` |
| Primary Language | English (U.S.) |
| Bundle ID | `com.danfoygel.plowtime` |
| SKU | `plowtime-ios` |
| User Access | Full Access |

If the name is taken, ask before choosing another.

## 2. App Information
| Field | Value |
| --- | --- |
| Name (30) | `Truckee Plow Time` |
| Subtitle (30) | `Placer County streets, too` |
| Category: Primary | Weather |
| Category: Secondary | Utilities |
| Content Rights | Yes: shows Apple Weather data (WeatherKit terms) and Placer County's and Truckee's public plow map data, credited in the app |
| Age Rating | See §6. Result: **4+** |
| Privacy Policy URL | `https://danfoygel.github.io/plowtime/privacy.html` |

## 3. Version page

### Promotional Text (170)
```
Has the plow been by yet? See when your Placer County or Truckee street was last plowed and how much snow has fallen since, in the app or widget.
```

### Description (4000)
```
Truckee Plow Time tells you when your street was last plowed, and how much snow has fallen since.

It's made for people on roads plowed by Placer County, California, from the foothills to Lake Tahoe, or by the Town of Truckee. Truckee Plow Time only covers those two.

PICK YOUR STREET ONCE
Search for your address or use your current location. Truckee Plow Time finds the plowed road nearest you. Live on a corner, or want the whole way out covered? Tap more road segments on the map to add them. Truckee Plow Time shows the one plowed longest ago, so you know everything you picked has been plowed since then.

SNOW SINCE THE PLOW
"Plowed 5h ago" means more when you know what fell afterward. Truckee Plow Time adds up the hourly snowfall at your home from Apple Weather since the plow came through.

SEE THE ROADS AROUND YOU
The map colors roads by how recently they were plowed: under 4 hours, 4 to 12, 12 to 24, or more than a day. Zoom out to see all of Truckee and Placer County's roads together.

SEE WHERE THE PLOWS ARE
The map shows where the plows were about 15 minutes ago, with a different icon for trucks, graders, loaders and snow blowers. Tap one to see what it is.

WIDGETS FOR HOME AND LOCK SCREEN
• Small: time since the plow and the snow since
• Medium: adds a chart of the last 24 hours of snowfall, with a line where the plow came through
• Lock Screen: circular, rectangular and inline
Widgets update more often when it's snowing or the plow has been out, and less often in dry weather to save battery.

PRIVATE
No account, no ads, no tracking. Your home and street are saved on your iPhone.

GOOD TO KNOW
• Plow data comes from Placer County's public Find My Plow map and Truckee's public Where's My Plow map. It's delayed by about 15 minutes, and not every Placer County vehicle reports yet.
• State highways, private roads, and streets plowed by other cities or by Nevada County aren't on those maps.
• A plowed road can fill in again quickly. Don't rely on Truckee Plow Time to decide whether a road is safe to drive.

Truckee Plow Time is an independent app. It is not affiliated with or endorsed by Placer County, the Town of Truckee or Geotab.
```

### Keywords (100)
```
tahoe,kings beach,tahoma,snowplow,road,street,winter,storm,snowfall,widget,removal,sierra,donner
```

| Field | Value |
| --- | --- |
| Support URL | `https://danfoygel.github.io/plowtime/` |
| Marketing URL | *(blank)* |
| Version | `1.1` |
| Copyright | `2026 Dan Foygel` |

### What's New in 1.1 (4000)
```
• See the plows on the map, with an icon for each kind: trucks, graders, loaders and snow blowers. Tap one to see what it is. Positions are about 15 minutes old.
• The map now shows Truckee and Placer County roads together. Zoom out to see how all of them are doing.
```

### Screenshots
In order: the status screen, the map zoomed out over Truckee with plows, the small widget in Today View, and the medium
widget on the Home Screen.
- `appstore/screenshots/6.3-inch/`: 1206 × 2622, for the "iPhone with Dynamic Island (medium display)" slot (used for
  every iPhone size)
- `appstore/screenshots/`: 1320 × 2868 (6.9"), from the iPhone 18 Pro Max simulator

### App Review Information
| Field | Value |
| --- | --- |
| Sign-in required | No |
| Contact | ☐ you: name, phone, email (only Apple sees these) |

**Notes:**
```
Truckee Plow Time needs no account. It only covers roads plowed by Placer County or the Town of Truckee, California, so please use an address there rather than your current location.

New in 1.1: the map shows the agencies' snow vehicles, from the same public files. The agencies leave out vehicles that are stopped, so none appear when no plows are out.

To try the main flow:
1. Tap "Find My Street".
2. In the "Street address" search field, type "Northwoods Blvd, Truckee" and tap the matching suggestion.
3. The app shows when that road was last plowed, the snowfall since then, and a map of nearby roads. Tap road segments on the map to add or remove them. In a dry spell the plow time can be days old, and roads with no record read "No plow on record".
4. To see the widget, add "Truckee Plow Time" from the Home Screen or Lock Screen widget gallery.

Location is optional: it's only read when "Use My Current Location" is tapped, to set the home address. Outside the covered area the app explains that no covered road is nearby.

Data sources: plow times and road segments are the public files behind Placer County's Find My Plow map (citizeninsights.geotab.com/#/placercounty) and Truckee's Where's My Plow map (citizeninsights.geotab.com/#/truckee), which the agencies publish for residents without sign-in. The app credits the agency and says it isn't affiliated with it. Snowfall comes from Apple WeatherKit, with the Apple Weather attribution shown in the app.
```

### Version Release
Automatically release this version after App Review approval.

## 4. Pricing and Availability
| Field | Value |
| --- | --- |
| Price | Free (USD 0) |
| Availability | United States only, since the app only covers Placer County and Truckee |

## 5. App Privacy
"Do you or your third-party partners collect data from this app?" → **No**. Why that's accurate: the developer runs no
server. Home coordinates go only to Apple (WeatherKit, MapKit). The plow files are the same public files for everyone in
an area, and no user data is sent to fetch them.

## 6. Age Ratings
None/No to every question. Result: **4+**.

## 7. Export compliance
Answered by the build: `ITSAppUsesNonExemptEncryption = NO`.

## 8. Upload
Archive with `xcodebuild … archive -allowProvisioningUpdates`, then `xcodebuild -exportArchive` with method
`app-store-connect` and destination `upload`. The app record must exist first. Bump `CURRENT_PROJECT_VERSION` in
`project.yml` for each re-upload.
