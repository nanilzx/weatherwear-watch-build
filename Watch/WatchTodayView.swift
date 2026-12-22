import SwiftUI

#if os(watchOS)
import CoreLocation

@MainActor
struct WatchTodayView: View {
    @ObservedObject var store: WatchStore
    @State private var permissionManager: CLLocationManager?
    @AppStorage("requestedBackgroundLocation") private var requestedBackgroundLocation = false

    var body: some View {
        NavigationStack {
            ScrollView {
                TimelineView(.everyMinute) { context in
                    WatchTodayContent(
                        plan: store.plan, status: store.notificationStatus, now: context.date,
                        phoneOnly: store.phoneOnly, testMessage: store.testMessage, refreshing: store.isRefreshing, refreshMessage: store.refreshMessage,
                        locationMessage: store.locationMessage,
                        locationDate: store.watchLocationEnabled ? store.lastLocationAt : nil,
                        refreshWeather: { Task { await store.refresh(force: true) } },
                        enableNotifications: { Task { await store.enableNotifications() } },
                        sendTestNotification: { Task { await store.testNotification() } }
                    )
                    .padding(.horizontal, 3)
                }
                if store.widgetWriteFailed {
                    Text("小组件无法共享数据。请添加「独立天气」并单独选择城市，或检查 App Group 签名。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                if store.watchLocationEnabled, !requestedBackgroundLocation,
                   let permissionManager, permissionManager.authorizationStatus == .authorizedWhenInUse {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("跨区后，手表可在系统唤醒时定位一次，更新当地提醒。")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Button("允许后台定位") {
                            guard store.watchLocationEnabled else { return }
                            requestedBackgroundLocation = true
                            permissionManager.requestAlwaysAuthorization()
                        }
                        .font(.footnote)
                    }
                    .padding(.horizontal, 3)
                }
            }
            .onAppear { permissionManager = CLLocationManager() }
            .navigationTitle("带件衣")
        }
    }
}
#endif

struct WatchTodayContent: View {
    let plan: ReminderPlan
    let status: LocalNotificationStatus
    let now: Date
    var phoneOnly = false
    var testMessage: String?
    var refreshing = false
    var refreshMessage: String?
    var locationMessage: String?
    var locationDate: Date?
    var refreshWeather: (() -> Void)? = nil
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
                    Text(refreshWeather != nil && plan.cityName != nil ? "点下方按钮更新天气" : (card.advice ?? card.detail))
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.92))
                }
                .watchCardSurface(WatchCardPalette.unavailable.background)
            }
            if let locationMessage {
                Label(locationMessage, systemImage: "location.slash")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else if let locationDate {
                let zone = plan.timeZoneIdentifier.flatMap { TimeZone(identifier: $0) } ?? .current
                Label("定位于 \(WeatherDisplay.upcoming(locationDate, in: zone, now: now))", systemImage: "location")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if let refreshWeather {
                controlButton(refreshing ? "正在更新…" : "刷新天气", tint: buttonTint, action: refreshWeather)
                    .disabled(refreshing)
            }
            if let refreshMessage {
                Text(refreshMessage).font(.caption2).foregroundStyle(.secondary)
            }
            if phoneOnly {
                statusHeading("由 iPhone 安排提醒", symbol: "iphone")
                    .watchCardSurface(reminderBackground)
            } else {
                reminderControls(pending: pending)
            }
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
            Text(current.outfit.watchRecommendation).font(.headline)
            Text(current.feelsLikeDetail)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.white.opacity(0.92))
            if let rain = plan.rainHint(at: now) {
                Text(rain).font(.caption2.weight(.semibold))
            }
            if let freshness = plan.freshness(at: now) {
                Text(freshness).font(.caption2.monospacedDigit()).foregroundStyle(.white.opacity(0.9))
            }
            if !current.accessories.isEmpty {
                Text(current.accessories.joined(separator: " · "))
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
                statusHeading("还没开启提醒哦", symbol: "bell.slash")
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
                statusHeading("暂时没有小提醒啦", symbol: "bell")
                    .watchCardSurface(reminderBackground)
            }
            if status.access == .quiet {
                Text("当前通知为静默显示。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            if pending.count > 1 {
                controlButton(showSchedule ? "收起提醒" : "还有 \(pending.count) 条 · 查看全部", tint: buttonTint) {
                    showSchedule.toggle()
                }
                if showSchedule {
                    ForEach(pending.dropFirst()) { reminder in
                        nextReminder(reminder, label: "已排提醒")
                    }
                }
            } else if pending.count == 1 {
                Text("还有 1 条提醒哦").font(.caption2).foregroundStyle(.secondary)
            }
            controlButton("发送测试提醒", tint: reminderBackground, action: sendTestNotification)
        }
    }

    private func nextReminder(_ reminder: WeatherReminder, label: String = "下次提醒你") -> some View {
        let zone = plan.timeZoneIdentifier.flatMap { TimeZone(identifier: $0) } ?? .current
        let time = WeatherDisplay.upcoming(reminder.triggerAt, in: zone, now: now)
        return VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(label)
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
                Text(reminder.compactAction ?? reminder.title)
            }
            .font(.footnote.weight(.semibold))
            Text(reminder.conciseBody)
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
