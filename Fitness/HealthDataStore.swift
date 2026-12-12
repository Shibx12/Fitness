import Foundation

@MainActor
final class HealthDataStore: ObservableObject {
    enum State {
        case idle
        case loading
        case loaded
        case unavailable
    }

    enum DataFreshness: Equatable {
        case current
        case stale
    }

    enum DataIssue: Equatable {
        case healthDataUnavailable
        case refreshFailed
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var runs: [OutdoorRun] = []
    @Published private(set) var isRefreshing = false
    @Published private(set) var dataFreshness: DataFreshness = .current
    @Published private(set) var dataIssue: DataIssue?
    private let healthKit: any HealthDataLoading
    private let cache: ProcessedRunCache
    private var elevationCache: [UUID: [ElevationTimelineSample]] = [:]
    private var hasLoaded = false
    private var isAuthorizedForThisLaunch = false
    private var historyRefreshTask: Task<Void, Never>?

    init(
        healthKit: any HealthDataLoading = HealthKitManager(),
        cache: ProcessedRunCache = ProcessedRunCache()
    ) {
        self.healthKit = healthKit
        self.cache = cache
    }

    func load() async {
        guard !hasLoaded else { return }
        state = .loading

        let cached = await cache.load()
        if let cached {
            runs = cached.runs
            hasLoaded = true
            state = .loaded
            dataFreshness = cached.isFresh ? .current : .stale
            if !cached.isFresh {
                scheduleHistoricalRefresh()
            }
            return
        }

        do {
            try await authorizeIfNeeded()
            if let recentRuns = try await healthKit.loadRecentOutdoorRuns(limit: 1) {
                apply(recentRuns)
                if recentRuns.isEmpty {
                    await cache.clear()
                } else {
                    scheduleHistoricalRefresh()
                }
            } else {
                let refreshedRuns = try await healthKit.loadOutdoorRuns()
                apply(refreshedRuns)
                await persist(refreshedRuns)
            }
        } catch is CancellationError {
            state = .idle
        } catch {
            state = .unavailable
            dataIssue = .healthDataUnavailable
        }
    }

    private func scheduleHistoricalRefresh() {
        historyRefreshTask?.cancel()
        historyRefreshTask = Task(priority: .utility) { [weak self] in
            guard let self else { return }
            do {
                try await Task.sleep(for: .milliseconds(350))
                try await authorizeIfNeeded()
                let refreshedRuns = try await healthKit.loadOutdoorRuns()
                try Task.checkCancellation()
                apply(refreshedRuns)
                await persist(refreshedRuns)
            } catch is CancellationError {
                return
            } catch {
                if !runs.isEmpty {
                    dataFreshness = .stale
                    dataIssue = .refreshFailed
                }
            }
        }
    }

    private func apply(_ refreshedRuns: [OutdoorRun]) {
        runs = refreshedRuns
        hasLoaded = true
        state = .loaded
        dataFreshness = .current
        dataIssue = nil
    }

    private func authorizeIfNeeded() async throws {
        guard !isAuthorizedForThisLaunch else { return }
        try await healthKit.requestAuthorization()
        isAuthorizedForThisLaunch = true
    }

    private func persist(_ refreshedRuns: [OutdoorRun]) async {
        if refreshedRuns.isEmpty {
            await cache.clear()
        } else {
            await cache.save(refreshedRuns)
        }
    }

    func refresh() async {
        guard !isRefreshing else { return }
        historyRefreshTask?.cancel()
        historyRefreshTask = nil
        isRefreshing = true
        defer { isRefreshing = false }

        do {
            try await authorizeIfNeeded()
            let refreshedRuns = try await healthKit.loadOutdoorRuns()

            apply(refreshedRuns)
            await persist(refreshedRuns)
        } catch is CancellationError {
            return
        } catch {
            if runs.isEmpty {
                state = .unavailable
                dataIssue = .healthDataUnavailable
            } else {
                dataFreshness = .stale
                dataIssue = .refreshFailed
            }
        }
    }

    func exportData(for workoutIDs: Set<UUID>) async throws -> [WorkoutHealthExport] {
        try await healthKit.loadWorkoutExportData(for: workoutIDs)
    }

    func elevationData(for workoutID: UUID) async throws -> [ElevationTimelineSample] {
        if let cached = elevationCache[workoutID] {
            return cached
        }
        let samples = try await healthKit.loadWorkoutElevationData(for: workoutID)
        elevationCache[workoutID] = samples
        return samples
    }
}

actor ProcessedRunCache {
    struct Snapshot: Sendable {
        let runs: [OutdoorRun]
        let isFresh: Bool
    }

    private struct Payload: Codable {
        let schemaVersion: Int
        let distanceUnit: RunningDistanceUnit
        let savedAt: Date
        let runs: [OutdoorRun]
    }

    private static let schemaVersion = 9
    private let freshnessInterval: TimeInterval = 15 * 60
    private let cacheURL: URL
    private let legacyCacheURLs: [URL]
    private let applicationSupportLegacyURL: URL?
    private let distanceUnit: RunningDistanceUnit

    init(
        directory: URL? = nil,
        legacyCacheURL: URL? = nil,
        distanceUnit: RunningDistanceUnit = .preferred()
    ) {
        self.distanceUnit = distanceUnit
        let fileManager = FileManager.default
        let resolvedDirectory = directory ?? fileManager
            .urls(for: .cachesDirectory, in: .userDomainMask)[0]
        cacheURL = resolvedDirectory
            .appendingPathComponent("ProcessedOutdoorRuns-v9.plist", isDirectory: false)
        if let legacyCacheURL {
            legacyCacheURLs = [legacyCacheURL]
        } else {
            legacyCacheURLs = [
                resolvedDirectory.appendingPathComponent("ProcessedOutdoorRuns-v8.json"),
                resolvedDirectory.appendingPathComponent("ProcessedOutdoorRuns-v7.json"),
                resolvedDirectory.appendingPathComponent("ProcessedOutdoorRuns-v6.json"),
                resolvedDirectory.appendingPathComponent("ProcessedOutdoorRuns-v5.json"),
                resolvedDirectory.appendingPathComponent("ProcessedOutdoorRuns-v4.json"),
                resolvedDirectory.appendingPathComponent("ProcessedOutdoorRuns-v3.json"),
                resolvedDirectory.appendingPathComponent("ProcessedOutdoorRuns-v2.json")
            ]
        }
        applicationSupportLegacyURL = directory == nil
            ? fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("ProcessedOutdoorRuns.json", isDirectory: false)
            : nil
    }

    func load() -> Snapshot? {
        do {
            let data = try Data(contentsOf: cacheURL, options: .mappedIfSafe)
            let payload = try PropertyListDecoder().decode(Payload.self, from: data)
            guard payload.schemaVersion == Self.schemaVersion,
                  payload.distanceUnit == distanceUnit else {
                try? FileManager.default.removeItem(at: cacheURL)
                return nil
            }
            return Snapshot(
                runs: payload.runs,
                isFresh: Date().timeIntervalSince(payload.savedAt) < freshnessInterval
            )
        } catch {
            try? FileManager.default.removeItem(at: cacheURL)
            removeLegacyCache()
            return nil
        }
    }

    func save(_ runs: [OutdoorRun]) {
        removeLegacyCache()
        do {
            let fileManager = FileManager.default
            try fileManager.createDirectory(
                at: cacheURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let payload = Payload(
                schemaVersion: Self.schemaVersion,
                distanceUnit: distanceUnit,
                savedAt: Date(),
                runs: runs
            )
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            let data = try encoder.encode(payload)
            try data.write(
                to: cacheURL,
                options: [.atomic, .completeFileProtection]
            )
            var resourceValues = URLResourceValues()
            resourceValues.isExcludedFromBackup = true
            var savedURL = cacheURL
            try savedURL.setResourceValues(resourceValues)
        } catch {
            // Cache failure must not prevent HealthKit data from being displayed.
        }
    }

    func clear() {
        try? FileManager.default.removeItem(at: cacheURL)
        removeLegacyCache()
    }

    private func removeLegacyCache() {
        for legacyCacheURL in legacyCacheURLs {
            try? FileManager.default.removeItem(at: legacyCacheURL)
        }
        if let applicationSupportLegacyURL {
            try? FileManager.default.removeItem(at: applicationSupportLegacyURL)
        }
    }
}
