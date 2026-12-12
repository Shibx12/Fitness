import Foundation
import HealthKit
import XCTest
@testable import Fitness

final class ProductionSafetyTests: XCTestCase {
    func testRunningDistanceUnitFollowsLocaleMeasurementSystem() {
        XCTAssertEqual(
            RunningDistanceUnit.preferred(for: Locale(identifier: "en_US")),
            .mile
        )
        XCTAssertEqual(
            RunningDistanceUnit.preferred(for: Locale(identifier: "fr_FR")),
            .kilometer
        )
    }

    func testProcessedRunCacheRoundTripsInCachesDirectory() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = ProcessedRunCache(directory: directory)
        let run = makeRun()

        await cache.save([run])
        let snapshot = await cache.load()

        XCTAssertEqual(snapshot?.runs.map(\.id), [run.id])
        XCTAssertEqual(snapshot?.isFresh, true)

        await cache.clear()
        let clearedSnapshot = await cache.load()
        XCTAssertNil(clearedSnapshot)
    }

    func testProcessedRunCacheRejectsOldSchema() async throws {
        struct OldPayload: Encodable {
            let schemaVersion = 4
            let savedAt = Date()
            let runs: [OutdoorRun]
        }

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        let cacheURL = directory.appendingPathComponent("ProcessedOutdoorRuns-v9.plist")
        let previousCacheURL = directory.appendingPathComponent("ProcessedOutdoorRuns-v8.json")
        try PropertyListEncoder().encode(OldPayload(runs: [makeRun()])).write(to: cacheURL)
        try Data("obsolete cadence cache".utf8).write(to: previousCacheURL)

        let cache = ProcessedRunCache(directory: directory)
        let snapshot = await cache.load()

        XCTAssertNil(snapshot)
        XCTAssertFalse(FileManager.default.fileExists(atPath: cacheURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: previousCacheURL.path))
    }

    func testCSVExportIsCreatedOnlyWhenRequestedAndContainsHeader() throws {
        let url = try OutdoorRunCSVExporter.export([makeRun()])
        defer { try? FileManager.default.removeItem(at: url) }

        let data = try Data(contentsOf: url)
        XCTAssertTrue(data.starts(with: [0xEF, 0xBB, 0xBF]))
        let content = String(decoding: data.dropFirst(3), as: UTF8.self)
        XCTAssertTrue(content.hasPrefix("workout_id,start_date"))
        XCTAssertTrue(content.contains("running_efficiency"))
#if !targetEnvironment(simulator)
        XCTAssertEqual(
            try FileManager.default.attributesOfItem(atPath: url.path)[.protectionKey]
                as? FileProtectionType,
            .complete
        )
#endif
    }

    func testCSVExportOmitsGPSRouteRecords() throws {
        let run = makeRun()
        let record = WorkoutHealthRecord(
            kind: .routePoint,
            metric: "workout_route",
            startDate: run.startDate,
            endDate: nil,
            value: nil,
            minimum: nil,
            maximum: nil,
            unit: "degrees/meters",
            sourceName: "Apple Watch",
            sourceBundleIdentifier: "com.apple.health",
            device: "Apple Watch | Watch",
            details: [
                "latitude=40.0", "longitude=-73.0", "altitude_m=12.5", "speed_mps=3.2",
                "horizontal_accuracy_m=5", "vertical_accuracy_m=6", "speed_accuracy_mps=0.1",
                "course_degrees=90", "course_accuracy_degrees=2", "floor=1",
                "simulated=false", "accessory=false",
                "sample_uuid=sample-id", "route_uuid=route-id", "activity_uuid=activity-id",
                "source_version=1", "product_type=Watch", "os_version=27.0.0",
                "weather=clear"
            ].joined(separator: ";")
        )
        let url = try OutdoorRunCSVExporter.export(
            [run],
            healthData: [
                WorkoutHealthExport(workoutID: run.id, records: [record])
            ]
        )
        defer { try? FileManager.default.removeItem(at: url) }

        let content = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(content.contains("record_kind,record_start_date"))
        XCTAssertFalse(content.contains("workout_route"))
        XCTAssertFalse(content.contains("route_point"))
        XCTAssertFalse(content.contains("Apple Watch"))
        XCTAssertFalse(content.contains("com.apple.health"))
        XCTAssertFalse(content.contains("latitude="))
        XCTAssertFalse(content.contains("longitude="))
        for key in [
            "source_name", "source_bundle_identifier", "device",
            "horizontal_accuracy_m", "vertical_accuracy_m", "speed_accuracy_mps",
            "course_degrees", "course_accuracy_degrees", "floor", "simulated", "accessory",
            "sample_uuid", "route_uuid", "activity_uuid", "source_version", "product_type", "os_version"
        ] {
            XCTAssertFalse(content.contains(key), "Unexpected exported field: \(key)")
        }
        for row in content.replacingOccurrences(of: "\u{FEFF}", with: "")
            .components(separatedBy: "\r\n") where !row.isEmpty {
            XCTAssertEqual(row.components(separatedBy: ",").count, 19)
        }
    }

    func testCSVExportOmitsNonRunningMetricsAndPreservesRawRunningSamples() throws {
        let run = makeRun()
        let excluded = ["AppleStandTime", "FlightsClimbed", "BasalEnergyBurned"]
        let retained = ["HeartRate", "RunningSpeed", "StepCount"]
        let records = (excluded + retained).flatMap { name in
            [WorkoutHealthRecord.Kind.statistic, .quantitySample].map { kind in
                WorkoutHealthRecord(
                    kind: kind,
                    metric: "HKQuantityTypeIdentifier\(name)",
                    startDate: run.startDate,
                    endDate: run.endDate,
                    value: 123,
                    minimum: nil,
                    maximum: nil,
                    unit: "test_unit",
                    sourceName: "Apple Watch",
                    sourceBundleIdentifier: "com.apple.health",
                    device: "Apple Watch",
                    details: "sample_uuid=sample-id;value=average;weather=clear"
                )
            }
        }
        let url = try OutdoorRunCSVExporter.export(
            [run],
            healthData: [WorkoutHealthExport(workoutID: run.id, records: records)]
        )
        defer { try? FileManager.default.removeItem(at: url) }
        let content = try String(contentsOf: url, encoding: .utf8)
        for name in excluded {
            XCTAssertFalse(content.contains("HKQuantityTypeIdentifier\(name)"))
        }
        for name in retained {
            let rows = content.components(separatedBy: "\r\n").filter {
                $0.contains("HKQuantityTypeIdentifier\(name)")
            }
            XCTAssertEqual(rows.count, 2)
            XCTAssertTrue(rows.contains { $0.contains(",statistic,") })
            XCTAssertTrue(rows.contains { $0.contains(",quantity_sample,") })
            XCTAssertTrue(rows.allSatisfy { $0.contains("123.00000000") })
        }
        XCTAssertTrue(content.contains(run.id.uuidString))
        XCTAssertTrue(content.contains("value=average;weather=clear"))
        XCTAssertFalse(content.contains("sample_uuid"))
    }

    func testElevationExportPreservesMinuteStatisticsAndLabelsEstimatedTotals() throws {
        let run = makeRun()
        let samples = [
            ElevationTimelineSample(elapsedSeconds: 0, meters: 100),
            ElevationTimelineSample(elapsedSeconds: 30, meters: 110),
            ElevationTimelineSample(elapsedSeconds: 60, meters: 115),
            ElevationTimelineSample(elapsedSeconds: 120, meters: 108),
            ElevationTimelineSample(elapsedSeconds: 300, meters: 200),
            ElevationTimelineSample(elapsedSeconds: -1, meters: 0),
            ElevationTimelineSample(elapsedSeconds: 700, meters: 0),
            ElevationTimelineSample(elapsedSeconds: 90, meters: .nan)
        ]
        let records = WorkoutElevationExport.records(
            samples: samples, startDate: run.startDate, endDate: run.endDate
        )
        let minutes = records.filter { $0.metric == "elevation_minute" }
        XCTAssertEqual(minutes.count, 4)
        XCTAssertEqual(minutes.first?.value, 105)
        XCTAssertEqual(minutes.first?.minimum, 100)
        XCTAssertEqual(minutes.first?.maximum, 110)
        XCTAssertEqual(records.first { $0.metric == "estimated_elevation_gain" }?.value, 10)
        XCTAssertEqual(records.first { $0.metric == "estimated_elevation_loss" }?.value, 7)
        let url = try OutdoorRunCSVExporter.export(
            [run], healthData: [WorkoutHealthExport(workoutID: run.id, records: records)]
        )
        defer { try? FileManager.default.removeItem(at: url) }
        let content = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(content.contains("elevation_minute"))
        XCTAssertTrue(content.contains("derived_route"))
        XCTAssertTrue(content.contains("method=adjacent_minute_average_difference;gaps=excluded"))
        XCTAssertFalse(content.contains("latitude"))
        XCTAssertFalse(content.contains("longitude"))
        XCTAssertTrue(WorkoutElevationExport.records(
            samples: [], startDate: run.startDate, endDate: run.endDate
        ).isEmpty)
    }

    func testCSVExportDeduplicatesMatchingSummariesAndZonesButPreservesDifferentValues() throws {
        let configuration = makeConfiguration(count: 3)
        let run = makeRun(configuration: configuration)
        func record(
            kind: WorkoutHealthRecord.Kind, metric: String, value: Double,
            minimum: Double? = nil, maximum: Double? = nil, unit: String, details: String
        ) -> WorkoutHealthRecord {
            WorkoutHealthRecord(
                kind: kind, metric: metric, startDate: run.startDate, endDate: run.endDate,
                value: value, minimum: minimum, maximum: maximum, unit: unit,
                sourceName: "Apple Watch", sourceBundleIdentifier: "com.apple.health",
                device: "Apple Watch", details: details
            )
        }
        let summary = record(
            kind: .workout, metric: "workout_summary", value: run.duration,
            unit: "seconds", details: "activity_type=37;weather=clear"
        )
        let zones = configuration.zones.map { zone in
            record(
                kind: .heartRateZone, metric: "apple_workout_zone_\(zone.number)",
                value: zone.duration, minimum: zone.minimumBPM, maximum: zone.maximumBPM,
                unit: "seconds; bounds=bpm",
                details: "configuration_source=\(configuration.source.rawValue)"
            )
        }
        let differentZone = record(
            kind: .heartRateZone, metric: "apple_workout_zone_1", value: 999,
            unit: "seconds; bounds=bpm",
            details: "configuration_source=\(configuration.source.rawValue)"
        )
        let sample = record(
            kind: .quantitySample, metric: "HKQuantityTypeIdentifierHeartRate", value: 140,
            unit: "bpm", details: "sample_uuid=first"
        )
        let duplicateSample = record(
            kind: .quantitySample, metric: "HKQuantityTypeIdentifierHeartRate", value: 140,
            unit: "bpm", details: "sample_uuid=second"
        )
        let differentSample = record(
            kind: .quantitySample, metric: "HKQuantityTypeIdentifierHeartRate", value: 150,
            unit: "bpm", details: "sample_uuid=third"
        )
        let url = try OutdoorRunCSVExporter.export(
            [run], healthData: [WorkoutHealthExport(
                workoutID: run.id,
                records: [summary, summary] + zones + [differentZone, sample, duplicateSample, differentSample]
            )]
        )
        defer { try? FileManager.default.removeItem(at: url) }
        let content = try String(contentsOf: url, encoding: .utf8)
        let rows = content.components(separatedBy: "\r\n")
        XCTAssertFalse(content.contains("workout_summary"))
        XCTAssertTrue(content.contains("activity_type=37;weather=clear"))
        XCTAssertEqual(rows.filter {
            let fields = $0.components(separatedBy: ",")
            return fields.count > 5 && fields[5] == "heart_rate_zone"
        }.count, 3)
        XCTAssertEqual(rows.filter { $0.contains("apple_workout_zone_1") }.count, 1)
        XCTAssertFalse(content.contains("apple_workout_zone_2"))
        XCTAssertTrue(content.contains("999.00000000"))
        XCTAssertEqual(rows.filter { $0.contains("HKQuantityTypeIdentifierHeartRate") }.count, 2)
        XCTAssertTrue(content.contains("140.00000000"))
        XCTAssertTrue(content.contains("150.00000000"))
        XCTAssertTrue(content.contains("configuration_source=\(configuration.source.rawValue)"))
    }

    @MainActor
    func testRefreshFailureRetainsLastSuccessfulDataAndMarksItStale() async {
        let loader = MockHealthDataLoader(results: [
            .success([makeRun()]),
            .failure(MockError.failed)
        ])
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = HealthDataStore(
            healthKit: loader,
            cache: ProcessedRunCache(directory: directory)
        )

        await store.load()
        let originalIDs = store.runs.map(\.id)
        await store.refresh()

        XCTAssertEqual(store.runs.map(\.id), originalIDs)
        XCTAssertEqual(store.dataFreshness, .stale)
        XCTAssertEqual(store.dataIssue, .refreshFailed)
    }

    @MainActor
    func testSuccessfulEmptyRefreshClearsDisplayedAndCachedRuns() async {
        let loader = MockHealthDataLoader(results: [
            .success([makeRun()]),
            .success([])
        ])
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = ProcessedRunCache(directory: directory)
        let store = HealthDataStore(healthKit: loader, cache: cache)

        await store.load()
        await store.refresh()

        XCTAssertTrue(store.runs.isEmpty)
        XCTAssertEqual(store.dataFreshness, .current)
        let snapshot = await cache.load()
        XCTAssertNil(snapshot)
    }

    @MainActor
    func testColdLoadPublishesRecentRunBeforeLoadingHistory() async throws {
        let recentRun = makeRun()
        let olderRun = makeRun()
        let loader = StagedHealthDataLoader(
            recentRuns: [recentRun],
            historicalRuns: [olderRun, recentRun]
        )
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = ProcessedRunCache(directory: directory)
        let store = HealthDataStore(healthKit: loader, cache: cache)

        await store.load()

        XCTAssertEqual(store.runs.map(\.id), [recentRun.id])
        let initialRecentLoadCount = await loader.recentLoadCount()
        let initialHistoryLoadCount = await loader.historyLoadCount()
        XCTAssertEqual(initialRecentLoadCount, 1)
        XCTAssertEqual(initialHistoryLoadCount, 0)

        for _ in 0..<30 where store.runs.count != 2 {
            try await Task.sleep(for: .milliseconds(50))
        }

        XCTAssertEqual(store.runs.map(\.id), [olderRun.id, recentRun.id])
        let completedHistoryLoadCount = await loader.historyLoadCount()
        XCTAssertEqual(completedHistoryLoadCount, 1)

        var cachedRunCount = await cache.load()?.runs.count
        for _ in 0..<10 where cachedRunCount != 2 {
            try await Task.sleep(for: .milliseconds(20))
            cachedRunCount = await cache.load()?.runs.count
        }
        XCTAssertEqual(cachedRunCount, 2)
    }

    func testSupportsThreeAppleWorkoutZones() {
        assertSupportedZoneCount(3)
    }

    func testSupportsFiveAppleWorkoutZones() {
        assertSupportedZoneCount(5)
    }

    func testSupportsSixAppleWorkoutZones() {
        assertSupportedZoneCount(6)
    }

    func testSupportsNineAppleWorkoutZones() {
        assertSupportedZoneCount(9)
    }

    func testZoneAggregationReportsConfigurationChangesWithoutBorrowingLatestBounds() {
        let first = makeRun(configuration: makeConfiguration(count: 5, boundaryOffset: 0))
        let second = makeRun(configuration: makeConfiguration(count: 5, boundaryOffset: 5))

        let analysis = HeartRateZoneAnalysis.make(for: [first, second])

        XCTAssertTrue(analysis.hasConfigurationVariation)
        XCTAssertEqual(analysis.summaries.count, 5)
        XCTAssertTrue(analysis.summaries.allSatisfy { $0.boundaries == .varied })
    }

    func testZoneAggregationKeepsMissingWorkoutExplicit() {
        let analysis = HeartRateZoneAnalysis.make(for: [
            makeRun(configuration: makeConfiguration(count: 3)),
            makeRun(configuration: nil)
        ])

        XCTAssertEqual(analysis.workoutCountWithZones, 1)
        XCTAssertEqual(analysis.workoutCountWithoutZones, 1)
        XCTAssertEqual(analysis.summaries.map(\.number), [1, 2, 3])
    }

    func testHeartRateTimelineDetectsRealGapsBeforeChartDownsampling() {
        let segments = HeartRateTimeline.segmentIndices(
            for: [0, 10, 20, 30, 60, 70, 80]
        )

        XCTAssertEqual(segments, [0, 0, 0, 0, 1, 1, 1])
        XCTAssertEqual([segments[0], segments[3], segments[4], segments[6]], [0, 0, 1, 1])
    }

    func testCadenceNormalizesPartialMinuteAndRecordsCoverage() throws {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let stepType = try XCTUnwrap(
            HKObjectType.quantityType(forIdentifier: .stepCount)
        )
        let sample = HKQuantitySample(
            type: stepType,
            quantity: HKQuantity(unit: .count(), doubleValue: 60),
            start: start,
            end: start.addingTimeInterval(30)
        )

        let cadence = HealthDataProcessor.minuteCadence(
            workoutID: UUID(),
            workoutStart: start,
            workoutEnd: start.addingTimeInterval(60),
            samples: [sample],
            deduplicatedStepCounts: [60]
        )

        let first = try XCTUnwrap(cadence.first)
        XCTAssertEqual(first.stepsPerMinute, 120, accuracy: 0.001)
        XCTAssertEqual(first.coverage, 0.5, accuracy: 0.001)
    }

    func testCadenceDoesNotDoubleCountOverlappingHealthKitSources() throws {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let stepType = try XCTUnwrap(
            HKObjectType.quantityType(forIdentifier: .stepCount)
        )
        let overlappingSamples = (0..<2).map { _ in
            HKQuantitySample(
                type: stepType,
                quantity: HKQuantity(unit: .count(), doubleValue: 150),
                start: start,
                end: start.addingTimeInterval(60)
            )
        }

        let cadence = HealthDataProcessor.minuteCadence(
            workoutID: UUID(),
            workoutStart: start,
            workoutEnd: start.addingTimeInterval(60),
            samples: overlappingSamples,
            deduplicatedStepCounts: [150]
        )

        let first = try XCTUnwrap(cadence.first)
        XCTAssertEqual(first.stepsPerMinute, 150, accuracy: 0.001)
        XCTAssertEqual(first.coverage, 1, accuracy: 0.001)
    }

    func testHeartRateIntervalsPreserveRealSamplingGap() throws {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let heartRateType = try XCTUnwrap(
            HKObjectType.quantityType(forIdentifier: .heartRate)
        )
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let samples = [5.0, 205.0].map { offset in
            HKQuantitySample(
                type: heartRateType,
                quantity: HKQuantity(unit: bpm, doubleValue: 140),
                start: start.addingTimeInterval(offset),
                end: start.addingTimeInterval(offset)
            )
        }

        let points = HealthDataProcessor.minuteHeartRate(
            workoutID: UUID(),
            workoutStart: start,
            workoutEnd: start.addingTimeInterval(220),
            samples: samples
        )

        XCTAssertEqual(points.map(\.elapsedSeconds), [0, 200])
    }

    func testMetricSplitsKeepFinalSegmentAtLeastTwoHundredMeters() throws {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let samples = try distanceSamples(
            start: start,
            segments: [(meters: 1_000, seconds: 300), (meters: 200, seconds: 60)]
        )

        let splits = HealthDataProcessor.distanceSplits(
            workoutID: UUID(),
            workoutStart: start,
            workoutEnd: start.addingTimeInterval(360),
            samples: samples,
            unit: .kilometer
        )

        XCTAssertEqual(splits.count, 2)
        XCTAssertEqual(splits.map(\.distanceMeters), [1_000, 200])
        XCTAssertEqual(splits[0].paceSecondsPerUnit, 300, accuracy: 0.001)
        XCTAssertEqual(splits[1].paceSecondsPerUnit, 300, accuracy: 0.001)
        XCTAssertTrue(splits.allSatisfy { $0.unit == .kilometer })
    }

    func testSplitIncludesAverageHeartRateForItsTimeRange() throws {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let heartRateType = try XCTUnwrap(
            HKObjectType.quantityType(forIdentifier: .heartRate)
        )
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let heartRates = [(60.0, 140.0), (240.0, 160.0), (310.0, 180.0)].map {
            offset, value in
            HKQuantitySample(
                type: heartRateType,
                quantity: HKQuantity(unit: bpm, doubleValue: value),
                start: start.addingTimeInterval(offset),
                end: start.addingTimeInterval(offset)
            )
        }
        let samples = try distanceSamples(
            start: start,
            segments: [(meters: 1_000, seconds: 300)]
        )

        let splits = HealthDataProcessor.distanceSplits(
            workoutID: UUID(),
            workoutStart: start,
            workoutEnd: start.addingTimeInterval(320),
            samples: samples,
            heartRateSamples: heartRates,
            unit: .kilometer
        )

        XCTAssertEqual(splits.count, 1)
        XCTAssertEqual(
            try XCTUnwrap(splits[0].averageHeartRateBPM),
            150,
            accuracy: 0.001
        )
    }

    func testSplitIncludesDurationWeightedAverageCadence() throws {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let workoutID = UUID()
        let cadence = [
            MinuteCadence(
                workoutID: workoutID,
                elapsedMinute: 1,
                stepsPerMinute: 150,
                coverage: 1
            ),
            MinuteCadence(
                workoutID: workoutID,
                elapsedMinute: 2,
                stepsPerMinute: 170,
                coverage: 1
            )
        ]
        let samples = try distanceSamples(
            start: start,
            segments: [(meters: 1_000, seconds: 120)]
        )

        let splits = HealthDataProcessor.distanceSplits(
            workoutID: workoutID,
            workoutStart: start,
            workoutEnd: start.addingTimeInterval(120),
            samples: samples,
            cadenceSamples: cadence,
            unit: .kilometer
        )

        XCTAssertEqual(splits.count, 1)
        XCTAssertEqual(
            try XCTUnwrap(splits[0].averageCadenceSPM),
            160,
            accuracy: 0.001
        )
    }

    func testTwoHundredMeterRunIsKeptAsPartialSplit() throws {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let samples = try distanceSamples(
            start: start,
            segments: [(meters: 200, seconds: 60)]
        )

        let splits = HealthDataProcessor.distanceSplits(
            workoutID: UUID(),
            workoutStart: start,
            workoutEnd: start.addingTimeInterval(60),
            samples: samples,
            unit: .kilometer
        )

        XCTAssertEqual(splits.count, 1)
        XCTAssertEqual(splits[0].distanceMeters, 200, accuracy: 0.001)
        XCTAssertEqual(splits[0].paceSecondsPerUnit, 300, accuracy: 0.001)
    }

    func testRunUnderTwoHundredMetersIsIgnored() throws {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let samples = try distanceSamples(
            start: start,
            segments: [(meters: 199, seconds: 60)]
        )

        let splits = HealthDataProcessor.distanceSplits(
            workoutID: UUID(),
            workoutStart: start,
            workoutEnd: start.addingTimeInterval(60),
            samples: samples,
            unit: .mile
        )

        XCTAssertTrue(splits.isEmpty)
    }

    func testMetricSplitsIgnoreOnlyFinalSegmentUnderTwoHundredMeters() throws {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let samples = try distanceSamples(
            start: start,
            segments: [(meters: 1_000, seconds: 300), (meters: 199, seconds: 60)]
        )

        let splits = HealthDataProcessor.distanceSplits(
            workoutID: UUID(),
            workoutStart: start,
            workoutEnd: start.addingTimeInterval(360),
            samples: samples,
            unit: .kilometer
        )

        XCTAssertEqual(splits.count, 1)
        XCTAssertEqual(splits[0].distanceMeters, 1_000, accuracy: 0.001)
    }

    func testMileSplitsUseMileBoundariesAndKeepTwoHundredMeterRemainder() throws {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let samples = try distanceSamples(
            start: start,
            segments: [
                (meters: 1_000, seconds: 200),
                (meters: 809.344, seconds: 161.8688)
            ]
        )

        let splits = HealthDataProcessor.distanceSplits(
            workoutID: UUID(),
            workoutStart: start,
            workoutEnd: start.addingTimeInterval(361.8688),
            samples: samples,
            unit: .mile
        )

        XCTAssertEqual(splits.count, 2)
        XCTAssertEqual(splits[0].distanceMeters, 1_609.344, accuracy: 0.001)
        XCTAssertEqual(splits[1].distanceMeters, 200, accuracy: 0.001)
        XCTAssertEqual(splits[0].paceSecondsPerUnit, 321.8688, accuracy: 0.001)
        XCTAssertEqual(splits[1].paceSecondsPerUnit, 321.8688, accuracy: 0.001)
        XCTAssertTrue(splits.allSatisfy { $0.unit == .mile })
    }

    func testRunningEfficiencyUsesDurationWeightedSpeed() throws {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let end = start.addingTimeInterval(190)
        let heartRateType = try XCTUnwrap(
            HKObjectType.quantityType(forIdentifier: .heartRate)
        )
        let speedType = try XCTUnwrap(
            HKObjectType.quantityType(forIdentifier: .runningSpeed)
        )
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let speedUnit = HKUnit.meter().unitDivided(by: .second())
        var heartRates: [HKQuantitySample] = []
        var speeds: [HKQuantitySample] = []
        for interval in 0..<19 {
            let intervalStart = start.addingTimeInterval(Double(interval * 10))
            heartRates.append(HKQuantitySample(
                type: heartRateType,
                quantity: HKQuantity(unit: bpm, doubleValue: 120),
                start: intervalStart.addingTimeInterval(5),
                end: intervalStart.addingTimeInterval(5)
            ))
            speeds.append(HKQuantitySample(
                type: speedType,
                quantity: HKQuantity(unit: speedUnit, doubleValue: 2),
                start: intervalStart,
                end: intervalStart.addingTimeInterval(9)
            ))
            speeds.append(HKQuantitySample(
                type: speedType,
                quantity: HKQuantity(unit: speedUnit, doubleValue: 6),
                start: intervalStart.addingTimeInterval(9),
                end: intervalStart.addingTimeInterval(10)
            ))
        }

        let result = HealthDataProcessor.runningMetrics(
            workoutStart: start,
            workoutEnd: end,
            heartRateSamples: heartRates,
            speedSamples: speeds,
            distanceSamples: [],
            workoutEvents: []
        ).runningEfficiency

        XCTAssertEqual(result.status, .available)
        XCTAssertEqual(
            try XCTUnwrap(result.averageSpeedKilometersPerHour),
            8.64,
            accuracy: 0.001
        )
    }

    func testRunningTimelineUsesHealthKitSpeedHeartRateAndStride() throws {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let heartRateType = try XCTUnwrap(
            HKObjectType.quantityType(forIdentifier: .heartRate)
        )
        let speedType = try XCTUnwrap(
            HKObjectType.quantityType(forIdentifier: .runningSpeed)
        )
        let strideType = try XCTUnwrap(
            HKObjectType.quantityType(forIdentifier: .runningStrideLength)
        )
        let heartRate = HKQuantitySample(
            type: heartRateType,
            quantity: HKQuantity(
                unit: HKUnit.count().unitDivided(by: .minute()),
                doubleValue: 150
            ),
            start: start.addingTimeInterval(5),
            end: start.addingTimeInterval(5)
        )
        let speed = HKQuantitySample(
            type: speedType,
            quantity: HKQuantity(
                unit: HKUnit.meter().unitDivided(by: .second()),
                doubleValue: 4
            ),
            start: start,
            end: start.addingTimeInterval(10)
        )
        let stride = HKQuantitySample(
            type: strideType,
            quantity: HKQuantity(unit: .meter(), doubleValue: 1.2),
            start: start,
            end: start.addingTimeInterval(10)
        )

        let metrics = HealthDataProcessor.runningMetrics(
            workoutStart: start,
            workoutEnd: start.addingTimeInterval(10),
            heartRateSamples: [heartRate],
            speedSamples: [speed],
            distanceSamples: [],
            workoutEvents: [],
            strideLengthSamples: [stride]
        )

        let point = try XCTUnwrap(metrics.runningTimeline.first)
        XCTAssertEqual(point.elapsedSeconds, 0)
        XCTAssertEqual(point.heartRateBPM, 150, accuracy: 0.001)
        XCTAssertEqual(point.paceSecondsPerKilometer, 250, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(point.strideLengthMeters), 1.2, accuracy: 0.001)
    }

    func testRunningWarmupUsesWorkoutElapsedTimeAcrossPause() throws {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let end = start.addingTimeInterval(300)
        let heartRateType = try XCTUnwrap(
            HKObjectType.quantityType(forIdentifier: .heartRate)
        )
        let speedType = try XCTUnwrap(
            HKObjectType.quantityType(forIdentifier: .runningSpeed)
        )
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let speedUnit = HKUnit.meter().unitDivided(by: .second())
        let activeIntervals = [0, 10] + Array(stride(from: 200, to: 300, by: 10))
        let heartRates = activeIntervals.map { offset in
            HKQuantitySample(
                type: heartRateType,
                quantity: HKQuantity(unit: bpm, doubleValue: 130),
                start: start.addingTimeInterval(Double(offset + 5)),
                end: start.addingTimeInterval(Double(offset + 5))
            )
        }
        let speeds = activeIntervals.map { offset in
            HKQuantitySample(
                type: speedType,
                quantity: HKQuantity(unit: speedUnit, doubleValue: 3),
                start: start.addingTimeInterval(Double(offset)),
                end: start.addingTimeInterval(Double(offset + 10))
            )
        }
        let events = [
            HKWorkoutEvent(
                type: .pause,
                dateInterval: DateInterval(start: start.addingTimeInterval(20), duration: 0),
                metadata: nil
            ),
            HKWorkoutEvent(
                type: .resume,
                dateInterval: DateInterval(start: start.addingTimeInterval(200), duration: 0),
                metadata: nil
            )
        ]

        let result = HealthDataProcessor.runningMetrics(
            workoutStart: start,
            workoutEnd: end,
            heartRateSamples: heartRates,
            speedSamples: speeds,
            distanceSamples: [],
            workoutEvents: events
        ).runningEfficiency

        XCTAssertEqual(result.status, .available)
        XCTAssertEqual(result.effectiveDuration, 100, accuracy: 0.001)
    }

    func testElevationChartSamplingKeepsEndpointsAndMaximumCount() {
        let samples = (0..<1_000).map {
            ElevationTimelineSample(elapsedSeconds: $0, meters: Double($0))
        }

        let displayed = ElevationTimeline.samplesForChart(samples, maximumCount: 100)

        XCTAssertEqual(displayed.count, 100)
        XCTAssertEqual(displayed.first?.elapsedSeconds, 0)
        XCTAssertEqual(displayed.last?.elapsedSeconds, 999)
    }

    func testRunningTimelineSamplingKeepsEndpointsAndMaximumCount() {
        let samples = (0..<1_000).map {
            RunningTimelineSample(
                elapsedSeconds: $0,
                heartRateBPM: 150,
                paceSecondsPerKilometer: 360,
                strideLengthMeters: nil
            )
        }

        let displayed = RunningTimeline.samplesForChart(samples, maximumCount: 120)

        XCTAssertEqual(displayed.count, 120)
        XCTAssertEqual(displayed.first?.elapsedSeconds, 0)
        XCTAssertEqual(displayed.last?.elapsedSeconds, 999)
    }

    private func makeRun(
        configuration: WorkoutHeartRateZoneConfiguration? = nil
    ) -> OutdoorRun {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        return OutdoorRun(
            id: UUID(),
            startDate: start,
            endDate: start.addingTimeInterval(600),
            duration: 600,
            distanceKm: 1.5,
            distanceSplits: [],
            minuteHeartRateData: [],
            minuteCadenceData: [],
            runningEfficiency: .insufficient(),
            effectiveRunningHeartRates: [],
            runningTimelineData: [],
            heartRateZoneConfiguration: configuration
        )
    }

    private func assertSupportedZoneCount(_ count: Int) {
        let configuration = makeConfiguration(count: count)
        let analysis = HeartRateZoneAnalysis.make(for: [
            makeRun(configuration: configuration)
        ])

        XCTAssertEqual(configuration.zoneCount, count)
        XCTAssertEqual(analysis.summaries.map(\.number), Array(1...count))
        XCTAssertFalse(analysis.hasConfigurationVariation)
        XCTAssertEqual(
            analysis.summaries.reduce(0) { $0 + $1.percentage },
            100,
            accuracy: 0.001
        )
    }

    private func makeConfiguration(
        count: Int,
        boundaryOffset: Double = 0
    ) -> WorkoutHeartRateZoneConfiguration {
        WorkoutHeartRateZoneConfiguration(
            source: .systemAutomatic,
            zones: (1...count).map { number in
                WorkoutHeartRateZone(
                    number: number,
                    duration: Double(number * 60),
                    minimumBPM: number == 1
                        ? nil
                        : 90 + Double(number * 10) + boundaryOffset,
                    maximumBPM: number == count
                        ? nil
                        : 100 + Double(number * 10) + boundaryOffset
                )
            }
        )
    }

    private func distanceSamples(
        start: Date,
        segments: [(meters: Double, seconds: TimeInterval)]
    ) throws -> [HKQuantitySample] {
        let distanceType = try XCTUnwrap(
            HKObjectType.quantityType(forIdentifier: .distanceWalkingRunning)
        )
        var segmentStart = start
        return segments.map { segment in
            let segmentEnd = segmentStart.addingTimeInterval(segment.seconds)
            defer { segmentStart = segmentEnd }
            return HKQuantitySample(
                type: distanceType,
                quantity: HKQuantity(unit: .meter(), doubleValue: segment.meters),
                start: segmentStart,
                end: segmentEnd
            )
        }
    }
}

private enum MockError: Error, Sendable {
    case failed
}

private actor MockHealthDataLoader: HealthDataLoading {
    private var results: [Result<[OutdoorRun], MockError>]

    init(results: [Result<[OutdoorRun], MockError>]) {
        self.results = results
    }

    func requestAuthorization() async throws {}

    func loadOutdoorRuns() async throws -> [OutdoorRun] {
        guard !results.isEmpty else { return [] }
        return try results.removeFirst().get()
    }
}

private actor StagedHealthDataLoader: HealthDataLoading {
    private let recentRuns: [OutdoorRun]
    private let historicalRuns: [OutdoorRun]
    private var recentLoads = 0
    private var historyLoads = 0

    init(recentRuns: [OutdoorRun], historicalRuns: [OutdoorRun]) {
        self.recentRuns = recentRuns
        self.historicalRuns = historicalRuns
    }

    func requestAuthorization() async throws {}

    func loadRecentOutdoorRuns(limit: Int) async throws -> [OutdoorRun]? {
        recentLoads += 1
        return Array(recentRuns.suffix(max(1, limit)))
    }

    func loadOutdoorRuns() async throws -> [OutdoorRun] {
        historyLoads += 1
        return historicalRuns
    }

    func recentLoadCount() -> Int { recentLoads }
    func historyLoadCount() -> Int { historyLoads }
}
