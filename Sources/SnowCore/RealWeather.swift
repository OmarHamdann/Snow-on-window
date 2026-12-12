import Foundation

/// A town the user chose, to show the weather it is really having.
///
/// The position is kept to one decimal place of a degree, about ten kilometres, and it is all
/// of the place that is ever sent anywhere: weather does not differ over less than that.
public struct WeatherPlace: Codable, Equatable, Sendable {
    public var name: String
    /// The state, province or region it is in, where the search gave one.
    public var region: String?
    public var country: String?
    public var latitude: Double
    public var longitude: Double

    public init(name: String, region: String? = nil, country: String? = nil, latitude: Double, longitude: Double) {
        self.name = name
        self.region = region
        self.country = country
        self.latitude = Self.rounded(min(max(latitude, -90), 90))
        self.longitude = Self.rounded(min(max(longitude, -180), 180))
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            name: try values.decode(String.self, forKey: .name),
            region: try values.decodeIfPresent(String.self, forKey: .region),
            country: try values.decodeIfPresent(String.self, forKey: .country),
            latitude: try values.decode(Double.self, forKey: .latitude),
            longitude: try values.decode(Double.self, forKey: .longitude)
        )
    }

    /// To one decimal place.
    public static func rounded(_ degrees: Double) -> Double {
        (degrees * 10).rounded() / 10
    }

    /// The name with enough after it to tell it from others of the same name: "Berlin, New
    /// Hampshire, United States". A region or country that only repeats the name is left out.
    public func label(separator: String = ", ") -> String {
        var parts = [name]
        for part in [region, country] {
            guard let part, !part.isEmpty, !parts.contains(part) else { continue }
            parts.append(part)
        }
        return parts.joined(separator: separator)
    }

    /// As text, to keep in the settings.
    public var encoded: String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(self)).flatMap { String(data: $0, encoding: .utf8) }
    }

    public init?(encoded: String) {
        guard let data = encoded.data(using: .utf8), !data.isEmpty,
              let place = try? JSONDecoder().decode(WeatherPlace.self, from: data),
              !place.name.isEmpty else { return nil }
        self = place
    }
}

/// What the weather service said about a place at one moment.
public struct WeatherReport: Equatable, Sendable {
    /// The kind of weather, as a number of the World Meteorological Organization's code.
    public var code: Int
    /// Degrees Celsius.
    public var temperature: Double
    /// Kilometres an hour.
    public var windSpeed: Double
    /// Where the wind blows from, in degrees clockwise from north.
    public var windDirection: Double
    /// Kilometres an hour.
    public var gusts: Double
    /// When the report is of.
    public var observed: Date?
    /// Today's sunrise and sunset at the place.
    public var sunrise: Date?
    public var sunset: Date?

    public init(
        code: Int, temperature: Double, windSpeed: Double = 0, windDirection: Double = 0, gusts: Double = 0,
        observed: Date? = nil, sunrise: Date? = nil, sunset: Date? = nil
    ) {
        self.code = code
        self.temperature = temperature
        self.windSpeed = windSpeed
        self.windDirection = windDirection
        self.gusts = gusts
        self.observed = observed
        self.sunrise = sunrise
        self.sunset = sunset
    }

    public var condition: WeatherCondition? { WeatherCondition(code: code) }

    /// When the sun rises and sets at the place, by the clock of this Mac: for a place far
    /// away that can be a sunrise late in the evening and a sunset in the morning. Nil where
    /// the report has no such times, or the sun does not properly rise or set that day.
    public func sunTimes(calendar: Calendar) -> SunTimes? {
        guard let sunrise, let sunset else { return nil }
        let length = sunset.timeIntervalSince(sunrise)
        guard length > 30 * 60, length < 23.5 * 3600 else { return nil }
        func minute(_ date: Date) -> Int {
            let parts = calendar.dateComponents([.hour, .minute], from: date)
            return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        }
        return SunTimes(rise: minute(sunrise), set: minute(sunset))
    }
}

/// The kinds of weather a report can name.
public enum WeatherCondition: String, CaseIterable, Sendable {
    case clear, mainlyClear, partlyCloudy, overcast
    case fog
    case drizzle, freezingDrizzle
    case lightRain, rain, heavyRain, freezingRain
    case lightSnow, snow, heavySnow, snowGrains
    case rainShowers, heavyRainShowers, snowShowers, heavySnowShowers
    case thunderstorm, thunderstormWithHail

    /// From a number of the World Meteorological Organization's weather code, as the service
    /// gives it. Nil for a number it does not use.
    public init?(code: Int) {
        switch code {
        case 0: self = .clear
        case 1: self = .mainlyClear
        case 2: self = .partlyCloudy
        case 3: self = .overcast
        case 45, 48: self = .fog
        case 51, 53, 55: self = .drizzle
        case 56, 57: self = .freezingDrizzle
        case 61: self = .lightRain
        case 63: self = .rain
        case 65: self = .heavyRain
        case 66, 67: self = .freezingRain
        case 71: self = .lightSnow
        case 73: self = .snow
        case 75: self = .heavySnow
        case 77: self = .snowGrains
        case 80, 81: self = .rainShowers
        case 82: self = .heavyRainShowers
        case 85: self = .snowShowers
        case 86: self = .heavySnowShowers
        case 95, 97: self = .thunderstorm
        case 96, 99: self = .thunderstormWithHail
        default: return nil
        }
    }
}

/// Turns a report of real weather into weather on the desktop.
public enum RealWeather {
    /// How long there is between one look at the weather and the next. The service works its
    /// answers out afresh every quarter of an hour, so looking more often would learn nothing.
    public static let interval: TimeInterval = 20 * 60

    /// How long to wait before trying again when a look has failed: two minutes after the
    /// first failure, twice as long after each further one, and never longer than the usual wait.
    public static func retryDelay(afterFailures failures: Int) -> TimeInterval {
        guard failures > 0 else { return interval }
        let delay = 120 * pow(2, Double(min(failures, 10) - 1))
        return min(delay, interval)
    }

    /// A wind of this many kilometres an hour, a near gale, is the wind setting at its hardest.
    public static let fullWind: Double = 50

    /// The wind setting for a real wind: how hard goes by its speed, and which way by whether
    /// it blows towards the east, to the right as a map has it, or towards the west.
    /// - Parameters:
    ///   - direction: Where it blows from, in degrees clockwise from north.
    ///   - before: The wind setting as it stands. A wind blowing almost due north or south is
    ///     neither way across the screen, and is left blowing the way it was.
    public static func wind(speed: Double, from direction: Double, before: Double) -> Double {
        let strength = min(max(speed, 0) / fullWind, 1)
        guard strength >= 0.04 else { return 0 }
        let eastward = -sin(direction * .pi / 180)
        let side: Double
        if abs(eastward) < 0.2, before != 0 {
            side = before < 0 ? -1 : 1
        } else {
            side = eastward < 0 ? -1 : 1
        }
        return side * (strength * 100).rounded() / 100
    }

    /// The whole number of degrees to show for a temperature, in Celsius or Fahrenheit. Just
    /// below freezing is nought, never "minus nought".
    public static func shownDegrees(celsius: Double, inFahrenheit: Bool) -> Int {
        let value = inFahrenheit ? celsius * 9 / 5 + 32 : celsius
        guard value.isFinite else { return 0 }
        return Int(value.rounded())
    }

    /// Whether the wind comes in gusts: they are strong, and well above the steady wind.
    public static func isGusty(speed: Double, gusts: Double) -> Bool {
        gusts >= 50 || (gusts >= 28 && gusts >= speed * 1.5)
    }

    /// What to show for a report: which weather, how much of it, and how the wind blows.
    /// Nil for a report whose kind of weather is not known, which changes nothing.
    /// - Parameter windBefore: The wind setting as it stands: see `wind(speed:from:before:)`.
    public static func recipe(for report: WeatherReport, windBefore: Double) -> WeatherScene.Recipe? {
        guard let condition = report.condition else { return nil }
        let wind = wind(speed: report.windSpeed, from: report.windDirection, before: windBefore)
        var gusts = isGusty(speed: report.windSpeed, gusts: report.gusts)

        let effect: EffectKind
        var intensity = 1.0
        var lightning: Bool?
        switch condition {
        case .clear, .mainlyClear:
            effect = .clear
        case .partlyCloudy:
            effect = .cloudy
            intensity = 0.4
        case .overcast:
            effect = .cloudy
            intensity = 1.6
        case .fog:
            effect = .fog
        case .drizzle:
            effect = .rain
            intensity = report.code == 51 ? 0.3 : report.code == 53 ? 0.4 : 0.55
            lightning = false
        case .freezingDrizzle:
            effect = .sleet
            intensity = report.code == 56 ? 0.4 : 0.6
        case .lightRain:
            effect = .rain
            intensity = 0.6
            lightning = false
        case .rain:
            effect = .rain
            intensity = 1
            lightning = false
        case .heavyRain:
            effect = .rain
            intensity = 1.6
            lightning = false
        case .freezingRain:
            effect = .sleet
            intensity = report.code == 66 ? 0.8 : 1.5
        case .lightSnow:
            effect = .snow
            intensity = 0.6
        case .snow:
            effect = .snow
            intensity = 1.1
        case .heavySnow:
            effect = .snow
            intensity = 1.8
        case .snowGrains:
            effect = .snow
            intensity = 0.4
        case .rainShowers:
            effect = .rain
            intensity = report.code == 80 ? 0.7 : 1.1
            lightning = false
        case .heavyRainShowers:
            effect = .rain
            intensity = 1.9
            lightning = false
        case .snowShowers:
            effect = .snow
            intensity = 0.8
        case .heavySnowShowers:
            effect = .snow
            intensity = 1.6
        case .thunderstorm:
            effect = .rain
            intensity = report.code == 97 ? 2 : 1.6
            lightning = true
            gusts = true
        case .thunderstormWithHail:
            effect = .hail
            intensity = report.code == 99 ? 1.8 : 1.2
            gusts = true
        }
        // How cold it is says what the snow is like: powder in a hard frost, wet near freezing.
        let snow = effect == .snow ? SnowCondition.falling(atCelsius: report.temperature) : nil
        return WeatherScene.Recipe(
            effect: effect, intensity: intensity, wind: wind, gusts: gusts, lightning: lightning, condition: snow
        )
    }
}

/// The public weather service that is asked: Open-Meteo. This is everything the app knows of
/// how to ask it and how to read what it says; the asking itself is done by the app.
public enum OpenMeteo {
    /// Where its credit, which has to be shown wherever its weather is, leads to.
    public static let creditAddress = "https://open-meteo.com/"

    public enum Failure: Error, Equatable {
        /// The answer was not what an answer looks like.
        case unreadable
        /// The service said no, and why.
        case refused(String)
    }

    /// The address that asks for the weather at a place now, and today's sunrise and sunset.
    /// The place's rounded position is the only thing in it that is the user's.
    public static func forecastURL(for place: WeatherPlace) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "api.open-meteo.com"
        components.path = "/v1/forecast"
        components.queryItems = [
            URLQueryItem(name: "latitude", value: degrees(place.latitude)),
            URLQueryItem(name: "longitude", value: degrees(place.longitude)),
            URLQueryItem(
                name: "current",
                value: "temperature_2m,weather_code,wind_speed_10m,wind_direction_10m,wind_gusts_10m"
            ),
            URLQueryItem(name: "daily", value: "sunrise,sunset"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "1"),
            URLQueryItem(name: "timeformat", value: "unixtime"),
        ]
        return components.url
    }

    /// The address that looks a place up by name. Nil for a name too short to look up.
    /// - Parameter language: The language to give the names in: "en" or "ar".
    public static func searchURL(name: String, language: String, count: Int = 6) -> URL? {
        let wanted = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        guard wanted.count >= 2 else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "geocoding-api.open-meteo.com"
        components.path = "/v1/search"
        components.queryItems = [
            URLQueryItem(name: "name", value: wanted),
            URLQueryItem(name: "count", value: String(min(max(count, 1), 20))),
            URLQueryItem(name: "language", value: language),
            URLQueryItem(name: "format", value: "json"),
        ]
        return components.url
    }

    /// One decimal place, with a point whatever the Mac's own way of writing numbers.
    private static func degrees(_ value: Double) -> String {
        String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    /// Reads the answer to a question about the weather.
    public static func report(from data: Data) throws -> WeatherReport {
        let answer = try object(from: data)
        guard let current = answer["current"] as? [String: Any],
              let code = number(current["weather_code"]),
              let temperature = number(current["temperature_2m"]) else { throw Failure.unreadable }
        let daily = answer["daily"] as? [String: Any]
        func first(_ key: String) -> Date? {
            guard let value = (daily?[key] as? [Any])?.first, let seconds = number(value), seconds > 0 else { return nil }
            return Date(timeIntervalSince1970: seconds)
        }
        return WeatherReport(
            code: Int(code), temperature: temperature,
            windSpeed: number(current["wind_speed_10m"]) ?? 0,
            windDirection: number(current["wind_direction_10m"]) ?? 0,
            gusts: number(current["wind_gusts_10m"]) ?? 0,
            observed: number(current["time"]).map { Date(timeIntervalSince1970: $0) },
            sunrise: first("sunrise"), sunset: first("sunset")
        )
    }

    /// Reads the answer to a search for a place. Nothing found is an empty list.
    public static func places(from data: Data) throws -> [WeatherPlace] {
        let answer = try object(from: data)
        guard let results = answer["results"] else { return [] }
        guard let list = results as? [[String: Any]] else { throw Failure.unreadable }
        return list.compactMap { entry in
            guard let name = entry["name"] as? String, !name.isEmpty,
                  let latitude = number(entry["latitude"]), let longitude = number(entry["longitude"]),
                  abs(latitude) <= 90, abs(longitude) <= 180 else { return nil }
            return WeatherPlace(
                name: name, region: entry["admin1"] as? String, country: entry["country"] as? String,
                latitude: latitude, longitude: longitude
            )
        }
    }

    private static func object(from data: Data) throws -> [String: Any] {
        guard let answer = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw Failure.unreadable
        }
        if answer["error"] as? Bool == true {
            throw Failure.refused(answer["reason"] as? String ?? "")
        }
        return answer
    }

    /// A number, however the answer wrote it. A true or false is not one.
    private static func number(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let value = number.doubleValue
        return value.isFinite ? value : nil
    }
}
