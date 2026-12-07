import SwiftUI

@MainActor
struct WatchTodayView: View {
    @ObservedObject var store: WatchStore
    private let mint = Color(red: 0.73, green: 0.95, blue: 0.74)

    var body: some View {
        NavigationStack {
            ScrollView {
                TimelineView(.everyMinute) { context in
                    VStack(alignment: .leading, spacing: 11) {
                        today(at: context.date)
                        notificationControls(at: context.date)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 3)
                }
            }
            .navigationTitle("添衣")
        }
    }

    @ViewBuilder
    private func today(at now: Date) -> some View {
        let plan = store.plan
        let zone = plan.timeZoneIdentifier.flatMap { TimeZone(identifier: $0) } ?? .current
        if let city = plan.cityName {
            Label(city, systemImage: "location")
                .font(.caption.weight(.semibold))
                .foregroundStyle(mint)
        }

        if let current = plan.snapshot(at: now) {
            VStack(alignment: .leading, spacing: 5) {
                Text(current.outfit.clothing)
                    .font(.system(.title3, design: .serif, weight: .bold))
                    .fixedSize(horizontal: false, vertical: true)
                Label(
                    "\(current.hour.condition.name) · 体感 \(WeatherDisplay.degrees(current.hour.apparentTemperature))",
                    systemImage: current.hour.condition.symbol
                )
                .font(.caption2)
                .foregroundStyle(.secondary)
                if !current.outfit.accessories.isEmpty {
                    Text(current.outfit.accessories.joined(separator: " · "))
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(mint)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(9)
            .background(.white.opacity(0.095), in: RoundedRectangle(cornerRadius: 14))
        } else {
            Text(plan.cityName == nil ? "在 iPhone 选择预报城市" : "等待 iPhone 更新天气")
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)
        }

        if let next = store.notificationStatus.scheduled.first(where: { $0.triggerAt > now }) {
            VStack(alignment: .leading, spacing: 4) {
                Label(WeatherDisplay.upcoming(next.triggerAt, in: zone, now: now), systemImage: next.kind.symbol)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(mint)
                Text(next.title)
                    .font(.footnote.weight(.semibold))
                Text(next.body)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }

        if plan.source == .qWeather, let validUntil = plan.validUntil, now < validUntil {
            VStack(alignment: .leading, spacing: 2) {
                Text("天气数据 · 和风天气")
                ForEach(Array((plan.attributions ?? []).enumerated()), id: \.offset) { _, attribution in
                    Text(attribution)
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func notificationControls(at now: Date) -> some View {
        let status = store.notificationStatus
        switch status.access {
        case .undetermined:
            Button("开启手表通知") { Task { await store.enableNotifications() } }
                .tint(mint)
        case .denied:
            Text("请到手表的通知设置允许「添衣」提醒。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        case .quiet, .allowed:
            if status.access == .quiet {
                Text("当前通知为静默显示。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            let count = status.scheduled.filter { $0.triggerAt > now }.count
            Text(count == 0 ? "暂无待发提醒" : "已排 \(count) 条提醒")
                .font(.caption2)
                .foregroundStyle(.secondary)
            Button("发送测试提醒") { Task { await store.testNotification() } }
                .tint(.gray)
                .font(.footnote)
        }
        if status.hadError {
            Text("部分提醒未能安排，打开应用后会重试。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        if let message = store.testMessage {
            Text(message)
                .font(.caption2)
                .foregroundStyle(mint)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
