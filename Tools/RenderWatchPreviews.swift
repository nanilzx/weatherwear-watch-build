import AppKit
import WidgetKit
import Foundation
import SwiftUI

@main
struct RenderWatchPreviews {
    @MainActor
    static func main() throws {
        guard CommandLine.arguments.count == 2 else { throw RenderError.missingOutputDirectory }
        _ = NSApplication.shared
        let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let examples = try PreviewExamples()
        try render(
            PreviewBoard(title: "冷天怎么穿") { ColdWeatherPreview(examples: examples) },
            to: output.appendingPathComponent("WeatherWear-Watch-Cold-Preview.png")
        )
        let day = PreviewExamples.changeDay()
        let phone = PhoneWidgetSnapshot(plan: day, state: .forecast)
        try render(
            PreviewBoard(title: "桌面小组件", device: "iPhone") {
                HStack(spacing: 20) {
                    phoneWidget(phone.card(at: day.generatedAt), family: .systemSmall)
                    phoneWidget(phone.card(at: day.generatedAt), family: .systemMedium)
                }
                HStack(alignment: .top, spacing: 20) {
                    phoneWidget(phone.card(at: day.generatedAt), family: .systemLarge)
                    VStack(spacing: 20) {
                        phoneWidget(phone.card(at: day.generatedAt.addingTimeInterval(3 * 3600)), family: .systemSmall)
                        phoneWidget(phone.card(at: day.validUntil ?? day.generatedAt), family: .systemSmall)
                    }
                }
            },
            to: output.appendingPathComponent("WeatherWear-iPhone-Widgets.png")
        )
        let alerts = day.pending(at: day.generatedAt).filter { $0.kind != .morning }
        let extraAlerts = alerts.filter { $0.watchCard?.style == .warm || $0.watchCard?.style == .storm }
        let overview = examples.notifications + extraAlerts + [examples.combined]
        try render(
            PreviewBoard(title: "晨报与天气提醒") {
                ForEach(0..<3) { row in
                    HStack(alignment: .top, spacing: 14) {
                        ForEach(overview.dropFirst(row * 3).prefix(3)) { reminder in
                            WatchFrame(time: WeatherDisplay.clock(reminder.triggerAt, in: examples.zone)) {
                                WatchNotificationCardView(card: reminder.watchCard)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
            },
            to: output.appendingPathComponent("WeatherWear-Overview.png")
        )
        guard alerts.count == 6 else { throw RenderError.missingReminder }
        let care = try PreviewExamples.careAlerts()
        for compact in [false, true] {
            let name = compact ? "WeatherWear-Care-Small.png" : "WeatherWear-Care.png"
            try render(
                PreviewBoard(title: compact ? "保暖提醒 · 小屏" : "保暖提醒") {
                    ForEach(0..<3) { row in
                        HStack(alignment: .top, spacing: 14) {
                            ForEach(row * 3..<min(row * 3 + 3, care.count), id: \.self) { index in
                                let reminder = care[index]
                                WatchFrame(
                                    time: WeatherDisplay.clock(reminder.triggerAt, in: examples.zone),
                                    width: compact ? 148 : 176
                                ) {
                                    WatchNotificationCardView(card: reminder.watchCard)
                                }
                                .frame(width: 185)
                            }
                        }
                    }
                },
                to: output.appendingPathComponent(name)
            )
        }
        try render(
            PreviewBoard(title: "一天的天气变化") {
                ForEach(0..<2) { row in
                    HStack(alignment: .top, spacing: 14) {
                        ForEach(alerts.dropFirst(row * 3).prefix(3)) { reminder in
                            WatchFrame(time: WeatherDisplay.clock(reminder.triggerAt, in: examples.zone)) {
                                WatchNotificationCardView(card: reminder.watchCard)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
            },
            to: output.appendingPathComponent("WeatherWear-Change-Day.png")
        )
        try render(
            PreviewBoard(title: "手表小组件") { WidgetPreview(examples: examples) },
            to: output.appendingPathComponent("WeatherWear-Watch-Widget-Preview.png")
        )
        try render(
            PreviewBoard(title: "腕上通知") { NotificationPreview(examples: examples) },
            to: output.appendingPathComponent("WeatherWear-Watch-Notification-Preview.png")
        )
        try render(
            PreviewBoard(title: "手表首页与状态") { HomePreview(examples: examples) },
            to: output.appendingPathComponent("WeatherWear-Watch-Home-Preview.png")
        )
    }

    private static func phoneWidget(_ card: PhoneWidgetCard, family: WidgetFamily) -> some View {
        PhoneOutfitContent(card: card, family: family, color: true)
            .padding(15)
            .frame(width: family == .systemSmall ? 169 : 358, height: family == .systemLarge ? 358 : 169)
            .background(card.palette.background, in: RoundedRectangle(cornerRadius: 23))
    }

    @MainActor
    private static func render<Content: View>(_ view: Content, to url: URL) throws {
        let renderer = ImageRenderer(content: view.environment(\.colorScheme, .dark))
        renderer.scale = 2
        renderer.isOpaque = true
        guard let image = renderer.cgImage,
              let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            throw RenderError.renderFailed
        }
        try data.write(to: url, options: .atomic)
    }
}

private enum RenderError: Error {
    case missingOutputDirectory
    case missingReminder
    case renderFailed
}

private struct PreviewBoard<Content: View>: View {
    let title: String
    var device = "Apple Watch"
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    PreviewAppIcon()
                    Text("带件衣 / \(device)")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.white.opacity(0.76))
                }
                Text(title)
                    .font(.system(size: 38, weight: .bold))
            }
            content
            Text("SwiftUI · macOS 渲染 · 示例预报")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.62))
        }
        .padding(28)
        .frame(width: 640, alignment: .leading)
        .background {
            RadialGradient(
                colors: [Color(red: 0.12, green: 0.22, blue: 0.18), Color(red: 0.039, green: 0.062, blue: 0.061)],
                center: .init(x: 0.48, y: 0.27), startRadius: 0, endRadius: 440
            )
        }
    }
}

private struct PreviewAppIcon: View {
    var body: some View {
        WatchArtwork.shirt.icon(tinted: true)
            .frame(width: 12, height: 12)
            .foregroundStyle(Color(red: 0.78, green: 0.95, blue: 0.84))
            .frame(width: 22, height: 22)
            .background(Color(red: 0.20, green: 0.32, blue: 0.25), in: RoundedRectangle(cornerRadius: 6))
    }
}

private struct ColdWeatherPreview: View {
    let examples: PreviewExamples

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 16) {
                notification("早凉午暖", examples.mildMorning)
                notification("傍晚起风", examples.windyEvening)
                notification("零下有雪", examples.snowMorning)
            }
            Text("智能叠放 · 显示实际气温")
                .font(.system(size: 16, weight: .semibold))
            HStack(spacing: 16) {
                widget(examples.mildMorning)
                widget(examples.windyEvening)
                widget(examples.snowMorning)
            }
        }
    }

    private func notification(_ label: String, _ sample: ColdSample) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(label)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white.opacity(0.86))
            WatchFrame(time: WeatherDisplay.clock(sample.reminder.triggerAt, in: examples.zone)) {
                WatchNotificationCardView(card: sample.reminder.watchCard)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func widget(_ sample: ColdSample) -> some View {
        WatchWidgetCardView(card: sample.widget, usesAppPalette: true)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(width: 176, height: 76)
            .background(WatchCardPalette(sky: sample.widget.sky).background, in: RoundedRectangle(cornerRadius: 13))
            .frame(maxWidth: .infinity)
    }
}

private struct ColdSample {
    let reminder: WeatherReminder
    let widget: WatchWidgetCard
}

private struct WidgetPreview: View {
    let examples: PreviewExamples

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                skySample("白天", card: examples.day)
                skySample("黄昏", card: examples.dusk)
            }
            HStack(spacing: 14) {
                skySample("夜间", card: examples.night)
                skySample("雨天", card: examples.rain)
            }
            HStack(spacing: 10) {
                smallSample("窄卡片 · 112 pt", card: examples.narrow)
                smallSample("等待同步", card: examples.unsynced)
                smallSample("预报已过期", card: examples.expired)
            }
            HStack(spacing: 10) {
                smallSample("缺区名", card: examples.noPlace)
                smallSample("下一小时预报", card: examples.forecastGap)
                smallSample("矩形表盘 · 系统着色", card: examples.current, stack: false)
            }
        }
    }

    private func skySample(_ label: String, card: WatchWidgetCard) -> some View {
        let width: CGFloat = 174, height: CGFloat = 66, scale: CGFloat = 1.45
        return VStack(alignment: .leading, spacing: 9) {
            Text(label)
                .font(.system(size: 15, weight: .semibold))
            sample(card, stack: true, width: width, height: height)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: width * scale, height: height * scale, alignment: .topLeading)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.black.opacity(0.26), in: RoundedRectangle(cornerRadius: 17))
    }

    private func smallSample(_ label: String, card: WatchWidgetCard, stack: Bool = true) -> some View {
        VStack(spacing: 8) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.82))
            sample(card, stack: stack, width: 112, height: 52)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 9)
        .background(.black.opacity(0.23), in: RoundedRectangle(cornerRadius: 12))
    }

    private func sample(_ card: WatchWidgetCard, stack: Bool, width: CGFloat, height: CGFloat) -> some View {
        WatchWidgetCardView(card: card, usesAppPalette: stack)
            .padding(.horizontal, stack ? 8 : 0)
            .padding(.vertical, stack ? 4 : 0)
            .frame(width: width, height: height)
            .background {
                if stack {
                    WatchWidgetCardView.stackBackground(for: card.sky)
                        .clipShape(RoundedRectangle(cornerRadius: 13))
                }
            }
    }
}

private struct NotificationPreview: View {
    let examples: PreviewExamples

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 14) {
                ForEach(Array(examples.notifications.prefix(3).enumerated()), id: \.offset) { _, reminder in
                    sample(reminder)
                }
            }
            HStack(alignment: .top, spacing: 14) {
                ForEach(Array(examples.notifications.suffix(3).enumerated()), id: \.offset) { _, reminder in
                    sample(reminder)
                }
            }
            Text("窄内容区 · 128 pt")
                .font(.system(size: 15, weight: .semibold))
            HStack(alignment: .top, spacing: 12) {
                compactSample("零项", card: examples.calmMorning)
                compactSample("一项", card: examples.rainMorning)
                compactSample("两项", card: examples.twoActionsMorning)
                compactSample("三项", card: examples.threeActionsMorning)
            }
            .frame(maxWidth: .infinity)
            HStack(alignment: .top, spacing: 14) {
                sample(examples.combined)
                compactSample("测试示例 · 大字", card: .testMorning, textScale: 1.35)
                WatchFrame(time: "15:30") {
                    WatchNotificationCardView(
                        card: nil,
                        fallbackTitle: "待会儿可能要下雨啦",
                        fallbackBody: "16:00 前后有 80% 的可能会下雨，出门记得带把伞哦。"
                    )
                }
                .frame(maxWidth: .infinity)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func compactSample(_ label: String, card: WatchNotificationCard, textScale: CGFloat = 1) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.system(size: 12, weight: .semibold))
            WatchNotificationCardView(card: card, textScale: textScale)
                .frame(width: 128)
        }
    }

    private func sample(_ reminder: WeatherReminder) -> some View {
        WatchFrame(time: WeatherDisplay.clock(reminder.triggerAt, in: examples.zone)) {
            WatchNotificationCardView(card: reminder.watchCard)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct HomePreview: View {
    let examples: PreviewExamples

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 14) {
                sample("白天", plan: examples.homeDay, now: examples.homeDayTime,
                       status: .init(access: .allowed, scheduled: examples.homeDay.reminders))
                sample("夜间", plan: examples.homeNight, now: examples.homeNightTime,
                       status: .init(access: .allowed))
                sample("通知未开启", plan: examples.homeDay, now: examples.homeDayTime, status: .init())
            }
            HStack(alignment: .top, spacing: 14) {
                sample("下一小时预报", plan: examples.homeGap, now: examples.homeDayTime,
                       status: .init(access: .allowed))
                sample("等待同步", plan: .empty(cityName: nil, at: examples.homeDayTime),
                       now: examples.homeDayTime, status: .init(access: .allowed))
                sample("预报已过期", plan: examples.homeDay, now: examples.expiry,
                       status: .init(access: .allowed))
            }
        }
    }

    private func sample(_ label: String, plan: ReminderPlan, now: Date, status: LocalNotificationStatus) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.system(size: 12, weight: .semibold))
            WatchFrame(time: WeatherDisplay.clock(now, in: examples.zone)) {
                WatchTodayContent(
                    plan: plan, status: status, now: now,
                    enableNotifications: {}, sendTestNotification: {}
                )
            }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct WatchFrame<Content: View>: View {
    let time: String
    var width: CGFloat = 176
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                PreviewAppIcon()
                Text("带件衣").font(.system(size: 12, weight: .semibold))
                Spacer()
                Text(time)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.75))
            }
            .padding(.horizontal, 2)
            content
        }
        .padding(10)
        .frame(width: width)
        .background(Color(red: 0.04, green: 0.055, blue: 0.085), in: RoundedRectangle(cornerRadius: 22))
    }
}

private struct PreviewExamples {
    let zone = TimeZone(identifier: "Asia/Shanghai")!
    let mildMorning: ColdSample
    let windyEvening: ColdSample
    let snowMorning: ColdSample
    let notifications: [WeatherReminder]
    let combined: WeatherReminder
    let calmMorning: WatchNotificationCard
    let rainMorning: WatchNotificationCard
    let twoActionsMorning: WatchNotificationCard
    let threeActionsMorning: WatchNotificationCard
    let homeDay: ReminderPlan
    let homeGap: ReminderPlan
    let homeNight: ReminderPlan
    let homeDayTime = Self.date(12, 56)
    let homeNightTime = Self.date(20, 48)
    let expiry: Date
    let current: WatchWidgetCard
    let day: WatchWidgetCard
    let dusk: WatchWidgetCard
    let night: WatchWidgetCard
    let rain: WatchWidgetCard
    let narrow: WatchWidgetCard
    let noPlace: WatchWidgetCard
    let forecastGap: WatchWidgetCard
    let unsynced: WatchWidgetCard
    let expired: WatchWidgetCard

    init() throws {
        mildMorning = try Self.coldSample(apparent: 6, code: 0, style: .morning)
        windyEvening = try Self.coldSample(apparent: 3, code: 2, style: .wind)
        snowMorning = try Self.coldSample(apparent: -2, code: 73, style: .morning)
        let original = Self.plan(windHour: 14, rainHour: 16)
        let rainOnly = Self.plan(rainHour: 16)
        let allActions = Self.plan(windHour: 14, rainHour: 16, sunHour: 12)
        let shownAt = Self.date(12, 56)
        let snapshot = WatchWidgetSnapshot(plan: original, scheduled: original.reminders)
        guard let calmMorning = try Self.reminder(.morning, in: Self.plan()).watchCard,
              let rainMorning = try Self.reminder(.morning, in: rainOnly).watchCard,
              let twoActionsMorning = try Self.reminder(.morning, in: original).watchCard,
              let threeActionsMorning = try Self.reminder(.morning, in: allActions).watchCard,
              let expiry = original.validUntil else {
            throw RenderError.missingReminder
        }
        notifications = try [
            Self.reminder(.morning, in: original),
            Self.reminder(.wind, in: original),
            Self.reminder(.cold, in: Self.plan(coldHour: 15)),
            Self.reminder(.rain, in: Self.plan(rainHour: 16, source: .qWeather)),
            Self.reminder(.snow, in: Self.plan(snowHour: 10)),
            Self.reminder(.sun, in: allActions)
        ]
        combined = try Self.reminder(.rain, in: Self.plan(windHour: 14, rainHour: 14))
        self.calmMorning = calmMorning
        self.rainMorning = rainMorning
        self.twoActionsMorning = twoActionsMorning
        self.threeActionsMorning = threeActionsMorning
        self.expiry = expiry
        homeDay = Self.weatherPlan(hour: 12, temperature: 22, apparent: 23, code: 0, reminders: original.reminders)
        homeNight = Self.weatherPlan(hour: 20, temperature: 15, apparent: 18, code: 0)
        current = snapshot.card(at: shownAt)
        day = Self.weatherCard(hour: 12, temperature: 22, apparent: 22, code: 0)
        dusk = Self.weatherCard(hour: 18, temperature: 19, apparent: 11, code: 0)
        night = Self.weatherCard(hour: 22, temperature: 15, apparent: 19, code: 0)
        rain = Self.weatherCard(hour: 14, temperature: 18, apparent: 18, code: 61)
        narrow = Self.weatherCard(
            hour: 14, temperature: 18, apparent: 18, code: 61,
            cityName: "深圳 · 南山区粤海街道科技园社区", usesQWeather: true
        )
        noPlace = Self.weatherCard(hour: 12, temperature: 22, apparent: 22, code: 0, cityName: nil)
        let gap = Self.weatherPlan(hour: 12, temperature: 22, apparent: 23, code: 0, hasCurrentHour: false)
        homeGap = gap
        forecastGap = WatchWidgetSnapshot(plan: gap, scheduled: []).card(at: shownAt)
        unsynced = WatchWidgetSnapshot.unsynced.card(at: shownAt)
        expired = snapshot.card(at: expiry)
    }

    private static func coldSample(
        apparent: Double, code: Int, style: WatchNotificationCard.Style
    ) throws -> ColdSample {
        let evening = style == .wind
        let hours = (6...20).map { hour in
            let windy = evening && hour >= 18
            let mildAfternoon = code == 0 && hour >= 12
            let feelsLike = mildAfternoon ? 14 : (evening && !windy ? 11 : apparent)
            return WeatherHour(
                date: date(hour), temperature: feelsLike + (windy ? 4 : 2), apparentTemperature: feelsLike,
                windSpeed: windy ? 31 : 8, windGust: windy ? 46 : 12,
                rainChance: code == 73 ? 90 : 0, rainAmount: 0, uvIndex: 1, conditionCode: code
            )
        }
        let city = WeatherCity(id: 1796236, name: "上海", region: nil, country: nil, latitude: 31.23, longitude: 121.47)
        let forecast = WeatherForecast(city: city, timeZoneIdentifier: "Asia/Shanghai", fetchedAt: date(6), hours: hours)
        let plan = ReminderPlanner.plan(for: forecast, preferences: .init(), now: date(6))
        let snapshot = WatchWidgetSnapshot(plan: plan, scheduled: plan.reminders)
        return ColdSample(
            reminder: try reminder(style, in: plan),
            widget: snapshot.card(at: date(evening ? 18 : 7))
        )
    }

    private static func weatherCard(
        hour: Int, temperature: Double, apparent: Double, code: Int, cityName: String? = "深圳 · 光明区",
        usesQWeather: Bool = false, hasCurrentHour: Bool = true
    ) -> WatchWidgetCard {
        let plan = weatherPlan(
            hour: hour, temperature: temperature, apparent: apparent, code: code, cityName: cityName,
            usesQWeather: usesQWeather, hasCurrentHour: hasCurrentHour
        )
        return WatchWidgetSnapshot(plan: plan, scheduled: []).card(at: date(hour))
    }

    private static func weatherPlan(
        hour: Int, temperature: Double, apparent: Double, code: Int, cityName: String? = "深圳 · 光明区",
        usesQWeather: Bool = false, hasCurrentHour: Bool = true, reminders: [WeatherReminder] = []
    ) -> ReminderPlan {
        let now = date(hour)
        let sample = WeatherHour(
            date: hasCurrentHour ? now : date(hour + 1), temperature: temperature, apparentTemperature: apparent,
            windSpeed: 8, windGust: 12, rainChance: code == 61 ? 80 : 0, rainAmount: code == 61 ? 0.8 : 0,
            uvIndex: nil, conditionCode: code
        )
        return ReminderPlan(
            cityName: cityName, timeZoneIdentifier: "Asia/Shanghai", generatedAt: now, fetchedAt: now,
            validUntil: date(hour + 5), todaySummary: nil,
            outlook: [OutfitSnapshot(hour: sample, outfit: OutfitRules.advice(for: sample, warmth: .balanced))],
            reminders: reminders, source: usesQWeather ? .qWeather : nil
        )
    }

    private static func reminder(_ style: WatchNotificationCard.Style, in plan: ReminderPlan) throws -> WeatherReminder {
        guard let reminder = plan.reminders.first(where: { $0.watchCard?.style == style }) else {
            throw RenderError.missingReminder
        }
        return reminder
    }

    static func careAlerts() throws -> [WeatherReminder] {
        func alert(
            from start: Int, feelsLike: [Double], winds: [Double] = [],
            rainAt: Int? = nil, winter: Bool = false
        ) throws -> WeatherReminder {
            let city = WeatherCity(id: 1796236, name: "上海", region: nil, country: "中国", latitude: 31.23, longitude: 121.47)
            let day = winter ? ISO8601DateFormatter().date(from: "2026-12-01T16:00:00Z")! : date(0)
            let now = day.addingTimeInterval(6 * 3600)
            let hours = feelsLike.enumerated().map { index, temperature in
                let hour = start + index
                let wind = winds.isEmpty ? 5 : winds[index]
                let rain = rainAt == hour
                return WeatherHour(
                    date: day.addingTimeInterval(Double(hour * 3600)),
                    temperature: temperature, apparentTemperature: temperature,
                    windSpeed: wind, windGust: wind + 4, rainChance: rain ? 85 : 0,
                    rainAmount: rain ? 1 : 0, uvIndex: nil, conditionCode: rain ? 61 : 0
                )
            }
            let forecast = WeatherForecast(
                city: city, timeZoneIdentifier: "Asia/Shanghai", fetchedAt: now, hours: hours, source: .qWeather
            )
            let plan = ReminderPlanner.plan(for: forecast, preferences: .init(), now: now)
            guard let care = plan.pending(at: now).first(where: { $0.kind == .layer }) else {
                throw RenderError.missingReminder
            }
            return care
        }
        return try [
            alert(from: 13, feelsLike: [26, 25, 24, 23, 22, 21, 19, 19]),
            alert(from: 13, feelsLike: [22, 22, 21, 20, 20], winds: [5, 6, 9, 16, 16]),
            alert(from: 12, feelsLike: [20, 20, 20, 14, 14]),
            alert(from: 15, feelsLike: [21, 20, 19, 17, 17], winter: true),
            alert(from: 7, feelsLike: [9, 9, 9, 9, 9], winds: [7, 8, 9, 15, 15]),
            alert(from: 11, feelsLike: [20, 20, 20, 16, 16], rainAt: 14),
            alert(from: 12, feelsLike: [26, 27, 26, 24, 23, 22, 18, 15, 14], winds: [3, 4, 4, 6, 8, 11, 19, 20, 18]),
            alert(from: 10, feelsLike: [21, 20, 19, 17, 17])
        ]
    }

    static func changeDay() -> ReminderPlan {
        let hours = (6...23).map { hour -> WeatherHour in
            let wet = [9, 17, 18].contains(hour)
            let wind = hour >= 22
            let temperature: Double = hour < 12 ? 17 : hour == 14 ? 19 : wind ? 20 : 24
            return WeatherHour(
                date: date(hour), temperature: temperature, apparentTemperature: temperature,
                windSpeed: wind ? 31 : 8, windGust: wind ? 46 : 12,
                rainChance: wet ? 80 : 10, rainAmount: wet ? 0.8 : 0,
                uvIndex: 3, conditionCode: hour == 18 ? 95 : wet ? 61 : 2
            )
        }
        let city = WeatherCity(id: 1796236, name: "上海", region: nil, country: "中国", latitude: 31.23, longitude: 121.47)
        let forecast = WeatherForecast(city: city, timeZoneIdentifier: "Asia/Shanghai", fetchedAt: date(6), hours: hours)
        return ReminderPlanner.plan(for: forecast, preferences: .init(), now: date(6))
    }

    private static func plan(
        windHour: Int? = nil, rainHour: Int? = nil, coldHour: Int? = nil,
        snowHour: Int? = nil, sunHour: Int? = nil, source: WeatherSource? = nil
    ) -> ReminderPlan {
        let temperature: Double = snowHour == nil ? 23 : 1
        let hours = (6...21).map { hour in
            let windy = windHour.map { ($0...($0 + 2)).contains(hour) } ?? false
            let rainy = rainHour.map { ($0...($0 + 1)).contains(hour) } ?? false
            let cold = coldHour.map { ($0...($0 + 2)).contains(hour) } ?? false
            let code = hour == snowHour ? 71 : rainy ? 80 : 2
            return WeatherHour(
                date: date(hour), temperature: temperature, apparentTemperature: windy ? 17 : cold ? 8 : temperature,
                windSpeed: windy ? 31 : 8, windGust: windy ? 46 : 12,
                rainChance: rainy ? 80 : 10, rainAmount: rainy ? 0.8 : 0,
                uvIndex: hour == sunHour ? 7 : 3, conditionCode: code
            )
        }
        let city = WeatherCity(id: 1796236, name: "上海", region: nil, country: nil, latitude: 31.23, longitude: 121.47)
        let forecast = WeatherForecast(
            city: city, timeZoneIdentifier: "Asia/Shanghai", fetchedAt: date(6), hours: hours, source: source
        )
        return ReminderPlanner.plan(for: forecast, preferences: .init(), now: date(6))
    }

    private static func date(_ hour: Int, _ minute: Int = 0) -> Date {
        ISO8601DateFormatter().date(from: "2026-06-01T16:00:00Z")!
            .addingTimeInterval(Double(hour * 3600 + minute * 60))
    }
}
