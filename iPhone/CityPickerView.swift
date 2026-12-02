import SwiftUI

@MainActor
struct CityPickerView: View {
    let client: OpenMeteoClient
    let selected: WeatherCity?
    let onSelect: (WeatherCity) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [WeatherCity] = []
    @State private var isSearching = false
    @State private var searchFailed = false

    private var searchTerm: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            List {
                if searchTerm.count >= 2 {
                    if isSearching {
                        ProgressView("正在搜索")
                    } else if searchFailed {
                        Text("暂时无法搜索，请稍后重试。")
                            .foregroundStyle(.secondary)
                    } else if results.isEmpty {
                        Text("没有匹配的城市，试试拼音或英文。")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(results) { cityRow($0) }
                    }
                } else {
                    Section("常用城市") {
                        ForEach(Self.presets) { cityRow($0) }
                    }
                }
            }
            .navigationTitle("预报城市")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索城市")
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
            onSelect(city)
            dismiss()
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(city.name)
                        .foregroundStyle(.primary)
                    if !city.subtitle.isEmpty {
                        Text(city.subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if city.id == selected?.id {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.green)
                        .accessibilityLabel("已选择")
                }
            }
        }
    }

    private func search(_ term: String) async {
        results = []
        searchFailed = false
        isSearching = term.count >= 2
        guard isSearching else { return }
        do {
            try await Task.sleep(nanoseconds: 350_000_000)
            let cities = try await client.searchCities(for: term)
            guard !Task.isCancelled, term == searchTerm else { return }
            results = cities
            isSearching = false
        } catch {
            guard !Task.isCancelled, term == searchTerm else { return }
            isSearching = false
            searchFailed = true
        }
    }

    private static let presets = [
        WeatherCity(id: 1816670, name: "北京", region: nil, country: "中国", latitude: 39.9042, longitude: 116.4074),
        WeatherCity(id: 1796236, name: "上海", region: nil, country: "中国", latitude: 31.2304, longitude: 121.4737),
        WeatherCity(id: 1809858, name: "广州", region: "广东", country: "中国", latitude: 23.1291, longitude: 113.2644),
        WeatherCity(id: 1795565, name: "深圳", region: "广东", country: "中国", latitude: 22.5431, longitude: 114.0579),
        WeatherCity(id: 1808926, name: "杭州", region: "浙江", country: "中国", latitude: 30.2741, longitude: 120.1551),
        WeatherCity(id: 1815286, name: "成都", region: "四川", country: "中国", latitude: 30.5728, longitude: 104.0668)
    ]
}
