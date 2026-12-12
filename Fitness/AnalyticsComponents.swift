import SwiftUI

enum ElevationTimeline {
    static func samplesForChart(
        _ samples: [ElevationTimelineSample],
        maximumCount: Int = 600
    ) -> [ElevationTimelineSample] {
        guard maximumCount >= 2, samples.count > maximumCount else { return samples }
        let step = Double(samples.count - 1) / Double(maximumCount - 1)
        return (0..<maximumCount).map { index in
            samples[Int((Double(index) * step).rounded())]
        }
    }
}

enum RunningTimeline {
    static func samplesForChart(
        _ samples: [RunningTimelineSample],
        maximumCount: Int = 480
    ) -> [RunningTimelineSample] {
        guard maximumCount >= 2, samples.count > maximumCount else { return samples }
        let step = Double(samples.count - 1) / Double(maximumCount - 1)
        return (0..<maximumCount).map { index in
            samples[Int((Double(index) * step).rounded())]
        }
    }
}

struct AnalyticsCard<Content: View>: View {
    let title: LocalizedStringResource
    let content: Content

    init(title: LocalizedStringResource, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title)
                .font(.title2.bold())
            content
        }
        .padding(20)
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 24, style: .continuous)
        )
    }
}

enum MetricFormatter {
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = .autoupdatingCurrent
        calendar.timeZone = .autoupdatingCurrent
        return calendar
    }

    static func pace(
        _ secondsPerKilometer: Double?,
        unit: RunningDistanceUnit = .preferred()
    ) -> String {
        guard let secondsPerKilometer else { return "—" }
        return pacePerUnit(unit.pace(fromSecondsPerKilometer: secondsPerKilometer), unit: unit)
    }

    static func pacePerUnit(_ seconds: Double?, unit: RunningDistanceUnit) -> String {
        guard let seconds, seconds.isFinite, seconds > 0 else { return "—" }
        let rounded = Int(seconds.rounded())
        return "\(rounded / 60):\(String(format: "%02d", rounded % 60)) /\(unit.symbol)"
    }

    static func distance(
        kilometers: Double,
        unit: RunningDistanceUnit = .preferred(),
        fractionLength: Int = 2
    ) -> String {
        let value = unit.distance(fromKilometers: kilometers)
        let formatted = value.formatted(
            .number.precision(.fractionLength(fractionLength)).locale(.autoupdatingCurrent)
        )
        return "\(formatted) \(unit.symbol)"
    }

    static func elevation(
        meters: Double,
        unit: RunningDistanceUnit = .preferred()
    ) -> String {
        let measurementUnit: UnitLength = unit == .kilometer ? .meters : .feet
        let value = Measurement(value: meters, unit: UnitLength.meters)
            .converted(to: measurementUnit)
            .value
        let symbol = unit == .kilometer ? "m" : "ft"
        return "\(Int(value.rounded())) \(symbol)"
    }

    static func cadence(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "—" }
        return "\(Int(value.rounded())) spm"
    }

    static func date(_ date: Date) -> String {
        date.formatted(
            .dateTime.year().month(.wide).day().locale(.autoupdatingCurrent)
        )
    }

    static func monthDay(_ date: Date) -> String {
        date.formatted(
            .dateTime.month(.wide).day().locale(.autoupdatingCurrent)
        )
    }

    static func monthDayWeekday(_ date: Date) -> String {
        date.formatted(
            .dateTime.month(.wide).day().weekday(.wide).locale(.autoupdatingCurrent)
        )
    }

    static func monthDayWeekdayTime(_ date: Date) -> String {
        date.formatted(
            .dateTime
                .month(.wide)
                .day()
                .weekday(.abbreviated)
                .hour(.twoDigits(amPM: .abbreviated))
                .minute(.twoDigits)
                .locale(.autoupdatingCurrent)
        )
    }

}

struct ChartTooltip: View {
    let title: String
    let value: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption.weight(.semibold))
            Text(value)
                .font(.caption.monospacedDigit())
            Text(detail)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
        .allowsHitTesting(false)
    }
}
