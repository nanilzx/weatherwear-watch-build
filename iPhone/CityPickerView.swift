import SwiftUI
import UIKit

@MainActor
struct CityPickerView: View {
    @ObservedObject var store: PhoneStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var query = ""
    @State private var results: [WeatherCity] = []
    @State private var isSearching = false
    @State private var searchFailed = false

    private var searchTerm: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        dismiss()
                        Task { await store.useCurrentLocation() }
                    } label: {
                        HStack {
                            Label("使用当前位置", systemImage: "location.fill")
                            Spacer()
                            if store.location.usesCurrentLocation {
                                Image(systemName: "checkmark")
                                    .accessibilityLabel("已选择")
                            }
                        }
                    }
                    if store.locationError == .permission, let settings = URL(string: UIApplication.openSettingsURLString) {
                        Button("打开系统设置") { openURL(settings) }
                    }
                } footer: {
                    if let issue = store.locationError {
                        Text(issue.localizedDescription)
                    }
                }

                if searchTerm.count >= 2 {
                    Section("手动选择") {
                        ForEach(localResults) { cityRow($0) }
                        ForEach(results) { cityRow($0) }
                        if isSearching {
                            ProgressView("正在搜索")
                        } else if localResults.isEmpty && results.isEmpty {
                            Text(searchFailed ? "暂时无法搜索。可以清空搜索，选择常用地点。" : "没有匹配的地点，试试城市名、区名或拼音。")
                                .foregroundStyle(.secondary)
                        }
                    }
                } else {
                    Section("手动选择") {
                        ForEach(ForecastLocation.presets) { cityRow($0) }
                    }
                }
            }
            .navigationTitle("预报地点")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索城市或区")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .task(id: searchTerm) {
                await search(searchTerm)
            }
        }
    }

    private func cityRow(_ city: WeatherCity) -> some View {
        Button {
            store.select(city)
            dismiss()
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(city.displayName)
                        .foregroundStyle(.primary)
                    if !city.subtitle.isEmpty {
                        Text(city.subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if !store.location.usesCurrentLocation && city.id == store.city?.id {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.green)
                        .accessibilityLabel("已选择")
                }
            }
        }
    }

    private var localResults: [WeatherCity] {
        ForecastLocation.presets(matching: searchTerm)
    }

    private func search(_ term: String) async {
        results = []
        searchFailed = false
        isSearching = term.count >= 2
        guard isSearching else { return }
        do {
            try await Task.sleep(nanoseconds: 350_000_000)
            let mapResults = (try? await PhoneLocation.searchPlaces(term)) ?? []
            try Task.checkCancellation()
            let cities: [WeatherCity]
            if mapResults.isEmpty {
                cities = try await store.client.searchCities(for: term)
            } else {
                cities = mapResults
            }
            guard !Task.isCancelled, term == searchTerm else { return }
            results = Array(cities.filter { city in
                !localResults.contains { $0.id == city.id || $0.displayName == city.displayName }
            }.prefix(12))
            isSearching = false
        } catch {
            guard !Task.isCancelled, term == searchTerm else { return }
            isSearching = false
            searchFailed = true
        }
    }
}
