import SwiftUI

@MainActor
struct TodayView: View {
    @ObservedObject var store: PhoneStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .largeTitle) private var temperatureSize: CGFloat = 44
    @State private var sheet: Screen?
    @State private var showAllReminders = false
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
            Text("带件衣")
                .font(.title.weight(.bold))
                .layoutPriority(1)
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
        if let sample = plan.displaySnapshot(at: now) {
            forecastCard(sample, at: now, zone: zone)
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
            if store.preferences.changesEnabled {
                reminderSchedule(plan, now: now, zone: zone)
            }
            if calendar.isDate(plan.generatedAt, inSameDayAs: now),
               !store.preferences.changesEnabled || plan.reminders.contains(where: {
                   $0.kind == .morning && $0.triggerAt > now && calendar.isDate($0.triggerAt, inSameDayAs: now)
               }) {
                preparation(plan)
            }
            let future = Array(plan.outlook.filter { $0.hour.date > now && $0.hour.date < validUntil }.prefix(10))
            if !future.isEmpty { hourly(future, zone: zone) }
        }
    }

    private func reminderSchedule(_ plan: ReminderPlan, now: Date, zone: TimeZone) -> some View {
        let changes = plan.pending(at: plan.generatedAt).filter { $0.kind != .morning && $0.triggerAt > now }
        let visible = changes.prefix(showAllReminders ? changes.count : 3)
        return PhoneSection(title: "天气变化提醒计划".previewCopy) {
            VStack(spacing: 0) {
                if changes.isEmpty {
                    PhoneRowLabel(
                        title: "暂无单独的天气变化提醒".previewCopy, icon: "bell", theme: theme,
                        detail: "预报更新后会自动重新判断。"
                    )
                    .phoneRow()
                }
                ForEach(visible) { reminder in
                    if reminder.id != changes.first?.id { Divider().overlay(theme.border) }
                    let time = WeatherDisplay.upcoming(reminder.triggerAt, in: zone, now: now)
                    let action = (reminder.compactAction ?? reminder.title).previewCopy
                    PhoneRowLabel(
                        title: "\(time) 提醒 · \(action)",
                        icon: reminder.symbol, theme: theme, detail: reminder.conciseBody.previewCopy,
                        tint: reminder.kind == .warm || reminder.kind == .sun ? theme.warm : theme.accent
                    )
                    .monospacedDigit()
                    .phoneRow()
                    .accessibilityElement(children: .combine)
                }
                if changes.count > 3 {
                    Divider().overlay(theme.border)
                    Button(showAllReminders ? "收起" : "查看全部 \(changes.count) 条") {
                        showAllReminders.toggle()
                    }
                    .font(.footnote.weight(.semibold))
                    .frame(minHeight: 44)
                }
            }
            .phonePanel(theme)
            Label(store.watchStatus.message, systemImage: store.watchStatus.symbol)
                .font(.caption)
                .foregroundStyle(theme.secondary)
        }
    }

    private func forecastCard(_ sample: OutfitSnapshot, at now: Date, zone: TimeZone) -> some View {
        let hour = sample.hour
        let sky = WeatherSky(condition: hour.condition, localHour: WeatherDisplay.calendar(in: zone).component(.hour, from: hour.date))
        let palette = WatchCardPalette(sky: sky)
        let outfit = sample.outfit.layer == .shortSleeves ? "短袖出门" : sample.outfit.clothing
        #if WEATHERWEAR_PREVIEWS && targetEnvironment(simulator)
        let greeting: String
        switch WeatherDisplay.calendar(in: zone).component(.hour, from: now) {
        case 5..<9: greeting = "早呀，今天穿什么呢？"
        case 9..<12: greeting = "上午好呀"
        case 12..<14: greeting = "中午好呀"
        case 14..<18: greeting = "下午好呀"
        default: greeting = "晚上好呀"
        }
        #else
        let greeting = "现在怎么穿"
        #endif
        let guidance = outfitHeadline(outfit.previewCopy, heading: sample.forecastLabel(at: now, in: zone) ?? greeting)
        let weather = currentWeather(hour, sky: sky, tint: palette.iconTint)

        return VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) {
                    guidance.fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 12)
                    weather.fixedSize(horizontal: true, vertical: false)
                }
                VStack(alignment: .leading, spacing: 12) {
                    guidance
                    weather
                }
            }

            if !sample.outfit.accessories.isEmpty {
                Text(sample.outfit.accessories.joined(separator: " · "))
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

    private func outfitHeadline(_ outfit: String, heading: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(heading)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white.opacity(0.92))
            Text(outfit)
                .font(.largeTitle.weight(.bold))
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func currentWeather(_ hour: WeatherHour, sky: WeatherSky, tint: Color) -> some View {
        HStack(spacing: 8) {
            PhoneBadge(
                icon: PhoneGlyph.weather(hour.condition, sky: sky), tint: tint, size: 48,
                background: .black.opacity(0.24)
            )
            VStack(alignment: .trailing, spacing: 2) {
                Text(WeatherDisplay.degrees(hour.temperature))
                    .font(.system(size: temperatureSize, weight: .medium).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                Text("\(hour.condition.name) · 体感 \(WeatherDisplay.degrees(hour.apparentTemperature))")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.92))
                    .multilineTextAlignment(.trailing)
            }
        }
        .accessibilityElement(children: .combine)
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
            PhoneSection(title: "出门准备".previewCopy) {
                VStack(spacing: 0) {
                    ForEach(Array(actions.enumerated()), id: \.offset) { index, action in
                        if index > 0 { Divider().overlay(theme.border) }
                        PhoneRowLabel(
                            title: action.previewTitle(afterAnotherItem: index > 0), icon: preparationIcon(action.icon), theme: theme,
                            detail: action.timing.previewCopy, tint: action.icon == .jacket ? theme.aqua : theme.accent
                        )
                        .padding(.vertical, 3)
                        .phoneRow()
                        .accessibilityElement(children: .combine)
                    }
                }
                .phonePanel(theme, fill: theme.search)
            }
        } else if let summary = plan.todaySummary {
            PhoneSection(title: "出门准备".previewCopy) {
                Text(summary)
                    .font(.subheadline)
                    .foregroundStyle(theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .phoneRow()
                    .phonePanel(theme, fill: theme.search)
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
                Text("查看当地穿衣建议，并在 Apple Watch 上提前收到天气提醒。")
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
        return PhoneSection(title: "接下来几小时".previewCopy) {
            ScrollView(.horizontal) {
                HStack(spacing: 7) {
                    ForEach(samples) { sample in
                        let hour = sample.hour
                        let sky = WeatherSky(condition: hour.condition, localHour: calendar.component(.hour, from: hour.date))
                        let clock = WeatherDisplay.clock(hour.date, in: zone)
                        let degrees = WeatherDisplay.degrees(hour.temperature)
                        let glyph = PhoneGlyph.weather(hour.condition, sky: sky, windproof: sample.outfit.windproof)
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
