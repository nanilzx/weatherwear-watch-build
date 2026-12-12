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

        func actionID(on dayID: String) -> String {
            switch style {
            case .rain, .storm, .snow:
                return "\(dayID).\(style.rawValue).\(Int(sample.hour.date.timeIntervalSince1970))"
            case .wind:
                return "\(dayID).wind"
            default:
                return "\(dayID).\(kind.rawValue)"
            }
        }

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
              calendar.isDate(morning, inSameDayAs: day),
              let start = calendar.date(bySettingHour: 8, minute: 0, second: 0, of: day),
              let close = calendar.date(bySettingHour: 23, minute: 0, second: 0, of: day) else { return nil }

        let available = samples.filter { $0.hour.date < validUntil }
        let morningSample = available.last { sample in
            let distance = morning.timeIntervalSince(sample.hour.date)
            return distance >= 0 && distance < 3600
        }
        let daytime = available.filter { $0.hour.date >= morning && $0.hour.date < close }
        // A morning packing suggestion compares with departure. A daytime alert needs a new onset.
        let changes = changes(in: available, during: start..<close, now: now)
        let atDeparture = changes.filter { $0.sample.hour.date.timeIntervalSince(morning) == 1800 }
        let report = morningSample.map {
            morningReport(start: $0, on: morning, daytime: daytime, atDeparture: atDeparture, calendar: calendar)
        }
        let components = calendar.dateComponents([.year, .month, .day], from: day)
        let dayID = "\(ReminderPlan.notificationPrefix)\(forecast.city.id).\(components.year ?? 0)-\(components.month ?? 0)-\(components.day ?? 0)"

        var alerts = preferences.changesEnabled
            ? daytimeAlerts(changes, dayID: dayID, zone: calendar.timeZone, now: now) : []
        if preferences.morningEnabled, morning > now, morning < validUntil, let report {
            let id = "\(dayID).morning"
            // Keep the separate warning in the plan in case the Watch syncs after the report.
            let covered = preferences.changesEnabled ? atDeparture.map { $0.actionID(on: dayID) } : []
            alerts.append(WeatherReminder(
                id: id, kind: .morning, actionIDs: [id] + covered,
                triggerAt: morning, title: "今天怎么穿", body: report.summary,
                compactAction: "看晨报", watchCard: report.card
            ))
        }
        if forecast.provider == .qWeather {
            for index in alerts.indices {
                alerts[index].watchCard?.qWeatherAttributions = forecast.attributions ?? []
            }
        }
        let preparation = report?.card.actions ?? changes.compactMap { preparationAction($0, in: calendar.timeZone) }
        return (report?.summary, preparation, alerts)
    }

    private static func preparationAction(_ change: Change, in zone: TimeZone) -> WatchNotificationCard.Action? {
        let timing = change.timing(in: zone)
        switch change.kind {
        case .layer:
            return .init(icon: .jacket, title: "带\(change.sample.outfit.compactClothing)", timing: timing)
        case .rain:
            return precipitationAction(for: change.sample, timing: timing)
        case .sun:
            return .init(icon: .sun, title: "做好防晒", timing: timing)
        case .warm, .morning:
            return nil
        }
    }

    private static func changes(
        in samples: [OutfitSnapshot], during window: Range<Date>, now: Date
    ) -> [Change] {
        var result: [Change] = []
        var seen = Set<WatchNotificationCard.Style>()
        for (index, sample) in samples.enumerated() {
            let date = sample.hour.date
            guard window.contains(date), date > now else { continue }
            let previous = index > 0 ? samples[index - 1] : nil
            let next = index + 1 < samples.count ? samples[index + 1] : nil
            let adjacent = previous.map { date.timeIntervalSince($0.hour.date) == 3600 } ?? false
            if let previous, adjacent {
                if needsLayer(sample, then: next, comparedWith: previous) {
                    let windy = sample.outfit.windproof && !previous.outfit.windproof
                    if seen.insert(windy ? .wind : .cold).inserted {
                        result.append(layerChange(sample, windy: windy))
                    }
                } else if !seen.contains(.warm), let next,
                          warmsUp(at: index, in: samples, then: next) {
                    seen.insert(.warm)
                    let temperature = WeatherDisplay.degrees(sample.hour.apparentTemperature)
                    result.append(Change(
                        kind: .warm, style: .warm, sample: sample, title: "暖起来了，可以减一层",
                        message: "体感升到 \(temperature)C，热了可以换成\(sample.outfit.clothing)",
                        action: "可以减一层", event: "体感回升"
                    ))
                }
            }

            // Two dry hours separate showers. A change to snow or thunder warrants its own warning.
            let wet = sample.outfit.precipitation
            let storm = sample.hour.condition == .storm
            let recent = samples[..<index].suffix(2).filter { date.timeIntervalSince($0.hour.date) <= 7200 }
            let newPrecipitation = wet != .none && !recent.contains { $0.outfit.precipitation == wet }
            let newStorm = storm && !recent.contains { $0.hour.condition == .storm }
            if newPrecipitation || newStorm {
                result.append(precipitationChange(sample))
            }

            if sample.outfit.sunProtection, previous?.outfit.sunProtection == false,
               seen.insert(.sun).inserted {
                let uv = Int((sample.hour.uvIndex ?? 0).rounded(.down))
                result.append(Change(
                    kind: .sun, style: .sun, sample: sample, title: "紫外线增强，记得防晒",
                    message: "紫外线指数升到 \(uv)，出门注意防晒", action: "做防晒", event: "起紫外线较强"
                ))
            }
        }
        return result
    }

    private static func layerChange(_ sample: OutfitSnapshot, windy: Bool) -> Change {
        let reason = windy ? "风会变大" : "体感温度会下降"
        let action: String
        switch sample.outfit.layer {
        case .longSleeves: action = "换薄长袖"
        case .sweater: action = "加卫衣"
        default: action = "加\(sample.outfit.compactClothing)"
        }
        let temperature = WeatherDisplay.degrees(sample.hour.apparentTemperature)
        return Change(
            kind: .layer, style: windy ? .wind : .cold, sample: sample,
            title: windy ? "风要大了，注意防风" : "要降温了，记得加衣",
            message: "\(reason)，体感 \(temperature)C。建议\(action)",
            action: action, event: windy ? "起风变大" : "体感转凉"
        )
    }

    private static func precipitationChange(_ sample: OutfitSnapshot) -> Change {
        if sample.outfit.precipitation == .snow {
            return Change(
                kind: .rain, style: .snow, sample: sample, title: "可能下雪",
                message: "可能下雪，出门穿防水鞋", action: "穿防水鞋", event: "前后可能下雪"
            )
        }
        let storm = sample.hour.condition == .storm
        let probability = sample.hour.rainChance.map { "（\($0)%）" } ?? ""
        return Change(
            kind: .rain, style: storm ? .storm : .rain, sample: sample,
            title: storm ? "可能有雷雨，留意行程" : "可能下雨，记得带伞",
            message: storm ? "可能有雷雨，尽量到室内避雨" : "可能下雨\(probability)，出门带雨具",
            action: storm ? "注意雷雨" : "带伞", event: storm ? "前后可能有雷雨" : "前后可能下雨"
        )
    }

    private static func needsLayer(
        _ sample: OutfitSnapshot, then next: OutfitSnapshot?, comparedWith baseline: OutfitSnapshot
    ) -> Bool {
        guard requiresMoreLayers(sample.outfit, than: baseline.outfit) else { return false }
        if sample.hour.date.timeIntervalSince(baseline.hour.date) == 3600,
           baseline.hour.apparentTemperature - sample.hour.apparentTemperature >= 4 { return true }
        guard let next, next.hour.date.timeIntervalSince(sample.hour.date) == 3600 else { return false }
        return requiresMoreLayers(next.outfit, than: baseline.outfit)
    }

    private static func warmsUp(at index: Int, in samples: [OutfitSnapshot], then next: OutfitSnapshot) -> Bool {
        let sample = samples[index]
        guard sample.outfit.layer < samples[index - 1].outfit.layer,
              !sample.outfit.windproof, sample.outfit.precipitation == .none,
              next.hour.date.timeIntervalSince(sample.hour.date) == 3600,
              next.outfit.layer <= sample.outfit.layer, next.outfit.precipitation == .none else { return false }
        // Ignore a one-hour dip followed by a return to the usual temperature.
        return samples[..<index].suffix(3).filter { earlier in
            sample.hour.date.timeIntervalSince(earlier.hour.date) <= 3 * 3600
                && sample.hour.apparentTemperature - earlier.hour.apparentTemperature >= 5
        }.count >= 2
    }

    private static func requiresMoreLayers(_ outfit: OutfitAdvice, than baseline: OutfitAdvice) -> Bool {
        outfit.layer > baseline.layer || (outfit.windproof && !baseline.windproof && outfit.layer >= baseline.layer)
    }

    private static func morningReport(
        start: OutfitSnapshot, on morning: Date, daytime: [OutfitSnapshot], atDeparture: [Change], calendar: Calendar
    ) -> (summary: String, card: WatchNotificationCard) {
        let zone = calendar.timeZone
        var parts = ["出门穿\(start.outfit.clothing)"]
        var actions: [WatchNotificationCard.Action] = []
        if let warm = atDeparture.first(where: { $0.kind == .warm }) {
            let timing = warm.timing(in: zone)
            parts.append("\(timing)，热了可以减一层")
            actions.append(.init(icon: .jacket, title: warm.action, timing: timing))
        }
        for (index, sample) in daytime.enumerated() {
            let next = index + 1 < daytime.count ? daytime[index + 1] : nil
            guard needsLayer(sample, then: next, comparedWith: start) else { continue }
            let time = WeatherDisplay.clock(sample.hour.date, in: zone)
            parts.append("\(time) 起可能要加\(sample.outfit.clothing)，出门时带上")
            let event = sample.outfit.windproof && !start.outfit.windproof ? "起风大" : "体感转凉"
            actions.append(.init(icon: .jacket, title: "带\(sample.outfit.compactClothing)", timing: "\(time) \(event)"))
            break
        }

        if let storm = atDeparture.first(where: { $0.style == .storm }) {
            let timing = storm.timing(in: zone)
            parts.append("\(timing)，尽量到室内避雨")
            actions.append(precipitationAction(for: storm.sample, timing: timing))
        } else if start.outfit.precipitation == .rain {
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
        if sample.hour.condition == .storm {
            return .init(icon: .umbrella, title: "注意雷雨", timing: timing)
        }
        return .init(icon: .umbrella, title: "带伞", timing: timing)
    }

    private static func daytimeAlerts(_ changes: [Change], dayID: String, zone: TimeZone, now: Date) -> [WeatherReminder] {
        let groups = Dictionary(grouping: changes, by: { $0.sample.hour.date })
        return groups.keys.sorted().compactMap { onset in
            let triggerAt = onset.addingTimeInterval(-30 * 60)
            guard let group = groups[onset], let first = group.first else { return nil }
            let ids = group.map { $0.actionID(on: dayID) }
            let time = WeatherDisplay.clock(onset, in: zone)
            let messages = group.map(\.message).joined(separator: "。")
            return WeatherReminder(
                id: ids[0], kind: first.kind, actionIDs: ids, triggerAt: triggerAt,
                title: group.count > 1 ? "天气要变了" : first.title, body: "预计 \(time) 起\(messages)。",
                compactAction: group.map(\.action).joined(separator: "、"),
                watchCard: daytimeCard(first: first, additional: group.dropFirst(), zone: zone),
                changeAt: onset
            ).scheduled(after: now)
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
        case .warm:
            heading = nil
            title = first.action
            secondaryDetail = "体感 \(WeatherDisplay.degrees(first.sample.hour.apparentTemperature))C · \(first.sample.outfit.compactClothing)"
        case .rain:
            heading = nil
            title = precipitationAction(for: first.sample, timing: timing).title
            if first.style == .storm {
                secondaryDetail = "尽量到室内避雨"
            } else {
                secondaryDetail = first.style == .rain ? first.sample.hour.rainChance.map { "降雨概率 \($0)%" } : nil
            }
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
