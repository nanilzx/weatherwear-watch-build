import Foundation

enum ReminderPlanner {
    private struct Change {
        let kind: ReminderKind
        let sample: OutfitSnapshot
        let title: String
        let message: String
        let action: String
    }

    static func plan(for forecast: WeatherForecast, preferences: ReminderPreferences, now: Date) -> ReminderPlan {
        guard let zone = TimeZone(identifier: forecast.timeZoneIdentifier),
              let lastHour = forecast.hours.map(\.date).max() else {
            return .empty(cityName: forecast.city.name, at: now)
        }
        let validUntil = min(forecast.freshUntil, lastHour.addingTimeInterval(3600))
        guard now < validUntil else {
            return ReminderPlan(
                cityName: forecast.city.name, timeZoneIdentifier: forecast.timeZoneIdentifier, generatedAt: now,
                fetchedAt: forecast.fetchedAt, validUntil: validUntil, todaySummary: nil, outlook: [], reminders: []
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
        while day < validUntil {
            if let result = dayPlan(
                on: day, calendar: calendar, city: forecast.city, samples: samples,
                preferences: preferences, now: now, validUntil: validUntil
            ) {
                if day == today { todaySummary = result.summary }
                reminders.append(contentsOf: result.reminders)
            }
            guard let nextDay = calendar.date(byAdding: .day, value: 1, to: day), nextDay > day else { break }
            day = nextDay
        }

        return ReminderPlan(
            cityName: forecast.city.name, timeZoneIdentifier: forecast.timeZoneIdentifier, generatedAt: now,
            fetchedAt: forecast.fetchedAt, validUntil: validUntil, todaySummary: todaySummary,
            outlook: samples.filter { $0.hour.date > now.addingTimeInterval(-3600) && $0.hour.date < validUntil },
            reminders: reminders.sorted { $0.triggerAt < $1.triggerAt }
        )
    }

    private static func dayPlan(
        on day: Date, calendar: Calendar, city: WeatherCity, samples: [OutfitSnapshot],
        preferences: ReminderPreferences, now: Date, validUntil: Date
    ) -> (summary: String, reminders: [WeatherReminder])? {
        let hour = preferences.morningEnabled ? min(23, max(0, preferences.morningHour)) : 7
        let minute = preferences.morningEnabled ? min(59, max(0, preferences.morningMinute)) : 30
        guard let morning = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day),
              calendar.isDate(morning, inSameDayAs: day), morning < validUntil,
              let close = calendar.date(bySettingHour: 21, minute: 0, second: 0, of: day),
              let start = samples.last(where: { sample in
                  let distance = morning.timeIntervalSince(sample.hour.date)
                  return distance >= 0 && distance < 3600
              }) else { return nil }

        let daytime = samples.filter { sample in
            sample.hour.date >= morning && sample.hour.date < close && sample.hour.date < validUntil
        }
        let eligible = daytime.filter { $0.hour.date >= morning.addingTimeInterval(3600) }
        let changes = changes(from: start, during: eligible)
        let summary = morningSummary(start: start, daytime: daytime, changes: changes, zone: calendar.timeZone)
        let components = calendar.dateComponents([.year, .month, .day], from: day)
        let dayID = "\(ReminderPlan.notificationPrefix)\(city.id).\(components.year ?? 0)-\(components.month ?? 0)-\(components.day ?? 0)"

        var alerts: [WeatherReminder] = []
        if preferences.morningEnabled && morning > now {
            let id = "\(dayID).morning"
            alerts.append(WeatherReminder(
                id: id, kind: .morning, actionIDs: [id], triggerAt: morning, title: "今天怎么穿", body: summary,
                compactAction: "看晨报"
            ))
        }
        if preferences.changesEnabled {
            alerts.append(contentsOf: daytimeAlerts(changes, dayID: dayID, zone: calendar.timeZone, now: now))
        }
        return (summary, alerts)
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
            default: action = "加\(sample.outfit.clothing)"
            }
            changes.append(Change(kind: .layer, sample: sample, title: title, message: message, action: action))
            break
        }

        if let wet = samples.first(where: {
            $0.outfit.precipitation != .none && $0.outfit.precipitation != baseline.outfit.precipitation
        }) {
            if wet.outfit.precipitation == .snow {
                changes.append(Change(
                    kind: .rain, sample: wet, title: "可能下雪",
                    message: "可能下雪，出门穿防水鞋", action: "穿防水鞋"
                ))
            } else {
                let probability = wet.hour.rainChance.map { "（\($0)%）" } ?? ""
                let message = "可能下雨\(probability)，出门带雨具"
                changes.append(Change(kind: .rain, sample: wet, title: "出门前带雨具", message: message, action: "带雨具"))
            }
        }
        if !baseline.outfit.sunProtection, let sunny = samples.first(where: { $0.outfit.sunProtection }) {
            let uv = Int((sunny.hour.uvIndex ?? 0).rounded(.down))
            changes.append(Change(
                kind: .sun, sample: sunny, title: "出门前做防晒",
                message: "紫外线指数升到 \(uv)，出门注意防晒", action: "做防晒"
            ))
        }
        return changes
    }

    private static func requiresMoreLayers(_ outfit: OutfitAdvice, than baseline: OutfitAdvice) -> Bool {
        outfit.layer > baseline.layer || (outfit.windproof && !baseline.windproof && outfit.layer >= baseline.layer)
    }

    private static func morningSummary(
        start: OutfitSnapshot, daytime: [OutfitSnapshot], changes: [Change], zone: TimeZone
    ) -> String {
        var parts = ["出门穿\(start.outfit.clothing)"]
        if let layer = changes.first(where: { $0.kind == .layer }) {
            let time = WeatherDisplay.clock(layer.sample.hour.date, in: zone)
            parts.append("\(time) 起可能要加\(layer.sample.outfit.clothing)，出门时带上")
        }

        if start.outfit.precipitation == .rain {
            parts.append("出门时有降雨预报，带雨具")
        } else if start.outfit.precipitation == .snow {
            parts.append("出门时可能下雪，穿防水鞋")
        } else if let wet = daytime.first(where: { $0.outfit.precipitation != .none }) {
            let time = WeatherDisplay.clock(wet.hour.date, in: zone)
            let advice = wet.outfit.precipitation == .snow ? "可能下雪，备防水鞋" : "可能下雨，带雨具"
            parts.append("\(time) 前后\(advice)")
        } else if daytime.contains(where: { $0.hour.rainChance != nil || $0.hour.conditionCode != nil }) {
            parts.append("白天暂无明显降水预报")
        } else {
            parts.append("暂无白天降水资料")
        }
        if start.outfit.sunProtection || daytime.contains(where: { $0.outfit.sunProtection }) {
            parts.append("白天紫外线较强，注意防晒")
        }
        return parts.joined(separator: "。") + "。"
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
                compactAction: group.map(\.action).joined(separator: "、")
            )
        }
    }
}
