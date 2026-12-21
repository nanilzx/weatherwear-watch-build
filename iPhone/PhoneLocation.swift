import CoreLocation
import Foundation
#if os(iOS)
import MapKit
#endif

enum PhoneLocationError: LocalizedError, Equatable {
    case permission, noFix

    var errorDescription: String? {
        switch self {
        case .permission: "当前位置无定位权限。可在系统设置中授权，或手动选择城市或区。"
        case .noFix: "暂时无法取得当前位置。可以重试，或手动选择城市或区。"
        }
    }
}

@MainActor
final class PhoneLocation: NSObject, CLLocationManagerDelegate {
    private var attemptID: UUID?
    private var manager: CLLocationManager?
    private var continuation: CheckedContinuation<CLLocation, Error>?
    private var requestingFix = false
    private var fixTimeout: Task<Void, Never>?
    private var geocoder: CLGeocoder?

    var canLocateInBackground: Bool {
        CLLocationManager().authorizationStatus == .authorizedAlways
    }

    var needsAuthorization: Bool {
        CLLocationManager().authorizationStatus == .notDetermined
    }

    var permissionDenied: Bool {
        Self.authorization(CLLocationManager().authorizationStatus) == .denied
    }

    func resolve(userInitiated: Bool, previous: WeatherCity?) async throws -> (place: WeatherCity, fix: LocationFix) {
        let id = UUID()
        attemptID = id
        defer { if attemptID == id { attemptID = nil } }

        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            let fix = try await requestFix(userInitiated: userInitiated)
            try Task.checkCancellation()
            guard attemptID == id else { throw CancellationError() }

            let metadata = LocationFix(timestamp: fix.timestamp, horizontalAccuracy: fix.horizontalAccuracy)
            let coordinate = Self.place(at: fix.coordinate, placemark: nil, previous: previous)
            if let previous, previous.name != "当前位置",
               previous.distance(to: coordinate) < LocationFix.movementThreshold {
                return (previous, metadata)
            }

            let geocoder = CLGeocoder()
            self.geocoder = geocoder
            let timeout = Task {
                do {
                    try await Task.sleep(for: .seconds(5))
                    geocoder.cancelGeocode()
                } catch {}
            }
            defer {
                timeout.cancel()
                if self.geocoder === geocoder { self.geocoder = nil }
            }
            let placemarks = try? await geocoder.reverseGeocodeLocation(fix, preferredLocale: Locale(identifier: "zh-Hans"))
            try Task.checkCancellation()
            guard attemptID == id else { throw CancellationError() }
            return (Self.place(at: fix.coordinate, placemark: placemarks?.first, previous: previous), metadata)
        } onCancel: {
            Task { @MainActor [weak self] in
                if self?.attemptID == id { self?.cancel() }
            }
        }
    }

    func cancel() {
        attemptID = nil
        finishFix(.failure(CancellationError()))
        geocoder?.cancelGeocode()
        geocoder = nil
    }

    private func requestFix(userInitiated: Bool) async throws -> CLLocation {
        try await withCheckedThrowingContinuation { continuation in
            let manager = CLLocationManager()
            manager.desiredAccuracy = kCLLocationAccuracyKilometer
            self.continuation = continuation
            self.manager = manager
            manager.delegate = self

            let access = Self.authorization(manager.authorizationStatus)
            switch access.action(userInitiated: userInitiated) {
            case .askPermission:
                setTimeout(for: manager, seconds: 30)
                manager.requestWhenInUseAuthorization()
            case .locate: startFix(with: manager)
            case .unavailable: finishFix(.failure(PhoneLocationError.permission))
            }
        }
    }

    private static func authorization(_ status: CLAuthorizationStatus) -> LocationAuthorization {
        switch status {
        case .notDetermined: .undetermined
        case .authorizedWhenInUse, .authorizedAlways: .allowed
        default: .denied
        }
    }

    private func startFix(with manager: CLLocationManager) {
        guard !requestingFix else { return }
        requestingFix = true
        setTimeout(for: manager, seconds: 15)
        manager.requestLocation()
    }

    private func setTimeout(for manager: CLLocationManager, seconds: Int) {
        fixTimeout?.cancel()
        fixTimeout = Task { [weak self, weak manager] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            guard let self, let manager, self.manager === manager else { return }
            finishFix(.failure(PhoneLocationError.noFix))
        }
    }

    private func finishFix(_ result: Result<CLLocation, Error>) {
        manager?.stopUpdatingLocation()
        manager?.delegate = nil
        manager = nil
        fixTimeout?.cancel()
        fixTimeout = nil
        requestingFix = false
        let waiting = continuation
        continuation = nil
        waiting?.resume(with: result)
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor [weak self] in
            guard let self, self.manager === manager else { return }
            switch manager.authorizationStatus {
            case .authorizedAlways, .authorizedWhenInUse: startFix(with: manager)
            case .denied, .restricted: finishFix(.failure(PhoneLocationError.permission))
            default: break
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor [weak self] in
            guard let self, self.manager === manager, self.requestingFix else { return }
            let now = Date.now
            if let fix = locations.last(where: {
                CLLocationCoordinate2DIsValid($0.coordinate)
                    && LocationFix(timestamp: $0.timestamp, horizontalAccuracy: $0.horizontalAccuracy).isReliable(at: now)
            }) {
                finishFix(.success(fix))
            } else {
                finishFix(.failure(PhoneLocationError.noFix))
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let code = (error as? CLError)?.code
        Task { @MainActor [weak self] in
            guard let self, self.manager === manager else { return }
            finishFix(.failure(code == .denied ? PhoneLocationError.permission : PhoneLocationError.noFix))
        }
    }

    #if os(iOS)
    static func searchPlaces(_ term: String) async throws -> [WeatherCity] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = term
        request.resultTypes = .address
        let result = try await MKLocalSearch(request: request).start()
        var ids: Set<Int> = []
        return result.mapItems.compactMap { item in
            let placemark = item.placemark
            guard placemark.thoroughfare == nil, CLLocationCoordinate2DIsValid(placemark.coordinate),
                  let name = item.name ?? placemark.locality ?? placemark.administrativeArea else { return nil }
            let coord = placemark.coordinate
            let id = WeatherCity.coordinateID(latitude: coord.latitude, longitude: coord.longitude, isCurrent: false)
            guard ids.insert(id).inserted else { return nil }

            let district = chineseDistrict(placemark)
            let city = cityName(placemark)
            let isDistrict = name == district || (placemark.isoCountryCode == "CN" && isChineseDistrict(name))
            let display = !isDistrict && name == placemark.locality ? (city ?? name) : name
            return WeatherCity(
                id: id, name: display, region: placemark.administrativeArea, country: placemark.country,
                latitude: coord.latitude, longitude: coord.longitude, parentCity: isDistrict ? city : nil,
                countryCode: placemark.isoCountryCode, timeZoneIdentifier: placemark.timeZone?.identifier
            )
        }
    }

    #endif

    private static func place(at coord: CLLocationCoordinate2D, placemark: CLPlacemark?, previous: WeatherCity?) -> WeatherCity {
        let id = WeatherCity.coordinateID(latitude: coord.latitude, longitude: coord.longitude, isCurrent: true)
        let nearby = previous?.id == id ? previous : nil
        let city = placemark.flatMap(cityName)
        let district = placemark.flatMap { chineseDistrict($0) ?? ($0.isoCountryCode == "CN" ? nil : $0.subLocality) }
        let name = district ?? city
        return WeatherCity(
            id: id, name: name ?? nearby?.name ?? "当前位置",
            region: placemark?.administrativeArea ?? nearby?.region, country: placemark?.country ?? nearby?.country,
            latitude: coord.latitude, longitude: coord.longitude,
            parentCity: name == nil ? nearby?.parentCity : (district == nil ? nil : city),
            countryCode: placemark?.isoCountryCode ?? nearby?.countryCode,
            timeZoneIdentifier: placemark?.timeZone?.identifier ?? nearby?.timeZoneIdentifier
        )
    }

    private static func cityName(_ placemark: CLPlacemark) -> String? {
        guard placemark.isoCountryCode == "CN" else {
            return placemark.locality ?? placemark.subAdministrativeArea ?? placemark.administrativeArea
        }
        let city = [placemark.locality, placemark.subAdministrativeArea, placemark.administrativeArea]
            .compactMap { $0 }.first { !isChineseDistrict($0) }
        guard let city else { return nil }
        return city.hasSuffix("市") ? String(city.dropLast()) : city
    }

    private static func chineseDistrict(_ placemark: CLPlacemark) -> String? {
        guard placemark.isoCountryCode == "CN" else { return nil }
        return [placemark.subLocality, placemark.locality, placemark.subAdministrativeArea]
            .compactMap { $0 }.first(where: isChineseDistrict)
    }

    private static func isChineseDistrict(_ name: String) -> Bool {
        name.hasSuffix("区") || name.hasSuffix("县") || name.hasSuffix("旗")
    }
}
