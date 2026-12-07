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
        let examples = try PreviewExamples()
        try render(
            PreviewBoard(title: "手表小组件") { WidgetPreview(examples: examples) },
            to: output.appendingPathComponent("WeatherWear-Watch-Widget-Preview.png")
        )
        try render(
            PreviewBoard(title: "腕上通知") { NotificationPreview(examples: examples) },
            to: output.appendingPathComponent("WeatherWear-Watch-Notification-Preview.png")
        )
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
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    PreviewAppIcon()
                    Text("添衣 / Apple Watch")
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
        VStack(alignment: .leading, spacing: 19) {
            HStack(spacing: 14) {
                placement("智能叠放", stack: true)
                placement("表盘矩形位置", stack: false)
            }
            HStack(spacing: 10) {
                smallSample("窄表盘 · 112 pt", card: examples.combined)
                smallSample("原提醒", card: examples.current)
                smallSample("预报更新后", card: examples.revised)
            }
            HStack(spacing: 10) {
                sample(examples.unsynced, stack: false, width: 148, height: 52).frame(maxWidth: .infinity)
                sample(examples.noReminders, stack: false, width: 148, height: 52).frame(maxWidth: .infinity)
                sample(examples.expired, stack: false, width: 148, height: 52).frame(maxWidth: .infinity)
            }
        }
    }

    private func placement(_ label: String, stack: Bool) -> some View {
        VStack(spacing: 9) {
            sample(examples.current, stack: stack, width: stack ? 167 : 144, height: stack ? 74 : 54)
                .scaleEffect(1.54)
                .frame(height: 130)
            Text(label)
                .font(.system(size: 15, weight: .semibold))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(.black.opacity(0.26), in: RoundedRectangle(cornerRadius: 17))
    }

    private func smallSample(_ label: String, card: WatchWidgetCard) -> some View {
        VStack(spacing: 8) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.78))
            sample(card, stack: false, width: 112, height: 47)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 9)
        .background(.black.opacity(0.23), in: RoundedRectangle(cornerRadius: 12))
    }

    private func sample(_ card: WatchWidgetCard, stack: Bool, width: CGFloat, height: CGFloat) -> some View {
        WatchWidgetCardView(card: card, usesAppPalette: stack)
            .padding(.horizontal, stack ? 11 : 0)
            .padding(.vertical, stack ? 6 : 0)
            .frame(width: width, height: height)
            .background {
                if stack {
                    WatchWidgetCardView.stackBackground
                        .clipShape(RoundedRectangle(cornerRadius: 15))
                }
            }
    }
}

private struct NotificationPreview: View {
    let examples: PreviewExamples

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 14) {
                sample("早上出门", reminder: examples.morning)
                sample("风变大前", reminder: examples.wind)
            }
            Text("窄内容区 · 128 pt")
                .font(.system(size: 15, weight: .semibold))
            HStack(alignment: .top, spacing: 12) {
                compactSample("零项", card: examples.calmMorning)
                compactSample("一项", card: examples.rainMorning)
                compactSample("两项", card: .testMorning)
                compactSample("两项 · 大字", card: .testMorning, textSize: .accessibility1)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func compactSample(_ label: String, card: WatchNotificationCard, textSize: DynamicTypeSize = .large) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.system(size: 12, weight: .semibold))
            WatchNotificationCardView(card: card)
                .dynamicTypeSize(textSize)
                .frame(width: 128)
        }
    }

    private func sample(_ label: String, reminder: WeatherReminder) -> some View {
        VStack(spacing: 11) {
            VStack(spacing: 10) {
                HStack(spacing: 5) {
                    PreviewAppIcon()
                    Text("添衣").font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Text(WeatherDisplay.clock(reminder.triggerAt, in: examples.zone))
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.75))
                }
                .padding(.horizontal, 4)
                WatchNotificationCardView(card: reminder.watchCard)
                    .frame(minHeight: 162, alignment: .top)
            }
            .padding(10)
            .frame(width: 176)
            .background(Color(red: 0.045, green: 0.064, blue: 0.064), in: RoundedRectangle(cornerRadius: 26))
            .scaleEffect(1.42)
            .frame(height: 310)
            Text(label)
                .font(.system(size: 15, weight: .semibold))
        }
        .frame(maxWidth: .infinity)
    }
}

private struct PreviewExamples {
    let zone = TimeZone(identifier: "Asia/Shanghai")!
    let morning: WeatherReminder
    let wind: WeatherReminder
    let calmMorning: WatchNotificationCard
    let rainMorning: WatchNotificationCard
    let current: WatchWidgetCard
    let revised: WatchWidgetCard
    let combined: WatchWidgetCard
    let unsynced: WatchWidgetCard
    let noReminders: WatchWidgetCard
    let expired: WatchWidgetCard

    init() throws {
        let original = Self.plan(windHour: 14, rainHour: 16)
        let update = Self.plan(windHour: 15, rainHour: 16)
        let overlap = Self.plan(windHour: 14, rainHour: 14)
        let shownAt = Self.date(12, 56)
        let snapshot = WatchWidgetSnapshot(plan: original, scheduled: original.reminders)
        guard let morning = original.reminders.first(where: { $0.kind == .morning }),
              let wind = original.reminders.first(where: { $0.kind == .layer }),
              let calmMorning = Self.plan().reminders.first(where: { $0.kind == .morning })?.watchCard,
              let rainMorning = Self.plan(rainHour: 16).reminders.first(where: { $0.kind == .morning })?.watchCard,
              let expiry = original.validUntil, morning.watchCard != nil, wind.watchCard != nil else {
            throw RenderError.missingReminder
        }
        self.morning = morning
        self.wind = wind
        self.calmMorning = calmMorning
        self.rainMorning = rainMorning
        current = snapshot.card(at: shownAt)
        revised = WatchWidgetSnapshot(plan: update, scheduled: update.reminders).card(at: shownAt)
        combined = WatchWidgetSnapshot(plan: overlap, scheduled: overlap.reminders).card(at: shownAt)
        unsynced = WatchWidgetSnapshot.unsynced.card(at: shownAt)
        noReminders = WatchWidgetSnapshot(plan: original, scheduled: []).card(at: shownAt)
        expired = snapshot.card(at: expiry)
    }

    private static func plan(windHour: Int? = nil, rainHour: Int? = nil) -> ReminderPlan {
        let hours = (6...21).map { hour in
            let windy = windHour.map { ($0...($0 + 2)).contains(hour) } ?? false
            let rainy = rainHour.map { ($0...($0 + 1)).contains(hour) } ?? false
            return WeatherHour(
                date: date(hour), temperature: 23, apparentTemperature: windy ? 17 : 23,
                windSpeed: windy ? 31 : 8, windGust: windy ? 46 : 12,
                rainChance: rainy ? 80 : 10, rainAmount: rainy ? 0.8 : 0,
                uvIndex: 3, conditionCode: rainy ? 80 : 2
            )
        }
        let city = WeatherCity(id: 1796236, name: "上海", region: nil, country: nil, latitude: 31.23, longitude: 121.47)
        let forecast = WeatherForecast(city: city, timeZoneIdentifier: "Asia/Shanghai", fetchedAt: date(6), hours: hours)
        return ReminderPlanner.plan(for: forecast, preferences: .init(), now: date(6))
    }

    private static func date(_ hour: Int, _ minute: Int = 0) -> Date {
        ISO8601DateFormatter().date(from: "2026-06-01T16:00:00Z")!
            .addingTimeInterval(Double(hour * 3600 + minute * 60))
    }
}
