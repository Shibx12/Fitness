import Charts
import SwiftUI
import UIKit

struct LatestRunVitalsCardView: View {
    @EnvironmentObject private var store: HealthDataStore
    @State private var selectedElapsedSeconds: Double?
    @State private var elevationSamples: [ElevationTimelineSample] = []
    private let heartRateRed = Color.red
    private let paceBlue = Color(red: 0.505_882, green: 0.831_373, blue: 0.980_392)
    private let elevationGreen = Color(red: 0.133_333, green: 0.772_549, blue: 0.368_627)

    private struct ChartPoint: Identifiable {
        let sample: RunningTimelineSample
        let segment: Int

        var id: String { "\(segment)-\(sample.elapsedSeconds)" }
    }

    private struct ElevationChartPoint: Identifiable {
        let sample: ElevationTimelineSample
        let segment: Int

        var id: String { "elevation-\(segment)-\(sample.elapsedSeconds)" }
    }

    private let latestRun: OutdoorRun?
    private let samples: [RunningTimelineSample]
    private let chartPoints: [ChartPoint]
    private let heartRateMinimum: Double
    private let heartRateMaximum: Double
    private let paceMinimum: Double
    private let paceMaximum: Double

    init(runs: [OutdoorRun]) {
        let latestRun = runs.max { $0.startDate < $1.startDate }
        let samples = latestRun?.runningTimelineData.sorted {
            $0.elapsedSeconds < $1.elapsedSeconds
        } ?? []
        let displayedSamples = RunningTimeline.samplesForChart(samples)
        let segments = HeartRateTimeline.segmentIndices(
            for: displayedSamples.map(\.elapsedSeconds)
        )
        self.latestRun = latestRun
        self.samples = samples
        chartPoints = displayedSamples.indices.map { index in
            ChartPoint(sample: displayedSamples[index], segment: segments[index])
        }
        heartRateMinimum = samples.map(\.heartRateBPM).min() ?? 0
        heartRateMaximum = samples.map(\.heartRateBPM).max() ?? 1
        paceMinimum = samples.map(\.paceSecondsPerKilometer).min() ?? 0
        paceMaximum = samples.map(\.paceSecondsPerKilometer).max() ?? 1
    }

    private var elevationChartPoints: [ElevationChartPoint] {
        let segments = HeartRateTimeline.segmentIndices(
            for: elevationSamples.map(\.elapsedSeconds)
        )
        return elevationSamples.indices.map { index in
            ElevationChartPoint(sample: elevationSamples[index], segment: segments[index])
        }
    }

    var body: some View {
        AnalyticsCard(title: "最近一次跑步") {
            if samples.isEmpty {
                Text("最近一次跑步没有可同时显示的心率和配速数据")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 140)
            } else {
                trendCharts
            }
        }
        .task(id: latestRun?.id) {
            elevationSamples = []
            guard let workoutID = latestRun?.id else { return }
            do {
                elevationSamples = ElevationTimeline.samplesForChart(
                    try await store.elevationData(for: workoutID)
                )
            } catch is CancellationError {
                return
            } catch {
                elevationSamples = []
            }
        }
    }

    private var trendCharts: some View {
        VStack(spacing: 12) {
            trendSection(
                title: "心率",
                value: heartRateText,
                color: heartRateRed
            ) {
                heartRateChart
            }

            trendSection(
                title: "配速",
                value: paceText,
                color: paceBlue
            ) {
                paceChart
            }

            trendSection(
                title: "海拔",
                value: elevationText,
                color: elevationGreen
            ) {
                elevationChart
            }
        }
    }

    private var heartRateChart: some View {
        Chart {
            ForEach(chartPoints) { point in
                LineMark(
                    x: .value("秒", point.sample.elapsedSeconds),
                    y: .value("标准化心率", normalizedHeartRate(point.sample.heartRateBPM)),
                    series: .value("心率分段", "heart-\(point.segment)")
                )
                .foregroundStyle(heartRateRed)
                .lineStyle(StrokeStyle(lineWidth: 2.3, lineCap: .round, lineJoin: .round))
            }

            selectionPoint(
                normalizedValue: selectedHeartRateBPM.map(normalizedHeartRate),
                color: heartRateRed
            )
        }
        .chartXScale(domain: 0...chartDuration)
        .chartYScale(domain: 0...1)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .modifier(
            SmoothChartSelectionModifier(
                selectedElapsedSeconds: $selectedElapsedSeconds,
                duration: chartDuration
            )
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("心率")
        .accessibilityValue("时间 \(selectedTimeText)，心率 \(heartRateText)")
    }

    private var paceChart: some View {
        Chart {
            ForEach(chartPoints) { point in
                LineMark(
                    x: .value("秒", point.sample.elapsedSeconds),
                    y: .value("标准化配速", normalizedPace(point.sample.paceSecondsPerKilometer)),
                    series: .value("配速分段", "pace-\(point.segment)")
                )
                .foregroundStyle(paceBlue)
                .lineStyle(StrokeStyle(lineWidth: 2.3, lineCap: .round, lineJoin: .round))
            }

            selectionPoint(
                normalizedValue: selectedPaceSeconds.map(normalizedPace),
                color: paceBlue
            )
        }
        .chartXScale(domain: 0...chartDuration)
        .chartYScale(domain: 0...1)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .modifier(
            SmoothChartSelectionModifier(
                selectedElapsedSeconds: $selectedElapsedSeconds,
                duration: chartDuration
            )
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("配速")
        .accessibilityValue("时间 \(selectedTimeText)，配速 \(paceText)")
    }

    private var elevationChart: some View {
        Chart {
            ForEach(elevationChartPoints) { point in
                LineMark(
                    x: .value("秒", point.sample.elapsedSeconds),
                    y: .value("标准化海拔", normalizedElevation(point.sample.meters)),
                    series: .value("海拔分段", "elevation-\(point.segment)")
                )
                .foregroundStyle(elevationGreen)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }

            selectionPoint(
                normalizedValue: selectedElevationMeters.map(normalizedElevation),
                color: elevationGreen
            )
        }
        .chartXScale(domain: 0...chartDuration)
        .chartYScale(domain: 0...1)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .modifier(
            SmoothChartSelectionModifier(
                selectedElapsedSeconds: $selectedElapsedSeconds,
                duration: chartDuration
            )
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("海拔")
        .accessibilityValue("时间 \(selectedTimeText)，海拔 \(elevationText)")
    }

    @ChartContentBuilder
    private func selectionPoint(
        normalizedValue: Double?,
        color: Color
    ) -> some ChartContent {
        if let activeElapsedSeconds, let normalizedValue {
            PointMark(
                x: .value("所选时间", activeElapsedSeconds),
                y: .value("所选值", normalizedValue)
            )
            .foregroundStyle(color)
            .symbol {
                ZStack {
                    Circle()
                        .fill(Color(.systemBackground))
                        .frame(width: 12, height: 12)
                    Circle()
                        .fill(color)
                        .frame(width: 8, height: 8)
                }
            }
        }
    }

    private func trendSection<Content: View>(
        title: LocalizedStringResource,
        value: String,
        color: Color,
        @ViewBuilder chart: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Label {
                    Text(title)
                } icon: {
                    Circle()
                        .fill(color)
                        .frame(width: 7, height: 7)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

                Spacer(minLength: 12)

                Text(value)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color(.secondaryLabel))
                    .monospacedDigit()
                    .lineLimit(1)
            }

            chart()
                .frame(height: 58)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var chartDuration: TimeInterval {
        guard let latestRun else { return 1 }
        return max(
            1,
            latestRun.endDate.timeIntervalSince(latestRun.startDate),
            Double(samples.last?.elapsedSeconds ?? 0),
            Double(elevationSamples.last?.elapsedSeconds ?? 0)
        )
    }

    private func normalizedHeartRate(_ value: Double) -> Double {
        normalized(value, minimum: heartRateMinimum, maximum: heartRateMaximum)
    }

    private func normalizedPace(_ value: Double) -> Double {
        normalized(value, minimum: paceMinimum, maximum: paceMaximum)
    }

    private func normalizedElevation(_ value: Double) -> Double {
        normalized(value, minimum: elevationMinimum, maximum: elevationMaximum)
    }

    private func normalized(_ value: Double, minimum: Double, maximum: Double) -> Double {
        guard maximum > minimum else { return 0.5 }
        return min(1, max(0, (value - minimum) / (maximum - minimum)))
    }

    private var heartRateText: String {
        guard let value = selectedHeartRateBPM else { return "—" }
        return "\(Int(value.rounded())) bpm"
    }

    private var paceText: String {
        MetricFormatter.pace(selectedPaceSeconds)
    }

    private var selectedTimeText: String {
        elapsedTime(Int((activeElapsedSeconds ?? 0).rounded()))
    }

    private var activeElapsedSeconds: Double? {
        guard !samples.isEmpty else { return nil }
        let elapsed = selectedElapsedSeconds ?? Double(samples.last?.elapsedSeconds ?? 0)
        return min(max(0, elapsed), chartDuration)
    }

    private var elevationText: String {
        guard let meters = selectedElevationMeters else { return "—" }
        return MetricFormatter.elevation(meters: meters)
    }

    private var elevationMinimum: Double { elevationSamples.map(\.meters).min() ?? 0 }
    private var elevationMaximum: Double { elevationSamples.map(\.meters).max() ?? 1 }

    private var selectedHeartRateBPM: Double? {
        interpolatedValue(
            at: activeElapsedSeconds,
            in: samples,
            elapsedSeconds: { Double($0.elapsedSeconds) },
            value: { $0.heartRateBPM }
        )
    }

    private var selectedPaceSeconds: Double? {
        interpolatedValue(
            at: activeElapsedSeconds,
            in: samples,
            elapsedSeconds: { Double($0.elapsedSeconds) },
            value: { $0.paceSecondsPerKilometer }
        )
    }

    private var selectedElevationMeters: Double? {
        interpolatedValue(
            at: activeElapsedSeconds,
            in: elevationSamples,
            elapsedSeconds: { Double($0.elapsedSeconds) },
            value: { $0.meters }
        )
    }

    private func interpolatedValue<Sample>(
        at elapsed: Double?,
        in values: [Sample],
        elapsedSeconds: (Sample) -> Double,
        value: (Sample) -> Double
    ) -> Double? {
        guard let elapsed, let first = values.first, let last = values.last else {
            return nil
        }
        if elapsed <= elapsedSeconds(first) { return value(first) }
        if elapsed >= elapsedSeconds(last) { return value(last) }

        var lowerIndex = 0
        var upperIndex = values.count - 1
        while upperIndex - lowerIndex > 1 {
            let middleIndex = (lowerIndex + upperIndex) / 2
            if elapsedSeconds(values[middleIndex]) <= elapsed {
                lowerIndex = middleIndex
            } else {
                upperIndex = middleIndex
            }
        }

        let lower = values[lowerIndex]
        let upper = values[upperIndex]
        let lowerTime = elapsedSeconds(lower)
        let upperTime = elapsedSeconds(upper)
        guard upperTime > lowerTime else { return value(lower) }
        let progress = (elapsed - lowerTime) / (upperTime - lowerTime)
        return value(lower) + (value(upper) - value(lower)) * progress
    }

    private func elapsedTime(_ seconds: Int) -> String {
        let minutes = max(0, seconds) / 60
        let remainder = max(0, seconds) % 60
        return "\(minutes):\(String(format: "%02d", remainder))"
    }
}

private struct SmoothChartSelectionModifier: ViewModifier {
    @Binding var selectedElapsedSeconds: Double?
    let duration: TimeInterval

    func body(content: Content) -> some View {
        content
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    HorizontalChartGestureView { locationX in
                        updateSelection(
                            atX: locationX,
                            proxy: proxy,
                            geometry: geometry
                        )
                    }
                }
            }
            .transaction { transaction in
                transaction.animation = nil
            }
    }

    private func updateSelection(
        atX locationX: CGFloat,
        proxy: ChartProxy,
        geometry: GeometryProxy
    ) {
        guard let plotFrame = proxy.plotFrame else { return }
        let frame = geometry[plotFrame]
        let plotX = min(max(0, locationX - frame.minX), frame.width)
        guard let elapsed: Double = proxy.value(atX: plotX) else { return }
        selectedElapsedSeconds = min(max(0, elapsed), duration)
    }
}

private struct HorizontalChartGestureView: UIViewRepresentable {
    let onChanged: (CGFloat) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onChanged: onChanged)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear

        let pan = UIPanGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handlePan(_:))
        )
        pan.cancelsTouchesInView = false
        pan.delegate = context.coordinator
        view.addGestureRecognizer(pan)

        let tap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleTap(_:))
        )
        tap.cancelsTouchesInView = false
        view.addGestureRecognizer(tap)

        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.onChanged = onChanged
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onChanged: (CGFloat) -> Void

        init(onChanged: @escaping (CGFloat) -> Void) {
            self.onChanged = onChanged
        }

        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            guard let view = gesture.view,
                  gesture.state == .began || gesture.state == .changed else {
                return
            }
            onChanged(gesture.location(in: view).x)
        }

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard let view = gesture.view, gesture.state == .ended else { return }
            onChanged(gesture.location(in: view).x)
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer,
                  let view = pan.view else {
                return true
            }
            let velocity = pan.velocity(in: view)
            return abs(velocity.x) > abs(velocity.y)
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }
}
