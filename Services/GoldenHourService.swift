import Foundation
import CoreLocation

struct SolarPhotographySchedule {
    let locationName: String
    let regionSubtitle: String
    let coordinateText: String
    let date: Date
    let morningBlueHourStart: Date
    let sunrise: Date
    let morningGoldenEnd: Date
    let eveningGoldenStart: Date
    let sunset: Date
    let eveningBlueHourEnd: Date

    /// Clearly indicates which exact lighting zone the user is currently in right now!
    var currentLightingZoneTitle: String {
        let now = Date()
        if now >= morningBlueHourStart && now < sunrise {
            return "Giờ Xanh Sáng (Blue Hour)"
        } else if now >= sunrise && now < morningGoldenEnd {
            return "Giờ Vàng Sáng (Golden Hour)"
        } else if now >= morningGoldenEnd && now < eveningGoldenStart {
            return "Ban Ngày (Nắng Trực Tiếp)"
        } else if now >= eveningGoldenStart && now < sunset {
            return "Giờ Vàng Chiều (Golden Hour)"
        } else if now >= sunset && now < eveningBlueHourEnd {
            return "Giờ Xanh Tối (Blue Hour)"
        } else {
            return "Ban Đêm (Phố Đêm / Phơi Sáng)"
        }
    }

    var currentZoneHex: String {
        let now = Date()
        if (now >= morningBlueHourStart && now < sunrise) || (now >= sunset && now < eveningBlueHourEnd) {
            return "60A5FA" // Blue Hour
        } else if (now >= sunrise && now < morningGoldenEnd) || (now >= eveningGoldenStart && now < sunset) {
            return "F59E0B" // Golden Hour
        } else if now >= morningGoldenEnd && now < eveningGoldenStart {
            return "D6B779" // Daylight
        } else {
            return "A78BFA" // Night
        }
    }

    var nextHighlightLabel: String {
        let now = Date()
        if now < morningBlueHourStart { return "Sắp tới Giờ Xanh sáng lúc \(formatTime(morningBlueHourStart))" }
        if now < sunrise { return "Bình minh lên lúc \(formatTime(sunrise))" }
        if now < morningGoldenEnd { return "Ánh nắng vàng đẹp kéo dài đến \(formatTime(morningGoldenEnd))" }
        if now < eveningGoldenStart { return "Giờ Vàng chiều bắt đầu lúc \(formatTime(eveningGoldenStart))" }
        if now < sunset { return "Hoàng hôn buông lúc \(formatTime(sunset))" }
        if now < eveningBlueHourEnd { return "Giờ Xanh tối kéo dài đến \(formatTime(eveningBlueHourEnd))" }
        return "Ngày mai: Giờ Xanh sáng lúc \(formatTime(morningBlueHourStart))"
    }

    func formatTime(_ date: Date) -> String {
        let df = DateFormatter()
        df.dateFormat = "HH:mm"
        return df.string(from: date)
    }
}

struct VietnamCityPreset: Identifiable, Hashable {
    let id: String
    let name: String
    let region: String
    let lat: Double
    let lon: Double

    static let presets: [VietnamCityPreset] = [
        VietnamCityPreset(id: "hanoi", name: "Hà Nội", region: "Miền Bắc · Việt Nam", lat: 21.0285, lon: 105.8542),
        VietnamCityPreset(id: "hcm", name: "TP. Hồ Chí Minh", region: "Miền Nam · Việt Nam", lat: 10.8231, lon: 106.6297),
        VietnamCityPreset(id: "danang", name: "Đà Nẵng", region: "Miền Trung · Việt Nam", lat: 16.0544, lon: 108.2022),
        VietnamCityPreset(id: "dalat", name: "Đà Lạt", region: "Tây Nguyên · Lâm Đồng", lat: 11.9404, lon: 108.4583),
        VietnamCityPreset(id: "phuquoc", name: "Phú Quốc", region: "Kiên Giang · Biển Tây Nam", lat: 10.2899, lon: 103.9840)
    ]
}

@MainActor
final class GoldenHourService: NSObject, ObservableObject {
    @Published var selectedCity: VietnamCityPreset = VietnamCityPreset.presets[0]
    @Published private(set) var schedule: SolarPhotographySchedule
    @Published private(set) var isUsingGPS: Bool = false
    @Published private(set) var isLocating: Bool = false
    @Published private(set) var gpsErrorText: String? = nil

    private let locationManager = CLLocationManager()
    private let geocoder = CLGeocoder()

    override init() {
        let def = VietnamCityPreset.presets[0]
        self.schedule = GoldenHourService.computeSchedule(
            for: Date(), lat: def.lat, lon: def.lon,
            name: def.name, region: def.region
        )
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyKilometer

        // Auto-locate immediately if user already granted Location permission!
        let st = locationManager.authorizationStatus
        if st == .authorizedWhenInUse || st == .authorizedAlways {
            isLocating = true
            locationManager.requestLocation()
        }
    }

    func selectCity(_ city: VietnamCityPreset) {
        selectedCity = city
        isUsingGPS = false
        gpsErrorText = nil
        schedule = GoldenHourService.computeSchedule(
            for: Date(), lat: city.lat, lon: city.lon,
            name: city.name, region: city.region
        )
    }

    func requestGPSLocation() {
        gpsErrorText = nil
        let status = locationManager.authorizationStatus
        switch status {
        case .notDetermined:
            isLocating = true
            locationManager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            isLocating = true
            locationManager.requestLocation()
        case .denied, .restricted:
            gpsErrorText = "Bạn đã tắt quyền Định vị cho CamID. Bật lại trong Cài đặt iPhone."
        @unknown default:
            break
        }
    }

    private func handleResolvedLocation(_ location: CLLocation) {
        let lat = location.coordinate.latitude
        let lon = location.coordinate.longitude
        isUsingGPS = true
        isLocating = false
        gpsErrorText = nil

        // Update times immediately with coordinates, then enrich with exact Vietnamese district/city/province via CLGeocoder
        schedule = GoldenHourService.computeSchedule(
            for: Date(), lat: lat, lon: lon,
            name: "Đang nhận diện khu vực...",
            region: String(format: "%.3f°N, %.3f°E", lat, lon)
        )

        geocoder.cancelGeocode()
        geocoder.reverseGeocodeLocation(location, preferredLocale: Locale(identifier: "vi_VN")) { [weak self] placemarks, _ in
            let pm = placemarks?.first
            let sub = pm?.subLocality
            let city = pm?.locality ?? pm?.subAdministrativeArea
            let admin = pm?.administrativeArea
            let country = pm?.country

            let primaryParts = [sub, city].compactMap { $0 }.filter { !$0.isEmpty }
            let primaryName: String
            if !primaryParts.isEmpty {
                primaryName = primaryParts.joined(separator: ", ")
            } else if let admin, !admin.isEmpty {
                primaryName = admin
            } else {
                primaryName = "Vị trí hiện tại của bạn"
            }

            let regionParts = [admin, country].compactMap { $0 }.filter { !$0.isEmpty && !primaryName.contains($0) }
            let regionLine = regionParts.isEmpty ? "Vùng định vị GPS thực tế" : regionParts.joined(separator: " · ")

            Task { @MainActor [weak self] in
                guard let self, self.isUsingGPS else { return }
                self.schedule = GoldenHourService.computeSchedule(
                    for: Date(), lat: lat, lon: lon,
                    name: primaryName,
                    region: regionLine
                )
            }
        }
    }

    /// Pure offline NOAA solar elevation calculation (no server required).
    static func computeSchedule(for date: Date, lat: Double, lon: Double, name: String, region: String) -> SolarPhotographySchedule {
        let cal = Calendar(identifier: .gregorian)
        let dayOfYear = Double(cal.ordinality(of: .day, in: .year, for: date) ?? 172)
        let startOfDay = cal.startOfDay(for: date)
        let tzHours = Double(TimeZone.current.secondsFromGMT(for: date)) / 3600.0

        let gamma = 2.0 * .pi / 365.0 * (dayOfYear - 1.0)
        let eqTime = 229.18 * (0.000075 + 0.001868 * cos(gamma) - 0.032077 * sin(gamma) - 0.014615 * cos(2 * gamma) - 0.040849 * sin(2 * gamma))
        let decl = 0.006918 - 0.399912 * cos(gamma) + 0.070257 * sin(gamma) - 0.006758 * cos(2 * gamma) + 0.000907 * sin(2 * gamma) - 0.002697 * cos(3 * gamma) + 0.00148 * sin(3 * gamma)

        let latRad = lat * .pi / 180.0
        let solarNoonMinutes = 720.0 - 4.0 * lon - eqTime + tzHours * 60.0

        func minutesForElevation(_ elevationDeg: Double, isMorning: Bool) -> Double {
            let zenithRad = (90.0 - elevationDeg) * .pi / 180.0
            let cosHA = (cos(zenithRad) / (cos(latRad) * cos(decl))) - tan(latRad) * tan(decl)
            let clamped = max(-0.999, min(0.999, cosHA))
            let haDeg = acos(clamped) * 180.0 / .pi
            return isMorning ? (solarNoonMinutes - haDeg * 4.0) : (solarNoonMinutes + haDeg * 4.0)
        }

        func dateFromMinutes(_ mins: Double) -> Date {
            startOfDay.addingTimeInterval(mins * 60.0)
        }

        let latDir = lat >= 0 ? "N" : "S"
        let lonDir = lon >= 0 ? "E" : "W"
        let coordStr = String(format: "%.2f°%@ · %.2f°%@", abs(lat), latDir, abs(lon), lonDir)

        return SolarPhotographySchedule(
            locationName: name,
            regionSubtitle: region,
            coordinateText: coordStr,
            date: date,
            morningBlueHourStart: dateFromMinutes(minutesForElevation(-6.0, isMorning: true)),
            sunrise: dateFromMinutes(minutesForElevation(-0.833, isMorning: true)),
            morningGoldenEnd: dateFromMinutes(minutesForElevation(6.0, isMorning: true)),
            eveningGoldenStart: dateFromMinutes(minutesForElevation(6.0, isMorning: false)),
            sunset: dateFromMinutes(minutesForElevation(-0.833, isMorning: false)),
            eveningBlueHourEnd: dateFromMinutes(minutesForElevation(-6.0, isMorning: false))
        )
    }
}

extension GoldenHourService: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        Task { @MainActor [weak self] in
            self?.handleResolvedLocation(loc)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor [weak self] in
            self?.isLocating = false
            self?.gpsErrorText = "Không lấy được tín hiệu GPS lúc này. Hãy thử lại hoặc chọn thành phố."
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        if status == .authorizedWhenInUse || status == .authorizedAlways {
            Task { @MainActor [weak self] in
                self?.isLocating = true
                self?.locationManager.requestLocation()
            }
        }
    }
}
