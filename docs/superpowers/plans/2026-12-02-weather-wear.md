# 添衣 Implementation Plan

> **For agentic workers:** Use Superpowers executing-plans in this session. Execute and verify the tasks in order.

**Goal** Deliver a native iPhone and Apple Watch tool that schedules clothing reminders from hourly forecasts.

**Architecture** The phone constructs a dated reminder plan. Watch Connectivity sends the newest plan to the paired watch. Only the watch schedules reminders, replacing obsolete requests when it receives revised data.

**Tech Stack** Swift 5, SwiftUI, Foundation, Watch Connectivity, User Notifications, Background Tasks, XCTest.

**Spec** [Approved design](../specs/2026-12-02-weather-wear-design.md)

## Global constraints

- Minimum iOS 17 and watchOS 10.
- Simplified Chinese, Celsius, and kilometers per hour.
- Local scheduling, one-off notifications with a 36-hour forecast validity window.
- Open-Meteo for personal use. Keep MIT attribution for adapted Cumulus logic.

## Tasks

- [ ] Define tests in `Tests/ForecastRulesTests.swift` for wind-only layer changes, simultaneous rain and UV, missing hours, time zones, stale forecasts and replacing untriggered alerts. Expose `OutfitRules.advice(for:warmth:)`, `ReminderPlanner.plan(for:preferences:now:)` and `OpenMeteoClient.decodeForecast(_:city:fetchedAt:)` in `Shared/`. Run `swift test` when a Swift toolchain is present.
- [ ] Implement `iPhone/PhoneStore.swift` and `iPhone/PhoneConnection.swift`. Fetch forecasts, cache by selected city, plan on refresh or settings change, request background refresh, and pass `ReminderPlan` over `WCSession.updateApplicationContext`.
- [ ] Implement `Watch/WatchStore.swift` and `Watch/WatchNotifications.swift`. Receive the newest plan, keep a local copy, preserve handled IDs for the validity window, and replace one-off requests by stable identifiers. Reconcile once per update and allow a five-second test alert after authorization.
- [ ] Implement SwiftUI views, launch entry points, icons and native Xcode project. Verify file references, build settings, scheme, and bundle embedding. Perform an Apple SDK build on macOS where available.
- [ ] Package the project and signing guide. Verify clean unzip, included files, and test commands.
