import Foundation
import Testing

/// A segment around a short east-west road at about Truckee's latitude: 0.0001° is ~11 m north-south and ~8.6 m
/// east-west there.
private let routesJSON = """
{"type":"FeatureCollection","features":[
 {"type":"Feature","properties":{"id":"a"},"geometry":{"type":"Polygon","coordinates":[[
   [-120.1000,39.3000],[-120.0990,39.3000],[-120.0990,39.3001],[-120.1000,39.3001],[-120.1000,39.3000]]]}},
 {"type":"Feature","properties":{"id":"b"},"geometry":{"type":"MultiPolygon","coordinates":[[[
   [-120.1000,39.3010],[-120.0990,39.3010],[-120.0990,39.3011],[-120.1000,39.3011],[-120.1000,39.3010]]]]}},
 {"type":"Feature","properties":{"id":"c"},"geometry":{"type":"Point","coordinates":[-120.1,39.3]}}
]}
"""

@Suite struct RouteSegmentTests {
    let segments = try! RouteSegments.decode(Data(routesJSON.utf8), layer: "L")

    @Test func decodesPolygonsAndMultiPolygonsAndSkipsOthers() {
        #expect(segments.map(\.ref.id) == ["a", "b"])
        #expect(segments[0].ref.layer == "L")
        #expect(segments[0].rings[0].first == Coordinate(latitude: 39.3, longitude: -120.1))
    }

    @Test func insideIsZero() {
        #expect(segments[0].distance(to: Coordinate(latitude: 39.30005, longitude: -120.0995)) == 0)
    }

    @Test func distanceIsInMetres() {
        // 0.0002° south of the segment's southern edge: about 22 m.
        let d = segments[0].distance(to: Coordinate(latitude: 39.2998, longitude: -120.0995))
        #expect(abs(d - 22.1) < 0.5)
    }

    @Test func nearestSortsAndFilters() {
        let point = Coordinate(latitude: 39.3003, longitude: -120.0995)
        #expect(segments.nearest(to: point, within: 500).map(\.segment.ref.id) == ["a", "b"])
        #expect(segments.nearest(to: point, within: 25).map(\.segment.ref.id) == ["a"])
        #expect(segments.nearest(to: point, within: 5).isEmpty)
    }
}

@Suite struct ServiceTimesTests {
    @Test func decodesFractionalAndWholeSecondTimes() throws {
        let json = """
        {"metadata":{"dateTime":"2026-12-23T15:00:16.953Z"},
         "serviceTimes":{"b1":"2026-12-22T19:06:54.813Z","b2":"2026-12-22T23:42:36Z","b3":"garbage"}}
        """
        let file = try ServiceTimes.decode(Data(json.utf8))
        #expect(file.times.count == 2)
        #expect(abs((file.asOf?.timeIntervalSince1970 ?? 0) - 1_798_038_016.953) < 0.001)
        #expect(file.times["b2"] == Date(timeIntervalSince1970: 1_797_982_956))
    }

    @Test func configNamesLayersFromActiveGroups() throws {
        let json = """
        {"cacheLocation":"United States","publicURL":"placercounty","serviceCategories":[
          {"id":"cat","active":true,"serviceGroups":[{"id":"g1","active":true},{"id":"g2","active":false}]},
          {"id":"off","active":false,"serviceGroups":[{"id":"g3","active":true}]}]}
        """
        let source = try JSONDecoder().decode(PlowAPI.Config.self, from: Data(json.utf8)).source()
        #expect(source.layers == ["cat-g1"])
        #expect(source.fileName(layer: "cat-g1", kind: "routes") == "placercounty-cat-g1-routes.json")
    }
}

@Suite struct AgencyTests {
    @Test func leavesOutTrailsAndSidewalks() throws {
        let config = """
        {"cacheLocation":"United States","publicURL":"truckee","languageStringsPath":"x.json","serviceCategories":[
          {"id":"s","active":true,"serviceGroups":[{"id":"g1","active":true},{"id":"g2","active":true}]},
          {"id":"t","active":true,"serviceGroups":[{"id":"g3","active":true}]}]}
        """
        let names = """
        {"en":{"disabled":false,"stringMap":{
          "StringKeys/CATEGORY_NAME/s":"Winter Snow Removal - Streets",
          "StringKeys/GROUP_NAME/s/g1":"Streets Snow Removal","StringKeys/GROUP_NAME/s/g2":"Trails and Sidewalks",
          "StringKeys/CATEGORY_NAME/t":"Winter Snow Removal -Trails"}},"es":{"stringMap":{}}}
        """
        let source = try JSONDecoder().decode(PlowAPI.Config.self, from: Data(config.utf8))
            .source(names: JSONDecoder().decode(PlowAPI.LayerNames.self, from: Data(names.utf8)))
        #expect(source.layers == ["s-g1"])
        #expect(Agency(source: source) == .truckee)
    }

    @Test func candidatesByArea() {
        func candidates(_ latitude: Double, _ longitude: Double) -> [Agency] {
            Agency.candidates(for: Coordinate(latitude: latitude, longitude: longitude))
        }
        #expect(candidates(38.90, -121.07) == [.placerCounty]) // Auburn
        #expect(candidates(39.17, -120.14) == [.placerCounty]) // Tahoe City
        #expect(candidates(39.36, -120.20) == [.truckee]) // Tahoe Donner
        #expect(candidates(39.32, -120.16) == [.placerCounty, .truckee]) // By the county line
        #expect(candidates(39.22, -121.06).contains(.truckee) == false) // Grass Valley
        #expect(candidates(39.53, -119.81).isEmpty) // Reno
    }


    @Test func agenciesInTheAreaShown() {
        func shown(_ latitudes: ClosedRange<Double>, _ longitudes: ClosedRange<Double>) -> [Agency] {
            Agency.all.filter { $0.plows(in: MapArea(latitudes: latitudes, longitudes: longitudes)) }
        }
        #expect(shown(39.16 ... 39.18, -120.15 ... -120.13) == [.placerCounty]) // Tahoe City
        #expect(shown(39.36 ... 39.37, -120.21 ... -120.19) == [.truckee]) // Tahoe Donner
        #expect(shown(39.10 ... 39.40, -120.30 ... -120.00) == [.placerCounty, .truckee]) // Both, zoomed out
        #expect(shown(39.50 ... 39.55, -119.85 ... -119.75).isEmpty) // Reno
    }
}

@Suite struct VehicleTests {
    @Test func kindsFromTheAgenciesNames() {
        func placer(_ name: String?) -> VehicleKind { VehicleKind(name: name, agency: "placercounty") }
        func truckee(_ name: String?) -> VehicleKind { VehicleKind(name: name, agency: "truckee") }
        #expect(placer("Snow Blower") == .blower)
        #expect(placer("Snow Plow - Grader") == .grader)
        #expect(placer("Snow Plow - Truck / Sander") == .truck)
        #expect(placer(nil) == .other)
        #expect(truckee("223 (b2D)") == .truck)
        #expect(truckee("410 (b3F)") == .grader)
        #expect(truckee("638  (b43)") == .loader)
        #expect(truckee("999 (b99)") == .other)
        // Fleet numbers are only Truckee's.
        #expect(placer("223 (b2D)") == .other)
    }

    @Test func decodesPositionsWithNamesFromTheConfig() throws {
        let config = """
        {"cacheLocation":"United States","publicURL":"placercounty","serviceCategories":[
          {"id":"cat","serviceGroups":[{"id":"g1","vehicleNicknames":[{"id":"b1","nickname":"Snow Blower"},{"id":"b3"}]},
            {"id":"g2"}]}]}
        """
        let names = try JSONDecoder().decode(PlowAPI.Config.self, from: Data(config.utf8)).vehicleNames
        let file = #"{"b2":[-120.2,39.2],"b1":[-120.1,39.1],"b3":null,"b4":[]}"#
        let vehicles = try Vehicle.decode(Data(file.utf8), agency: "placercounty", names: names, asOf: .distantPast)
        #expect(vehicles.map(\.id) == ["placercounty-b1", "placercounty-b2"])
        #expect(vehicles.map(\.kind) == [.blower, .other])
        #expect(vehicles[0].coordinate == Coordinate(latitude: 39.1, longitude: -120.1))
    }
}

@Suite struct SetupTests {
    let county = DataSource(cacheLocation: "US", publicURL: "placercounty", layers: ["c-g"])
    let town = DataSource(cacheLocation: "US", publicURL: "truckee", layers: ["t-g"])

    @Test func readsSetupsSavedWithOneAgency() throws {
        let json = """
        {"home":{"coordinate":{"latitude":39.31,"longitude":-120.18},"label":"Home"},
         "source":{"cacheLocation":"US","publicURL":"placercounty","layers":["c-g"]},
         "segments":[{"layer":"c-g","id":"b1"}]}
        """
        let setup = try JSONDecoder().decode(Setup.self, from: Data(json.utf8))
        #expect(setup.sources == [county])
        #expect(setup.segments == [SegmentRef(layer: "c-g", id: "b1")])
        #expect(try JSONDecoder().decode(Setup.self, from: JSONEncoder().encode(setup)) == setup)
    }

    @Test func keepsAgenciesApart() throws {
        let setup = Setup(
            home: Home(coordinate: Coordinate(latitude: 39.31, longitude: -120.18), label: "Home"),
            sources: [county, town], segments: [SegmentRef(layer: "t-g", id: "b1")]
        )
        #expect(!setup.picks(from: county))
        #expect(setup.picks(from: town))
        #expect(try JSONDecoder().decode(Setup.self, from: JSONEncoder().encode(setup)) == setup)
    }
}

@Suite struct SnowfallTests {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000 - 1_800_000_000.truncatingRemainder(dividingBy: 3600))

    var report: SnowReport {
        SnowReport(
            hours: (0 ..< 4).map { SnowHour(start: t0.addingTimeInterval(Double($0) * 3600), millimeters: 10) },
            asOf: t0.addingTimeInterval(3.5 * 3600)
        )
    }

    @Test func proratesPartialHoursAtBothEnds() {
        // From 15 minutes into the first hour to half way through the fourth: 0.75 + 1 + 1 + 0.5 hours.
        let mm = report.millimeters(from: t0.addingTimeInterval(15 * 60), to: report.asOf)
        #expect(abs(mm - 32.5) < 0.0001)
    }

    @Test func coverage() {
        #expect(report.covers(t0.addingTimeInterval(60)))
        #expect(!report.covers(t0.addingTimeInterval(-60)))
    }

    @Test func statusUsesOldestPlowedSegment() {
        let status = PlowStatus(
            lastPlowed: t0.addingTimeInterval(3600), dataAsOf: nil, fetchedAt: report.asOf, segmentCount: 2,
            unrecordedCount: 0, snow: report
        )
        #expect(status.snowSincePlow.map { abs($0 - 25) < 0.0001 } == true)
        #expect(status.snowCoversPlow)
    }
}

@Suite struct FormatTests {
    @Test func ages() {
        #expect(Format.age(45 * 60) == "45m")
        #expect(Format.age(3 * 3600 + 20 * 60) == "3h 20m")
        #expect(Format.age(3 * 3600) == "3h")
        #expect(Format.age(20.5 * 3600) == "20h")
        #expect(Format.age(80 * 3600) == "3d")
        #expect(Format.age(-5) == "0m")
        #expect(Format.shortAge(5.4 * 3600) == "5h")
        #expect(Format.shortAge(45 * 60) == "45m")
        #expect(Format.shortAge(80 * 3600) == "3d")
    }

    @Test func leftOutNote() {
        func note(_ unrecorded: Int, of segments: Int) -> String? {
            Format.leftOutNote(PlowStatus(
                lastPlowed: nil, dataAsOf: nil, fetchedAt: .now, segmentCount: segments, unrecordedCount: unrecorded,
                setup: Setup(
                    home: Home(coordinate: Coordinate(latitude: 39.24, longitude: -120.03), label: "Kings Beach"),
                    sources: [DataSource(cacheLocation: "US", publicURL: "p", layers: ["L"])], segments: []
                )
            ))
        }
        #expect(note(1, of: 2) == "1 of the 2 segments picked has no plow on record, so it's left out.")
        #expect(note(2, of: 3) == "2 of the 3 segments picked have no plow on record, so they're left out.")
        #expect(note(0, of: 2) == nil)
        #expect(note(1, of: 1) == nil)
        #expect(note(2, of: 2) == nil)
    }

    @Test func bands() {
        let now = Date.now
        #expect(ServiceBand(lastPlowed: now.addingTimeInterval(-3600), at: now) == .within4Hours)
        #expect(ServiceBand(lastPlowed: now.addingTimeInterval(-5 * 3600), at: now) == .within12Hours)
        #expect(ServiceBand(lastPlowed: now.addingTimeInterval(-13 * 3600), at: now) == .within24Hours)
        #expect(ServiceBand(lastPlowed: now.addingTimeInterval(-30 * 3600), at: now) == .older)
        #expect(ServiceBand(lastPlowed: nil, at: now) == .unknown)
    }
}

@Suite struct RefreshScheduleTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let setup = Setup(
        home: Home(coordinate: Coordinate(latitude: 39.3, longitude: -120.1), label: "Home"),
        sources: [DataSource(cacheLocation: "US", publicURL: "p", layers: ["L"])],
        segments: [SegmentRef(layer: "L", id: "a")]
    )

    /// Weather from 30 hours ago to `ahead` hours from now, with 5 mm in the hour starting `snowAt` hours from now.
    func status(
        plowedHoursAgo: Double? = nil, snowAt: Int? = nil, ahead: Int = 14, chance: @escaping (Int) -> Double? = { _ in 0.3 }
    ) -> PlowStatus {
        PlowStatus(
            lastPlowed: plowedHoursAgo.map { now.addingTimeInterval(-$0 * 3600) }, dataAsOf: now, fetchedAt: now,
            segmentCount: 1, unrecordedCount: 0,
            snow: SnowReport(
                hours: (-30 ..< ahead).map {
                    SnowHour(
                        start: now.addingTimeInterval(Double($0) * 3600), millimeters: $0 == snowAt ? 5 : 0,
                        precipitationChance: chance($0)
                    )
                },
                asOf: now
            ),
            setup: setup
        )
    }

    @Test func quietOnlyWithoutSnowOrPlowing() {
        let quiet = RefreshSchedule.quietInterval, active = RefreshSchedule.activeInterval
        #expect(RefreshSchedule.interval(after: status()) == quiet)
        #expect(RefreshSchedule.interval(after: status(plowedHoursAgo: 72)) == quiet)
        #expect(RefreshSchedule.interval(after: status(snowAt: -28)) == quiet)
        #expect(RefreshSchedule.interval(after: status(plowedHoursAgo: 5)) == active)
        #expect(RefreshSchedule.interval(after: status(snowAt: -10)) == active)
        #expect(RefreshSchedule.interval(after: status(snowAt: 1)) == active)
    }

    @Test func dryOnlyWhenPrecipitationIsUnlikelyUntilNextFetch() {
        let dry = RefreshSchedule.dryInterval, quiet = RefreshSchedule.quietInterval
        let active = RefreshSchedule.activeInterval
        #expect(RefreshSchedule.interval(after: status { _ in 0.05 }) == dry)
        #expect(RefreshSchedule.interval(after: status(plowedHoursAgo: 72) { _ in 0 }) == dry)
        // Past rain doesn't matter; a likely hour ahead does, as do unknown chances and a short forecast.
        #expect(RefreshSchedule.interval(after: status { $0 < 0 ? 1 : 0 }) == dry)
        #expect(RefreshSchedule.interval(after: status { $0 == 11 ? 0.1 : 0 }) == quiet)
        #expect(RefreshSchedule.interval(after: status { _ in nil }) == quiet)
        #expect(RefreshSchedule.interval(after: status(ahead: 6) { _ in 0 }) == quiet)
        // Snow or a plow in the last day still wins.
        #expect(RefreshSchedule.interval(after: status(plowedHoursAgo: 5) { _ in 0 }) == active)
        #expect(RefreshSchedule.interval(after: status(snowAt: -10) { _ in 0 }) == active)
    }

    @Test func snowLaterTodayIsQuietUntilItNears() {
        #expect(RefreshSchedule.interval(after: status(snowAt: 9)) == RefreshSchedule.quietInterval)
        #expect(RefreshSchedule.interval(after: status(snowAt: 2)) == RefreshSchedule.activeInterval)
    }

    @Test func readsWeatherSavedWithoutChances() throws {
        let hour = try JSONDecoder().decode(SnowHour.self, from: Data(#"{"start":0,"millimeters":2}"#.utf8))
        #expect(hour.precipitationChance == nil)
    }

    @Test func activeWithoutCurrentWeather() {
        var missing = status()
        missing.snow = nil
        #expect(RefreshSchedule.interval(after: missing) == RefreshSchedule.activeInterval)
        var kept = status()
        kept.snow?.asOf = now.addingTimeInterval(-3600)
        #expect(RefreshSchedule.interval(after: kept) == RefreshSchedule.activeInterval)
        #expect(RefreshSchedule.interval(after: status(ahead: 1)) == RefreshSchedule.activeInterval)
    }

    @Test func reusesOnlyRecentStatusOfSameStreet() {
        let status = status()
        #expect(RefreshSchedule.canReuse(status, for: setup, at: now.addingTimeInterval(10 * 60)))
        #expect(!RefreshSchedule.canReuse(status, for: setup, at: now.addingTimeInterval(16 * 60)))
        var other = setup
        other.segments = []
        #expect(!RefreshSchedule.canReuse(status, for: other, at: now))
    }

    @Test func retriesSlowDownInAnOutage() {
        #expect(RefreshSchedule.retryInterval(lastFetched: now.addingTimeInterval(-1800), now: now) == 600)
        #expect(RefreshSchedule.retryInterval(lastFetched: now.addingTimeInterval(-7200), now: now) == 1800)
        #expect(RefreshSchedule.retryInterval(lastFetched: nil, now: now) == 1800)
    }
}
