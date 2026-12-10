import Foundation

enum ReminderPlanner {
    private struct Change {
        let kind: ReminderKind
        let style: WatchNotificationCard.Style
        let sample: OutfitSnapshot
        let title: String
        let message: String
        let action: String
        let event: String

        func timing(in zone: TimeZone) -> String {
            "\(WeatherDisplay.clock(sample.hour.date, in: zone)) \(event)"
        }
    }

    static func plan(for forecast: WeatherForecast, preferences: ReminderPreferences, now: Date) -> ReminderPlan {
        guard let zone = TimeZone(identifier: forecast.timeZoneIdentifier),
              let lastHour = forecast.hours.map(\.date).max() else {
            return .empty(cityName: forecast.city.displayName, at: now)
        }
        let validUntil = min(forecast.freshUntil, lastHour.addingTimeInterval(3600))
        guard now < validUntil else {
            return ReminderPlan(
                cityName: forecast.city.displayName, timeZoneIdentifier: forecast.timeZoneIdentifier, generatedAt: now,
                fetchedAt: forecast.fetchedAt, validUntil: validUntil, todaySummary: nil, outlook: [], reminders: [],
                source: forecast.source, attributions: forecast.attributions
            )
        }
        let samples = forecast.hours.sorted { $0.date < $1.date }.map { hour in
            OutfitSnapshot(hour: hour, outfit: OutfitRules.advice(for: hour, warmth: preferences.warmth))
        }

        let calendar = WeatherDisplay.calendar(in: zone)
        let today = calendar.startOfDay(for: now)
        var day = today
        var reminders: [WeatherReminder] = []
        var todaySummary: String?
        var todayPreparation: [WatchNotificationCard.Action]?
        while day < validUntil {
            if let result = dayPlan(
                on: day, calendar: calendar, forecast: forecast, samples: samples,
                preferences: preferences, now: now, validUntil: validUntil
            ) {
                if day == today {
                    todaySummary = result.summary
                    todayPreparation = result.preparation
                }
                reminders.append(contentsOf: result.reminders)
            }
            guard let nextDay = calendar.date(byAdding: .day, value: 1, to: day), nextDay > day else { break }
            day = nextDay
        }

        return ReminderPlan(
            cityName: forecast.city.displayName, timeZoneIdentifier: forecast.timeZoneIdentifier, generatedAt: now,
            fetchedAt: forecast.fetchedAt, validUntil: validUntil, todaySummary: todaySummary,
            outlook: samples.filter { $0.hour.date > now.addingTimeInterval(-3600) && $0.hour.date < validUntil },
            reminders: reminders.sorted { $0.triggerAt < $1.triggerAt },
            source: forecast.source, attributions: forecast.attributions, todayPreparation: todayPreparation
        )
    }

    private static func dayPlan(
        on day: Date, calendar: Calendar, forecast: WeatherForecast, samples: [OutfitSnapshot],
        preferences: ReminderPreferences, now: Date, validUntil: Date
    ) -> (summary: String?, preparation: [WatchNotificationCard.Action], reminders: [WeatherReminder])? {
        let hour = preferences.morningEnabled ? min(23, max(0, preferences.morningHour)) : 7
        let minute = preferences.morningEnabled ? min(59, max(0, preferences.morningMinute)) : 30
        guard let morning = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day),
              calendar.isDate(morning, inSameDayAs: day), morning < validUntil,
              let close = calendar.date(bySettingHour: 21, minute: 0, second: 0, of: day) else { return nil }

        let morningSample = samples.last { sample in
            let distance = morning.timeIntervalSince(sample.hour.date)
            return distance >= 0 && distance < 3600
        }
        let daytime = samples.filter { sample in
            sample.hour.date >= morning && sample.hour.date < close && sample.hour.date < validUntil
        }
        var baseline = morningSample
        if baseline == nil, forecast.provider == .qWeather, morning <= now, now < close {
            // The rolling hourly API can start after departure time on the first refresh of the day.
            baseline = daytime.last { $0.hour.date <= now && now.timeIntervalSince($0.hour.date) < 3600 }
                ?? daytime.first { $0.hour.date > now }
        }
        guard let start = baseline else { return nil }
        let eligible = daytime.filter {
            $0.hour.date >= morning.addingTimeInterval(3600) && $0.hour.date > start.hour.date
        }
        let changes = changes(from: start, during: eligible)
        let report = morningSample.map {
            morningReport(start: $0, on: morning, daytime: daytime, changes: changes, calendar: calendar)
        }
        let components = calendar.dateComponents([.year, .month, .day], from: day)
        let dayID = "\(ReminderPlan.notificationPrefix)\(forecast.city.id).\(components.year ?? 0)-\(components.month ?? 0)-\(components.day ?? 0)"

        var alerts: [WeatherReminder] = []
        if preferences.morningEnabled, morning > now, let report {
            let id = "\(dayID).morning"
            alerts.append(WeatherReminder(
                id: id, kind: .morning, actionIDs: [id], triggerAt: morning, title: "今天怎么穿", body: report.summary,
                compactAction: "看晨报", watchCard: report.card
            ))
        }
        if preferences.changesEnabled {
            alerts.append(contentsOf: daytimeAlerts(changes, dayID: dayID, zone: calendar.timeZone, now: now))
        }
        if forecast.provider == .qWeather {
            for index in alerts.indices {
                alerts[index].watchCard?.qWeatherAttributions = forecast.attributions ?? []
            }
        }
        let preparation = report?.card.actions ?? changes
            .filter { $0.sample.hour.date > now }
            .map { preparationAction($0, in: calendar.timeZone) }
        return (report?.summary, preparation, alerts)
    }

    private static func preparationAction(_ change: Change, in zone: TimeZone) -> WatchNotificationCard.Action {
        let timing = change.timing(in: zone)
        switch change.kind {
        case .layer:
            return .init(icon: .jacket, title: "带\(change.sample.outfit.compactClothing)", timing: timing)
        case .rain:
            return precipitationAction(for: change.sample, timing: timing)
        case .sun, .morning:
            return .init(icon: .sun, title: "做好防晒", timing: timing)
        }
    }

    private static func changes(from baseline: OutfitSnapshot, during samples: [OutfitSnapshot]) -> [Change] {
        var changes: [Change] = []
        for (sample, next) in zip(samples, samples.dropFirst()) {
            guard next.hour.date.timeIntervalSince(sample.hour.date) == 3600,
                  requiresMoreLayers(sample.outfit, than: baseline.outfit),
                  requiresMoreLayers(next.outfit, than: baseline.outfit) else { continue }
            let windChanged = sample.outfit.windproof && !baseline.outfit.windproof
            let reason = windChanged ? "风会变大" : "体感温度会下降"
            let suggestion = sample.outfit.layer == .longSleeves
                ? "出门改穿薄长袖" : "出门前穿\(sample.outfit.clothing)"
            let message = "\(reason)，体感 \(WeatherDisplay.degrees(sample.hour.apparentTemperature))C。\(suggestion)"
            let title = sample.outfit.layer >= .lightJacket ? "出门前加件外套" : "出门前加一层"
            let action: String
            switch sample.outfit.layer {
            case .longSleeves: action = "换薄长袖"
            case .sweater: action = "加卫衣"
            default: action = "加\(sample.outfit.compactClothing)"
            }
            changes.append(Change(
                kind: .layer, style: windChanged ? .wind : .cold, sample: sample,
                title: title, message: message, action: action, event: windChanged ? "起风变大" : "体感转凉"
            ))
            break
        }

        if let wet = samples.first(where: {
            $0.outfit.precipitation != .none && $0.outfit.precipitation != baseline.outfit.precipitation
        }) {
            if wet.outfit.precipitation == .snow {
                changes.append(Change(
                    kind: .rain, style: .snow, sample: wet, title: "可能下雪",
                    message: "可能下雪，出门穿防水鞋", action: "穿防水鞋", event: "前后可能下雪"
                ))
            } else {
                let probability = wet.hour.rainChance.map { "（\($0)%）" } ?? ""
                let message = "可能下雨\(probability)，出门带雨具"
                changes.append(Change(
                    kind: .rain, style: .rain, sample: wet, title: "出门前带雨具",
                    message: message, action: "带雨具", event: "前后可能下雨"
                ))
            }
        }
        if !baseline.outfit.sunProtection, let sunny = samples.first(where: { $0.outfit.sunProtection }) {
            let uv = Int((sunny.hour.uvIndex ?? 0).rounded(.down))
            changes.append(Change(
                kind: .sun, style: .sun, sample: sunny, title: "出门前做防晒",
                message: "紫外线指数升到 \(uv)，出门注意防晒", action: "做防晒", event: "起紫外线较强"
            ))
        }
        return changes
    }

    private static func requiresMoreLayers(_ outfit: OutfitAdvice, than baseline: OutfitAdvice) -> Bool {
        outfit.layer > baseline.layer || (outfit.windproof && !baseline.windproof && outfit.layer >= baseline.layer)
    }

    private static func morningReport(
        start: OutfitSnapshot, on morning: Date, daytime: [OutfitSnapshot], changes: [Change], calendar: Calendar
    ) -> (summary: String, card: WatchNotificationCard) {
        let zone = calendar.timeZone
        var parts = ["出门穿\(start.outfit.clothing)"]
        var actions: [WatchNotificationCard.Action] = []
        if let layer = changes.first(where: { $0.kind == .layer }) {
            let time = WeatherDisplay.clock(layer.sample.hour.date, in: zone)
            parts.append("\(time) 起可能要加\(layer.sample.outfit.clothing)，出门时带上")
            let event = layer.style == .wind ? "起风大" : layer.event
            actions.append(.init(icon: .jacket, title: "带\(layer.sample.outfit.compactClothing)", timing: "\(time) \(event)"))
        }

        if start.outfit.precipitation == .rain {
            parts.append("出门时有降雨预报，带雨具")
            actions.append(precipitationAction(for: start, timing: "出门时可能下雨"))
        } else if start.outfit.precipitation == .snow {
            parts.append("出门时可能下雪，穿防水鞋")
            actions.append(precipitationAction(for: start, timing: "出门时可能下雪"))
        } else if let wet = daytime.first(where: { $0.outfit.precipitation != .none }) {
            let time = WeatherDisplay.clock(wet.hour.date, in: zone)
            let snow = wet.outfit.precipitation == .snow
            let advice = snow ? "可能下雪，备防水鞋" : "可能下雨，带雨具"
            parts.append("\(time) 前后\(advice)")
            actions.append(precipitationAction(for: wet, timing: "\(time) 前后可能下\(snow ? "雪" : "雨")"))
        } else if daytime.contains(where: { $0.hour.rainChance != nil || $0.hour.conditionCode != nil }) {
            parts.append("白天暂无明显降水预报")
        } else {
            parts.append("暂无白天降水资料")
        }
        let firstSun = start.outfit.sunProtection ? start : daytime.first { $0.outfit.sunProtection }
        if let firstSun {
            parts.append("白天紫外线较强，注意防晒")
            let time = WeatherDisplay.clock(firstSun.hour.date, in: zone)
            let timing = firstSun.hour.date <= morning ? "出门时紫外线较强" : "\(time) 起紫外线较强"
            actions.append(.init(icon: .sun, title: "做好防晒", timing: timing))
        }
        let period: String
        switch calendar.component(.hour, from: morning) {
        case 0..<6: period = "凌晨"
        case 6..<12: period = "上午"
        case 12..<18: period = "下午"
        default: period = "晚上"
        }
        let card = WatchNotificationCard(
            style: .morning, heading: nil, title: "\(start.outfit.compactClothing)出门",
            detail: "\(period) \(WeatherDisplay.degrees(start.hour.temperature))C",
            secondaryDetail: nil, actions: actions
        )
        return (parts.joined(separator: "。") + "。", card)
    }

    private static func precipitationAction(for sample: OutfitSnapshot, timing: String) -> WatchNotificationCard.Action {
        if sample.outfit.precipitation == .snow {
            return .init(icon: .boots, title: "穿防水鞋", timing: timing)
        }
        return .init(icon: .umbrella, title: "带伞", timing: timing)
    }

    private static func daytimeAlerts(_ changes: [Change], dayID: String, zone: TimeZone, now: Date) -> [WeatherReminder] {
        let groups = Dictionary(grouping: changes, by: { $0.sample.hour.date })
        return groups.keys.sorted().compactMap { onset in
            let triggerAt = onset.addingTimeInterval(-30 * 60)
            guard triggerAt > now, let group = groups[onset], let first = group.first else { return nil }
            let ids = group.map { "\(dayID).\($0.kind.rawValue)" }
            let time = WeatherDisplay.clock(onset, in: zone)
            let messages = group.map(\.message).joined(separator: "。")
            return WeatherReminder(
                id: "\(dayID).\(first.kind.rawValue)", kind: first.kind, actionIDs: ids, triggerAt: triggerAt,
                title: group.count > 1 ? "天气要变了" : first.title, body: "预计 \(time) 起\(messages)。",
                compactAction: group.map(\.action).joined(separator: "、"),
                watchCard: daytimeCard(first: first, additional: group.dropFirst(), zone: zone)
            )
        }
    }

    private static func daytimeCard(
        first: Change, additional: ArraySlice<Change>, zone: TimeZone
    ) -> WatchNotificationCard {
        let timing = first.timing(in: zone)
        let heading: String?
        let title: String
        let secondaryDetail: String?
        switch first.kind {
        case .layer:
            heading = "加衣"
            let outfit = first.sample.outfit
            title = outfit.layer == .longSleeves ? first.action : outfit.compactClothing
            secondaryDetail = "体感 \(WeatherDisplay.degrees(first.sample.hour.apparentTemperature))C"
        case .rain:
            heading = nil
            title = precipitationAction(for: first.sample, timing: timing).title
            secondaryDetail = first.style == .rain ? first.sample.hour.rainChance.map { "降雨概率 \($0)%" } : nil
        case .sun:
            heading = nil
            title = "做好防晒"
            secondaryDetail = first.sample.hour.uvIndex.map { "紫外线指数 \(Int($0.rounded(.down)))" }
        case .morning:
            heading = nil
            title = first.title
            secondaryDetail = nil
        }
        let actions: [WatchNotificationCard.Action] = additional.map { change in
            let timing = change.timing(in: zone)
            if change.kind == .rain { return precipitationAction(for: change.sample, timing: timing) }
            return .init(icon: .sun, title: "做好防晒", timing: timing)
        }
        return WatchNotificationCard(
            style: first.style, heading: heading, title: title,
            detail: timing, secondaryDetail: secondaryDetail, actions: actions
        )
    }
}
