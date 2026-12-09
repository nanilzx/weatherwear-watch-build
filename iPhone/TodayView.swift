import SwiftUI

@MainActor
struct TodayView: View {
    @ObservedObject var store: PhoneStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .largeTitle) private var temperatureSize: CGFloat = 64
    @State private var sheet: Screen?
    #if WEATHERWEAR_PREVIEWS && targetEnvironment(simulator)
    var previewTime: Date?
    #endif

    private enum Screen: String, Identifiable {
        case cities, settings
        var id: Self { self }
    }

    private var theme: PhoneTheme { PhoneTheme(scheme: colorScheme) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 17) {
                header
                TimelineView(.everyMinute) { context in
                    #if WEATHERWEAR_PREVIEWS && targetEnvironment(simulator)
                    forecastContents(at: previewTime ?? context.date)
                    #else
                    forecastContents(at: context.date)
                    #endif
                }
                footer
            }
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .refreshable { await store.refresh(force: true) }
        .phoneCanvas(theme)
        .sheet(item: $sheet) { screen in
            switch screen {
            case .cities: CityPickerView(store: store)
            case .settings: ReminderSettingsView(store: store)
            }
        }
    }

    private var header: some View {
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 9))
        return layout {
            Text("添衣")
                .font(.title.weight(.bold))
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button {
                    sheet = .cities
                } label: {
                    HStack(spacing: 6) {
                        PhoneGlyph(name: store.location.usesCurrentLocation ? "current-location" : "map-pin", size: 15)
                        Text(store.city?.displayName ?? "选择地点")
                            .lineLimit(1)
                            .truncationMode(.middle)
                        PhoneGlyph(name: "chevron.down", size: 9)
                    }
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 10)
                    .phonePanel(theme, radius: 20)
                    .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityHint("打开预报地点选择")
                Button {
                    sheet = .settings
                } label: {
                    PhoneBadge(icon: "adjustments-horizontal", tint: theme.primary, size: 40, background: theme.surface)
                        .overlay { Circle().strokeBorder(theme.border) }
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("设置")
            }
        }
    }

    @ViewBuilder
    private func forecastContents(at now: Date) -> some View {
        let plan = store.plan
        let zone = plan.timeZoneIdentifier.flatMap { TimeZone(identifier: $0) } ?? .current
        if let current = plan.snapshot(at: now) {
            currentCard(current, zone: zone)
        } else {
            emptyCard
        }

        if let issue = store.locationError {
            Label(issue.localizedDescription, systemImage: "location.slash")
                .font(.footnote)
                .foregroundStyle(theme.secondary)
        }
        if let message = store.refreshError {
            Label(message, systemImage: "arrow.clockwise.circle")
                .font(.footnote)
                .foregroundStyle(theme.secondary)
        }

        if let validUntil = plan.validUntil, now < validUntil {
            let calendar = WeatherDisplay.calendar(in: zone)
            if calendar.isDate(plan.generatedAt, inSameDayAs: now) {
                preparation(plan)
            }
            let future = Array(plan.outlook.filter { $0.hour.date > now }.prefix(10))
            if !future.isEmpty { hourly(future, zone: zone) }
        }
        wristReminders(plan.pending(at: now), zone: zone, now: now)
    }

    private func currentCard(_ current: OutfitSnapshot, zone: TimeZone) -> some View {
        let hour = current.hour
        let sky = WeatherSky(condition: hour.condition, localHour: WeatherDisplay.calendar(in: zone).component(.hour, from: hour.date))
        let palette = WatchCardPalette(sky: sky)
        let outfit = current.outfit.layer == .shortSleeves ? "短袖出门" : current.outfit.clothing
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(hour.condition.name).font(.subheadline.weight(.semibold))
                    Text(WeatherDisplay.degrees(hour.temperature))
                        .font(.system(size: temperatureSize, weight: .medium).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                }
                Spacer(minLength: 0)
                PhoneBadge(
                    icon: PhoneGlyph.weather(hour.condition, sky: sky), tint: palette.iconTint, size: 64,
                    background: .black.opacity(0.24)
                )
            }

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    Text(outfit).font(.title2.weight(.bold)).fixedSize()
                    feelsLike(hour).fixedSize()
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(outfit).font(.title2.weight(.bold))
                    feelsLike(hour)
                }
            }

            if !current.outfit.accessories.isEmpty {
                Text(current.outfit.accessories.joined(separator: " · "))
                    .font(.footnote.weight(.semibold))
            }

            Rectangle().fill(.white.opacity(0.28)).frame(height: 1)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { metrics(hour) }
                VStack(alignment: .leading, spacing: 7) { metrics(hour) }
            }
        }
        .foregroundStyle(.white)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.background, in: RoundedRectangle(cornerRadius: 22))
        .accessibilityElement(children: .contain)
    }

    private func feelsLike(_ hour: WeatherHour) -> some View {
        Text("体感 \(WeatherDisplay.degrees(hour.apparentTemperature))")
            .font(.footnote.monospacedDigit())
            .foregroundStyle(.white.opacity(0.92))
    }

    @ViewBuilder
    private func metrics(_ hour: WeatherHour) -> some View {
        metric("风速", value: "\(Int(hour.windSpeed.rounded())) km/h", icon: "wind")
        metric("降水", value: hour.rainChance.map { "\($0)%" } ?? "—", icon: "droplet")
        metric("紫外线", value: hour.uvIndex.map { "\(Int($0.rounded()))" } ?? "—", icon: "sun")
    }

    private func metric(_ title: String, value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                PhoneGlyph(name: icon, size: 13)
                Text(title)
            }
            .font(.caption)
            .foregroundStyle(.white.opacity(0.92))
            Text(value).font(.subheadline.weight(.semibold).monospacedDigit())
        }
        .fixedSize(horizontal: true, vertical: false)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func preparation(_ plan: ReminderPlan) -> some View {
        if let actions = plan.todayPreparation, !actions.isEmpty {
            PhoneSection(title: "出门准备") {
                VStack(spacing: 0) {
                    ForEach(Array(actions.enumerated()), id: \.offset) { index, action in
                        if index > 0 { Divider().overlay(theme.border) }
                        PhoneRowLabel(
                            title: action.title, icon: preparationIcon(action.icon), theme: theme,
                            detail: action.timing, tint: action.icon == .jacket ? theme.aqua : theme.accent
                        )
                        .phoneRow()
                        .accessibilityElement(children: .combine)
                    }
                }
                .phonePanel(theme)
            }
        } else if let summary = plan.todaySummary {
            PhoneSection(title: "出门准备") {
                Text(summary)
                    .font(.subheadline)
                    .foregroundStyle(theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .phoneRow()
                    .phonePanel(theme)
            }
        }
    }

    private func preparationIcon(_ icon: WatchNotificationCard.Action.Icon) -> String {
        switch icon {
        case .jacket: "jacket"
        case .umbrella: "umbrella"
        case .boots: "shoe"
        case .sun: "sun"
        }
    }

    private var emptyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            PhoneBadge(icon: "shirt", tint: Color(red: 0.73, green: 0.85, blue: 1), size: 44)
            if store.isLocating || store.isRefreshing {
                ProgressView(store.isLocating ? "正在取得当前位置" : "正在读取预报")
                    .tint(.white)
            } else if store.city == nil {
                Text("选择预报地点").font(.title2.weight(.bold))
                Text("查看当地穿衣建议，把提醒排到 Apple Watch。")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.92))
                Button("选择地点") { sheet = .cities }
                    .buttonStyle(PhonePrimaryButtonStyle(theme: theme))
            } else {
                Text("暂无可用的小时预报").font(.title2.weight(.bold))
                Button("刷新预报") { Task { await store.refresh(force: true) } }
                    .buttonStyle(PhonePrimaryButtonStyle(theme: theme))
            }
        }
        .foregroundStyle(.white)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(WatchCardPalette.unavailable.background, in: RoundedRectangle(cornerRadius: 22))
    }

    private func hourly(_ samples: [OutfitSnapshot], zone: TimeZone) -> some View {
        let calendar = WeatherDisplay.calendar(in: zone)
        return PhoneSection(title: "接下来几小时") {
            ScrollView(.horizontal) {
                HStack(spacing: 7) {
                    ForEach(samples) { sample in
                        let hour = sample.hour
                        let sky = WeatherSky(condition: hour.condition, localHour: calendar.component(.hour, from: hour.date))
                        let clock = WeatherDisplay.clock(hour.date, in: zone)
                        let degrees = WeatherDisplay.degrees(hour.temperature)
                        let glyph = sample.outfit.windproof && hour.condition != .rain && hour.condition != .storm
                            ? "wind" : PhoneGlyph.weather(hour.condition, sky: sky)
                        VStack(spacing: 5) {
                            Text(clock).font(.caption2.monospacedDigit()).foregroundStyle(theme.secondary)
                            PhoneGlyph(name: glyph, size: 16)
                                .foregroundStyle(glyph == "sun" ? theme.warm : theme.accent)
                            Text(degrees).font(.subheadline.weight(.semibold).monospacedDigit())
                            Text(sample.outfit.compactClothing).font(.caption2).foregroundStyle(theme.secondary)
                        }
                        .fixedSize()
                        .frame(minWidth: 64)
                        .padding(8)
                        .phonePanel(theme, radius: 13)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(clock)，\(hour.condition.name)，\(degrees)，\(sample.outfit.clothing)")
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    private func wristReminders(_ reminders: [WeatherReminder], zone: TimeZone, now: Date) -> some View {
        PhoneSection(title: "腕上提醒") {
            HStack(spacing: 5) {
                PhoneGlyph(name: store.watchStatus.symbol == "applewatch" ? "device-watch" : store.watchStatus.symbol, size: 15)
                Text(store.watchStatus.message)
            }
            .font(.footnote)
            .foregroundStyle(theme.secondary)

            if reminders.isEmpty {
                if store.city != nil {
                    Text(store.preferences.hasReminders ? "暂无待安排的提醒" : "提醒已关闭")
                        .font(.footnote)
                        .foregroundStyle(theme.secondary)
                }
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(reminders.enumerated()), id: \.element.id) { index, reminder in
                        if index > 0 { Divider().overlay(theme.border) }
                        HStack(alignment: .top, spacing: 6) {
                            PhoneRowLabel(
                                title: reminder.kind == .morning ? reminder.title : reminder.compactAction ?? reminder.title,
                                icon: reminderIcon(reminder), theme: theme,
                                detail: reminder.conciseBody,
                                tint: reminder.kind == .morning || reminder.kind == .sun ? theme.warm : theme.accent
                            )
                            Spacer(minLength: 0)
                            Text(WeatherDisplay.upcoming(reminder.triggerAt, in: zone, now: now))
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .multilineTextAlignment(.trailing)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 4)
                                .background(theme.selection, in: RoundedRectangle(cornerRadius: 6))
                        }
                        .phoneRow()
                        .accessibilityElement(children: .combine)
                    }
                }
                .phonePanel(theme)
            }
        }
    }

    private func reminderIcon(_ reminder: WeatherReminder) -> String {
        if reminder.watchCard?.style == .snow { return "snowflake" }
        switch reminder.kind {
        case .morning: return "sunrise"
        case .layer: return "wind"
        case .rain: return "cloud-rain"
        case .sun: return "sun"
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
        .foregroundStyle(theme.secondary)
    }
}
