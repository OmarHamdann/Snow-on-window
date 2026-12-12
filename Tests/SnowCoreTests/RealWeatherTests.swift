import CoreGraphics
import Foundation
import Testing
@testable import SnowCore

/// Answers the weather service really gave, on 11 December 2026, to questions about Berlin.
private enum Answers {
    static let forecast = #"""
    {"latitude":52.506966,"longitude":13.39165,"generationtime_ms":0.10502338409423828,"utc_offset_seconds":3600,"timezone":"Europe/Berlin","timezone_abbreviation":"GMT+1","elevation":43.0,"current_units":{"time":"unixtime","interval":"seconds","temperature_2m":"°C","weather_code":"wmo code","wind_speed_10m":"km/h","wind_direction_10m":"°","wind_gusts_10m":"km/h","is_day":""},"current":{"time":1796996700,"interval":900,"temperature_2m":2.8,"weather_code":3,"wind_speed_10m":12.4,"wind_direction_10m":292,"wind_gusts_10m":30.2,"is_day":1},"daily_units":{"time":"unixtime","sunrise":"unixtime","sunset":"unixtime"},"daily":{"time":[1796943600],"sunrise":[1796972805],"sunset":[1797000733]}}
    """#

    static let search = #"""
    {"results":[{"id":2950159,"name":"Berlin","latitude":52.52437,"longitude":13.41053,"elevation":74.0,"feature_code":"PPLC","country_code":"DE","admin1_id":2950157,"admin3_id":6547383,"admin4_id":6547539,"timezone":"Europe/Berlin","population":3426354,"postcodes":["10967","13347"],"country_id":2921044,"country":"Germany","admin1":"State of Berlin","admin3":"Berlin, Stadt","admin4":"Berlin"},{"id":5083330,"name":"Berlin","latitude":44.46867,"longitude":-71.18508,"elevation":311.0,"feature_code":"PPL","country_code":"US","admin1_id":5090174,"admin2_id":5084973,"admin3_id":5083340,"timezone":"America/New_York","population":9367,"postcodes":["03570"],"country_id":6252001,"country":"United States","admin1":"New Hampshire","admin2":"Coos","admin3":"City of Berlin"},{"id":4500771,"name":"Berlin","latitude":39.79123,"longitude":-74.92905,"elevation":50.0,"feature_code":"PPL","country_code":"US","admin1_id":5101760,"admin2_id":4501019,"admin3_id":4500776,"timezone":"America/New_York","population":7590,"postcodes":["08009"],"country_id":6252001,"country":"United States","admin1":"New Jersey","admin2":"Camden","admin3":"Borough of Berlin"}],"generationtime_ms":0.17309189}
    """#

    /// What a search answers when there is no such place.
    static let nothingFound = #"{"generationtime_ms":0.16582012}"#

    static func data(_ text: String) -> Data { Data(text.utf8) }
}

private func calendar(in zone: String) throws -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: zone))
    return calendar
}

@Suite("Real weather: the place")
struct WeatherPlaceTests {
    @Test func thePositionIsKeptToAboutTenKilometresAndNoFiner() {
        let place = WeatherPlace(name: "Berlin", latitude: 52.52437, longitude: 13.41053)
        #expect(place.latitude == 52.5)
        #expect(place.longitude == 13.4)
        #expect(WeatherPlace.rounded(-33.86785) == -33.9)
        #expect(WeatherPlace.rounded(0.04) == 0)
        // Nonsense is brought back onto the globe.
        let off = WeatherPlace(name: "Nowhere", latitude: 123, longitude: -500)
        #expect(off.latitude == 90)
        #expect(off.longitude == -180)
    }

    @Test func aPlaceIsNamedWithEnoughToTellItFromItsNamesakes() {
        let german = WeatherPlace(name: "Berlin", region: "State of Berlin", country: "Germany", latitude: 52.5, longitude: 13.4)
        let american = WeatherPlace(name: "Berlin", region: "New Hampshire", country: "United States", latitude: 44.5, longitude: -71.2)
        #expect(german.label() == "Berlin, State of Berlin, Germany")
        #expect(american.label() == "Berlin, New Hampshire, United States")
        #expect(german.label() != american.label())
        // What only says the name again is left out, and so is what is missing.
        let city = WeatherPlace(name: "Singapore", region: "", country: "Singapore", latitude: 1.3, longitude: 103.9)
        #expect(city.label() == "Singapore")
        let bare = WeatherPlace(name: "Somewhere", latitude: 10, longitude: 10)
        #expect(bare.label() == "Somewhere")
        #expect(german.label(separator: "، ") == "Berlin، State of Berlin، Germany")
    }

    @Test func aPlaceComesBackFromTheSettingsAsItWentIn() throws {
        let place = WeatherPlace(name: "عمّان", region: "Amman", country: "الأردن", latitude: 31.95522, longitude: 35.94503)
        let text = try #require(place.encoded)
        #expect(WeatherPlace(encoded: text) == place)
        // And what is not a place is no place.
        #expect(WeatherPlace(encoded: "") == nil)
        #expect(WeatherPlace(encoded: "Berlin") == nil)
        #expect(WeatherPlace(encoded: #"{"name":"","latitude":1,"longitude":2}"#) == nil)
        #expect(WeatherPlace(encoded: #"{"name":"X"}"#) == nil)
        // A position written finer than is kept, by hand perhaps, is rounded on the way in.
        let fine = try #require(WeatherPlace(encoded: #"{"name":"X","latitude":52.52437,"longitude":13.41053}"#))
        #expect(fine.latitude == 52.5)
        #expect(fine.longitude == 13.4)
    }
}

@Suite("Real weather: what a report shows")
struct RealWeatherRecipeTests {
    /// Every number the service's documentation lists.
    static let codes = [0, 1, 2, 3, 45, 48, 51, 53, 55, 56, 57, 61, 63, 65, 66, 67, 71, 73, 75, 77, 80, 81, 82, 85, 86, 95, 96, 97, 99]

    private func recipe(_ code: Int, wind: Double = 0, from direction: Double = 270, gusts: Double = 0) -> WeatherScene.Recipe? {
        RealWeather.recipe(
            for: WeatherReport(code: code, temperature: 5, windSpeed: wind, windDirection: direction, gusts: gusts),
            windBefore: 0
        )
    }

    @Test func everyKindOfWeatherTheServiceNamesIsKnown() {
        for code in Self.codes {
            #expect(WeatherCondition(code: code) != nil, "\(code)")
            #expect(recipe(code) != nil, "\(code)")
        }
        // And every kind the app has a name for is one the service can say.
        let reachable = Set(Self.codes.compactMap { WeatherCondition(code: $0) })
        #expect(reachable.count == WeatherCondition.allCases.count)
    }

    @Test func aNumberTheServiceDoesNotUseChangesNothing() {
        for code in [-1, 4, 10, 50, 60, 70, 79, 90, 98, 100, 1000] {
            #expect(WeatherCondition(code: code) == nil, "\(code)")
            #expect(recipe(code) == nil, "\(code)")
        }
    }

    @Test func eachKindOfWeatherIsShownAsTheNearestThingTheAppHas() {
        for code in [0, 1] { #expect(recipe(code)?.effect == .clear, "\(code)") }
        // Cloud is shown as cloud: a little of it when the sky is partly cloudy, a sky full when overcast.
        for code in [2, 3] { #expect(recipe(code)?.effect == .cloudy, "\(code)") }
        #expect((recipe(2)?.intensity ?? 9) < (recipe(3)?.intensity ?? 0))
        for code in [45, 48] { #expect(recipe(code)?.effect == .fog, "\(code)") }
        for code in [51, 53, 55, 61, 63, 65, 80, 81, 82, 95, 97] {
            #expect(recipe(code)?.effect == .rain, "\(code)")
        }
        // Rain that freezes as it falls is the nearest thing there is to sleet.
        for code in [56, 57, 66, 67] { #expect(recipe(code)?.effect == .sleet, "\(code)") }
        #expect((recipe(56)?.intensity ?? 9) < (recipe(57)?.intensity ?? 0))
        #expect((recipe(66)?.intensity ?? 9) < (recipe(67)?.intensity ?? 0))
        for code in [71, 73, 75, 77, 85, 86] { #expect(recipe(code)?.effect == .snow, "\(code)") }
        for code in [96, 99] { #expect(recipe(code)?.effect == .hail, "\(code)") }
    }

    @Test func heavierWeatherIsMoreOfIt() throws {
        func intensity(_ code: Int) throws -> Double { try #require(recipe(code)).intensity }
        // Drizzle, then rain, each from light to heavy.
        let drizzle = try [51, 53, 55].map(intensity)
        #expect(drizzle == drizzle.sorted() && Set(drizzle).count == 3)
        let rain = try [61, 63, 65].map(intensity)
        #expect(rain == rain.sorted() && Set(rain).count == 3)
        #expect(try intensity(55) < intensity(63))
        let showers = try [80, 81, 82].map(intensity)
        #expect(showers == showers.sorted() && Set(showers).count == 3)
        let snow = try [77, 71, 73, 75].map(intensity)
        #expect(snow == snow.sorted() && Set(snow).count == 4)
        #expect(try intensity(85) < intensity(86))
        #expect(try intensity(95) < intensity(97))
        #expect(try intensity(96) < intensity(99))
        // All of it within what the Intensity slider can show.
        for code in Self.codes {
            #expect(Settings.intensityRange.contains(try intensity(code)), "\(code)")
        }
    }

    @Test func onlyAThunderstormBringsLightning() {
        for code in Self.codes {
            let recipe = recipe(code)
            switch code {
            case 95, 97:
                #expect(recipe?.lightning == true, "\(code)")
                // A storm is gusty whatever the wind was measured at.
                #expect(recipe?.gusts == true, "\(code)")
            case 96, 99:
                #expect(recipe?.gusts == true, "\(code)")
            default:
                // Rain without thunder says so; weather that is not rain leaves the choice alone.
                #expect(recipe?.lightning == (recipe?.effect == .rain ? false : nil), "\(code)")
            }
        }
    }

    @Test func theWindBlowsTheWayItReallyBlowsAndAsHard() {
        // From the west it blows to the east: to the right, as a map has it.
        #expect(RealWeather.wind(speed: 25, from: 270, before: 0) == 0.5)
        #expect(RealWeather.wind(speed: 25, from: 90, before: 0) == -0.5)
        #expect(RealWeather.wind(speed: 10, from: 225, before: 0) == 0.2)
        #expect(RealWeather.wind(speed: 10, from: 135, before: 0) == -0.2)
        // A near gale is the setting at its hardest, and so is anything above it.
        #expect(RealWeather.wind(speed: 50, from: 270, before: 0) == 1)
        #expect(RealWeather.wind(speed: 120, from: 90, before: 0) == -1)
        // Hardly any wind is none.
        #expect(RealWeather.wind(speed: 1.5, from: 270, before: 0.6) == 0)
        #expect(RealWeather.wind(speed: 0, from: 0, before: -0.3) == 0)
        #expect(RealWeather.wind(speed: -5, from: 0, before: 0) == 0)
    }

    @Test func aWindFromDueNorthOrSouthKeepsBlowingTheWayItWas() {
        // It is neither way across the screen, and must not flip from side to side as it veers
        // a degree or two.
        for direction in [355.0, 0, 5, 175, 180, 185] {
            #expect(RealWeather.wind(speed: 20, from: direction, before: 0.3) == 0.4, "\(direction)")
            #expect(RealWeather.wind(speed: 20, from: direction, before: -0.3) == -0.4, "\(direction)")
        }
        // With no wind before to go by, it still blows as hard as it does.
        #expect(abs(RealWeather.wind(speed: 20, from: 0, before: 0)) == 0.4)
        // Once it has clearly come round, it changes sides.
        #expect(RealWeather.wind(speed: 20, from: 60, before: 0.3) == -0.4)
        #expect(RealWeather.wind(speed: 20, from: 300, before: -0.3) == 0.4)
    }

    @Test func gustsAreStrongAndWellAboveTheSteadyWind() {
        #expect(RealWeather.isGusty(speed: 12.4, gusts: 30.2))
        #expect(!RealWeather.isGusty(speed: 12, gusts: 20))
        #expect(!RealWeather.isGusty(speed: 30, gusts: 36))
        #expect(RealWeather.isGusty(speed: 45, gusts: 55))
        #expect(!RealWeather.isGusty(speed: 0, gusts: 0))
        #expect(recipe(3, wind: 12.4, gusts: 30.2)?.gusts == true)
        #expect(recipe(3, wind: 12, gusts: 15)?.gusts == false)
    }

    @Test func itLooksEveryTwentyMinutesAndSoonerAfterAFailure() {
        #expect(RealWeather.interval == 1200)
        #expect(WeatherRhythm.real.interval == RealWeather.interval)
        #expect(RealWeather.retryDelay(afterFailures: 0) == RealWeather.interval)
        #expect(RealWeather.retryDelay(afterFailures: 1) == 120)
        #expect(RealWeather.retryDelay(afterFailures: 2) == 240)
        #expect(RealWeather.retryDelay(afterFailures: 3) == 480)
        #expect(RealWeather.retryDelay(afterFailures: 4) == 960)
        // Never longer than the usual wait, however long the service has been away.
        for failures in 5...40 {
            #expect(RealWeather.retryDelay(afterFailures: failures) == RealWeather.interval)
        }
        // Well inside what the service allows a free user: ten thousand questions a day.
        #expect(86_400 / RealWeather.interval < 100)
        #expect(86_400 / RealWeather.retryDelay(afterFailures: 1) < 1000)
    }

    @Test func realWeatherIsNotOneOfTheScenesTheForecasterPicks() {
        var generator = SeededGenerator(seed: 7)
        let picked = WeatherForecaster.next(
            rhythm: .real, current: nil, month: 1, hour: 12, southern: false, using: &generator
        )
        #expect(picked == nil)
    }
}

@Suite("Real weather: how cold it is says what the snow is like")
struct RealSnowConditionTests {
    private func recipe(code: Int, temperature: Double) -> WeatherScene.Recipe? {
        RealWeather.recipe(for: WeatherReport(code: code, temperature: temperature), windBefore: 0)
    }

    @Test func snowIsPowderInAHardFrostAndWetNearFreezing() {
        for code in [71, 73, 75, 77, 85, 86] {
            #expect(recipe(code: code, temperature: -12)?.effect == .snow)
            #expect(recipe(code: code, temperature: -12)?.condition == .powder)
            #expect(recipe(code: code, temperature: -3)?.condition == .ordinary)
            #expect(recipe(code: code, temperature: 0.5)?.condition == .wet)
        }
    }

    @Test func weatherThatIsNotSnowHasNothingToSayAboutIt() {
        // Rain, freezing rain (which is shown as sleet), overcast, and a clear sky.
        for code in [63, 66, 3, 0] {
            #expect(recipe(code: code, temperature: -10)?.condition == nil)
            #expect(recipe(code: code, temperature: 5)?.condition == nil)
        }
        #expect(recipe(code: 66, temperature: -1)?.effect == .sleet)
    }
}

@Suite("Real weather: asking the service and reading its answers")
struct OpenMeteoTests {
    private func items(_ url: URL) -> [String: String] {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
    }

    @Test func theQuestionAboutTheWeatherCarriesTheRoundedPositionAndNothingElseOfTheUsers() throws {
        let place = WeatherPlace(name: "Berlin", region: "State of Berlin", country: "Germany", latitude: 52.52437, longitude: 13.41053)
        let url = try #require(OpenMeteo.forecastURL(for: place))
        #expect(url.scheme == "https")
        #expect(url.host == "api.open-meteo.com")
        #expect(url.path == "/v1/forecast")
        let sent = items(url)
        #expect(sent["latitude"] == "52.5")
        #expect(sent["longitude"] == "13.4")
        #expect(sent["current"] == "temperature_2m,weather_code,wind_speed_10m,wind_direction_10m,wind_gusts_10m")
        #expect(sent["daily"] == "sunrise,sunset")
        #expect(sent["timezone"] == "auto")
        #expect(sent["forecast_days"] == "1")
        #expect(sent["timeformat"] == "unixtime")
        #expect(sent.count == 7)
        // Not the name, and not the position any finer than it is kept.
        let whole = url.absoluteString
        #expect(!whole.contains("Berlin"))
        #expect(!whole.contains("Germany"))
        #expect(!whole.contains("52.52"))
        #expect(!whole.contains("13.41"))
    }

    @Test func positionsSouthAndWestAreWrittenWithAMinusAndAPoint() throws {
        let place = WeatherPlace(name: "Somewhere", latitude: -33.86785, longitude: -70.64827)
        let sent = items(try #require(OpenMeteo.forecastURL(for: place)))
        #expect(sent["latitude"] == "-33.9")
        #expect(sent["longitude"] == "-70.6")
        let equator = WeatherPlace(name: "Null Island", latitude: 0, longitude: 0)
        let zero = items(try #require(OpenMeteo.forecastURL(for: equator)))
        #expect(zero["latitude"] == "0.0")
        #expect(zero["longitude"] == "0.0")
    }

    @Test func aSearchSendsTheNameTypedAndTheLanguageToAnswerIn() throws {
        let url = try #require(OpenMeteo.searchURL(name: "  New York  ", language: "en"))
        #expect(url.scheme == "https")
        #expect(url.host == "geocoding-api.open-meteo.com")
        #expect(url.path == "/v1/search")
        let sent = items(url)
        #expect(sent["name"] == "New York")
        #expect(sent["language"] == "en")
        #expect(sent["format"] == "json")
        #expect(sent["count"] == "6")
        #expect(sent.count == 4)
        // A name in Arabic goes as it is.
        let arabic = try #require(OpenMeteo.searchURL(name: "عمّان", language: "ar"))
        #expect(items(arabic)["name"] == "عمّان")
        #expect(items(arabic)["language"] == "ar")
    }

    @Test func aNameTooShortToLookUpIsNotSentAtAll() throws {
        #expect(OpenMeteo.searchURL(name: "", language: "en") == nil)
        #expect(OpenMeteo.searchURL(name: "   ", language: "en") == nil)
        #expect(OpenMeteo.searchURL(name: " a ", language: "en") == nil)
        #expect(OpenMeteo.searchURL(name: "Ur", language: "en") != nil)
        // Something very long is cut short, and a silly count is brought into reason.
        let long = try #require(OpenMeteo.searchURL(name: String(repeating: "x", count: 500), language: "en", count: 9999))
        #expect(items(long)["name"]?.count == 80)
        #expect(items(long)["count"] == "20")
    }

    @Test func aRealAnswerAboutTheWeatherIsRead() throws {
        let report = try OpenMeteo.report(from: Answers.data(Answers.forecast))
        #expect(report.code == 3)
        #expect(report.condition == .overcast)
        #expect(abs(report.temperature - 2.8) < 0.001)
        #expect(abs(report.windSpeed - 12.4) < 0.001)
        #expect(report.windDirection == 292)
        #expect(abs(report.gusts - 30.2) < 0.001)
        #expect(report.observed == Date(timeIntervalSince1970: 1_796_996_700))
        #expect(report.sunrise == Date(timeIntervalSince1970: 1_796_972_805))
        #expect(report.sunset == Date(timeIntervalSince1970: 1_797_000_733))

        // Overcast with a gusty breeze out of the west-north-west.
        let recipe = try #require(RealWeather.recipe(for: report, windBefore: 0))
        #expect(recipe.effect == .cloudy)
        #expect(Clouds.cover(for: recipe.effect, intensity: recipe.intensity).amount > 0.9)
        #expect(recipe.wind == 0.25)
        #expect(recipe.gusts)
        #expect(recipe.lightning == nil)
    }

    @Test func sunriseAndSunsetAreToldByTheClockOfTheMac() throws {
        let report = try OpenMeteo.report(from: Answers.data(Answers.forecast))
        // In Berlin itself: up at 8:06, down at 15:52, as December has it there.
        let berlin = try #require(report.sunTimes(calendar: try calendar(in: "Europe/Berlin")))
        #expect(berlin == SunTimes(rise: 8 * 60 + 6, set: 15 * 60 + 52))
        // Seen from two hours further east, the same sunrise is at 10:06 by the clock.
        let amman = try #require(report.sunTimes(calendar: try calendar(in: "Asia/Riyadh")))
        #expect(amman == SunTimes(rise: 10 * 60 + 6, set: 17 * 60 + 52))
        // And from the other side of the world it comes up in the evening and goes down
        // before dawn.
        let auckland = try #require(report.sunTimes(calendar: try calendar(in: "Pacific/Auckland")))
        #expect(auckland.rise > auckland.set)
        #expect(auckland == SunTimes(rise: 20 * 60 + 6, set: 3 * 60 + 52))
        // Ten at night in Auckland is ten in the morning in Berlin: day there.
        #expect(DayPart.at(minute: 22 * 60, sun: auckland) == .day)
        // Five in the morning in Auckland is five in the afternoon in Berlin: dark there.
        #expect(DayPart.at(minute: 5 * 60, sun: auckland) == .night)
        #expect(DayPart.at(minute: 20 * 60, sun: auckland) == .dawn)
        #expect(DayPart.at(minute: 4 * 60, sun: auckland) == .dusk)
        #expect(DayPart.at(minute: 0, sun: auckland) == .day)
        #expect(DayPart.at(minute: 12 * 60, sun: auckland) == .night)
    }

    @Test func aDayWithoutAProperSunriseOrSunsetHasNoSunTimes() throws {
        let zone = try calendar(in: "UTC")
        var report = WeatherReport(code: 0, temperature: -20)
        #expect(report.sunTimes(calendar: zone) == nil)
        // Polar night: the service gives the same moment for both.
        report.sunrise = Date(timeIntervalSince1970: 1_796_972_805)
        report.sunset = report.sunrise
        #expect(report.sunTimes(calendar: zone) == nil)
        // Midnight sun: up all but a moment.
        report.sunset = report.sunrise?.addingTimeInterval(23.9 * 3600)
        #expect(report.sunTimes(calendar: zone) == nil)
        report.sunset = report.sunrise?.addingTimeInterval(8 * 3600)
        #expect(report.sunTimes(calendar: zone) != nil)
    }

    @Test func anAnswerWithoutSunTimesOrWindIsStillAReport() throws {
        let report = try OpenMeteo.report(from: Answers.data(#"{"current":{"temperature_2m":-3,"weather_code":71}}"#))
        #expect(report.code == 71)
        #expect(report.temperature == -3)
        #expect(report.windSpeed == 0)
        #expect(report.sunrise == nil)
        #expect(report.observed == nil)
        #expect(RealWeather.recipe(for: report, windBefore: 0.4)?.wind == 0)
    }

    @Test func whatIsNotAnAnswerIsNotRead() {
        #expect(throws: OpenMeteo.Failure.unreadable) { try OpenMeteo.report(from: Data()) }
        #expect(throws: OpenMeteo.Failure.unreadable) { try OpenMeteo.report(from: Answers.data("<html>Sign in to the hotel Wi-Fi</html>")) }
        #expect(throws: OpenMeteo.Failure.unreadable) { try OpenMeteo.report(from: Answers.data("[1,2,3]")) }
        #expect(throws: OpenMeteo.Failure.unreadable) { try OpenMeteo.report(from: Answers.data(#"{"latitude":52.5}"#)) }
        #expect(throws: OpenMeteo.Failure.unreadable) {
            try OpenMeteo.report(from: Answers.data(#"{"current":{"temperature_2m":2,"weather_code":"rain"}}"#))
        }
        #expect(throws: OpenMeteo.Failure.unreadable) {
            try OpenMeteo.report(from: Answers.data(#"{"current":{"temperature_2m":2,"weather_code":true}}"#))
        }
        // The service saying no, in its own words.
        let refusal = #"{"error":true,"reason":"Latitude must be in range of -90 to 90. Given: 123.0."}"#
        #expect(throws: OpenMeteo.Failure.refused("Latitude must be in range of -90 to 90. Given: 123.0.")) {
            try OpenMeteo.report(from: Answers.data(refusal))
        }
        #expect(throws: OpenMeteo.Failure.refused("Parameter count must be between 1 and 100.")) {
            try OpenMeteo.places(from: Answers.data(#"{"error":true,"reason":"Parameter count must be between 1 and 100."}"#))
        }
    }

    @Test func aRealAnswerToASearchIsRead() throws {
        let places = try OpenMeteo.places(from: Answers.data(Answers.search))
        #expect(places.count == 3)
        #expect(places[0].label() == "Berlin, State of Berlin, Germany")
        #expect(places[1].label() == "Berlin, New Hampshire, United States")
        #expect(places[2].label() == "Berlin, New Jersey, United States")
        // Each is kept at its rounded position from the start.
        #expect(places[0].latitude == 52.5)
        #expect(places[0].longitude == 13.4)
        #expect(places[1].latitude == 44.5)
        #expect(places[1].longitude == -71.2)
    }

    @Test func nothingFoundIsAnEmptyListAndNotAFailure() throws {
        #expect(try OpenMeteo.places(from: Answers.data(Answers.nothingFound)).isEmpty)
        #expect(try OpenMeteo.places(from: Answers.data(#"{"results":[]}"#)).isEmpty)
        // An entry with no name or no position is passed over.
        let ragged = #"{"results":[{"name":"A"},{"latitude":1,"longitude":2},{"name":"B","latitude":10.26,"longitude":20.24},{"name":"C","latitude":500,"longitude":2}]}"#
        let places = try OpenMeteo.places(from: Answers.data(ragged))
        #expect(places.count == 1)
        #expect(places.first?.name == "B")
        #expect(places.first?.latitude == 10.3)
        #expect(throws: OpenMeteo.Failure.unreadable) { try OpenMeteo.places(from: Answers.data(#"{"results":"none"}"#)) }
        #expect(throws: OpenMeteo.Failure.unreadable) { try OpenMeteo.places(from: Answers.data("not json")) }
    }

    @Test func theCreditLeadsToTheServicesOwnAddress() {
        #expect(OpenMeteo.creditAddress == "https://open-meteo.com/")
        #expect(URL(string: OpenMeteo.creditAddress)?.host == "open-meteo.com")
    }

    @Test func degreesAreShownWholeInEitherScale() {
        #expect(RealWeather.shownDegrees(celsius: 2.8, inFahrenheit: false) == 3)
        #expect(RealWeather.shownDegrees(celsius: 2.8, inFahrenheit: true) == 37)
        #expect(RealWeather.shownDegrees(celsius: 0, inFahrenheit: true) == 32)
        #expect(RealWeather.shownDegrees(celsius: -40, inFahrenheit: true) == -40)
        #expect(RealWeather.shownDegrees(celsius: 37.8, inFahrenheit: true) == 100)
        #expect(RealWeather.shownDegrees(celsius: -12.6, inFahrenheit: false) == -13)
        // Just below freezing is nought, with no minus sign in front of it.
        let justBelow = RealWeather.shownDegrees(celsius: -0.3, inFahrenheit: false)
        #expect(justBelow == 0)
        #expect("\(justBelow)" == "0")
        #expect(RealWeather.shownDegrees(celsius: .nan, inFahrenheit: false) == 0)
    }
}

@Suite("Day and night for a place far away")
struct FarAwaySunTests {
    @Test func whereTheSunRisesBeforeItSetsNothingHasChanged() {
        let sun = SunTimes(rise: 7 * 60 + 30, set: 17 * 60)
        #expect(DayPart.at(minute: 3 * 60, sun: sun) == .night)
        #expect(DayPart.at(minute: 7 * 60 + 30, sun: sun) == .dawn)
        #expect(DayPart.at(minute: 7 * 60 + 30 + DayPart.twilight, sun: sun) == .dawn)
        #expect(DayPart.at(minute: 7 * 60 + 31 + DayPart.twilight, sun: sun) == .day)
        #expect(DayPart.at(minute: 12 * 60, sun: sun) == .day)
        #expect(DayPart.at(minute: 17 * 60 - DayPart.twilight, sun: sun) == .dusk)
        #expect(DayPart.at(minute: 17 * 60 + DayPart.twilight + 1, sun: sun) == .night)
        #expect(DayPart.at(minute: 23 * 60 + 59, sun: sun) == .night)
    }

    @Test func twilightReachesAcrossMidnight() {
        // The sun of a town to the east comes up at ten past midnight by this Mac's clock.
        let sun = SunTimes(rise: 10, set: 9 * 60)
        #expect(DayPart.at(minute: 23 * 60 + 45, sun: sun) == .dawn)
        #expect(DayPart.at(minute: 0, sun: sun) == .dawn)
        #expect(DayPart.at(minute: 50, sun: sun) == .dawn)
        #expect(DayPart.at(minute: 51, sun: sun) == .day)
        #expect(DayPart.at(minute: 23 * 60, sun: sun) == .night)
    }

    @Test func everyMinuteOfTheDayIsOnePartAndTheDayIsAsLongAsItShouldBe() {
        // Up at 20:06, down at 03:52: seven and three quarter hours of sun, across midnight.
        let sun = SunTimes(rise: 20 * 60 + 6, set: 3 * 60 + 52)
        var counts: [DayPart: Int] = [:]
        for minute in 0..<1440 { counts[DayPart.at(minute: minute, sun: sun), default: 0] += 1 }
        #expect(counts[.dawn] == 2 * DayPart.twilight + 1)
        #expect(counts[.dusk] == 2 * DayPart.twilight + 1)
        // From sunrise to sunset is 466 minutes; twilight takes forty off each end.
        #expect(counts[.day] == 466 - 2 * DayPart.twilight - 1)
        #expect(counts.values.reduce(0, +) == 1440)
    }
}
