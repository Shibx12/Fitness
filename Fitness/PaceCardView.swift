import SwiftUI

struct PaceCardView: View {
    private struct DayGroup: Identifiable {
        let date: Date
        let splits: [DistanceSplit]
        var id: String { "day-\(date.timeIntervalSinceReferenceDate)" }
    }

    let splits: [DistanceSplit]
    private let dayGroups: [DayGroup]
    private let average: Double?
    private let fastest: Double?
    private let latest: Double?
    private let unit: RunningDistanceUnit
    @State private var visibleItemID: String?
    @State private var renderedDayCount = 1
    private let historyBatchSize = 5

    init(splits: [DistanceSplit]) {
        self.splits = splits
        dayGroups = Self.makeDayGroups(from: splits)
        average = Self.averagePace(for: splits)
        fastest = splits.map(\.paceSecondsPerUnit).min()
        latest = Self.latestPace(in: splits)
        unit = splits.first?.unit ?? .preferred()
    }

    private static func latestPace(in splits: [DistanceSplit]) -> Double? {
        let workouts = Dictionary(grouping: splits, by: \.workoutID).values.compactMap {
            workoutSplits -> (date: Date, splits: [DistanceSplit])? in
            guard let date = workoutSplits.map(\.startTime).min() else { return nil }
            return (date, workoutSplits)
        }
        guard let latestSplits = workouts.max(by: { $0.date < $1.date })?.splits else {
            return nil
        }
        return averagePace(for: latestSplits)
    }

    private static func makeDayGroups(from splits: [DistanceSplit]) -> [DayGroup] {
        let calendar = Calendar.autoupdatingCurrent
        return Dictionary(grouping: splits) {
            calendar.startOfDay(for: $0.startTime)
        }
        .map { date, daySplits in
            DayGroup(date: date, splits: daySplits.sorted { $0.startTime < $1.startTime })
        }
        .sorted { $0.date < $1.date }
    }

    private var renderedDayGroups: [DayGroup] {
        Array(dayGroups.suffix(max(1, renderedDayCount)))
    }
    private var carouselHeight: CGFloat {
        let group = renderedDayGroups.first { $0.id == visibleItemID }
            ?? renderedDayGroups.last
        guard let group else { return 0 }
        return dayCardHeight(group) + 4
    }

    var body: some View {
        AnalyticsCard(title: "Summary") {
            if splits.isEmpty {
                unavailable("没有至少 200 米的分段")
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    ScrollView(.horizontal) {
                        LazyHStack(alignment: .top, spacing: 12) {
                            ForEach(renderedDayGroups) { group in
                                dayCard(group)
                                .id(group.id)
                                .containerRelativeFrame(.horizontal, count: 1, spacing: 12)
                            }
                        }
                        .scrollTargetLayout()
                        .padding(.vertical, 2)
                    }
                    .scrollIndicators(.hidden)
                    .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
                    .scrollPosition(id: $visibleItemID, anchor: .center)
                    .onAppear {
                        if visibleItemID == nil {
                            visibleItemID = renderedDayGroups.last?.id
                        }
                    }
                    .onChange(of: dayGroups.last?.id) { _, latestID in
                        renderedDayCount = dayGroups.isEmpty ? 0 : 1
                        visibleItemID = latestID
                    }
                    .onChange(of: visibleItemID) { _, itemID in
                        guard renderedDayCount > 1,
                              itemID == renderedDayGroups.first?.id else { return }
                        renderNextHistoryBatch()
                    }
                    .simultaneousGesture(historyLoadingGesture)
                    .frame(height: carouselHeight, alignment: .top)
                    .clipped()
                    .animation(.smooth(duration: 0.35), value: carouselHeight)

                    Divider()
                    paceSummary
                }
            }
        }
    }

    private var historyLoadingGesture: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                guard renderedDayCount == 1,
                      value.translation.width > 12,
                      abs(value.translation.width) > abs(value.translation.height) else { return }
                renderNextHistoryBatch()
            }
            .onEnded { value in
                guard value.translation.width > 36,
                      abs(value.translation.width) > abs(value.translation.height),
                      visibleItemID == dayGroups.last?.id,
                      let previousDay = renderedDayGroups.dropLast().last else { return }
                withAnimation(.snappy) {
                    visibleItemID = previousDay.id
                }
            }
    }

    private func renderNextHistoryBatch() {
        guard renderedDayCount < dayGroups.count else { return }
        renderedDayCount = min(dayGroups.count, renderedDayCount + historyBatchSize)
    }

    private func dayCard(_ group: DayGroup) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: MetricFormatter.monthDayWeekday(group.date))
                .font(.headline)

            Divider()

            LazyVStack(spacing: 0) {
                ForEach(group.splits) { split in
                    splitRow(split)
                    if split.id != group.splits.last?.id {
                        Divider()
                    }
                }
            }
        }
        .padding(14)
        .frame(
            maxWidth: .infinity,
            minHeight: dayCardHeight(group),
            maxHeight: dayCardHeight(group),
            alignment: .leading
        )
        .background(
            Color(.tertiarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
    }

    private func splitRow(_ split: DistanceSplit) -> some View {
        HStack(spacing: 10) {
            Text(verbatim: splitTitle(split))
                .font(.subheadline.weight(.medium))

            Spacer(minLength: 4)

            Text(verbatim: paceTime(split.paceSecondsPerUnit))
                .font(.subheadline.weight(.regular))
                .monospacedDigit()
                .foregroundStyle(.secondary)

            Text(verbatim: MetricFormatter.cadence(split.averageCadenceSPM))
                .font(.subheadline.weight(.regular))
                .monospacedDigit()
                .foregroundStyle(.secondary)

            Text(verbatim: heartRate(split.averageHeartRateBPM))
                .font(.subheadline.weight(.regular))
                .monospacedDigit()
                .foregroundStyle(.red)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    private func dayCardHeight(_ group: DayGroup) -> CGFloat {
        let rowCount = max(group.splits.count, 1)
        return 48 + CGFloat(rowCount) * 31
    }

    private var paceSummary: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 12) {
                paceMetric(L10n.string("平均配速"), value: MetricFormatter.pacePerUnit(average, unit: unit))
                Spacer(minLength: 0)
                paceMetric(L10n.string("最快配速"), value: MetricFormatter.pacePerUnit(fastest, unit: unit))
                Spacer(minLength: 0)
                paceMetric(
                    L10n.string("最近配速"),
                    value: MetricFormatter.pacePerUnit(latest, unit: unit),
                    alignment: .trailing
                )
            }
            VStack(alignment: .leading, spacing: 10) {
                paceMetric(L10n.string("平均配速"), value: MetricFormatter.pacePerUnit(average, unit: unit))
                paceMetric(L10n.string("最快配速"), value: MetricFormatter.pacePerUnit(fastest, unit: unit))
                paceMetric(L10n.string("最近配速"), value: MetricFormatter.pacePerUnit(latest, unit: unit))
            }
        }
    }

    private func paceMetric(
        _ title: String,
        value: String,
        alignment: HorizontalAlignment = .leading
    ) -> some View {
        VStack(alignment: alignment, spacing: 4) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.headline.weight(.semibold))
                .foregroundStyle(.primary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
    }

    private func splitTitle(_ split: DistanceSplit) -> String {
        switch split.unit {
        case .kilometer:
            L10n.string("第 \(split.splitIndex) 公里")
        case .mile:
            L10n.string("第 \(split.splitIndex) 英里")
        }
    }

    private func paceTime(_ seconds: Double) -> String {
        let rounded = max(0, Int(seconds.rounded()))
        return "\(rounded / 60):\(String(format: "%02d", rounded % 60))"
    }

    private func heartRate(_ value: Double?) -> String {
        guard let value, value.isFinite, value > 0 else { return "— bpm" }
        return "\(Int(value.rounded())) bpm"
    }

    private static func averagePace(for splits: [DistanceSplit]) -> Double? {
        guard let unit = splits.first?.unit else { return nil }
        let distance = splits.reduce(0) { $0 + $1.distanceMeters }
        let duration = splits.reduce(0) { $0 + $1.endTime.timeIntervalSince($1.startTime) }
        guard distance > 0, duration > 0 else { return nil }
        return duration * unit.metersPerUnit / distance
    }

    private func unavailable(_ text: LocalizedStringResource) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: 140)
    }
}
