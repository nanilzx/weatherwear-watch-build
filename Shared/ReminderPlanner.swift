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
        var careSlot: Int? = nil
        var careCopy: CareCopy? = nil
        var rainOnset: Date? = nil
        var rainBucket: Date? = nil
        var onset: Date { rainOnset ?? sample.hour.date }

        func actionID(on dayID: String) -> String {
            if let careSlot { return "\(dayID).care.\(careSlot)" }
            switch style {
            case .rain, .storm, .snow:
                // Keep one ID for each hourly bucket as short-range timings shift.
                let bucket = Int((rainBucket ?? onset).timeIntervalSince1970)
                return "\(dayID).\(style.rawValue).\(bucket)"
            default:
                return "\(dayID).\(kind.rawValue)"
            }
        }

        func timing(in zone: TimeZone) -> String {
            "\(WeatherDisplay.clock(onset, in: zone)) \(event)"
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

        var ruleSamples = samples
        if let baseline = forecast.ruleBaseline,
           now >= baseline.date, !samples.contains(where: { $0.hour.date == baseline.date }) {
            ruleSamples.append(OutfitSnapshot(hour: baseline, outfit: OutfitRules.advice(for: baseline, warmth: preferences.warmth)))
            ruleSamples.sort { $0.hour.date < $1.hour.date }
        }
        let calendar = WeatherDisplay.calendar(in: zone)
        let today = calendar.startOfDay(for: now)
        var day = today
        var reminders: [WeatherReminder] = []
        var todaySummary: String?
        var todayPreparation: [WatchNotificationCard.Action]?
        while day < validUntil {
            if let result = dayPlan(
                on: day, calendar: calendar, forecast: forecast, samples: ruleSamples,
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

        if let handoff = preferences.handoffDates, !handoff.isEmpty {
            let handled = Set(handoff.keys)
            reminders.removeAll { !$0.hasUnhandledAction(in: handled) }
        }
        return ReminderPlan(
            cityName: forecast.city.displayName, timeZoneIdentifier: forecast.timeZoneIdentifier, generatedAt: now,
            fetchedAt: forecast.fetchedAt, validUntil: validUntil, todaySummary: todaySummary,
            outlook: samples.filter { $0.hour.date > now.addingTimeInterval(-3600) && $0.hour.date < validUntil },
            reminders: reminders.sorted { $0.triggerAt < $1.triggerAt },
            source: forecast.source, attributions: forecast.attributions, todayPreparation: todayPreparation,
            observation: forecast.observation.map {
                OutfitSnapshot(hour: $0, outfit: OutfitRules.advice(for: $0, warmth: preferences.warmth))
            }, nextRain: forecast.nextRain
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
        var morningSample = available.last { sample in
            let distance = morning.timeIntervalSince(sample.hour.date)
            return distance >= 0 && distance < 3600
        }
        var departureForecastDate: Date?
        if let baseline = forecast.ruleBaseline, morningSample?.hour.date == baseline.date {
            departureForecastDate = forecast.ruleBaselineFetchedAt
            if let departureForecastDate, morning.timeIntervalSince(departureForecastDate) >= WeatherForecast.maximumAge {
                morningSample = nil
            }
        }
        if let live = forecast.observation, live.date <= now, morning > now,
           morning.timeIntervalSince(live.date) < OutfitSnapshot.observationLifetime {
            morningSample = OutfitSnapshot(hour: live, outfit: OutfitRules.advice(for: live, warmth: preferences.warmth))
            departureForecastDate = nil
        }
        let daytime = available.filter { $0.hour.date >= morning && $0.hour.date < close }
        // Align a copy to the hourly grid for comparisons only. Do not overwrite the
        // hourly forecast or treat the observation as valid for the rest of the day.
        var comparisons = available
        if var live = forecast.observation, calendar.isDate(day, inSameDayAs: now),
           (0..<OutfitSnapshot.observationLifetime).contains(now.timeIntervalSince(live.date)),
           let currentHour = calendar.dateInterval(of: .hour, for: now) {
            live.date = currentHour.start
            let current = OutfitSnapshot(hour: live, outfit: OutfitRules.advice(for: live, warmth: preferences.warmth))
            comparisons.removeAll { (currentHour.start..<currentHour.end).contains($0.hour.date) }
            let index = comparisons.firstIndex { $0.hour.date > now } ?? comparisons.endIndex
            comparisons.insert(current, at: index)
        }
        // A morning packing suggestion compares with departure. A daytime alert needs a new onset.
        var changes = changes(
            in: comparisons, during: start..<close, now: now,
            preferences: preferences, calendar: calendar, city: forecast.city
        )
        if preferences.changesEnabled {
            refineRain(&changes, forecast: forecast, available: available, calendar: calendar, window: start..<close, now: now, validUntil: validUntil)
        }
        let enabled = changes.filter { preferences.mutedChanges?.contains($0.kind) != true }
        let atDeparture = enabled.filter { $0.onset.timeIntervalSince(morning) == preferences.leadTime }
        let shortRain = forecast.nextRain.flatMap { onset -> Date? in
            guard onset > now, onset >= morning, onset < close, onset < validUntil,
                  onset.timeIntervalSince(now) <= 7200,
                  (0..<1800).contains(now.timeIntervalSince(forecast.fetchedAt)) else { return nil }
            return onset
        }
        let report = morningSample.map {
            morningReport(start: $0, on: morning, daytime: daytime, atDeparture: atDeparture,
                          shortRain: shortRain, calendar: calendar)
        }
        let components = calendar.dateComponents([.year, .month, .day], from: day)
        let dayID = "\(ReminderPlan.notificationPrefix)\(forecast.city.id).\(components.year ?? 0)-\(components.month ?? 0)-\(components.day ?? 0)"

        var alerts = preferences.changesEnabled
            ? daytimeAlerts(enabled, dayID: dayID, zone: calendar.timeZone, now: now, lead: preferences.leadTime) : []
        if preferences.morningEnabled, morning > now, morning < validUntil, let report {
            let id = "\(dayID).morning"
            // Keep the separate warning in the plan in case the Watch syncs after the report.
            let covered = preferences.changesEnabled ? atDeparture.map { $0.actionID(on: dayID) } : []
            alerts.append(WeatherReminder(
                id: id, kind: .morning, actionIDs: [id] + covered,
                triggerAt: morning, title: "\(WeatherDisplay.greeting(at: morning, in: calendar.timeZone))，今天这样穿",
                body: report.summary,
                compactAction: "看看怎么穿", watchCard: report.card, departureForecastDate: departureForecastDate
            ))
        }
        if let preview = tomorrowPreview(on: day, dayID: dayID, calendar: calendar, preferences: preferences,
                                         samples: available, now: now, validUntil: validUntil) {
            alerts.append(preview)
        }
        if forecast.provider == .qWeather {
            for index in alerts.indices {
                alerts[index].watchCard?.qWeatherAttributions = forecast.attributions ?? []
            }
        }
        let preparation = report?.card.actions ?? changes.compactMap { preparationAction($0, in: calendar.timeZone) }
        return (report?.summary, preparation, alerts)
    }

    private static func tomorrowPreview(
        on day: Date, dayID: String, calendar: Calendar, preferences: ReminderPreferences,
        samples: [OutfitSnapshot], now: Date, validUntil: Date
    ) -> WeatherReminder? {
        let mode = preferences.tomorrow ?? .off
        guard mode != .off else { return nil }
        let minutes = preferences.eveningMinutes ?? (21 * 60 + 30)
        guard let trigger = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day),
              now < trigger, trigger < validUntil,
              let tomorrow = calendar.date(byAdding: .day, value: 1, to: day),
              let morning = calendar.date(bySettingHour: 8, minute: 0, second: 0, of: tomorrow),
              let start = samples.first(where: { $0.hour.date == morning }) else { return nil }

        let today = samples.first { calendar.isDate($0.hour.date, inSameDayAs: day) && calendar.component(.hour, from: $0.hour.date) == 8 }
        let delta = today.map { start.hour.apparentTemperature - $0.hour.apparentTemperature }
        let daytime = samples.filter {
            calendar.isDate($0.hour.date, inSameDayAs: tomorrow) && (8...22).contains(calendar.component(.hour, from: $0.hour.date))
        }
        let wet = daytime.first { $0.outfit.precipitation != .none }
        let packing = packingSample(from: start, during: daytime)
        let temperatureChange = abs(delta ?? 0) >= 5
        guard mode == .daily || temperatureChange || wet != nil || packing != nil else { return nil }

        let title: String
        if let delta, temperatureChange {
            title = "明早体感比今天\(delta < 0 ? "低" : "高") \(Int(abs(delta).rounded()))°"
        } else {
            title = "明早\(start.outfit.recommendation)"
        }
        var details = ["08:00 体感 \(WeatherDisplay.degrees(start.hour.apparentTemperature))"]
        if temperatureChange { details.append(start.outfit.recommendation) }
        if let packing { details.append("备好\(packing.outfit.compactClothing)") }
        if let wet {
            let time = WeatherDisplay.clock(wet.hour.date, in: calendar.timeZone)
            let tip = wet.outfit.precipitation == .snow ? "可能下雪，穿防水鞋" : "可能下雨，记得带伞"
            details.append("\(time) \(wet.hour.condition == .storm ? "可能有雷雨，注意安全" : tip)")
        }
        let id = "\(dayID).evening"
        return WeatherReminder(id: id, kind: .evening, actionIDs: [id], triggerAt: trigger,
                               title: title, body: details.joined(separator: "。") + "。")
    }

    private static func refineRain(
        _ changes: inout [Change], forecast: WeatherForecast, available: [OutfitSnapshot],
        calendar: Calendar, window: Range<Date>, now: Date, validUntil: Date
    ) {
        if let live = forecast.observation, live.isRaining,
           (0..<OutfitSnapshot.observationLifetime).contains(now.timeIntervalSince(live.date)) {
            changes.removeAll { $0.kind == .rain && $0.style == .rain && $0.onset.timeIntervalSince(now) <= 3600 }
        }
        guard let onset = forecast.nextRain, window.contains(onset), onset < validUntil,
              onset > now, onset.timeIntervalSince(now) <= 7200, now.timeIntervalSince(forecast.fetchedAt) < 1800,
              let sample = available.min(by: { abs($0.hour.date.timeIntervalSince(onset)) < abs($1.hour.date.timeIntervalSince(onset)) }),
              abs(sample.hour.date.timeIntervalSince(onset)) <= 3600,
              !changes.contains(where: { ($0.style == .storm || $0.style == .snow) && abs($0.onset.timeIntervalSince(onset)) <= 5400 })
        else { return }
        let nearby = changes.firstIndex { $0.kind == .rain && $0.style == .rain && abs($0.onset.timeIntervalSince(onset)) <= 5400 }
        if let nearby {
            let original = changes[nearby].onset
            // Preserve a combined care alert and its single delivery.
            guard !changes.contains(where: { $0.onset == original && $0.kind != .rain }) else { return }
            changes.remove(at: nearby)
        }
        changes.append(Change(kind: .rain, style: .rain, sample: sample, title: "待会儿可能要下雨啦",
                              message: "短时预报有雨，出门记得带把伞哦", action: "带伞哦",
                              event: "前后可能下雨", rainOnset: onset, rainBucket: calendar.dateInterval(of: .hour, for: onset)?.start))
        changes.sort { $0.onset < $1.onset }
    }

    private static func preparationAction(_ change: Change, in zone: TimeZone) -> WatchNotificationCard.Action? {
        let timing = change.timing(in: zone)
        switch change.kind {
        case .layer:
            return .init(icon: .jacket, title: change.title, timing: timing)
        case .rain:
            return precipitationAction(for: change.sample, timing: timing)
        case .sun:
            return .init(icon: .sun, title: "记得防晒呀", timing: timing)
        case .warm, .morning, .evening:
            return nil
        }
    }

    private static func changes(
        in samples: [OutfitSnapshot], during window: Range<Date>, now: Date,
        preferences: ReminderPreferences, calendar: Calendar, city: WeatherCity
    ) -> [Change] {
        var result: [Change] = []
        var seen = Set<WatchNotificationCard.Style>()
        var care = CareDay(warmth: preferences.warmth, leadTime: preferences.leadTime)
        for (index, sample) in samples.enumerated() {
            let date = sample.hour.date
            guard window.contains(date) else { continue }
            let previous = index > 0 ? samples[index - 1] : nil
            let next = index + 1 < samples.count ? samples[index + 1] : nil
            let adjacent = previous.map { date.timeIntervalSince($0.hour.date) == 3600 } ?? false
            // Replay earlier hours too, so a refresh doesn't turn the same cold spell into a new alert.
            let cooling = care.change(at: index, in: samples, calendar: calendar, city: city)
            guard date > now else { continue }
            if let cooling {
                result.append(cooling)
            } else if adjacent, !seen.contains(.warm), let next,
                      warmsUp(at: index, in: samples, then: next) {
                seen.insert(.warm)
                let temperature = WeatherDisplay.degrees(sample.hour.apparentTemperature)
                result.append(Change(
                    kind: .warm, style: .warm, sample: sample, title: "待会儿就暖和啦",
                    message: "体感会升到 \(temperature)C，热了就减一件呀，可以换成\(sample.outfit.compactClothing)",
                    action: "热了减一件呀", event: "开始回暖"
                ))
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
                    kind: .sun, style: .sun, sample: sample, title: "待会儿有点晒哦",
                    message: "紫外线指数会升到 \(uv)，出门记得防晒呀", action: "记得防晒呀", event: "紫外线增强"
                ))
            }
        }
        return result
    }

    private struct CareDay {
        let warmth: WarmthPreference
        let leadTime: TimeInterval
        private var peak: Double?
        private var warmNoon = false
        private var first: WeatherHour?
        private var count = 0
        private var lowSinceFirst = Double.infinity
        private var recovered = false

        init(warmth: WarmthPreference, leadTime: TimeInterval) {
            self.warmth = warmth
            self.leadTime = leadTime
        }

        mutating func change(
            at index: Int, in samples: [OutfitSnapshot], calendar: Calendar, city: WeatherCity
        ) -> Change? {
            let sample = samples[index]
            let hour = sample.hour
            let localHour = calendar.component(.hour, from: hour.date)
            let temperature = hour.apparentTemperature
            let earlierPeak = peak
            if localHour < 17 {
                peak = max(peak ?? temperature, temperature)
                if (11...14).contains(localHour), temperature >= 22,
                   hour.condition == .clear || hour.condition == .partlyCloudy {
                    warmNoon = true
                }
            }
            guard count < 2 else { return nil }
            if first != nil {
                lowSinceFirst = min(lowSinceFirst, temperature)
                if temperature >= lowSinceFirst + 2 { recovered = true }
            }

            // Compare timestamps, not row offsets. A missing measurement is not calm wind.
            let previous = samples[..<index].last?.hour
            let oneHour = previous.flatMap { hour.date.timeIntervalSince($0.date) == 3600 ? $0 : nil }
            let threeHours = samples[..<index].suffix(3).last {
                hour.date.timeIntervalSince($0.hour.date) == 3 * 3600
            }?.hour
            let next = samples.dropFirst(index + 1).first?.hour
            let following = next.flatMap { $0.date.timeIntervalSince(hour.date) == 3600 ? $0 : nil }
            let drop1 = oneHour.map { $0.apparentTemperature - temperature } ?? 0
            let drop3 = threeHours.map { $0.apparentTemperature - temperature } ?? 0
            let riseInWind = threeHours.map { hour.windSpeed - $0.windSpeed } ?? 0
            let windHolds = following.map { $0.windSpeed >= 15 } ?? false
            let windy = hour.windSpeed >= 15 && windHolds
            let coldWind = temperature < 15 && windy && riseInWind >= 8
            let coolingWind = windy && riseInWind >= 10 && drop3 >= 2
            // Clothing offsets are larger than the thresholds for triggering an alert.
            let adjustment: Double = switch warmth {
            case .runsCold: -1
            case .balanced: 0
            case .runsWarm: 1
            }
            let rapid = drop1 >= 3 + adjustment
            let sustained = drop3 >= 4 + adjustment
            let dayDrop = (earlierPeak ?? temperature) - temperature >= 6 + adjustment
            let anotherDrop = first.map { $0.apparentTemperature - temperature >= 5 } ?? false
            let coolEnough = temperature <= 21 - 2 * adjustment
            guard coldWind || (coolEnough && (rapid || sustained || dayDrop || coolingWind || anotherDrop)) else {
                return nil
            }

            // Ignore a brief dip that immediately rebounds, but keep sudden drops.
            if !rapid && !coldWind && !anotherDrop {
                if drop1 < 0 { return nil }
                if let following, following.apparentTemperature >= temperature + 2 { return nil }
            }
            if let first, !anotherDrop {
                guard hour.date.timeIntervalSince(first.date) >= 4 * 3600 else { return nil }
                let newWind = (coldWind || coolingWind) && (oneHour?.windSpeed ?? hour.windSpeed) < 15
                let newCooling = drop1 > 0 && (rapid || sustained || (recovered && dayDrop))
                guard newWind || newCooling else { return nil }
            }

            count += 1
            if first == nil {
                first = hour
                lowSinceFirst = temperature
            }
            let evening = localHour >= 17 && warmNoon && dayDrop
            let copy: CareCopy
            if sample.outfit.precipitation == .rain && hour.condition != .storm {
                copy = .rain
            } else if coolingWind || coldWind {
                copy = evening ? .dinner : (coldWind ? .coldWind : .wind)
            } else if evening {
                copy = .evening
            } else if rapid {
                copy = .rapid
            } else if localHour >= 16 && Self.nearSunset(at: hour.date.addingTimeInterval(-leadTime), city: city, calendar: calendar) {
                copy = .sunset
            } else {
                copy = .gradual
            }
            return Change(
                kind: .layer, style: copy.style, sample: sample, title: copy.title, message: copy.message,
                action: copy.title, event: copy.style == .wind ? "风会大起来" : "开始转凉",
                careSlot: count, careCopy: copy
            )
        }

        // Approximate solar elevation at notification time. This selects wording only.
        private static func nearSunset(at date: Date, city: WeatherCity, calendar: Calendar) -> Bool {
            guard let day = calendar.ordinality(of: .day, in: .year, for: date) else { return false }
            let radians = Double.pi / 180
            let latitude = city.latitude * radians
            let declination = 23.44 * radians * sin(2 * .pi * (Double(day) - 81) / 365)
            let utcHour = date.timeIntervalSince1970.truncatingRemainder(dividingBy: 86400) / 3600
            let hourAngle = (15 * (utcHour - 12) + city.longitude) * radians
            let elevation = sin(latitude) * sin(declination) + cos(latitude) * cos(declination) * cos(hourAngle)
            return sin(hourAngle) > 0 && elevation < sin(-5 * radians) && elevation > sin(-18 * radians)
        }
    }

    private struct CareCopy {
        let style: WatchNotificationCard.Style
        let narrowTitle: String
        let message: String
        var narrowMessage: String? = nil

        var title: String { narrowTitle.replacingOccurrences(of: "\n", with: "") }

        static let evening = Self(style: .cold, narrowTitle: "晚上\n有点凉哦", message: "白天还挺暖和的，\n晚上可别着凉啦。")
        static let wind = Self(style: .wind, narrowTitle: "外面起风啦", message: "风吹着会有点冷，\n记得注意保暖呀。")
        static let rapid = Self(style: .cold, narrowTitle: "一下子\n冷了好多", message: "待会儿要降温啦，\n记得多穿一点哦。")
        static let sunset = Self(
            style: .cold, narrowTitle: "太阳下山啦", message: "外面也渐渐凉下来了，\n照顾好自己呀。",
            narrowMessage: "外面也渐渐\n凉下来了，\n照顾好自己呀。"
        )
        static let coldWind = Self(style: .wind, narrowTitle: "外面风\n有点大哦", message: "天已经够冷啦，\n出去记得挡挡风呀。")
        static let rain = Self(style: .rain, narrowTitle: "下雨了，\n也变凉啦", message: "记得带伞，\n别淋湿了着凉哦。")
        static let dinner = Self(style: .wind, narrowTitle: "晚上风大，\n有点冷", message: "中午还暖洋洋的，\n晚上就凉下来啦，\n记得注意保暖哦。")
        static let gradual = Self(style: .cold, narrowTitle: "有点凉啦", message: "外面慢慢凉下来了，\n别着凉哦。")
    }

    private static func precipitationChange(_ sample: OutfitSnapshot) -> Change {
        if sample.outfit.precipitation == .snow {
            return Change(
                kind: .rain, style: .snow, sample: sample, title: "待会儿可能要下雪啦",
                message: "可能会下雪，换双防水鞋，路上慢点走哦",
                action: "换双防水鞋哦", event: "前后可能下雪"
            )
        }
        if sample.hour.condition == .storm {
            return Change(
                kind: .rain, style: .storm, sample: sample, title: "待会儿可能有雷雨哦",
                message: "可能有雷雨，尽量在室内避雨，注意安全呀",
                action: "去室内避雨哦", event: "前后可能有雷雨"
            )
        }
        let protection = sample.outfit.coldRain ? "，外层选防风防水的哦" : ""
        let chance = sample.hour.rainChance.map { "有 \($0)% 的可能会下雨" } ?? "可能会下雨"
        return Change(
            kind: .rain, style: .rain, sample: sample, title: "待会儿可能要下雨啦",
            message: "\(chance)，出门记得带把伞哦\(protection)",
            action: "带伞哦", event: "前后可能下雨"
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

    // Pack for a sustained need for down even if a lighter change comes first.
    private static func packingSample(from start: OutfitSnapshot, during daytime: [OutfitSnapshot]) -> OutfitSnapshot? {
        var first: OutfitSnapshot?
        for (index, sample) in daytime.enumerated() {
            let next = index + 1 < daytime.count ? daytime[index + 1] : nil
            guard needsLayer(sample, then: next, comparedWith: start) else { continue }
            if first == nil { first = sample }
            if let next, next.hour.date.timeIntervalSince(sample.hour.date) == 3600,
               min(sample.outfit.layer, next.outfit.layer) >= .lightDownJacket { return sample }
        }
        return first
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
        start: OutfitSnapshot, on morning: Date, daytime: [OutfitSnapshot], atDeparture: [Change],
        shortRain: Date?, calendar: Calendar
    ) -> (summary: String, card: WatchNotificationCard) {
        let zone = calendar.timeZone
        var parts = [start.outfit.recommendation]
        var actions: [WatchNotificationCard.Action] = []
        if let gear = start.outfit.coldGear { parts.append(gear) }
        let temperatures = [start.hour.apparentTemperature] + daytime.map(\.hour.apparentTemperature)
        if let low = temperatures.min(), let high = temperatures.max(), high - low >= 8 {
            let range = "体感 \(WeatherDisplay.degrees(low))C 至 \(WeatherDisplay.degrees(high))C"
            parts.append("\(range)，分层穿方便增减哦")
            actions.append(.init(icon: .jacket, title: "分层穿，方便增减", timing: range))
        }
        if let warm = atDeparture.first(where: { $0.kind == .warm }) {
            let timing = warm.timing(in: zone)
            parts.append("\(timing)，热了就减一件呀")
            actions.append(.init(icon: .jacket, title: warm.action, timing: timing))
        }
        let care = atDeparture.first { $0.kind == .layer }
        let packing = packingSample(from: start, during: daytime)
        if let care {
            let timing = care.timing(in: zone)
            let tip = care.sample.outfit.coldReminder ?? "记得保暖哦"
            parts.append("\(timing)，\(tip)")
            actions.append(.init(icon: .jacket, title: tip, timing: timing))
        }
        if let sample = packing,
           care == nil || (sample.outfit.layer >= .lightDownJacket && sample.hour.date != care?.sample.hour.date) {
            let time = WeatherDisplay.clock(sample.hour.date, in: zone)
            let outfit = sample.outfit
            let windy = outfit.windproof && !start.outfit.windproof
            let detail = outfit.layer >= .lightDownJacket ? sample.feelsLikeDetail : (windy ? "风会大起来" : "开始转凉")
            let timing = "\(time) \(detail)"
            let carry = outfit.windproof && outfit.layer == .lightJacket ? "带件防风外套哦" : outfit.carryAction
            parts.append("\(timing)，\(carry)")
            actions.append(.init(icon: .jacket, title: outfit.carryAction, timing: timing))
        }

        let departureStorm = atDeparture.first { $0.style == .storm }?.sample
        let firstWet: OutfitSnapshot? = start.outfit.precipitation == .none
            ? daytime.first { $0.outfit.precipitation != .none } : start
        if let shortRain, departureStorm == nil, firstWet?.hour.condition != .storm,
           firstWet?.outfit.precipitation != .snow, shortRain < (firstWet?.hour.date ?? .distantFuture) {
            let timing = "\(WeatherDisplay.clock(shortRain, in: zone)) 前后可能下雨"
            parts.append("\(timing)，记得带把伞哦")
            actions.append(.init(icon: .umbrella, title: "带伞哦", timing: timing))
        } else if let wet = departureStorm ?? firstWet {
            let when = wet.hour.date <= morning ? "出门时" : "\(WeatherDisplay.clock(wet.hour.date, in: zone)) 前后"
            let timing: String
            if wet.hour.condition == .storm {
                timing = "\(when)可能有雷雨"
                parts.append("\(timing)，尽量在室内避雨哦")
            } else if wet.outfit.precipitation == .snow {
                timing = "\(when)可能下雪"
                parts.append("\(timing)，换双防水鞋，路上慢点走哦")
            } else {
                timing = "\(when)可能下雨"
                let advice = wet.outfit.coldRain ? "带伞，外层选防风防水的哦" : (actions.isEmpty ? "记得带把伞哦" : "伞也带上")
                parts.append("\(timing)，\(advice)")
            }
            actions.append(precipitationAction(for: wet, timing: timing, additional: !actions.isEmpty))
        } else if daytime.contains(where: { $0.hour.rainChance != nil || $0.hour.conditionCode != nil }) {
            parts.append("接下来没什么雨雪哦")
        } else {
            parts.append("暂时还查不到降水预报呢")
        }
        let firstSun = start.outfit.sunProtection ? start : daytime.first { $0.outfit.sunProtection }
        if let firstSun {
            let time = WeatherDisplay.clock(firstSun.hour.date, in: zone)
            let timing = firstSun.hour.date <= morning ? "出门时紫外线较强" : "\(time) 紫外线增强"
            parts.append("\(timing)，记得防晒呀")
            actions.append(.init(icon: .sun, title: "记得防晒呀", timing: timing))
        }
        let period: String
        switch calendar.component(.hour, from: morning) {
        case 0..<6: period = "凌晨"
        case 6..<12: period = "上午"
        case 12..<18: period = "下午"
        default: period = "晚上"
        }
        let narrowTitle: String? = switch start.outfit.layer {
        case .shortSleeves: "短袖就好啦"
        case .shortOrLightSleeves: "短袖或\n薄长袖"
        default: nil
        }
        let card = WatchNotificationCard(
            style: .morning, heading: WeatherDisplay.greeting(at: morning, in: zone),
            title: start.outfit.watchRecommendation,
            detail: start.outfit.layer >= .warmCoat
                ? start.feelsLikeDetail : "\(period) \(WeatherDisplay.degrees(start.hour.temperature))C",
            secondaryDetail: start.outfit.coldGear, actions: actions, narrowTitle: narrowTitle
        )
        return (parts.joined(separator: "。") + "。", card)
    }

    private static func precipitationAction(
        for sample: OutfitSnapshot, timing: String, additional: Bool = false
    ) -> WatchNotificationCard.Action {
        if sample.outfit.precipitation == .snow {
            return .init(icon: .boots, title: "换双防水鞋哦", timing: timing)
        }
        if sample.hour.condition == .storm {
            return .init(icon: .umbrella, title: "去室内避雨哦", timing: timing)
        }
        if sample.outfit.coldRain {
            return .init(icon: .umbrella, title: "带伞，外层防风防水", timing: timing)
        }
        return .init(icon: .umbrella, title: additional ? "伞也带上" : "带伞哦", timing: timing)
    }

    private static func combinedTitle(for group: [Change]) -> String {
        let styles = group.map(\.style)
        if styles.contains(.storm) { return "待会儿可能有雷雨哦" }
        if styles.contains(.snow) { return "待会儿可能下雪哦" }
        if styles.contains(.warm) && styles.contains(.sun) { return "待会儿会暖和，也有点晒" }
        return "出门前，看看天气哦"
    }

    private static func daytimeAlerts(_ changes: [Change], dayID: String, zone: TimeZone, now: Date, lead: TimeInterval) -> [WeatherReminder] {
        let groups = Dictionary(grouping: changes, by: { $0.onset })
        return groups.keys.sorted().compactMap { onset in
            let triggerAt = onset.addingTimeInterval(-lead)
            guard let group = groups[onset], let first = group.first else { return nil }
            let ids = group.map { $0.actionID(on: dayID) }
            let time = WeatherDisplay.clock(onset, in: zone)
            if let copy = first.careCopy {
                let others = group.dropFirst().filter { !($0.style == .rain && first.style == .rain) }
                let forecast = "\(time)  体感 \(WeatherDisplay.degrees(first.sample.hour.apparentTemperature))C"
                let urgent = others.first { $0.style == .storm || $0.style == .snow }
                let title = urgent?.title ?? first.title
                let actions = others.compactMap { preparationAction($0, in: zone) }
                let tip = first.sample.outfit.coldReminder
                let card = WatchNotificationCard(
                    style: first.style, heading: nil, title: first.title, detail: first.message,
                    secondaryDetail: tip, actions: actions, narrowTitle: copy.narrowTitle,
                    careForecast: forecast, narrowDetail: copy.narrowMessage
                )
                let notes = (tip.map { $0 + "。" } ?? "") + others.map { $0.message + "。" }.joined()
                let message = first.message.replacingOccurrences(of: "\n", with: "")
                return WeatherReminder(
                    id: ids[0], kind: .layer, actionIDs: ids, triggerAt: triggerAt, title: title,
                    body: "\(forecast) · \(message)\(notes)", compactAction: title,
                    watchCard: card, changeAt: onset
                ).scheduled(after: now)
            }
            let combined = group.count > 1 ? combinedTitle(for: group) : nil
            let messages = group.map(\.message).joined(separator: "。")
            return WeatherReminder(
                id: ids[0], kind: first.kind, actionIDs: ids, triggerAt: triggerAt,
                title: combined ?? first.title, body: "\(time) 左右\(messages)。",
                compactAction: group.map(\.action).joined(separator: "、"),
                watchCard: daytimeCard(first: first, additional: group.dropFirst(), heading: combined, zone: zone),
                changeAt: onset
            ).scheduled(after: now)
        }
    }

    private static func daytimeCard(
        first: Change, additional: ArraySlice<Change>, heading: String?, zone: TimeZone
    ) -> WatchNotificationCard {
        let timing = first.timing(in: zone)
        let hour = first.sample.hour
        let title = first.style == .rain ? "记得带伞哦" : first.action
        let secondaryDetail: String?
        switch first.style {
        case .wind, .cold:
            secondaryDetail = "体感 \(WeatherDisplay.degrees(hour.apparentTemperature))C"
        case .warm:
            secondaryDetail = "体感 \(WeatherDisplay.degrees(hour.apparentTemperature))C · \(first.sample.outfit.compactClothing)"
        case .storm:
            secondaryDetail = "出门注意安全呀"
        case .snow:
            secondaryDetail = "路上慢点走哦"
        case .rain:
            let chance = first.rainOnset != nil ? "短时降水预报" : hour.rainChance.map { "降雨概率 \($0)%" }
            secondaryDetail = first.sample.outfit.coldRain
                ? [chance, "外层防风防水"].compactMap { $0 }.joined(separator: " · ") : chance
        case .sun:
            secondaryDetail = hour.uvIndex.map { "紫外线指数 \(Int($0.rounded(.down)))" }
        case .morning:
            secondaryDetail = nil
        }
        let actions: [WatchNotificationCard.Action] = additional.map { change in
            let timing = change.timing(in: zone)
            if change.kind == .rain {
                return precipitationAction(for: change.sample, timing: timing, additional: true)
            }
            return .init(icon: .sun, title: "记得防晒呀", timing: timing)
        }
        return WatchNotificationCard(
            style: first.style, heading: heading, title: title,
            detail: timing, secondaryDetail: secondaryDetail, actions: actions
        )
    }
}
