import SwiftUI
import UIKit

@MainActor
struct ReminderSettingsView: View {
    @ObservedObject var store: PhoneStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openURL) private var openURL
    @State private var choosingLocation = false

    private let timeZone = TimeZone(secondsFromGMT: 0)!
    private var theme: PhoneTheme { PhoneTheme(scheme: colorScheme) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    deliverySettings
                    notificationSettings
                    if store.widgetWriteFailed {
                        Text("小组件无法共享数据。请添加「独立天气」，长按编辑并选择城市。要跟随 App，请检查 App Group 签名。")
                            .font(.footnote)
                            .foregroundStyle(theme.secondary)
                    }
                    warmthSettings
                    locationSettings

                    PhoneSection(title: "天气来源") {
                        NavigationLink {
                            QWeatherSettingsView(store: store)
                        } label: {
                            HStack(spacing: 8) {
                                PhoneRowLabel(title: "和风天气", icon: "cloud", theme: theme)
                                Spacer(minLength: 4)
                                Text(store.qWeatherHost != nil ? "已配置" : "配置")
                                    .font(.footnote)
                                    .foregroundStyle(theme.secondary)
                                PhoneGlyph(name: "chevron.right", size: 13)
                                    .foregroundStyle(theme.secondary)
                            }
                            .phoneRow()
                            .phonePanel(theme)
                        }
                        .buttonStyle(.plain)
                        if store.plan.source == .qWeather {
                            Link("天气数据 · 和风天气", destination: URL(string: "https://www.qweather.com/")!)
                            ForEach(Array((store.plan.attributions ?? []).enumerated()), id: \.offset) { _, attribution in
                                if let url = URL(string: attribution), url.scheme == "https", url.host != nil {
                                    Link("数据归属说明", destination: url)
                                } else {
                                    Text(attribution)
                                }
                            }
                        } else if store.plan.fetchedAt != nil {
                            Link("天气数据 · Open-Meteo", destination: URL(string: "https://open-meteo.com/")!)
                        }
                    }
                }
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .phoneCanvas(theme)
            .navigationTitle("设置")
            .sheet(isPresented: $choosingLocation) { CityPickerView(store: store) }
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(theme.background, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private var locationSettings: some View {
        let automatic = store.location.usesCurrentLocation
        let zone = store.plan.timeZoneIdentifier.flatMap { TimeZone(identifier: $0) } ?? .current
        return PhoneSection(title: "定位与刷新") {
            VStack(spacing: 0) {
                Button {
                    choosingLocation = true
                } label: {
                    HStack(spacing: 8) {
                        PhoneRowLabel(
                            title: store.city?.displayName ?? "选择预报地点",
                            icon: automatic ? "current-location" : "map-pin", theme: theme,
                            detail: automatic ? "使用当前位置" : "可选当前位置或指定城市"
                        )
                        Spacer(minLength: 4)
                        PhoneGlyph(name: "chevron.right", size: 13).foregroundStyle(theme.secondary)
                    }
                    .phoneRow()
                }
                .buttonStyle(.plain)
                Divider().overlay(theme.border)
                Toggle(isOn: $store.watchLocationEnabled) {
                    PhoneRowLabel(
                        title: "允许手表自主定位", icon: "device-watch", theme: theme,
                        detail: automatic ? "开启后请在手表上打开 App 并允许定位。移动约 3 公里后更新预报地点。" : "请先在上方选择「使用当前位置」。",
                        tint: theme.aqua
                    )
                }
                .disabled(!automatic)
                .phoneRow()
                Divider().overlay(theme.border)
                VStack(spacing: 9) {
                    LabeledContent("天气更新", value: updateTime(store.plan.fetchedAt, zone: zone))
                    if automatic {
                        LabeledContent("位置更新", value: updateTime(store.lastLocationAt, zone: zone))
                    }
                    LabeledContent("手表同步", value: store.watchStatus.message)
                }
                .font(.footnote.monospacedDigit())
                .phoneRow()
            }
            .phonePanel(theme)
            Text("手机申请 5 分钟后刷新，手表按需申请 30 分钟后刷新。实际时间由系统安排。")
                .font(.footnote)
                .foregroundStyle(theme.secondary)
        }
    }

    private func updateTime(_ date: Date?, zone: TimeZone) -> String {
        guard let date else { return "尚未更新" }
        return WeatherDisplay.upcoming(date, in: zone)
    }

    private var deliverySettings: some View {
        PhoneSection(title: "提醒设备") {
            VStack(spacing: 0) {
                LabeledContent {
                    Picker("安排提醒", selection: $store.reminderDevice) {
                        ForEach(ReminderDevice.allCases, id: \.self) { device in
                            Text(device.title).tag(device)
                        }
                    }
                    .labelsHidden()
                } label: {
                    PhoneRowLabel(title: "安排提醒", icon: "device-watch", theme: theme)
                }
                .phoneRow()
                if store.reminderDevice != .watch {
                    Divider().overlay(theme.border)
                    phoneAuthorization
                }
                if store.reminderDevice != .phone {
                    Divider().overlay(theme.border)
                    Text(store.watchStatus.message)
                        .font(.footnote)
                        .phoneRow()
                }
            }
            .phonePanel(theme)
            if store.reminderDevice == .both {
                Text("手机和手表会分别安排提醒，可能收到两次。")
                    .font(.footnote).foregroundStyle(theme.warm)
            }
            Text(store.reminderDevice == .phone
                 ? "iPhone 通知可能由系统转到手表。切换设备后，请打开手表 App 同步，离线时旧提醒可能仍会发出。"
                 : "请在手表上允许通知并查看已排提醒。切换设备需等手表收到新设置后生效。")
                .font(.footnote).foregroundStyle(theme.secondary)
        }
    }

    @ViewBuilder private var phoneAuthorization: some View {
        let status = store.notificationStatus
        switch status.access {
        case .undetermined:
            Button("开启 iPhone 通知") { Task { await store.requestPhoneNotifications() } }
                .phoneRow()
        case .denied:
            Button("通知已关闭，前往系统设置") {
                if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
            }
            .phoneRow()
        case .allowed, .quiet:
            let count = status.scheduled.filter { $0.triggerAt > .now }.count
            LabeledContent(status.access == .quiet ? "iPhone · 静默通知" : "iPhone 通知", value: "已安排 \(count) 条")
                .phoneRow()
            Divider().overlay(theme.border)
            Button("发送 iPhone 测试提醒") { Task { await store.testPhoneNotification() } }
                .phoneRow()
        }
        if status.hadError {
            Text("部分提醒未能安排，下次刷新时重试。").font(.footnote).phoneRow()
        }
        if let message = store.notificationMessage { Text(message).font(.footnote).phoneRow() }
    }

    private var notificationSettings: some View {
        PhoneSection(title: "通知") {
            VStack(spacing: 0) {
                Toggle(isOn: $store.preferences.morningEnabled) {
                    PhoneRowLabel(title: "每日穿衣提醒", icon: "sunrise", theme: theme, tint: theme.warm)
                }
                .phoneRow()
                if store.preferences.morningEnabled {
                    Divider().overlay(theme.border)
                    DatePicker(selection: morningTime, displayedComponents: .hourAndMinute) {
                        PhoneRowLabel(title: "晨报时间", icon: "clock", theme: theme)
                    }
                    .datePickerStyle(.compact)
                    .environment(\.timeZone, timeZone)
                    .phoneRow()
                }
                Divider().overlay(theme.border)
                Toggle(isOn: $store.preferences.changesEnabled) {
                    PhoneRowLabel(title: "天气变化提醒", icon: "bell", theme: theme)
                }
                .phoneRow()
                if store.preferences.changesEnabled {
                    Divider().overlay(theme.border)
                    changeSettings
                }
                Divider().overlay(theme.border)
                LabeledContent {
                    Picker("明日穿衣预告", selection: Binding(
                        get: { store.preferences.tomorrow ?? .off },
                        set: { store.preferences.tomorrow = $0 }
                    )) {
                        ForEach(TomorrowMode.allCases, id: \.self) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .labelsHidden()
                } label: {
                    PhoneRowLabel(title: "明日穿衣预告", icon: "moon-stars", theme: theme)
                }
                .phoneRow()
                if (store.preferences.tomorrow ?? .off) != .off {
                    Divider().overlay(theme.border)
                    DatePicker(selection: eveningTime, displayedComponents: .hourAndMinute) {
                        PhoneRowLabel(title: "预告时间", icon: "clock", theme: theme)
                    }
                    .datePickerStyle(.compact)
                    .environment(\.timeZone, timeZone)
                    .phoneRow()
                }
            }
            .phonePanel(theme)
            if store.preferences.tomorrow == .changes {
                Text("明早 8 点体感相比今天变化至少 5°C、明天有雨雪或需要加衣时预告。")
                    .font(.footnote).foregroundStyle(theme.secondary)
            }
            Text("按预报地点当地时间，提醒 08:00 至 22:00 的天气变化。保暖提醒每天最多两次。关闭提醒不影响小组件。")
                .font(.footnote)
                .foregroundStyle(theme.secondary)
        }
    }

    private var changeSettings: some View {
        Group {
            LabeledContent {
                Picker("提前提醒", selection: Binding(
                    get: { store.preferences.advanceMinutes ?? 30 },
                    set: { store.preferences.advanceMinutes = $0 }
                )) {
                    ForEach([15, 30, 60], id: \.self) { minutes in
                        Text("\(minutes) 分钟").tag(minutes)
                    }
                }
                .labelsHidden()
            } label: {
                PhoneRowLabel(title: "提前提醒", icon: "clock", theme: theme)
            }
            .phoneRow()
            Divider().overlay(theme.border)
            DisclosureGroup {
                changeToggle("降雨、雷雨和下雪", kind: .rain)
                changeToggle("降温和起风", kind: .layer)
                changeToggle("回暖", kind: .warm)
                changeToggle("防晒", kind: .sun)
            } label: {
                PhoneRowLabel(title: "提醒类别", icon: "adjustments-horizontal", theme: theme)
            }
            .phoneRow()
        }
    }

    private func changeToggle(_ title: String, kind: ReminderKind) -> some View {
        Toggle(title, isOn: Binding(
            get: { store.preferences.mutedChanges?.contains(kind) != true },
            set: { enabled in
                var muted = store.preferences.mutedChanges ?? []
                if enabled { muted.remove(kind) } else { muted.insert(kind) }
                store.preferences.mutedChanges = muted
            }
        ))
        .padding(.vertical, 6)
    }

    private var eveningTime: Binding<Date> {
        let calendar = WeatherDisplay.calendar(in: timeZone)
        return Binding(
            get: {
                let minutes = store.preferences.eveningMinutes ?? 1290
                return calendar.date(from: DateComponents(year: 2001, month: 1, day: 1,
                                                           hour: minutes / 60, minute: minutes % 60)) ?? .now
            },
            set: { date in
                store.preferences.eveningMinutes = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
            }
        )
    }

    private var warmthSettings: some View {
        PhoneSection(title: "你怕冷还是怕热呀？") {
            HStack(spacing: 4) {
                ForEach(WarmthPreference.allCases) { preference in
                    let selected = store.preferences.warmth == preference
                    Button {
                        store.preferences.warmth = preference
                    } label: {
                        Text(preference.title)
                            .font(.subheadline.weight(selected ? .semibold : .regular))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(selected ? theme.selection : Color.clear, in: RoundedRectangle(cornerRadius: 9))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(4)
            .phonePanel(theme, radius: 13)
            Text("穿衣建议按体感温度计算。怕冷按低 4°C 推荐，怕热按高 3°C 推荐，显示的天气数据不变。")
                .font(.footnote)
                .foregroundStyle(theme.secondary)
        }
    }

    private var morningTime: Binding<Date> {
        let calendar = WeatherDisplay.calendar(in: timeZone)
        return Binding(
            get: {
                calendar.date(from: DateComponents(
                    year: 2001, month: 1, day: 1,
                    hour: store.preferences.morningHour, minute: store.preferences.morningMinute
                )) ?? .now
            },
            set: { date in
                let time = calendar.dateComponents([.hour, .minute], from: date)
                guard let hour = time.hour, let minute = time.minute else { return }
                var preferences = store.preferences
                preferences.morningHour = hour
                preferences.morningMinute = minute
                store.preferences = preferences
            }
        )
    }
}

@MainActor
struct QWeatherSettingsView: View {
    @ObservedObject var store: PhoneStore
    @Environment(\.colorScheme) private var colorScheme
    @State private var host = ""
    @State private var key = ""
    @State private var message: String?
    @State private var confirmRemoval = false

    private var theme: PhoneTheme { PhoneTheme(scheme: colorScheme) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                PhoneSection(title: "本机配置") {
                    credentials
                    Button {
                        do {
                            try store.saveQWeather(host: host, key: key)
                            host = store.qWeatherHost ?? ""
                            key = ""
                            message = nil
                        } catch {
                            message = error.localizedDescription
                        }
                    } label: {
                        Text("保存并更新预报").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PhonePrimaryButtonStyle(theme: theme))
                    .disabled(host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || key.isEmpty)
                    Text(configurationHelp)
                        .font(.footnote)
                        .foregroundStyle(theme.secondary)
                }
                if let message {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(theme.secondary)
                }
                if store.qWeatherHost != nil {
                    Toggle("允许配对手表独立查询和风天气", isOn: Binding(
                        get: { store.watchCredentialID != nil },
                        set: { store.shareWeatherWithWatch($0) }
                    ))
                    .phoneRow()
                    .phonePanel(theme)
                    Text("开启后请在手机附近打开手表 App。密钥通过配对连接传至手表钥匙串。关闭后，手表在收到新设置时删除密钥。独立查询会消耗接口额度。")
                        .font(.footnote)
                        .foregroundStyle(theme.secondary)
                }
                if store.qWeatherHost != nil || store.keychainUnavailable {
                    Button("移除和风配置", role: .destructive) { confirmRemoval = true }
                        .phoneRow()
                        .phonePanel(theme)
                        .confirmationDialog("移除和风配置？", isPresented: $confirmRemoval, titleVisibility: .visible) {
                            Button("移除", role: .destructive) {
                                do {
                                    try store.removeQWeather()
                                    host = ""
                                    key = ""
                                    message = nil
                                } catch {
                                    message = error.localizedDescription
                                }
                            }
                        }
                }
            }
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .scrollDismissesKeyboard(.interactively)
        .phoneCanvas(theme)
        .navigationTitle("和风天气")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(theme.background, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .onAppear { host = store.qWeatherHost ?? "" }
    }

    private var configurationHelp: String {
        if store.keychainUnavailable { return "暂时无法读取钥匙串。" }
        if store.qWeatherHost != nil { return "已保存到此 iPhone 的钥匙串。需要更换时，请重新填写 API Key。" }
        return "填写和风天气控制台的专属 API Host 和 API Key。配置前使用 Open-Meteo。"
    }

    private var credentials: some View {
        VStack(spacing: 0) {
            credentialRow("专属 API Host", icon: "server") {
                TextField(
                    "专属 API Host", text: $host,
                    prompt: Text("输入控制台提供的 Host").foregroundColor(theme.secondary)
                )
                    .textContentType(.URL)
                    .keyboardType(.URL)
            }
            Divider().overlay(theme.border)
            credentialRow("API Key", icon: "key") {
                SecureField(
                    "API Key", text: $key,
                    prompt: Text("输入 API Key").foregroundColor(theme.secondary)
                )
            }
        }
        .phonePanel(theme)
    }

    private func credentialRow(_ label: String, icon: String, @ViewBuilder field: () -> some View) -> some View {
        HStack(spacing: 10) {
            PhoneBadge(icon: icon, tint: theme.accent)
            VStack(alignment: .leading, spacing: 4) {
                Text(label).font(.subheadline.weight(.semibold))
                    .accessibilityHidden(true)
                field()
                    .font(.subheadline)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
        }
        .phoneRow()
    }
}
