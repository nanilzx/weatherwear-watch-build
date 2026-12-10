import SwiftUI
import UIKit

@MainActor
struct CityPickerView: View {
    @ObservedObject var store: PhoneStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.colorScheme) private var colorScheme
    @State private var query = ""
    @State private var results: [WeatherCity] = []
    @State private var isSearching = false
    @State private var searchFailed = false

    private var searchTerm: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var theme: PhoneTheme { PhoneTheme(scheme: colorScheme) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    searchField
                    currentLocation
                    cityList
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .phoneCanvas(theme)
            .navigationTitle("预报地点")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(theme.background, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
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

    private var searchField: some View {
        HStack(spacing: 9) {
            PhoneGlyph(name: "search")
                .foregroundStyle(theme.secondary)
            TextField(
                "搜索城市或区", text: $query,
                prompt: Text("搜索城市或区").foregroundColor(theme.secondary)
            )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !query.isEmpty {
                Button { query = "" } label: {
                    PhoneGlyph(name: "xmark.circle.fill", size: 18)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清空搜索")
            }
        }
        .phoneRow()
        .phonePanel(theme, fill: theme.search, radius: 13)
    }

    private var currentLocation: some View {
        VStack(alignment: .leading, spacing: 7) {
            Button {
                dismiss()
                Task { await store.useCurrentLocation() }
            } label: {
                HStack {
                    PhoneRowLabel(title: "使用当前位置", icon: "current-location", theme: theme)
                    Spacer(minLength: 4)
                    PhoneGlyph(name: store.location.usesCurrentLocation ? "checkmark" : "chevron.right", size: 14)
                        .foregroundStyle(theme.accent)
                }
                .phoneRow()
                .phonePanel(theme, fill: theme.selection)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(store.location.usesCurrentLocation ? .isSelected : [])
            if let issue = store.locationError {
                Text(issue.localizedDescription)
                    .font(.footnote)
                    .foregroundStyle(theme.secondary)
            }
            if store.locationError == .permission, let settings = URL(string: UIApplication.openSettingsURLString) {
                Button("打开系统设置") { openURL(settings) }
                    .font(.footnote.weight(.semibold))
            }
        }
    }

    private var cityList: some View {
        let cities = searchTerm.count >= 2 ? localResults + results : ForecastLocation.presets
        return PhoneSection(title: "手动选择") {
            VStack(spacing: 0) {
                ForEach(Array(cities.enumerated()), id: \.element.id) { index, city in
                    if index > 0 { Divider().overlay(theme.border) }
                    cityRow(city)
                }
                if isSearching {
                    ProgressView("正在搜索").phoneRow()
                } else if cities.isEmpty {
                    Text(searchFailed ? "暂时无法搜索。可以清空搜索，选择常用地点。" : "没有匹配的地点，试试城市名、区名或拼音。")
                        .foregroundStyle(theme.secondary)
                        .phoneRow()
                }
            }
            .phonePanel(theme)
        }
    }

    private func cityRow(_ city: WeatherCity) -> some View {
        let selected = !store.location.usesCurrentLocation && city.id == store.city?.id
        return Button {
            store.select(city)
            dismiss()
        } label: {
            HStack {
                PhoneRowLabel(
                    title: city.displayName, icon: "map-pin", theme: theme,
                    detail: city.subtitle.isEmpty ? nil : city.subtitle
                )
                Spacer(minLength: 4)
                if selected {
                    PhoneGlyph(name: "checkmark", size: 15).foregroundStyle(theme.accent)
                }
            }
            .phoneRow()
            .background(selected ? theme.selection : Color.clear)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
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
