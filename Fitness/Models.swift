import Foundation

enum RunningDistanceUnit: String, Codable, Sendable, Equatable {
    case kilometer
    case mile

    static func preferred(for locale: Locale = .autoupdatingCurrent) -> Self {
        locale.measurementSystem == .metric ? .kilometer : .mile
    }

    var metersPerUnit: Double {
        switch self {
        case .kilometer: 1_000
        case .mile: 1_609.344
        }
    }

    var symbol: String {
        switch self {
        case .kilometer: "km"
        case .mile: "mi"
        }
    }

    var speedSymbol: String {
        switch self {
        case .kilometer: "km/h"
        case .mile: "mph"
        }
    }

    func distance(fromKilometers kilometers: Double) -> Double {
        kilometers * 1_000 / metersPerUnit
    }

    func pace(fromSecondsPerKilometer seconds: Double) -> Double {
        seconds * metersPerUnit / 1_000
    }

    func speed(fromKilometersPerHour speed: Double) -> Double {
        speed * 1_000 / metersPerUnit
    }
}

struct OutdoorRun: Identifiable, Codable, Sendable {
    let id: UUID
    let startDate: Date
    let endDate: Date
    let duration: TimeInterval
    let distanceKm: Double
    let distanceSplits: [DistanceSplit]
    let minuteHeartRateData: [MinuteHeartRate]
    let minuteCadenceData: [MinuteCadence]
    let runningEfficiency: RunningEfficiency
    let effectiveRunningHeartRates: [EffectiveRunningHeartRate]
    let runningTimelineData: [RunningTimelineSample]
    let heartRateZoneConfiguration: WorkoutHeartRateZoneConfiguration?
}

struct RunningTimelineSample: Identifiable, Codable, Sendable {
    var id: Int { elapsedSeconds }
    let elapsedSeconds: Int
    let heartRateBPM: Double
    let paceSecondsPerKilometer: Double
    let strideLengthMeters: Double?
}

struct ElevationTimelineSample: Identifiable, Sendable {
    var id: Int { elapsedSeconds }
    let elapsedSeconds: Int
    let meters: Double
}

/// Data read on demand for a user-selected workout export. Keeping this out of
/// `OutdoorRun` prevents large HealthKit sample and route collections from
/// increasing the processed-run cache or normal screen loading cost.
struct WorkoutHealthExport: Sendable {
    let workoutID: UUID
    let records: [WorkoutHealthRecord]
}

struct WorkoutHealthRecord: Sendable {
    enum Kind: String, Sendable {
        case workout
        case metadata
        case event
        case activity
        case statistic
        case quantitySample = "quantity_sample"
        case heartRateZone = "heart_rate_zone"
        case routePoint = "route_point"
    }

    let kind: Kind
    let metric: String
    let startDate: Date?
    let endDate: Date?
    let value: Double?
    let minimum: Double?
    let maximum: Double?
    let unit: String
    let sourceName: String
    let sourceBundleIdentifier: String
    let device: String
    let details: String
}

enum WorkoutElevationExport {
    static func records(
        samples: [ElevationTimelineSample],
        startDate: Date,
        endDate: Date
    ) -> [WorkoutHealthRecord] {
        let valid = samples.filter {
            $0.elapsedSeconds >= 0 && $0.meters.isFinite
                && startDate.addingTimeInterval(Double($0.elapsedSeconds)) <= endDate
        }
        let minutes = Dictionary(grouping: valid) { $0.elapsedSeconds / 60 }
        let averages = minutes.keys.sorted().compactMap { minute -> (Int, Double, Double, Double)? in
            guard let values = minutes[minute]?.map(\.meters),
                  let minimum = values.min(), let maximum = values.max() else { return nil }
            return (minute, values.reduce(0, +) / Double(values.count), minimum, maximum)
        }
        var records = averages.map { minute, average, minimum, maximum in
            record(
                metric: "elevation_minute", value: average, minimum: minimum, maximum: maximum,
                startDate: startDate.addingTimeInterval(Double(minute * 60)),
                endDate: min(endDate, startDate.addingTimeInterval(Double((minute + 1) * 60))),
                details: "method=minute_average"
            )
        }
        var ascent = 0.0
        var descent = 0.0
        var hasAdjacentMinutes = false
        for (previous, current) in zip(averages, averages.dropFirst()) {
            // Do not invent elevation changes across gaps in route coverage.
            guard current.0 == previous.0 + 1 else { continue }
            hasAdjacentMinutes = true
            let difference = current.1 - previous.1
            ascent += max(0, difference)
            descent += max(0, -difference)
        }
        if hasAdjacentMinutes {
            for (metric, value) in [
                ("estimated_elevation_gain", ascent), ("estimated_elevation_loss", descent)
            ] {
                records.append(record(
                    metric: metric, value: value, minimum: nil, maximum: nil,
                    startDate: startDate, endDate: endDate,
                    details: "method=adjacent_minute_average_difference;gaps=excluded"
                ))
            }
        }
        return records
    }

    private static func record(
        metric: String, value: Double, minimum: Double?, maximum: Double?,
        startDate: Date, endDate: Date, details: String
    ) -> WorkoutHealthRecord {
        WorkoutHealthRecord(
            kind: .statistic, metric: metric, startDate: startDate, endDate: endDate,
            value: value, minimum: minimum, maximum: maximum, unit: "m",
            sourceName: "", sourceBundleIdentifier: "", device: "", details: details
        )
    }
}

struct WorkoutHeartRateZoneConfiguration: Codable, Sendable, Equatable {
    enum Source: String, Codable, Sendable {
        case systemAutomatic
        case userCustom
        case appCustom
        case unknown
    }

    let source: Source
    let zones: [WorkoutHeartRateZone]

    var zoneCount: Int { zones.count }
    var totalDuration: TimeInterval {
        zones.reduce(0) { $0 + max(0, $1.duration) }
    }
}

struct WorkoutHeartRateZone: Identifiable, Codable, Sendable, Equatable {
    var id: Int { number }
    let number: Int
    let duration: TimeInterval
    let minimumBPM: Double?
    let maximumBPM: Double?
}

struct RunningEfficiency: Codable, Sendable {
    enum Status: String, Codable, Sendable {
        case available
        case insufficientData
    }

    let status: Status
    let value: Double?
    let averageSpeedKilometersPerHour: Double?
    let averageHeartRateBPM: Double?
    let effectiveDuration: TimeInterval

    static func insufficient(effectiveDuration: TimeInterval = 0) -> Self {
        Self(
            status: .insufficientData,
            value: nil,
            averageSpeedKilometersPerHour: nil,
            averageHeartRateBPM: nil,
            effectiveDuration: effectiveDuration
        )
    }
}

struct EffectiveRunningHeartRate: Codable, Sendable {
    let elapsedSeconds: Int
    let beatsPerMinute: Double
}

struct DistanceSplit: Identifiable, Codable, Sendable {
    var id: String { "\(workoutID.uuidString)-\(unit.rawValue)-\(splitIndex)" }
    let workoutID: UUID
    let splitIndex: Int
    let startTime: Date
    let endTime: Date
    let distanceMeters: Double
    let paceSecondsPerUnit: Double
    let averageCadenceSPM: Double?
    let averageHeartRateBPM: Double?
    let unit: RunningDistanceUnit
}

struct MinuteHeartRate: Identifiable, Codable, Sendable {
    var id: String { "\(workoutID.uuidString)-\(elapsedSeconds)" }
    let workoutID: UUID
    let elapsedSeconds: Int
    let minimumBPM: Double
    let maximumBPM: Double
    let averageBPM: Double
}

struct MinuteCadence: Codable, Sendable {
    let workoutID: UUID
    let elapsedMinute: Int
    let stepsPerMinute: Double
    let coverage: Double
}

extension Array where Element == OutdoorRun {
    var splits: [DistanceSplit] { flatMap(\.distanceSplits) }
}
