import Foundation
import CoreLocation

struct SolarPhotographySchedule {
    let locationName: String
    let date: Date
    let morningBlueHourStart: Date
    let sunrise: Date
    let morningGoldenEnd: Date
    let eveningGoldenStart: Date
    let sunset: Date
    let eveningBlueHourEnd: Date

    var nextHighlightLabel: String {
        let now = Date()
        if now < morningBlueHourStart { return "Sắp tới Giờ Xanh sáng (\(formatTime(morningBlueHourStart)))" }
        if now < sunrise { return "Đang trong Giờ Xanh sáng · Bình minh \(formatTime(sunrise))" }
        if now < morningGoldenEnd { return "Đang trong Giờ Vàng sáng (đến \(formatTime(morningGoldenEnd)))" }
        if now < eveningGoldenStart { return "Giờ Vàng chiều bắt đầu lúc \(formatTime(eveningGoldenStart))" }
        if now < sunset { return "Đang trong Giờ Vàng chiều · Hoàng hôn \(formatTime(sunset))" }
        if now < eveningBlueHourEnd { return "Đang trong Giờ Xanh tối (đến \(formatTime(eveningBlueHourEnd)))" }
        return "Chuẩn bị đón Giờ Xanh sáng ngày mai"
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
    let lat: Double
    let lon: Double

    static let presets: [VietnamCityPreset] = [
        VietnamCityPreset(id: "hanoi", name: "Hà Nội", lat: 21.0285, lon: 105.8542),
        VietnamCityPreset(id: "hcm", name: "TP. Hồ Chí Minh", lat: 10.8231, lon: 106.6297),
        VietnamCityPreset(id: "danang", name: "Đà Nẵng", lat: 16.0544, lon: 108.2022),
        VietnamCityPreset(id: "dalat", name: "Đà Lạt", lat: 11.9404, lon: 108.4583),
        VietnamCityPreset(id: "phuquoc", name: "Phú Quốc", lat: 10.2899, lon: 103.9840)
    ]
}

@MainActor
final class GoldenHourService: NSObject, ObservableObject {
    @Published var selectedCity: VietnamCityPreset = VietnamCityPreset.presets[0]
    @Published private(set) var schedule: SolarPhotographySchedule
    @Published private(set) var isUsingGPS: Bool = false

    private let locationManager = CLLocationManager()

    override init() {
        let def = VietnamCityPreset.presets[0]
        self.schedule = GoldenHourService.computeSchedule(for: Date(), lat: def.lat, lon: def.lon, name: def.name)
        super.init()
        locationManager.delegate = self
    }

    func selectCity(_ city: VietnamCityPreset) {
        selectedCity = city
        isUsingGPS = false
        schedule = GoldenHourService.computeSchedule(for: Date(), lat: city.lat, lon: city.lon, name: city.name)
    }

    func requestGPSLocation() {
        let status = locationManager.authorizationStatus
        if status == .notDetermined {
            locationManager.requestWhenInUseAuthorization()
        } else if status == .authorizedWhenInUse || status == .authorizedAlways {
            locationManager.requestLocation()
        }
    }

    /// Pure offline NOAA solar elevation calculation (no server required).
    static func computeSchedule(for date: Date, lat: Double, lon: Double, name: String) -> SolarPhotographySchedule {
        let cal = Calendar(identifier: .gregorian)
        let dayOfYear = Double(cal.ordinality(of: .day, in: .year, for: date) ?? 172)
        let startOfDay = cal.startOfDay(for: date)
        let tzHours = Double(TimeZone.current.secondsFromGMT(for: date)) / 3600.0

        // Fractional year gamma (radians)
        let gamma = 2.0 * .pi / 365.0 * (dayOfYear - 1.0)
        // Equation of time (minutes)
        let eqTime = 229.18 * (0.000075 + 0.001868 * cos(gamma) - 0.032077 * sin(gamma) - 0.014615 * cos(2 * gamma) - 0.040849 * sin(2 * gamma))
        // Solar declination (radians)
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

        return SolarPhotographySchedule(
            locationName: name,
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
        let lat = loc.coordinate.latitude
        let lon = loc.coordinate.longitude
        Task { @MainActor [weak self] in
            self?.isUsingGPS = true
            self?.schedule = GoldenHourService.computeSchedule(for: Date(), lat: lat, lon: lon, name: "Vị trí GPS của bạn")
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways {
            manager.requestLocation()
        }
    }
}
