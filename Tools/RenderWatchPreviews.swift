import AppKit
import Foundation
import SwiftUI

@main
struct RenderWatchPreviews {
    @MainActor
    static func main() throws {
        guard CommandLine.arguments.count == 2 else { throw RenderError.missingOutputDirectory }
        _ = NSApplication.shared
        let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        for (layout, proposed, compact) in [("new", true, false), ("small", true, true), ("original", false, false)] {
            try render(
                CareSheet(proposed: proposed, compact: compact),
                to: output.appendingPathComponent("care-\(layout)-overview.png")
            )
            for sample in CareSample.samples {
                let card = sample.notification(proposed: proposed, compact: compact)
                let payload = try WatchNotificationPayload.userInfo(for: card)
                guard WatchNotificationPayload.card(from: payload) == card,
                      card.title.replacingOccurrences(of: "\n", with: "") == sample.title,
                      card.detail.replacingOccurrences(of: "\n", with: "") == sample.message.replacingOccurrences(of: "\n", with: "")
                else { throw RenderError.missingReminder }
                let frame = CareFrame(sample: sample, proposed: proposed, compact: compact)
                    .padding(10)
                    .background(Color.black)
                try render(frame, to: output.appendingPathComponent("care-\(layout)-\(sample.id).png"), scale: 4)
            }
        }
        let examples = try PreviewExamples()
        let day = PreviewExamples.changeDay()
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

    @MainActor
    private static func render<Content: View>(_ view: Content, to url: URL, scale: CGFloat = 2) throws {
        let renderer = ImageRenderer(content: view.environment(\.colorScheme, .dark))
        renderer.scale = scale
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
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    PreviewAppIcon()
                    Text("带件衣 / Apple Watch")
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

    private func sample(_ label: String, plan: ReminderPlan, now: Date, status: WatchNotificationStatus) -> some View {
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
        combined = try Self.reminder(.wind, in: Self.plan(windHour: 14, rainHour: 14))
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

    static func changeDay() -> ReminderPlan {
        let hours = (6...23).map { hour -> WeatherHour in
            let wet = [9, 17, 18].contains(hour)
            let wind = hour >= 22
            let temperature: Double = hour < 12 ? 17 : hour == 14 ? 19 : wind ? 22 : 24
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


private struct CareSample: Identifiable {
    let id: String
    let scene: String
    let style: WatchNotificationCard.Style
    let hour: Int
    let temperature: Int
    let title: String
    let message: String
    let compactTitle: String
    let compactMessage: String

    var time: String { String(format: "%02d:30", hour - 1) }
    var forecast: String { String(format: "%02d:00", hour) + "  体感 \(temperature)°C" }

    static let samples: [CareSample] = [
        CareSample(
            id: "01-evening", scene: "白天暖，晚上凉", style: .cold, hour: 19, temperature: 19,
            title: "晚上有点凉哦", message: "白天还挺暖和的，\n晚上可别着凉啦。",
            compactTitle: "晚上\n有点凉哦", compactMessage: "白天还挺暖和的，\n晚上可别着凉啦。"
        ),
        CareSample(
            id: "02-wind", scene: "风力增强", style: .wind, hour: 16, temperature: 20,
            title: "外面起风啦", message: "风吹着会有点冷，\n记得注意保暖呀。",
            compactTitle: "外面起风啦", compactMessage: "风吹着会有点冷，\n记得注意保暖呀。"
        ),
        CareSample(
            id: "03-rapid", scene: "突然降温", style: .cold, hour: 15, temperature: 14,
            title: "一下子冷了好多", message: "待会儿要降温啦，\n记得多穿一点哦。",
            compactTitle: "一下子\n冷了好多", compactMessage: "待会儿要降温啦，\n记得多穿一点哦。"
        ),
        CareSample(
            id: "04-sunset", scene: "日落转凉", style: .cold, hour: 18, temperature: 17,
            title: "太阳下山啦", message: "外面也渐渐凉下来了，\n照顾好自己呀。",
            compactTitle: "太阳下山啦", compactMessage: "外面也渐渐\n凉下来了，\n照顾好自己呀。"
        ),
        CareSample(
            id: "05-cold-wind", scene: "低温起风", style: .wind, hour: 10, temperature: 9,
            title: "外面风有点大哦", message: "天已经够冷啦，\n出去记得挡挡风呀。",
            compactTitle: "外面风\n有点大哦", compactMessage: "天已经够冷啦，\n出去记得挡挡风呀。"
        ),
        CareSample(
            id: "06-rain", scene: "降雨伴随降温", style: .rain, hour: 14, temperature: 16,
            title: "下雨了，也变凉啦", message: "记得带伞，\n别淋湿了着凉哦。",
            compactTitle: "下雨了，\n也变凉啦", compactMessage: "记得带伞，\n别淋湿了着凉哦。"
        ),
        CareSample(
            id: "07-dinner", scene: "晚饭前 · 起风又降温", style: .wind, hour: 18, temperature: 18,
            title: "晚上风大，有点冷", message: "中午还暖洋洋的，\n晚上就凉下来啦，\n记得注意保暖哦。",
            compactTitle: "晚上风大，\n有点冷", compactMessage: "中午还暖洋洋的，\n晚上就凉下来啦，\n记得注意保暖哦。"
        )
    ]

    func notification(proposed: Bool, compact: Bool) -> WatchNotificationCard {
        let narrow = proposed && compact
        return WatchNotificationCard(
            style: style, heading: proposed ? forecast : nil,
            title: narrow ? compactTitle : title,
            detail: proposed ? (narrow ? compactMessage : message) : message.replacingOccurrences(of: "\n", with: ""),
            secondaryDetail: proposed ? nil : forecast,
            actions: [],
            qWeatherAttributions: []
        )
    }
}

private struct CareFrame: View {
    let sample: CareSample
    let proposed: Bool
    let compact: Bool

    var body: some View {
        WatchFrame(time: sample.time, width: compact ? 148 : 176) {
            WatchNotificationCardView(card: sample.notification(proposed: proposed, compact: compact))
        }
    }
}

private struct CareSheet: View {
    let proposed: Bool
    let compact: Bool

    var body: some View {
        PreviewBoard(title: proposed ? (compact ? "关怀提醒 · 小屏" : "关怀提醒") : "关怀提醒 · 原版式") {
            ForEach(0..<2, id: \.self) { row in
                HStack(alignment: .top, spacing: 14) {
                    ForEach(CareSample.samples.dropFirst(row * 3).prefix(3)) { sample in
                        CareFrame(sample: sample, proposed: proposed, compact: compact)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            let dinner = CareSample.samples[6]
            HStack(spacing: 14) {
                CareFrame(sample: dinner, proposed: proposed, compact: compact)
                    .frame(width: 185)
                VStack(alignment: .leading, spacing: 10) {
                    Text(dinner.scene)
                        .font(.system(size: 17, weight: .semibold))
                    HStack(alignment: .center, spacing: 22) {
                        forecastHour("12:00", symbol: "sun.max.fill", temperature: 26, wind: 3)
                        Image(systemName: "arrow.right").foregroundStyle(.secondary)
                        forecastHour("18:00", symbol: "wind", temperature: 18, wind: 19)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 12)
            }
        }
    }

    private func forecastHour(_ time: String, symbol: String, temperature: Int, wind: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(time, systemImage: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color(red: 0.76, green: 0.92, blue: 0.84))
            Text("体感 \(temperature)°C").font(.system(size: 16, weight: .semibold))
            Text("风速 \(wind) km/h").font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }
}
