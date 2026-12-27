import Foundation

/// A plow or other snow vehicle, where it was when the agency's file was generated.
struct Vehicle: Identifiable, Equatable, Sendable {
    /// Unique across agencies.
    let id: String
    let kind: VehicleKind
    let coordinate: Coordinate
    /// When it was there.
    let asOf: Date

    /// Older positions say nothing about where the plows are, so a stalled feed shows none.
    static let maxAge: TimeInterval = 3600

    /// Decodes a vehicle-locations file, `{"b50D": [-120.39, 39.30]}`: [longitude, latitude] by vehicle.
    static func decode(_ data: Data, agency: String, names: [String: String], asOf: Date) throws -> [Vehicle] {
        try JSONDecoder().decode([String: [Double]?].self, from: data).compactMap { id, position in
            guard let position, position.count >= 2 else { return nil }
            return Vehicle(
                id: "\(agency)-\(id)", kind: VehicleKind(name: names[id], agency: agency),
                coordinate: Coordinate(latitude: position[1], longitude: position[0]), asOf: asOf
            )
        }
        .sorted { $0.id < $1.id }
    }
}

enum VehicleKind: String, CaseIterable, Sendable {
    case truck, grader, loader, blower
    /// Vehicles the agency doesn't label.
    case other

    /// From the agency's name for the vehicle. Placer County's say what it is ("Snow Plow - Grader"), while Truckee's
    /// are only its fleet numbers ("223 (b2D)").
    init(name: String?, agency: String) {
        let name = name?.lowercased() ?? ""
        if name.contains("blower") {
            self = .blower
        } else if name.contains("grader") {
            self = .grader
        } else if name.contains("loader") {
            self = .loader
        } else if name.contains("truck") || name.contains("sander") {
            self = .truck
        } else if agency == Agency.truckee.id {
            self = Int(name.prefix { $0.isNumber }).flatMap { Self.truckeeFleet[$0] } ?? .other
        } else {
            self = .other
        }
    }

    var label: String {
        switch self {
        case .truck: "Truck"
        case .grader: "Grader"
        case .loader: "Loader"
        case .blower: "Snow blower"
        case .other: "Snow vehicle"
        }
    }

    /// The icon in the app's asset catalog.
    var imageName: String { "Vehicle-\(rawValue)" }

    /// The numbered vehicles on Truckee's map, from the fleet inventory in the town's Municipal Electric Vehicle
    /// Infrastructure Master Plan (July 2026). Newer ones show as `other` until they're added here.
    private static let truckeeFleet: [Int: VehicleKind] = {
        let fleet: [VehicleKind: [Int]] = [
            .truck: [217, 219, 220, 221, 222, 223, 225, 226],
            .grader: [409, 410],
            .loader: [634, 636, 637, 638, 639, 640, 641, 642, 643, 645, 646, 647, 648, 650, 651],
        ]
        return Dictionary(uniqueKeysWithValues: fleet.flatMap { kind, units in units.map { ($0, kind) } })
    }()
}
