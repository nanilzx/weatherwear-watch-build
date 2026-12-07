import SwiftUI

@MainActor
struct ReminderSettingsView: View {
    @ObservedObject var store: PhoneStore
    @Environment(\.dismiss) private var dismiss

    private let timeZone = TimeZone(secondsFromGMT: 0)!

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("早间穿衣提醒", isOn: $store.preferences.morningEnabled)
                    if store.preferences.morningEnabled {
                        DatePicker("晨报时间", selection: morningTime, displayedComponents: .hourAndMinute)
                            .environment(\.timeZone, timeZone)
                    }
                    Toggle("天气变化提醒", isOn: $store.preferences.changesEnabled)
                } footer: {
                    Text("按预报地点的当地时间。天气变化提醒默认提前 30 分钟。")
                }

                Section("体感偏好") {
                    Picker("冷暖感受", selection: $store.preferences.warmth) {
                        ForEach(WarmthPreference.allCases) { preference in
                            Text(preference.title).tag(preference)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section("Apple Watch") {
                    Label(store.watchStatus.message, systemImage: store.watchStatus.symbol)
                    Text("在手表上打开「添衣」并允许通知，即可查看排程或发送测试提醒。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("天气来源") {
                    NavigationLink {
                        QWeatherSettingsView(store: store)
                    } label: {
                        HStack {
                            Text("和风天气")
                            Spacer()
                            Text(store.qWeatherHost != nil ? "已配置" : "配置")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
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
private struct QWeatherSettingsView: View {
    @ObservedObject var store: PhoneStore
    @State private var host = ""
    @State private var key = ""
    @State private var message: String?
    @State private var confirmRemoval = false

    var body: some View {
        Form {
            Section {
                TextField("专属 API Host", text: $host)
                    .textContentType(.URL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("API Key", text: $key)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("保存并更新预报") {
                    do {
                        try store.saveQWeather(host: host, key: key)
                        host = store.qWeatherHost ?? ""
                        key = ""
                        message = nil
                    } catch {
                        message = error.localizedDescription
                    }
                }
                .disabled(host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || key.isEmpty)
            } header: {
                Text("本机配置")
            } footer: {
                if store.keychainUnavailable {
                    Text("暂时无法读取钥匙串。")
                } else if store.qWeatherHost != nil {
                    Text("已保存到此 iPhone 的钥匙串。需要更换时，请重新填写 API Key。")
                } else {
                    Text("填写和风天气控制台的专属 API Host 和 API Key。配置前使用 Open-Meteo。")
                }
            }
            if let message {
                Text(message)
                    .foregroundStyle(.secondary)
            }
            if store.qWeatherHost != nil || store.keychainUnavailable {
                Button("移除和风配置", role: .destructive) { confirmRemoval = true }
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
        .navigationTitle("和风天气")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { host = store.qWeatherHost ?? "" }
    }
}
