import AppKit
import CoreLocation
import MapKit
import SwiftUI

// MARK: - Weather (Open-Meteo)

struct WeatherSnapshot: Equatable {
    struct Hour: Equatable, Identifiable { let id: Date; let temp: Double; let code: Int; let isDay: Bool }
    struct Day: Equatable, Identifiable { let id: Date; let max: Double; let min: Double; let code: Int; let rain: Int }
    var place: String
    var temp: Double
    var feels: Double
    var code: Int
    var isDay: Bool
    var humidity: Int
    var wind: Double
    var sunrise: Date?
    var sunset: Date?
    var hours: [Hour]
    var days: [Day]
    // 予報地点のタイムゾーン（都市を指定したとき、時刻や曜日をその土地の時間で出す）
    var timeZone: TimeZone
}

@Observable
final class WeatherService: NSObject, CLLocationManagerDelegate {
    private(set) var snapshot: WeatherSnapshot?
    private(set) var status = loc("読み込み中…")

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var location: CLLocationManager?
    @ObservationIgnored private var place = ""

    func setActive(_ on: Bool) {
        timer?.invalidate()
        timer = nil
        guard on else { return }
        refresh()
        let t = Timer(timeInterval: 30 * 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        t.tolerance = 120
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func refresh() {
        let settings = DockSettings.shared
        if settings.useCurrentLocation {
            if location == nil {
                let m = CLLocationManager()
                m.delegate = self
                m.desiredAccuracy = kCLLocationAccuracyKilometer
                location = m
            }
            switch location!.authorizationStatus {
            case .notDetermined: location!.requestWhenInUseAuthorization()
            case .denied, .restricted:
                if settings.weatherCity.isEmpty {
                    status = loc("位置情報が許可されていません")
                } else {
                    Task { await self.load(city: settings.weatherCity) }
                }
            default: location!.requestLocation()
            }
        } else if !settings.weatherCity.isEmpty {
            Task { await self.load(city: settings.weatherCity) }
        } else {
            status = loc("設定で都市を指定してください")
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        Task { @MainActor in
            if let request = MKReverseGeocodingRequest(location: loc), let item = try? await request.mapItems.first {
                self.place = item.addressRepresentations?.cityName ?? item.name ?? ""
            }
            await self.load(lat: loc.coordinate.latitude, lon: loc.coordinate.longitude)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            let city = DockSettings.shared.weatherCity
            if !city.isEmpty { await self.load(city: city) } else { self.status = loc("現在地を取得できません") }
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            if manager.authorizationStatus == .authorizedAlways { manager.requestLocation() }
            else if manager.authorizationStatus == .denied { self.refresh() }
        }
    }

    private func load(city: String) async {
        var comps = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        let language = Bundle.main.preferredLocalizations.first == "ja" ? "ja" : "en"
        comps.queryItems = [.init(name: "name", value: city), .init(name: "count", value: "1"), .init(name: "language", value: language)]
        // URLComponents は「+」をエスケープしないため、空白として解釈されないようにする
        comps.percentEncodedQuery = comps.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        if let url = comps.url,
           let (data, _) = try? await URLSession.shared.data(from: url),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let first = (json["results"] as? [[String: Any]])?.first,
           let lat = first["latitude"] as? Double, let lon = first["longitude"] as? Double {
            place = first["name"] as? String ?? city
            await load(lat: lat, lon: lon)
            return
        }
        // Open-Meteo の検索は日本語の地名（「東京」など）を見つけられないため、macOS のジオコーディングで探し直す
        if let request = MKGeocodingRequest(addressString: city), let item = try? await request.mapItems.first {
            place = item.addressRepresentations?.cityName ?? item.name ?? city
            await load(lat: item.location.coordinate.latitude, lon: item.location.coordinate.longitude)
            return
        }
        status = loc("「%@」が見つかりません", city)
    }

    private func load(lat: Double, lon: Double) async {
        let unit = DockSettings.shared.temperatureUnit == .fahrenheit ? "fahrenheit" : "celsius"
        var comps = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        comps.queryItems = [
            .init(name: "latitude", value: String(format: "%.2f", lat)),
            .init(name: "longitude", value: String(format: "%.2f", lon)),
            .init(name: "current", value: "temperature_2m,apparent_temperature,weather_code,is_day,relative_humidity_2m,wind_speed_10m"),
            .init(name: "hourly", value: "temperature_2m,weather_code,is_day"),
            .init(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset,precipitation_probability_max"),
            .init(name: "timezone", value: "auto"),
            .init(name: "forecast_days", value: "7"),
            .init(name: "temperature_unit", value: unit),
        ]
        guard let url = comps.url,
              let (data, _) = try? await URLSession.shared.data(from: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let current = json["current"] as? [String: Any],
              let hourly = json["hourly"] as? [String: Any],
              let daily = json["daily"] as? [String: Any]
        else {
            status = loc("天気を取得できません")
            return
        }
        let offset = json["utc_offset_seconds"] as? Int ?? 0
        // 週の途中で夏時間が切り替わっても正しく読めるよう、固定の時差ではなく地点のタイムゾーンで解釈する
        let tz = (json["timezone"] as? String).flatMap(TimeZone.init(identifier:)) ?? TimeZone(secondsFromGMT: offset) ?? .current
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = tz
        f.dateFormat = "yyyy-MM-dd'T'HH:mm"
        let df = DateFormatter()
        df.locale = f.locale
        df.timeZone = f.timeZone
        df.dateFormat = "yyyy-MM-dd"

        func nums(_ d: [String: Any], _ k: String) -> [Double] { (d[k] as? [Any])?.map { ($0 as? NSNumber)?.doubleValue ?? 0 } ?? [] }
        func strs(_ d: [String: Any], _ k: String) -> [String] { d[k] as? [String] ?? [] }
        // 外部の JSON なので、配列の長さがそろっていない・値が大きすぎる場合でも落ちないようにする
        func int(_ v: Double?) -> Int { v.map { $0.isFinite && abs($0) < 1e9 ? Int($0) : 0 } ?? 0 }

        let now = Date()
        // 読めない時刻があっても他の配列と位置がずれないよう、compactMap ではなく位置を保ったまま読む
        let hTimes = strs(hourly, "time").map { f.date(from: $0) }
        let hTemps = nums(hourly, "temperature_2m"), hCodes = nums(hourly, "weather_code"), hDay = nums(hourly, "is_day")
        let hours = hTimes.indices.compactMap { i -> WeatherSnapshot.Hour? in
            guard let t = hTimes[i], t > now.addingTimeInterval(-3600), let temp = hTemps[safe: i] else { return nil }
            return WeatherSnapshot.Hour(id: t, temp: temp, code: int(hCodes[safe: i]), isDay: (hDay[safe: i] ?? 1) == 1)
        }.prefix(12)

        let dTimes = strs(daily, "time").map { df.date(from: $0) }
        let dMax = nums(daily, "temperature_2m_max"), dMin = nums(daily, "temperature_2m_min")
        let dCode = nums(daily, "weather_code"), dRain = nums(daily, "precipitation_probability_max")
        let days = dTimes.indices.compactMap { i -> WeatherSnapshot.Day? in
            guard let t = dTimes[i], let hi = dMax[safe: i], let lo = dMin[safe: i] else { return nil }
            return WeatherSnapshot.Day(id: t, max: hi, min: lo, code: int(dCode[safe: i]), rain: int(dRain[safe: i]))
        }
        let sunrise = strs(daily, "sunrise").first.flatMap(f.date)
        let sunset = strs(daily, "sunset").first.flatMap(f.date)

        func num(_ k: String) -> Double { (current[k] as? NSNumber)?.doubleValue ?? 0 }
        snapshot = WeatherSnapshot(
            place: place, temp: num("temperature_2m"), feels: num("apparent_temperature"),
            code: int(num("weather_code")), isDay: num("is_day") == 1,
            humidity: int(num("relative_humidity_2m")), wind: num("wind_speed_10m"),
            sunrise: sunrise, sunset: sunset, hours: Array(hours), days: days, timeZone: tz
        )
        status = ""
    }

    static func symbol(_ code: Int, day: Bool = true) -> String {
        switch code {
        case 0: day ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: day ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: "cloud.fill"
        case 45, 48: "cloud.fog.fill"
        case 51...57: "cloud.drizzle.fill"
        case 61, 63, 66: "cloud.rain.fill"
        case 65, 67: "cloud.heavyrain.fill"
        case 71...77, 85, 86: "cloud.snow.fill"
        case 80...82: day ? "cloud.sun.rain.fill" : "cloud.moon.rain.fill"
        case 95...99: "cloud.bolt.rain.fill"
        default: "cloud.fill"
        }
    }

    static func describe(_ code: Int) -> String {
        switch code {
        case 0: loc("快晴")
        case 1: loc("晴れ")
        case 2: loc("晴れ時々曇り")
        case 3: loc("曇り")
        case 45, 48: loc("霧")
        case 51...57: loc("霧雨")
        case 61, 63, 66: loc("雨")
        case 65, 67: loc("大雨")
        case 71...77: loc("雪")
        case 80...82: loc("にわか雨")
        case 85, 86: loc("にわか雪")
        case 95...99: loc("雷雨")
        default: "—"
        }
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
