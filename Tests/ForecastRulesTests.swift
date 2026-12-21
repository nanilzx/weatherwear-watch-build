import Foundation
import XCTest
@testable import WeatherWearCore

final class ForecastRulesTests: XCTestCase {
    func testSustainedWindWithTwoDegreeFeelsLikeDropWarnsAtUnchangedAirTemperature() throws {
        let forecast = makeForecast(windyHours: 14...16)
        let plan = ReminderPlanner.plan(for: forecast, preferences: .init(), now: local(6))

        let change = try XCTUnwrap(plan.reminders.first { $0.kind == .layer })
        XCTAssertEqual(change.triggerAt, instant("2026-06-02T05:30:00Z"))
        XCTAssertTrue(change.body.contains("风吹着"))
        let card = try XCTUnwrap(change.watchCard)
        XCTAssertEqual(card.style, .wind)
        XCTAssertNil(card.heading)
        XCTAssertEqual(card.title, "外面起风啦")
        XCTAssertEqual(card.detail, "风吹着会有点冷，\n记得注意保暖呀。")
        XCTAssertEqual(card.careForecast, "14:00  体感 21°C")
        XCTAssertNil(card.secondaryDetail)
        let morning = try XCTUnwrap(plan.reminders.first { $0.kind == .morning })
        XCTAssertTrue(morning.body.contains("短袖"))
        XCTAssertTrue(morning.body.contains("防风"))
    }

    func testAnIsolatedGustDoesNotScheduleAnOuterLayerReminder() {
        let forecast = makeForecast(windyHours: 14...14)
        let plan = ReminderPlanner.plan(for: forecast, preferences: .init(), now: local(6))
        XCTAssertFalse(plan.reminders.contains { $0.kind == .layer })
    }

    func testAColderAfternoonCanRequireMoreLayersWithCalmWind() throws {
        let forecast = makeForecast(coldHours: 15...17)
        let plan = ReminderPlanner.plan(for: forecast, preferences: .init(), now: local(6))

        let change = try XCTUnwrap(plan.reminders.first { $0.kind == .layer })
        XCTAssertEqual(change.triggerAt, instant("2026-06-02T06:30:00Z"))
        XCTAssertTrue(change.body.contains("记得多穿一点哦"))
        XCTAssertEqual(change.watchCard?.style, .cold)
        XCTAssertEqual(change.watchCard?.title, "一下子冷了好多")
        XCTAssertEqual(change.watchCard?.careForecast, "15:00  体感 10°C")
    }

    func testRainAndUVCanBothAffectTheOutfit() {
        let condition = WeatherHour(
            date: local(12), temperature: 28, apparentTemperature: 28, windSpeed: 8,
            windGust: 15, rainChance: 75, rainAmount: 0.6, uvIndex: 7, conditionCode: 80
        )
        let advice = OutfitRules.advice(for: condition, warmth: .balanced)
        XCTAssertEqual(advice.layer, .shortSleeves)
        XCTAssertEqual(advice.precipitation, .rain)
        XCTAssertTrue(advice.sunProtection)
    }

    func testSnowyConditionsSuggestSnowGearEvenWithHighPrecipitationChance() {
        let condition = WeatherHour(
            date: local(12), temperature: -2, apparentTemperature: -3, windSpeed: 12,
            windGust: 18, rainChance: 95, rainAmount: 0, uvIndex: 1, conditionCode: 73
        )
        XCTAssertEqual(OutfitRules.advice(for: condition, warmth: .balanced).precipitation, .snow)
    }

    func testMorningUsesTheForecastCityTimeZone() throws {
        let plan = ReminderPlanner.plan(for: makeForecast(), preferences: .init(), now: local(6))
        let morning = try XCTUnwrap(plan.reminders.first { $0.kind == .morning })
        XCTAssertEqual(morning.triggerAt, instant("2026-06-01T23:30:00Z"))
    }

    func testMorningCardUsesDepartureWeatherAndTimedCarryItems() throws {
        let forecast = makeForecast(windyHours: 14...16, rainHours: 16...17)
        var preferences = ReminderPreferences()
        preferences.changesEnabled = false
        let plan = ReminderPlanner.plan(for: forecast, preferences: preferences, now: local(6))
        let morning = try XCTUnwrap(plan.reminders.first)
        let decoded = try JSONDecoder().decode(WeatherReminder.self, from: JSONEncoder().encode(morning))
        let card = try XCTUnwrap(decoded.watchCard)

        XCTAssertEqual(plan.reminders.map(\.kind), [.morning])
        XCTAssertEqual(morning.title, "早呀，今天这样穿")
        XCTAssertEqual(card.heading, "早呀")
        XCTAssertEqual(card.title, "短袖或薄长袖")
        XCTAssertEqual(card.narrowTitle, "短袖或\n薄长袖")
        XCTAssertEqual(card.detail, "上午 23°C")
        XCTAssertEqual(card.actions, [
            .init(icon: .jacket, title: "带件外套哦", timing: "14:00 风会大起来"),
            .init(icon: .umbrella, title: "伞也带上", timing: "16:00 前后可能下雨")
        ])
    }

    func testMorningPreparationItemsSurvivePlanSyncAndNotificationPayload() throws {
        let jacket = WatchNotificationCard.Action(icon: .jacket, title: "带件外套哦", timing: "14:00 风会大起来")
        let umbrella = WatchNotificationCard.Action(icon: .umbrella, title: "伞也带上", timing: "16:00 前后可能下雨")
        let cases: [(forecast: WeatherForecast, actions: [WatchNotificationCard.Action])] = [
            (makeForecast(), []),
            (makeForecast(windyHours: 14...16), [jacket]),
            (makeForecast(rainHours: 16...17), [.init(icon: .umbrella, title: "带伞哦", timing: umbrella.timing)]),
            (makeForecast(windyHours: 14...16, rainHours: 16...17), [jacket, umbrella])
        ]

        for (forecast, actions) in cases {
            let plan = ReminderPlanner.plan(for: forecast, preferences: .init(), now: local(6))
            let original = try XCTUnwrap(plan.reminders.first { $0.kind == .morning }?.watchCard)
            XCTAssertEqual(original.actions, actions)

            let synced = try JSONDecoder().decode(ReminderPlan.self, from: JSONEncoder().encode(plan))
            XCTAssertEqual(synced.todayPreparation, actions)
            let card = try XCTUnwrap(synced.reminders.first { $0.kind == .morning }?.watchCard)
            XCTAssertEqual(card, original)

            let userInfo = try WatchNotificationPayload.userInfo(for: card)
            let data = try PropertyListSerialization.data(fromPropertyList: userInfo, format: .binary, options: 0)
            let restored = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
            let delivered = try XCTUnwrap(restored as? [AnyHashable: Any])
            XCTAssertEqual(WatchNotificationPayload.card(from: delivered), original)
        }
    }

    func testARevisedForecastMovesTheSamePendingReminderAndKeepsItsIdentity() throws {
        let before = ReminderPlanner.plan(
            for: makeForecast(windyHours: 14...16), preferences: .init(), now: local(6)
        )
        let revision = ReminderPlanner.plan(
            for: makeForecast(windyHours: 16...18), preferences: .init(), now: local(8)
        )
        let previous = try XCTUnwrap(before.reminders.first { $0.kind == .layer })
        let replacement = try XCTUnwrap(revision.reminders.first { $0.kind == .layer })
        XCTAssertEqual(previous.id, replacement.id)
        XCTAssertEqual(replacement.triggerAt, instant("2026-06-02T07:30:00Z"))
        XCTAssertEqual(replacement.watchCard?.careForecast, "16:00  体感 21°C")
        XCTAssertFalse(revision.pending(at: local(8), handledIDs: Set(previous.actionIDs)).contains(replacement))
    }

    func testLateRefreshAndWatchSyncStillWarnBeforeOnset() throws {
        let forecast = makeForecast(windyHours: 14...16, rainHours: 14...15)
        let refresh = local(14).addingTimeInterval(-20 * 60)
        let revised = ReminderPlanner.plan(for: forecast, preferences: .init(), now: refresh)
        let change = try XCTUnwrap(revised.reminders.first)
        XCTAssertGreaterThan(change.triggerAt, refresh)
        XCTAssertLessThanOrEqual(change.triggerAt, refresh.addingTimeInterval(10))
        XCTAssertEqual(change.actionIDs.count, 2)
        XCTAssertEqual(change.watchCard?.title, "下雨了，也变凉啦")
        XCTAssertEqual(change.watchCard?.careForecast, "14:00  体感 21°C")

        let early = ReminderPlanner.plan(for: forecast, preferences: .init(), now: local(6))
        let arrival = local(14).addingTimeInterval(-60)
        for plan in [early, revised] {
            let synced = try JSONDecoder().decode(ReminderPlan.self, from: JSONEncoder().encode(plan))
            let pending = synced.pending(at: arrival)
            XCTAssertEqual(pending.count, 1)
            let reminder = try XCTUnwrap(pending.first)
            XCTAssertEqual(reminder.id, change.id)
            XCTAssertGreaterThan(reminder.triggerAt, arrival)
            XCTAssertLessThan(reminder.triggerAt, local(14))
            XCTAssertTrue(synced.pending(at: arrival, handledIDs: Set(change.actionIDs)).isEmpty)
            XCTAssertTrue(synced.pending(at: local(14)).isEmpty)
        }
    }

    func testPastRainDoesNotHideNewRainOrTurnOngoingRainIntoANewEvent() throws {
        let first = makeForecast(rainHours: 9...10)
        let later = makeForecast(rainHours: 15...17)
        let forecast = WeatherForecast(
            city: city, timeZoneIdentifier: first.timeZoneIdentifier, fetchedAt: local(12),
            hours: first.hours.filter { $0.date < local(12) } + later.hours.filter { $0.date >= local(12) }
        )
        let plan = ReminderPlanner.plan(for: forecast, preferences: .init(), now: local(12))
        let rain = try XCTUnwrap(plan.reminders.first { $0.kind == .rain })
        XCTAssertEqual(rain.triggerAt, local(15).addingTimeInterval(-1800))
        let earlierPlan = ReminderPlanner.plan(for: first, preferences: .init(), now: local(6))
        let earlierRain = try XCTUnwrap(earlierPlan.reminders.first { $0.kind == .rain })
        let handled = Set(earlierRain.actionIDs)
        XCTAssertEqual(plan.pending(at: local(12), handledIDs: handled), [rain])
        let fullDay = ReminderPlanner.plan(for: forecast, preferences: .init(), now: local(6))
        XCTAssertEqual(fullDay.reminders.filter { $0.kind == .rain }, [earlierRain, rain])
        XCTAssertEqual(fullDay.pending(at: local(12), handledIDs: handled), [rain])

        let ongoing = ReminderPlanner.plan(for: forecast, preferences: .init(), now: local(15))
        XCTAssertTrue(ongoing.reminders.isEmpty)
    }

    func testBriefBreakAndRevisedRainTimeDoNotCreateExtraAlerts() throws {
        let first = makeForecast(rainHours: 9...9)
        let revised = makeForecast(rainHours: 11...12)
        let interrupted = WeatherForecast(
            city: city, timeZoneIdentifier: first.timeZoneIdentifier, fetchedAt: local(6),
            hours: first.hours.filter { $0.date < local(10) } + revised.hours.filter { $0.date >= local(10) }
        )
        let original = ReminderPlanner.plan(for: interrupted, preferences: .init(), now: local(6))
        let showers = original.reminders.filter { $0.kind == .rain }
        XCTAssertEqual(showers.count, 1)
        let handled = Set(try XCTUnwrap(showers.first).actionIDs)
        let moved = ReminderPlanner.plan(for: revised, preferences: .init(), now: local(9))
        XCTAssertTrue(moved.pending(at: local(9), handledIDs: handled).isEmpty)
        XCTAssertEqual(moved.pending(at: local(9)).count, 1)
    }

    func testSharpSingleHourDropGetsAnAlertWithoutWarmReboundNoise() throws {
        let forecast = makeForecast(coldHours: 15...15)
        let plan = ReminderPlanner.plan(for: forecast, preferences: .init(), now: local(12))
        XCTAssertEqual(plan.reminders.map(\.kind), [.layer])
        XCTAssertEqual(plan.reminders.first?.triggerAt, local(15).addingTimeInterval(-1800))
        XCTAssertEqual(plan.reminders.first?.watchCard?.style, .cold)
    }

    func testEveningRainAndMorningCommuteAreIndependentOfMorningSettings() throws {
        var preferences = ReminderPreferences()
        preferences.morningEnabled = false
        let early = makeForecast(rainHours: 8...9)
        let commute = ReminderPlanner.plan(for: early, preferences: preferences, now: local(6))
        XCTAssertEqual(commute.reminders.map(\.kind), [.rain])
        let morning = ReminderPlanner.plan(for: early, preferences: .init(), now: local(6))
        let atDeparture = morning.pending(at: local(6))
        XCTAssertEqual(atDeparture.map(\.kind), [.morning])
        XCTAssertEqual(atDeparture.first?.watchCard?.actions.first?.title, "带伞哦")
        let handled = Set(try XCTUnwrap(atDeparture.first).actionIDs)
        XCTAssertTrue(commute.pending(at: local(8).addingTimeInterval(-600), handledIDs: handled).isEmpty)
        XCTAssertEqual(morning.pending(at: local(8).addingTimeInterval(-600)).map(\.kind), [.rain])

        preferences.morningEnabled = true
        preferences.morningHour = 11
        let laterMorning = ReminderPlanner.plan(for: early, preferences: preferences, now: local(6))
        XCTAssertEqual(laterMorning.reminders.map(\.kind), [.rain, .morning])
        XCTAssertEqual(laterMorning.reminders.last?.watchCard?.heading, "上午好呀")
        let evening = ReminderPlanner.plan(for: makeForecast(rainHours: 22...23), preferences: preferences, now: local(19))
        XCTAssertEqual(evening.reminders.map(\.triggerAt), [local(22).addingTimeInterval(-1800)])
        let night = ReminderPlanner.plan(for: makeForecast(rainHours: 23...23), preferences: preferences, now: local(19))
        XCTAssertTrue(night.reminders.isEmpty)
    }

    func testSnowUsesDistinctWeatherAlertAndPreparationIcons() throws {
        for windy in [false, true] {
            let forecast = makeForecast(windyHours: windy ? 14...16 : nil, snowHours: 14...15)
            let plan = ReminderPlanner.plan(for: forecast, preferences: .init(), now: local(6))
            let morning = try XCTUnwrap(plan.reminders.first { $0.kind == .morning })
            XCTAssertEqual(morning.symbol, "sunrise")
            XCTAssertTrue(morning.watchCard?.actions.contains { $0.icon == .boots } == true)
            let alert = try XCTUnwrap(plan.reminders.first { $0.changeAt == local(14) })
            XCTAssertEqual(alert.symbol, "snowflake")
            XCTAssertEqual(alert.watchCard?.style, windy ? .wind : .snow)
            if windy { XCTAssertEqual(alert.watchCard?.actions.first?.icon, .boots) }

            let sample = try XCTUnwrap(plan.snapshot(at: local(14)))
            let card = WatchWidgetSnapshot(plan: plan, scheduled: []).card(at: local(14))
            XCTAssertEqual(card.stackSymbol, "cloud.snow")
            XCTAssertEqual(card.sky.symbol(for: sample.hour.condition, windproof: sample.outfit.windproof), "cloud.snow")
        }
        XCTAssertEqual(WeatherSky.day.symbol(for: .clear, windproof: true), "wind")
        XCTAssertEqual(WeatherSky.rain.symbol(for: .rain, windproof: true), "cloud.rain")
    }

    func testThunderAfterRainIsNotSilencedByTheEarlierShower() throws {
        let forecast = makeForecast(rainHours: 12...16, stormHours: 14...15)
        let plan = ReminderPlanner.plan(for: forecast, preferences: .init(), now: local(10))
        XCTAssertEqual(plan.reminders.compactMap { $0.watchCard?.style }, [.rain, .storm])
        let rain = try XCTUnwrap(plan.reminders.first)
        XCTAssertEqual(rain.symbol, "cloud.rain")
        let pending = plan.pending(at: local(13), handledIDs: Set(rain.actionIDs))
        XCTAssertEqual(pending.first?.watchCard?.title, "去室内避雨哦")
        XCTAssertEqual(pending.first?.triggerAt, local(14).addingTimeInterval(-1800))
    }

    func testEveningCoolingAfterAWarmAfternoonCanReturnToMorningTemperature() throws {
        let morning = makeForecast(coldHours: 6...9)
        let evening = makeForecast(coldHours: 17...20)
        let forecast = WeatherForecast(
            city: city, timeZoneIdentifier: morning.timeZoneIdentifier, fetchedAt: local(6),
            hours: morning.hours.filter { $0.date < local(12) } + evening.hours.filter { $0.date >= local(12) }
        )
        let plan = ReminderPlanner.plan(for: forecast, preferences: .init(), now: local(6))
        let warm = try XCTUnwrap(plan.reminders.first { $0.kind == .warm })
        XCTAssertEqual(warm.triggerAt, local(10).addingTimeInterval(-1800))
        XCTAssertEqual(warm.watchCard?.title, "热了减一件呀")
        let change = try XCTUnwrap(plan.reminders.first { $0.kind == .layer })
        XCTAssertEqual(change.triggerAt, local(17).addingTimeInterval(-1800))
        XCTAssertEqual(plan.todayPreparation, [
            .init(icon: .jacket, title: "分层穿，方便增减", timing: "体感 10°C 至 23°C")
        ])
    }

    func testExpiredForecastProducesNoSchedulingInstructions() {
        let forecast = makeForecast(windyHours: 14...16)
        let stale = ReminderPlanner.plan(
            for: forecast, preferences: .init(), now: local(6).addingTimeInterval(40 * 3600)
        )
        XCTAssertTrue(stale.reminders.isEmpty)
        XCTAssertNil(stale.current)
    }

    func testDifferentActionsAtTheSameHourShareOneNotification() throws {
        let forecast = makeForecast(windyHours: 14...16, rainHours: 14...15)
        let plan = ReminderPlanner.plan(for: forecast, preferences: .init(), now: local(6))
        let afternoon = plan.reminders.filter { $0.kind != .morning }
        XCTAssertEqual(afternoon.count, 1)
        let notification = try XCTUnwrap(afternoon.first)
        XCTAssertEqual(notification.actionIDs.count, 2)
        XCTAssertEqual(notification.title, "下雨了，也变凉啦")
        XCTAssertEqual(notification.watchCard?.style, .rain)
        XCTAssertEqual(notification.watchCard?.title, notification.title)
        XCTAssertTrue(notification.body.contains("记得带伞，别淋湿了着凉哦。"))
        XCTAssertEqual(notification.watchCard?.actions, [])
    }

    func testDecoderSkipsRowsWithMissingEssentialMeasurements() throws {
        let payload = Data("""
        {
          "timezone": "Asia/Shanghai",
          "hourly": {
            "time": [1780358400, 1780362000, 1780365600],
            "temperature_2m": [25, 26, 27],
            "apparent_temperature": [24, null, 26],
            "wind_speed_10m": [12, 14, 16],
            "precipitation_probability": [55, 5],
            "uv_index": [6],
            "weather_code": [80, 1, 2]
          }
        }
        """.utf8)
        let decoded = try OpenMeteoClient.decodeForecast(payload, city: city, fetchedAt: local(6))
        XCTAssertEqual(decoded.hours.map(\.apparentTemperature), [24, 26])
        XCTAssertEqual(decoded.hours.first?.rainChance, 55)
        XCTAssertNil(decoded.hours.last?.rainChance)
        XCTAssertEqual(decoded.hours.last?.windGust, 16)
    }

    func testNineLayersUseApparentTemperatureAndPreserveCachedIDs() throws {
        let cases: [(Double, ClothingLayer)] = [
            (-0.1, .heavyDownJacket), (0, .downJacket), (4.9, .downJacket),
            (5, .lightDownJacket), (7.9, .lightDownJacket), (8, .warmCoat),
            (12, .lightJacket), (15, .sweater), (18, .longSleeves),
            (22, .shortOrLightSleeves), (26, .shortSleeves)
        ]
        for (temperature, expected) in cases {
            let hour = winterHour(7, feelsLike: temperature)
            XCTAssertEqual(OutfitRules.advice(for: hour, warmth: .balanced).layer, expected, "\(temperature)°C")
        }
        let legacy: [ClothingLayer] = [.shortSleeves, .longSleeves, .sweater, .lightJacket, .warmCoat, .downJacket]
        let decoded = try JSONDecoder().decode([ClothingLayer].self, from: Data("[0,1,2,3,4,5]".utf8))
        XCTAssertEqual(decoded, legacy)
        XCTAssertTrue(ClothingLayer.warmCoat < .lightDownJacket)
        XCTAssertTrue(ClothingLayer.lightDownJacket < .downJacket)
        XCTAssertTrue(ClothingLayer.shortOrLightSleeves < .longSleeves)
    }

    func testPreferencesAdjustTheRecommendationWithoutChangingWeather() throws {
        let hour = winterHour(7, feelsLike: 8)
        XCTAssertEqual(OutfitRules.advice(for: hour, warmth: .runsCold).layer, .downJacket)
        XCTAssertEqual(OutfitRules.advice(for: hour, warmth: .balanced).layer, .warmCoat)
        XCTAssertEqual(OutfitRules.advice(for: hour, warmth: .runsWarm).layer, .warmCoat)
        XCTAssertEqual(OutfitRules.advice(for: winterHour(7, feelsLike: 5), warmth: .runsWarm).layer, .warmCoat)
        let plan = winterPlan([hour], warmth: .runsCold)
        let card = try XCTUnwrap(plan.reminders.first?.watchCard)
        XCTAssertEqual(card.detail, "体感 8°C")
        XCTAssertEqual(card.title, "记得穿羽绒服")
        XCTAssertEqual(card.secondaryDetail, "戴围巾")
    }

    func testColdWindRainAndSnowKeepInsulationAndGearVisible() throws {
        let plan = winterPlan([winterHour(7, feelsLike: 3, windy: true, code: 61)])
        let current = try XCTUnwrap(plan.snapshot(at: local(7)))
        XCTAssertEqual(current.outfit.layer, .downJacket)
        XCTAssertEqual(current.outfit.compactClothing, "防风羽绒服")
        XCTAssertEqual(current.accessories, ["戴围巾", "记得带把伞哦", "外层防风防水"])
        let widget = WatchWidgetSnapshot(plan: plan, scheduled: []).card(at: local(7))
        XCTAssertEqual(widget.title, "防风羽绒服")
        XCTAssertEqual(widget.advice, "羽绒服 · 带伞")
        let morning = try XCTUnwrap(plan.reminders.first?.watchCard)
        XCTAssertEqual(morning.detail, "体感 3°C · 风大")
        XCTAssertEqual(morning.actions.first?.title, "带伞，外层防风防水")
        let snow = winterPlan([winterHour(7, feelsLike: -2, code: 73)])
        XCTAssertEqual(snow.reminders.first?.watchCard?.secondaryDetail, "戴围巾、帽子和手套")
        XCTAssertEqual(WatchWidgetSnapshot(plan: snow, scheduled: []).card(at: local(7)).advice, "厚羽绒服 · 防水鞋")
        XCTAssertNil(OutfitRules.advice(for: winterHour(7, feelsLike: 5), warmth: .balanced).coldGear)
    }

    func testEveningDropAfterWarmAfternoonAndColdMorning() throws {
        let hours = (7...19).map { winterHour($0, feelsLike: (11...17).contains($0) ? 14 : 3) }
        let plan = winterPlan(hours)
        XCTAssertTrue(plan.todaySummary?.contains("分层穿") == true)
        let alerts = plan.reminders.filter { $0.kind == .layer }
        XCTAssertEqual(alerts.count, 1)
        let alert = try XCTUnwrap(alerts.first)
        XCTAssertEqual(alert.triggerAt, local(18).addingTimeInterval(-1800))
        XCTAssertEqual(alert.watchCard?.careForecast, "18:00  体感 3°C")
        XCTAssertEqual(alert.watchCard?.secondaryDetail, "记得穿羽绒服 · 戴围巾")
        XCTAssertTrue(alert.body.contains("戴围巾"))
        let card = try XCTUnwrap(alert.watchCard)
        XCTAssertEqual(WatchNotificationPayload.card(from: try WatchNotificationPayload.userInfo(for: card)), card)
    }

    func testMorningPacksDownForEveningWithoutSuppressingEarlierCare() {
        let hours = (7...19).map { winterHour($0, feelsLike: $0 < 15 ? 14 : ($0 < 18 ? 10 : 3)) }
        let plan = winterPlan(hours)
        let changes = plan.reminders.filter { $0.kind == .layer }
        XCTAssertEqual(changes.compactMap(\.changeAt), [local(15), local(18)])
        XCTAssertTrue(plan.todayPreparation?.contains { $0.title == "带件羽绒服哦" } == true)
    }

    func testColdRainCareKeepsUmbrellaAndSpecificJacketInOneAlert() throws {
        let hours = [winterHour(12, feelsLike: 11), winterHour(13, feelsLike: 6, code: 61)]
        let plan = winterPlan(hours)
        XCTAssertEqual(plan.reminders.count, 1)
        let reminder = try XCTUnwrap(plan.reminders.first)
        XCTAssertEqual(reminder.actionIDs.count, 2)
        XCTAssertEqual(reminder.watchCard?.style, .rain)
        XCTAssertTrue(reminder.body.contains("带伞"))
        XCTAssertEqual(reminder.watchCard?.secondaryDetail, "穿轻薄羽绒服 · 外层防风防水")
        XCTAssertTrue(reminder.watchCard?.actions.isEmpty == true)
    }

    func testWindyDownJacketTipSurvivesMorningMergeAndSync() throws {
        let hours = [winterHour(7, feelsLike: 10), winterHour(8, feelsLike: 3, windy: true)]
        let original = winterPlan(hours)
        let data = try JSONEncoder().encode(original)
        let plan = try JSONDecoder().decode(ReminderPlan.self, from: data)
        let pending = plan.pending(at: local(6))
        XCTAssertEqual(pending.map(\.kind), [.morning])
        XCTAssertEqual(pending.first?.watchCard?.actions.map(\.title), ["穿防风羽绒服 · 戴围巾"])
        XCTAssertEqual(plan.pending(at: local(8).addingTimeInterval(-600)).first?.watchCard?.secondaryDetail,
                       "穿防风羽绒服 · 戴围巾")
    }

    func testSwingThresholdUsesUnadjustedTemperatures() {
        for warmth in WarmthPreference.allCases {
            let first = winterHour(7, feelsLike: 6)
            let mild = winterPlan([first, winterHour(12, feelsLike: 13.9)], warmth: warmth)
            let swing = winterPlan([first, winterHour(12, feelsLike: 14)], warmth: warmth)
            XCTAssertEqual(mild.todayPreparation, [])
            XCTAssertEqual(swing.todayPreparation?.first?.timing, "体感 6°C 至 14°C")
        }
    }

    func testPhoneOnlyRetiresWatchAlertsWithoutSuppressingOutfits() throws {
        let legacy = #"{"morningEnabled":true,"changesEnabled":true,"morningHour":7,"morningMinute":30,"warmth":"balanced"}"#
        var preferences = try JSONDecoder().decode(ReminderPreferences.self, from: Data(legacy.utf8))
        XCTAssertNil(preferences.device)
        let forecast = makeForecast(rainHours: 16...17)
        preferences.tomorrow = .daily
        preferences.device = .phone
        let watch = ReminderPlanner.plan(for: forecast, preferences: preferences.forWatch, now: local(6))
        XCTAssertFalse(preferences.forWatch.hasReminders)
        XCTAssertTrue(watch.reminders.isEmpty)
        XCTAssertNotNil(watch.current)
        XCTAssertTrue(preferences.hasReminders)
        for device in [ReminderDevice.watch, .both] {
            preferences.device = device
            XCTAssertEqual(preferences.forWatch, preferences)
            XCTAssertFalse(ReminderPlanner.plan(for: forecast, preferences: preferences.forWatch, now: local(6)).reminders.isEmpty)
        }
    }

    func testPhoneWidgetUsesOnsetAndExpiresIndependentlyOfNotificationSettings() throws {
        let forecast = makeForecast(coldHours: 19...21, rainHours: 16...17)
        let disabled = ReminderPreferences(morningEnabled: false, changesEnabled: false)
        XCTAssertTrue(ReminderPlanner.plan(for: forecast, preferences: disabled, now: local(6)).reminders.isEmpty)
        let widget = PhoneWidgetSnapshot.make(forecast: forecast, warmth: disabled.warmth, now: local(6))
        let card = widget.card(at: local(15).addingTimeInterval(31 * 60))
        XCTAssertEqual(card.tips.map(\.time), ["16:00", "19:00"])
        XCTAssertTrue(card.tips.first?.text.contains("带伞") == true)
        XCTAssertFalse(widget.card(at: local(16)).tips.contains { $0.time == "16:00" })
        let expiry = try XCTUnwrap(widget.plan.validUntil)
        XCTAssertEqual(widget.timelineDates(from: local(6)).last, expiry)
        XCTAssertNil(widget.card(at: expiry).sample)
        XCTAssertEqual(widget.card(at: expiry).link, "weatherwear://refresh")
        XCTAssertEqual(try JSONDecoder().decode(PhoneWidgetSnapshot.self, from: JSONEncoder().encode(widget)), widget)
    }

    func testShortRangeRainAndObservationChangeWidgetBetweenHours() {
        var forecast = makeForecast()
        forecast.observation = winterHour(6, feelsLike: 16)
        let onset = local(6).addingTimeInterval(15 * 60)
        forecast.nextRain = onset
        let widget = PhoneWidgetSnapshot.make(forecast: forecast, warmth: .balanced, now: local(6))
        XCTAssertEqual(widget.card(at: local(6)).title, "穿件卫衣哦")
        XCTAssertEqual(widget.card(at: local(6)).tips.first?.time, "06:15")
        // The daytime alert window starts at 08:00, but packing advice can be needed earlier.
        let expiry = local(6).addingTimeInterval(1800)
        XCTAssertTrue(widget.timelineDates(from: local(6)).contains(expiry))
        XCTAssertEqual(widget.card(at: expiry).sample?.outfit.layer, .shortOrLightSleeves)
        forecast = WeatherForecast(city: city, timeZoneIdentifier: "Asia/Shanghai", fetchedAt: local(9), hours: forecast.hours)
        forecast.nextRain = local(9).addingTimeInterval(15 * 60)
        let later = PhoneWidgetSnapshot.make(forecast: forecast, warmth: .balanced, now: local(9))
        XCTAssertEqual(later.card(at: local(9)).tips.first?.time, "09:15")
        XCTAssertTrue(later.timelineDates(from: local(9)).contains(local(9).addingTimeInterval(900)))
    }

    func testAdvanceIntervalFiltersAndReportDeduplication() throws {
        let forecast = makeForecast(rainHours: 8...9)
        var preferences = ReminderPreferences(morningHour: 7, morningMinute: 0, advanceMinutes: 60)
        let plan = ReminderPlanner.plan(for: forecast, preferences: preferences, now: local(6))
        XCTAssertEqual(plan.pending(at: local(6)).map(\.kind), [.morning])
        XCTAssertTrue(try XCTUnwrap(plan.reminders.first { $0.kind == .morning }).phoneCopy.title.contains("伞"))
        preferences.advanceMinutes = 15
        let revised = ReminderPlanner.plan(for: forecast, preferences: preferences, now: local(6))
        XCTAssertEqual(revised.pending(at: local(6)).last?.triggerAt, local(8).addingTimeInterval(-900))
        preferences.mutedChanges = [.rain]
        let filtered = ReminderPlanner.plan(for: forecast, preferences: preferences, now: local(6))
        XCTAssertEqual(filtered.reminders.map(\.kind), [.morning])
    }

    func testHandoffSkipsOnlyPreviouslyDueActionsInEitherDirection() throws {
        let forecast = makeForecast(rainHours: 16...17)
        let switchTime = local(15).addingTimeInterval(40 * 60)
        for previous in [ReminderDevice.phone, .watch] {
            var preferences = ReminderPreferences(device: previous)
            let original = ReminderPlanner.plan(for: forecast, preferences: preferences, now: local(15))
            let rain = try XCTUnwrap(original.pending(at: local(15)).first)
            XCTAssertEqual(rain.triggerAt, local(15).addingTimeInterval(1800))
            let dates = Dictionary(uniqueKeysWithValues: rain.actionIDs.map { ($0, rain.triggerAt) })
            let config = WeatherConfiguration(city: city, source: .openMeteo, preferences: preferences)
            let transfer = WeatherTransfer(configuration: config, issuedAt: switchTime, forecast: forecast, watchActionDates: dates)
            let received = try XCTUnwrap(WeatherTransfer.decode(transfer.encoded()))
            let next: ReminderDevice = previous == .phone ? .watch : .phone
            preferences.switchDevice(to: next, at: switchTime, previousSchedule: received.watchActionDates ?? [:])
            let revised = ReminderPlanner.plan(for: forecast, preferences: preferences, now: switchTime)
            XCTAssertTrue(revised.pending(at: switchTime).isEmpty)
            var early = ReminderPreferences(device: previous)
            early.switchDevice(to: next, at: local(15), previousSchedule: dates)
            XCTAssertEqual(ReminderPlanner.plan(for: forecast, preferences: early, now: local(15)).pending(at: local(15)), [rain])
            let unscheduled = ReminderPlanner.plan(for: forecast, preferences: .init(device: next), now: switchTime)
            XCTAssertEqual(unscheduled.pending(at: switchTime).first?.triggerAt, switchTime.addingTimeInterval(5))
        }
    }

    func testLockScreenKeepsStormAheadOfOverlappingShortRangeRain() throws {
        let base = makeForecast(stormHours: 9...10)
        var forecast = WeatherForecast(city: city, timeZoneIdentifier: "Asia/Shanghai", fetchedAt: local(7), hours: base.hours)
        forecast.nextRain = local(9).addingTimeInterval(-300)
        let widget = PhoneWidgetSnapshot.make(forecast: forecast, warmth: .balanced, now: local(7))
        let fresh = widget.card(at: local(7))
        XCTAssertEqual(fresh.tips.first?.time, "09:00")
        XCTAssertEqual(fresh.tips.count, 1)
        let aged = widget.card(at: local(8))
        XCTAssertEqual(aged.label, "可能有变")
        XCTAssertTrue(aged.lockDetail.contains("雷雨"))
        XCTAssertTrue(aged.compactTitle.contains("23°"))
        XCTAssertEqual(aged.link, "weatherwear://today")
    }

    func testTomorrowPreviewRequiresValidNextMorningAndHonorsLocalTimeAndMode() throws {
        var forecast = makeForecast()
        var preferences = ReminderPreferences(morningEnabled: false, changesEnabled: false, tomorrow: .daily)
        func preview() -> WeatherReminder? {
            ReminderPlanner.plan(for: forecast, preferences: preferences, now: local(20)).reminders.first
        }
        XCTAssertNil(preview())
        forecast.hours.append(winterHour(32, feelsLike: 23))
        XCTAssertEqual(preview()?.triggerAt, local(21).addingTimeInterval(1800))
        preferences.tomorrow = .changes
        XCTAssertNil(preview())
        forecast.hours[forecast.hours.count - 1] = winterHour(32, feelsLike: 18.4)
        XCTAssertNil(preview(), "4.6°C is below the threshold even though it rounds to 5°C")
        forecast.hours[forecast.hours.count - 1] = winterHour(32, feelsLike: 18)
        XCTAssertNotNil(preview())
        forecast.hours[forecast.hours.count - 1] = winterHour(32, feelsLike: 14)
        preferences.eveningMinutes = 22 * 60
        let alert = try XCTUnwrap(preview())
        XCTAssertEqual(alert.triggerAt, local(22))
        XCTAssertTrue(alert.title.contains("低 9°"))
        XCTAssertTrue(alert.body.contains("薄外套"))
        XCTAssertNil(alert.scheduled(after: local(22)))
        preferences.tomorrow = .off
        XCTAssertNil(preview())
    }

    private func winterHour(_ hour: Int, feelsLike: Double, windy: Bool = false, code: Int = 2) -> WeatherHour {
        WeatherHour(
            date: local(hour), temperature: feelsLike + 4, apparentTemperature: feelsLike,
            windSpeed: windy ? 30 : 8, windGust: windy ? 40 : 12,
            rainChance: nil, rainAmount: nil, uvIndex: nil, conditionCode: code
        )
    }

    private func winterPlan(_ hours: [WeatherHour], warmth: WarmthPreference = .balanced) -> ReminderPlan {
        let forecast = WeatherForecast(city: city, timeZoneIdentifier: "Asia/Shanghai", fetchedAt: local(6), hours: hours)
        return ReminderPlanner.plan(for: forecast, preferences: .init(warmth: warmth), now: local(6))
    }

    private var city: WeatherCity {
        WeatherCity(id: 1796236, name: "上海", region: nil, country: "中国", latitude: 31.23, longitude: 121.47)
    }

    private func makeForecast(
        windyHours: ClosedRange<Int>? = nil,
        coldHours: ClosedRange<Int>? = nil,
        rainHours: ClosedRange<Int>? = nil,
        stormHours: ClosedRange<Int>? = nil,
        snowHours: ClosedRange<Int>? = nil
    ) -> WeatherForecast {
        let hours = (6...23).map { hour in
            let windy = windyHours?.contains(hour) == true
            let cold = coldHours?.contains(hour) == true
            let rainy = rainHours?.contains(hour) == true
            let snowy = snowHours?.contains(hour) == true
            let code = snowy ? 71 : stormHours?.contains(hour) == true ? 95 : rainy ? 80 : 2
            return WeatherHour(
                date: local(hour), temperature: cold ? 11 : 23, apparentTemperature: cold ? 10 : windy ? 21 : 23,
                windSpeed: windy ? 31 : 8, windGust: windy ? 46 : 12,
                rainChance: rainy ? 80 : 10, rainAmount: rainy ? 0.8 : 0,
                uvIndex: 2, conditionCode: code
            )
        }
        return WeatherForecast(city: city, timeZoneIdentifier: "Asia/Shanghai", fetchedAt: local(6), hours: hours)
    }

    private func local(_ hour: Int) -> Date {
        instant("2026-06-01T16:00:00Z").addingTimeInterval(Double(hour) * 3600)
    }

    private func instant(_ value: String) -> Date {
        ISO8601DateFormatter().date(from: value)!
    }
}
