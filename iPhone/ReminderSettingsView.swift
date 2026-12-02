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
                    Text("按预报城市的当地时间。天气变化提醒默认提前 30 分钟。")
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
            }
            .navigationTitle("提醒设置")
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
