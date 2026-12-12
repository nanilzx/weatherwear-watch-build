import SwiftUI

#if os(watchOS)
@MainActor
struct WatchTodayView: View {
    @ObservedObject var store: WatchStore

    var body: some View {
        NavigationStack {
            ScrollView {
                TimelineView(.everyMinute) { context in
                    WatchTodayContent(
                        plan: store.plan, status: store.notificationStatus, now: context.date,
                        testMessage: store.testMessage,
                        enableNotifications: { Task { await store.enableNotifications() } },
                        sendTestNotification: { Task { await store.testNotification() } }
                    )
                    .padding(.horizontal, 3)
                }
            }
            .navigationTitle("带件衣")
        }
    }
}
#endif

struct WatchTodayContent: View {
    let plan: ReminderPlan
    let status: WatchNotificationStatus
    let now: Date
    var testMessage: String?
    let enableNotifications: () -> Void
    let sendTestNotification: () -> Void
    @State private var showSchedule = false

    @ScaledMetric(relativeTo: .largeTitle) private var temperatureSize: CGFloat = 34

    private let reminderBackground = Color(red: 0.08, green: 0.13, blue: 0.22)
    private let buttonTint = Color(red: 0.26, green: 0.42, blue: 0.66)

    var body: some View {
        let card = WatchWidgetSnapshot(plan: plan, scheduled: []).card(at: now)
        let expiry = plan.validUntil ?? .distantPast
        let pending = status.scheduled.filter { $0.triggerAt > now && $0.triggerAt < expiry }
            .sorted { $0.triggerAt < $1.triggerAt }

        VStack(alignment: .leading, spacing: 8) {
            if let sample = plan.displaySnapshot(at: now) {
                weatherCard(sample, widget: card)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    statusHeading(card.title, symbol: card.symbol)
                    Text(card.advice ?? card.detail)
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.92))
                }
                .watchCardSurface(WatchCardPalette.unavailable.background)
            }
            if let attributions = card.qWeatherAttributions {
                VStack(alignment: .leading, spacing: 2) {
                    Text("天气数据 · 和风天气")
                    ForEach(Array(attributions.enumerated()), id: \.offset) { _, attribution in
                        Text(attribution)
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            reminderControls(pending: pending)
            if status.hadError {
                Text("部分提醒未能安排，打开应用后会重试。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            if let testMessage {
                Text(testMessage)
                    .font(.caption2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func weatherCard(_ current: OutfitSnapshot, widget: WatchWidgetCard) -> some View {
        let palette = WatchCardPalette(sky: widget.sky)
        let condition = current.hour.condition.name
        let heading = [widget.forecastLabel, condition, widget.placeName].compactMap { $0 }.joined(separator: " · ")
        let clothing = current.outfit.precipitation == .none
            ? widget.advice ?? current.outfit.clothing
            : current.outfit.clothing
        return VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .top, spacing: 5) {
                Text(heading)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.92))
                    .frame(maxWidth: .infinity, alignment: .leading)
                WatchCardIcon(tint: palette.iconTint, size: 19) {
                    Image(systemName: widget.stackSymbol)
                }
            }
            Text(WeatherDisplay.degrees(current.hour.temperature))
                .font(.system(size: temperatureSize, weight: .medium).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(clothing.previewCopy).font(.headline)
            Text("体感 \(WeatherDisplay.degrees(current.hour.apparentTemperature))")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.white.opacity(0.92))
            if !current.outfit.accessories.isEmpty {
                Text(current.outfit.accessories.joined(separator: " · "))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.white.opacity(0.92))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .watchCardSurface(palette.background)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func reminderControls(pending: [WeatherReminder]) -> some View {
        switch status.access {
        case .undetermined, .denied:
            VStack(alignment: .leading, spacing: 5) {
                statusHeading("通知未开启", symbol: "bell.slash")
                if status.access == .undetermined {
                    controlButton("开启手表通知", tint: buttonTint, action: enableNotifications)
                } else {
                    Text("请到手表的通知设置允许「带件衣」提醒。")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.92))
                }
            }
            .watchCardSurface(WatchCardPalette.unavailable.background)
        case .quiet, .allowed:
            if let next = pending.first {
                nextReminder(next)
            } else {
                statusHeading("暂无待发提醒".previewCopy, symbol: "bell")
                    .watchCardSurface(reminderBackground)
            }
            if status.access == .quiet {
                Text("当前通知为静默显示。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            if pending.count > 1 {
                controlButton(showSchedule ? "收起提醒" : "已排 \(pending.count) 条 · 查看全部", tint: buttonTint) {
                    showSchedule.toggle()
                }
                if showSchedule {
                    ForEach(pending.dropFirst()) { reminder in
                        nextReminder(reminder, label: "已排提醒")
                    }
                }
            } else if pending.count == 1 {
                Text("已排 1 条提醒").font(.caption2).foregroundStyle(.secondary)
            }
            controlButton("发送测试提醒", tint: reminderBackground, action: sendTestNotification)
        }
    }

    private func nextReminder(_ reminder: WeatherReminder, label: String = "下一条提醒") -> some View {
        let zone = plan.timeZoneIdentifier.flatMap { TimeZone(identifier: $0) } ?? .current
        let time = WeatherDisplay.upcoming(reminder.triggerAt, in: zone, now: now)
        return VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(label.previewCopy)
                    .font(.caption.weight(.medium))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(time)
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .multilineTextAlignment(.trailing)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
            }
            HStack(spacing: 4) {
                if let symbol = reminder.watchCard?.snowAlertSymbol {
                    Image(systemName: symbol)
                        .foregroundStyle(WatchCardPalette.snow.iconTint)
                        .accessibilityHidden(true)
                }
                Text((reminder.compactAction ?? reminder.title).previewCopy)
            }
            .font(.footnote.weight(.semibold))
            Text(reminder.conciseBody.previewCopy)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.white.opacity(0.92))
        }
        .fixedSize(horizontal: false, vertical: true)
        .watchCardSurface(reminderBackground)
        .accessibilityElement(children: .combine)
    }

    private func statusHeading(_ title: String, symbol: String) -> some View {
        HStack(spacing: 5) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
            WatchCardIcon(tint: WatchCardPalette.night.iconTint) {
                Image(systemName: symbol)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func controlButton(_ title: String, tint: Color, action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: 9)
        let label = Text(title)
            .font(.footnote.weight(.semibold))
            .multilineTextAlignment(.center)
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(tint, in: shape)
            .contentShape(shape)
        #if os(watchOS)
        Button(action: action) { label }.buttonStyle(.plain)
        #else
        // ImageRenderer cannot draw a native AppKit-backed button.
        label
        #endif
    }
}
