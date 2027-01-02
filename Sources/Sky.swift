import AppKit
import Combine
import CoreLocation

/// Knows when the sun rises and what's falling from the sky, and picks the painting to match.
final class Sky: NSObject, CLLocationManagerDelegate {
    static let shared = Sky()
    enum Fall: Int { case none, rain, snow }
    private let manager = CLLocationManager()
    private var place: CLLocationCoordinate2D?
    private var sunrise: Date?, sunset: Date?
    private var falling = (kind: Fall.none, amount: 0.0)
    private var fetched = Date.distantPast
    private var bag = Set<AnyCancellable>()
    /// Runs once the location question has been answered.
    var settled: (() -> Void)?

    func start() {
        let s = Settings.shared, m = Music.shared
        Publishers.MergeMany(s.$painting.map { _ in }.eraseToAnyPublisher(), s.$weather.map { _ in }.eraseToAnyPublisher(),
                             s.$album.map { _ in }.eraseToAnyPublisher(), m.$art.map { _ in }.eraseToAnyPublisher(),
                             m.$track.map { $0?.playing }.removeDuplicates().map { _ in }.eraseToAnyPublisher())
            .debounce(for: .seconds(0.7), scheduler: RunLoop.main).sink { [weak self] in self?.hang() }.store(in: &bag)
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyThreeKilometers
    }

    func ask() {
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() } else { settled?(); settled = nil }
    }

    /// Called every few seconds. Looks at the weather every 20 minutes.
    func poll() {
        let s = Settings.shared
        guard s.wallpaper || s.widgets.contains(Widget.weather.rawValue) else { return }
        if s.wallpaper { hang() }
        guard Date().timeIntervalSince(fetched) > 1200 else { return }
        fetched = Date()
        if [.authorized, .authorizedAlways].contains(manager.authorizationStatus) { manager.requestLocation() } else { look() }
    }

    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        guard m.authorizationStatus != .notDetermined else { return }
        fetched = .distantPast
        settled?(); settled = nil
    }
    func locationManager(_ m: CLLocationManager, didUpdateLocations all: [CLLocation]) { place = all.last?.coordinate; look() }
    func locationManager(_ m: CLLocationManager, didFailWithError error: Error) { look() }

    /// Without a location this only learns New York's sunrise and sunset, never its rain.
    private func look() {
        let known = place != nil
        guard known || TimeZone.current.identifier == "America/New_York" else { return }
        let lat = String(format: "%.1f", place?.latitude ?? 40.7), lon = String(format: "%.1f", place?.longitude ?? -74.0)
        guard let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)&current=weather_code,temperature_2m&temperature_unit=\(Outside.american ? "fahrenheit" : "celsius")&daily=sunrise,sunset&timezone=auto&forecast_days=1&timeformat=unixtime") else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data, let sky = Self.read(data) else { return }
            DispatchQueue.main.async {
                self?.sunrise = sky.rise
                self?.sunset = sky.set
                self?.falling = known ? Self.fall(sky.code) : (.none, 0)
                Outside.shared.code = sky.code
                Outside.shared.degrees = known ? sky.degrees : nil
                if Settings.shared.wallpaper { self?.hang() }
            }
        }.resume()
    }

    static func read(_ data: Data) -> (rise: Date, set: Date, code: Int, degrees: Int?)? {
        guard let all = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let day = all["daily"] as? [String: Any], let rise = (day["sunrise"] as? [Double])?.first, let set = (day["sunset"] as? [Double])?.first,
              let now = all["current"] as? [String: Any], let code = now["weather_code"] as? Int else { return nil }
        return (Date(timeIntervalSince1970: rise), Date(timeIntervalSince1970: set), code, (now["temperature_2m"] as? Double).map { Int($0.rounded()) })
    }

    static func fall(_ code: Int) -> (kind: Fall, amount: Double) {
        switch code {
        case 51, 53, 56, 61, 66, 80: return (.rain, 0.45)
        case 55, 57, 63, 81: return (.rain, 0.7)
        case 65, 67, 82, 95...99: return (.rain, 1)
        case 71, 77, 85: return (.snow, 0.45)
        case 73: return (.snow, 0.7)
        case 75, 86: return (.snow, 1)
        default: return (.none, 0)
        }
    }

    static func phase(_ now: Date, _ rise: Date?, _ set: Date?) -> String {
        let midnight = Calendar.current.startOfDay(for: now)
        func today(_ d: Date?, _ hour: Double) -> Date {
            // Yesterday's times are still good to a minute or two.
            d.map { midnight.addingTimeInterval($0.timeIntervalSince(Calendar.current.startOfDay(for: $0))) } ?? midnight.addingTimeInterval(hour * 3600)
        }
        let up = today(rise, 6.8), down = today(set, 17.8)
        if now < up.addingTimeInterval(-2400) || now > down.addingTimeInterval(2700) { return "night" }
        if now < up.addingTimeInterval(7200) { return "dawn" }
        return now > down.addingTimeInterval(-4500) ? "sunset" : "day"
    }

    /// Puts up the right picture and weather. Does nothing when they're already up.
    private func hang() {
        let s = Settings.shared, m = Music.shared
        switch s.weather {
        case "rain": Painting.shared.air = (.rain, 0.8)
        case "snow": Painting.shared.air = (.snow, 0.8)
        case "off": Painting.shared.air = (.none, 0)
        default: Painting.shared.air = falling
        }
        if s.album, m.playing, let art = m.art { Painting.shared.want("album", art) }
        else { Painting.shared.want(s.painting == "auto" ? Self.phase(Date(), sunrise, sunset) : s.painting) }
        Dressing.shared.update()
        Beat.shared.update()
        Wallpaper.shared.refresh()
    }
}
