import SwiftUI

@MainActor
struct TodayView: View {
    @ObservedObject var store: PhoneStore
    @Environment(\.colorScheme) private var colorScheme
    @State private var sheet: Screen?

    private enum Screen: String, Identifiable {
        case cities, settings
        var id: Self { self }
    }

    private var paper: Color {
        colorScheme == .dark ? Color(red: 0.08, green: 0.12, blue: 0.11) : Color(red: 0.96, green: 0.95, blue: 0.91)
    }

    private var card: Color {
        colorScheme == .dark ? Color(red: 0.13, green: 0.19, blue: 0.17) : Color(red: 1.0, green: 0.99, blue: 0.965)
    }

    private let pine = Color(red: 0.09, green: 0.23, blue: 0.19)
    private let mint = Color(red: 0.78, green: 0.92, blue: 0.75)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                TimelineView(.everyMinute) { context in
                    forecastContents(at: context.date)
                }
                footer
            }
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 22)
            .padding(.vertical, 16)
        }
        .refreshable { await store.refresh(force: true) }
        .background(paper.ignoresSafeArea())
        .sheet(item: $sheet) { screen in
            switch screen {
            case .cities:
                CityPickerView(store: store)
            case .settings:
                ReminderSettingsView(store: store)
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Text("添衣")
                    .font(.system(.largeTitle, design: .serif, weight: .black))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button {
                    sheet = .settings
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.title3.weight(.medium))
                        .frame(width: 46, height: 46)
                        .background(card, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("设置")
            }
            Button {
                sheet = .cities
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: store.location.usesCurrentLocation ? "location.fill" : "location")
                    Text(store.city?.displayName ?? "选择地点")
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold))
                }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 13)
                .padding(.vertical, 9)
                .background(card, in: Capsule())
                .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityHint("打开预报地点选择")
        }
    }

    @ViewBuilder
    private func forecastContents(at now: Date) -> some View {
        let plan = store.plan
        let zone = plan.timeZoneIdentifier.flatMap { TimeZone(identifier: $0) } ?? .current
        if let current = plan.snapshot(at: now) {
            currentCard(current)
        } else {
            emptyCard
        }

        if let issue = store.locationError {
            Label(issue.localizedDescription, systemImage: "location.slash")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        if let message = store.refreshError {
            Label(message, systemImage: "arrow.clockwise.circle")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }

        if let validUntil = plan.validUntil, now < validUntil {
            let calendar = WeatherDisplay.calendar(in: zone)
            if let summary = plan.todaySummary, calendar.isDate(plan.generatedAt, inSameDayAs: now) {
                VStack(alignment: .leading, spacing: 9) {
                    Label("出门准备", systemImage: "bag")
                        .font(.headline)
                    Text(summary)
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(card, in: RoundedRectangle(cornerRadius: 21))
            }

            let future = Array(plan.outlook.filter { $0.hour.date > now }.prefix(10))
            if !future.isEmpty { hourly(future, zone: zone) }
        }
        wristReminders(plan.pending(at: now), zone: zone, now: now)
    }

    private func currentCard(_ current: OutfitSnapshot) -> some View {
        let hour = current.hour
        return VStack(alignment: .leading, spacing: 16) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    outfitHeadline(current)
                    Spacer(minLength: 4)
                    temperature(hour)
                }
                VStack(alignment: .leading, spacing: 10) {
                    outfitHeadline(current)
                    temperature(hour)
                }
            }

            if !current.outfit.accessories.isEmpty {
                Text(current.outfit.accessories.joined(separator: " · "))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(mint)
            }

            Divider().overlay(.white.opacity(0.15))
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { weatherMetrics(hour) }
                VStack(alignment: .leading, spacing: 10) { weatherMetrics(hour) }
            }
        }
        .padding(20)
        .background(
            LinearGradient(colors: [pine, Color(red: 0.14, green: 0.34, blue: 0.28)], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 27)
        )
        .foregroundStyle(.white)
    }

    private func outfitHeadline(_ current: OutfitSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("现在怎么穿", systemImage: "tshirt")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(mint)
            Text(current.outfit.clothing)
                .font(.system(.title, design: .serif, weight: .bold))
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func temperature(_ hour: WeatherHour) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(WeatherDisplay.degrees(hour.temperature), systemImage: hour.condition.symbol)
                .font(.title2.weight(.semibold))
            Text("\(hour.condition.name) · 体感 \(WeatherDisplay.degrees(hour.apparentTemperature))")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.8))
        }
        .fixedSize()
    }

    @ViewBuilder
    private func weatherMetrics(_ hour: WeatherHour) -> some View {
        metric("风速", value: "\(Int(hour.windSpeed.rounded())) km/h", symbol: "wind")
        metric("降水", value: hour.rainChance.map { "\($0)%" } ?? "—", symbol: "drop")
        metric("紫外线", value: hour.uvIndex.map { "\(Int($0.rounded()))" } ?? "—", symbol: "sun.max")
    }

    private func metric(_ title: String, value: String, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(title, systemImage: symbol)
                .font(.caption)
                .foregroundStyle(mint)
            Text(value)
                .font(.subheadline.monospacedDigit())
        }
        .fixedSize(horizontal: true, vertical: false)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var emptyCard: some View {
        VStack(alignment: .leading, spacing: 11) {
            Image(systemName: "tshirt")
                .font(.system(size: 29, weight: .medium))
                .foregroundStyle(mint)
                .accessibilityHidden(true)
            if store.isLocating || store.isRefreshing {
                ProgressView(store.isLocating ? "正在取得当前位置" : "正在读取预报")
                    .tint(.white)
            } else if store.city == nil {
                Text("选择预报地点")
                    .font(.system(.title2, design: .serif, weight: .bold))
                Text("查看当地穿衣建议，把提醒排到 Apple Watch。")
                    .foregroundStyle(.white.opacity(0.84))
                Button("选择地点") { sheet = .cities }
                    .buttonStyle(.borderedProminent)
                    .tint(mint)
                    .foregroundStyle(pine)
            } else {
                Text("暂无可用的小时预报")
                    .font(.system(.title2, design: .serif, weight: .bold))
                Button("刷新预报") { Task { await store.refresh(force: true) } }
                    .buttonStyle(.borderedProminent)
                    .tint(mint)
                    .foregroundStyle(pine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(pine, in: RoundedRectangle(cornerRadius: 27))
        .foregroundStyle(.white)
    }

    private func hourly(_ samples: [OutfitSnapshot], zone: TimeZone) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("接下来几小时")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(samples) { sample in
                        VStack(spacing: 8) {
                            Text(WeatherDisplay.clock(sample.hour.date, in: zone))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                            Image(systemName: sample.hour.condition.symbol)
                                .font(.body)
                                .accessibilityLabel(sample.hour.condition.name)
                            Text(WeatherDisplay.degrees(sample.hour.temperature))
                                .font(.subheadline.weight(.semibold))
                            Text(sample.outfit.clothing)
                                .font(.caption2)
                        }
                        .fixedSize()
                        .frame(minWidth: 60)
                        .padding(9)
                        .background(card, in: RoundedRectangle(cornerRadius: 14))
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    private func wristReminders(_ reminders: [WeatherReminder], zone: TimeZone, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            Text("腕上提醒")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Label(store.watchStatus.message, systemImage: store.watchStatus.symbol)
                .font(.footnote)
                .foregroundStyle(.secondary)
            if reminders.isEmpty {
                if store.city != nil {
                    Text(store.preferences.hasReminders ? "暂无待安排的提醒" : "提醒已关闭")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else {
                ForEach(reminders) { reminder in
                    HStack(alignment: .top, spacing: 11) {
                        Image(systemName: reminder.kind.symbol)
                            .frame(width: 28, height: 28)
                            .background(paper, in: Circle())
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(reminder.title)
                                .font(.subheadline.weight(.semibold))
                            Text(reminder.body)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 4)
                        Text(WeatherDisplay.upcoming(reminder.triggerAt, in: zone, now: now))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .padding(13)
                    .background(card, in: RoundedRectangle(cornerRadius: 14))
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private var footer: some View {
        HStack(alignment: .top) {
            if store.plan.source == .qWeather {
                VStack(alignment: .leading, spacing: 4) {
                    Link("天气数据 · 和风天气", destination: URL(string: "https://www.qweather.com/")!)
                    ForEach(Array((store.plan.attributions ?? []).enumerated()), id: \.offset) { _, attribution in
                        if let url = URL(string: attribution), url.scheme == "https", url.host != nil {
                            Link(attribution, destination: url)
                        } else {
                            Text(attribution)
                        }
                    }
                }
            } else if store.plan.fetchedAt != nil {
                Link("天气数据 · Open-Meteo", destination: URL(string: "https://open-meteo.com/")!)
            }
            Spacer(minLength: 14)
            if let fetchedAt = store.plan.fetchedAt {
                let zone = store.plan.timeZoneIdentifier.flatMap { TimeZone(identifier: $0) } ?? .current
                Text("\(WeatherDisplay.clock(fetchedAt, in: zone)) 更新")
                    .monospacedDigit()
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}
