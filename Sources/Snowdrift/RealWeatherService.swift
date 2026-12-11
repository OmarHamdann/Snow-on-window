import AppKit
import SnowCore

/// Asks a public weather service, Open-Meteo, what the weather is at the town the user chose.
///
/// This is the only part of the app that goes on the internet. It does so only while Automatic
/// Weather is set to match real weather and the weather is showing, and all it sends is the
/// town's position, rounded to about ten kilometres: no name, no account, and nothing that
/// says which Mac is asking beyond the internet address every question comes from. When the
/// user searches for a town, the name they typed is sent, once, to the same service. Nothing is
/// kept between questions: no cookies, no cache, no sign-in. And no permission is involved,
/// because the app never asks macOS where the Mac is.
@MainActor
final class RealWeatherService: ObservableObject {
    enum State: Equatable {
        /// No town has been chosen.
        case needsPlace
        /// The first question about a town is on its way.
        case asking
        /// The latest answer.
        case known(WeatherReport)
        /// No answer came: the internet or the service could not be reached.
        case unreachable
        /// An answer came that could not be read.
        case unreadable
    }

    enum SearchFailure: Error, Equatable {
        /// The name is too short to look up.
        case tooShort
        case unreachable
        case unreadable
    }

    private enum Trouble: Error {
        case unreachable, unreadable
    }

    /// Posted whenever there is something new to show: an answer, a failure, another town.
    static let didChangeNotification = Notification.Name("SnowdriftRealWeatherDidChange")

    private(set) var state: State
    /// The town being asked about.
    private(set) var place: WeatherPlace?
    /// The last answer that came, kept while a later question fails.
    private(set) var report: WeatherReport?
    /// When the service was last asked and answered.
    private(set) var lookedAt: Date?
    /// Called with every answer, and again with the last one when it is wanted afresh.
    var onReport: ((WeatherReport) -> Void)?
    /// Called when the town is changed or taken away: what was known was about the old one.
    var onForget: (() -> Void)?

    /// Developer aid: a file to read the answer from. Nothing is then asked of anyone.
    var debugFile: URL?
    /// Developer aid: a file to read the answer to every search from.
    var debugPlacesFile: URL?

    private let settings: Settings
    private var isWanted = false
    private var nextLook = Date.distantPast
    private var lastAsked = Date.distantPast
    private var failures = 0
    private var asking: URLSessionDataTask?
    /// Goes up whenever the town changes, so that an answer about the old one is dropped.
    private var round = 0
    private var searching: URLSessionDataTask?
    private var searchRound = 0
    private var searchDone: ((Result<[WeatherPlace], SearchFailure>) -> Void)?
    /// Testing aid (SNOWDRIFT_OFFLINE=1): never go on the internet, whatever is chosen.
    private let staysOffline: Bool
    private lazy var session = Self.makeSession()

    init(settings: Settings) {
        self.settings = settings
        let environment = ProcessInfo.processInfo.environment
        staysOffline = environment["SNOWDRIFT_OFFLINE"] == "1"
        // Testing aids: SNOWDRIFT_WEATHER_FILE and SNOWDRIFT_PLACES_FILE give the answers.
        debugFile = environment["SNOWDRIFT_WEATHER_FILE"].map { URL(fileURLWithPath: $0) }
        debugPlacesFile = environment["SNOWDRIFT_PLACES_FILE"].map { URL(fileURLWithPath: $0) }
        place = settings.realWeatherPlace
        state = place == nil ? .needsPlace : .asking
    }

    // MARK: - Asking about the weather

    /// Says whether the real weather is wanted just now: it is chosen, and the weather is
    /// showing. While it is not, nothing is asked.
    func setWanted(_ wanted: Bool) {
        guard wanted != isWanted else { return }
        isWanted = wanted
        if wanted {
            syncPlace()
            // What is already known is still good until the next look is due.
            if let report, Date() < nextLook { onReport?(report) }
            lookIfDue()
        } else {
            asking?.cancel()
            asking = nil
        }
    }

    /// Asks, if it is wanted and it is time to. Called once a minute.
    func lookIfDue(now: Date = Date()) {
        syncPlace()
        guard isWanted, place != nil, asking == nil, now >= nextLook else { return }
        look(now: now)
    }

    /// Asks now: the user said to, or chose another town. Not more than once in ten seconds.
    /// - Parameter force: Developer aid: ask even so.
    func lookNow(now: Date = Date(), force: Bool = false) {
        syncPlace()
        guard place != nil, force || now.timeIntervalSince(lastAsked) >= 10 else { return }
        asking?.cancel()
        asking = nil
        look(now: now)
    }

    /// Makes a town the one to ask about, and asks.
    func choose(_ place: WeatherPlace) {
        settings.realWeatherPlace = place
        syncPlace()
        if asking == nil { look(now: Date()) }
    }

    /// Takes up the town in the settings, if it is not the one in hand.
    private func syncPlace() {
        let chosen = settings.realWeatherPlace
        guard chosen != place else { return }
        place = chosen
        round += 1
        asking?.cancel()
        asking = nil
        report = nil
        lookedAt = nil
        failures = 0
        nextLook = .distantPast
        lastAsked = .distantPast
        state = chosen == nil ? .needsPlace : .asking
        onForget?()
        changed()
    }

    private func look(now: Date) {
        guard let place, let url = OpenMeteo.forecastURL(for: place) else { return }
        lastAsked = now
        if report == nil, state != .asking {
            state = .asking
            changed()
        }
        let asked = round
        if let debugFile {
            let outcome: Result<WeatherReport, Trouble> = (try? Data(contentsOf: debugFile))
                .map(Self.report(in:)) ?? .failure(.unreachable)
            finish(outcome, round: asked)
            return
        }
        guard !staysOffline else {
            finish(.failure(.unreachable), round: asked)
            return
        }
        let task = session.dataTask(with: url) { [weak self] data, response, error in
            // Called off because the town changed or the user asked afresh: not a failure.
            if (error as? URLError)?.code == .cancelled { return }
            let outcome = Self.body(data, response, error).flatMap(Self.report(in:))
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.finish(outcome, round: asked) }
            }
        }
        asking = task
        task.resume()
    }

    private func finish(_ outcome: Result<WeatherReport, Trouble>, round asked: Int) {
        guard asked == round else { return }
        asking = nil
        let now = Date()
        switch outcome {
        case .success(let report):
            self.report = report
            lookedAt = now
            failures = 0
            nextLook = now.addingTimeInterval(RealWeather.interval)
            state = .known(report)
            changed()
            onReport?(report)
        case .failure(let trouble):
            failures += 1
            nextLook = now.addingTimeInterval(RealWeather.retryDelay(afterFailures: failures))
            state = trouble == .unreachable ? .unreachable : .unreadable
            changed()
        }
    }

    private func changed() {
        Narrator.say("real weather: \(debugLine)")
        objectWillChange.send()
        NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
    }

    // MARK: - Finding a town

    /// Looks a town up by name. The answer comes on the main thread; a search still under way
    /// is dropped.
    func search(for name: String, completion: @escaping (Result<[WeatherPlace], SearchFailure>) -> Void) {
        searching?.cancel()
        searching = nil
        searchRound += 1
        let asked = searchRound
        guard let url = OpenMeteo.searchURL(name: name, language: Localizer.shared.language.rawValue) else {
            completion(.failure(.tooShort))
            return
        }
        if let debugPlacesFile {
            completion((try? Data(contentsOf: debugPlacesFile)).map(Self.places(in:)) ?? .failure(.unreachable))
            return
        }
        guard !staysOffline else {
            completion(.failure(.unreachable))
            return
        }
        searchDone = completion
        let task = session.dataTask(with: url) { [weak self] data, response, error in
            if (error as? URLError)?.code == .cancelled { return }
            let outcome = Self.body(data, response, error)
                .mapError { $0 == .unreachable ? SearchFailure.unreachable : .unreadable }
                .flatMap(Self.places(in:))
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.finishSearch(outcome, round: asked) }
            }
        }
        searching = task
        task.resume()
    }

    private func finishSearch(_ outcome: Result<[WeatherPlace], SearchFailure>, round asked: Int) {
        guard asked == searchRound else { return }
        searching = nil
        let done = searchDone
        searchDone = nil
        done?(outcome)
    }

    // MARK: - The connection

    func stop() {
        asking?.cancel()
        searching?.cancel()
        asking = nil
        searching = nil
        searchDone = nil
        isWanted = false
    }

    /// A connection that keeps nothing: no cache, no cookies, no stored sign-in, and that says
    /// no more about the Mac than it must.
    private static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 30
        configuration.waitsForConnectivity = false
        // Left to itself the system would name the version of macOS and the languages the
        // user prefers. The service needs neither.
        configuration.httpAdditionalHeaders = [
            "User-Agent": "Snowdrift",
            "Accept": "application/json",
            "Accept-Language": "en",
        ]
        return URLSession(configuration: configuration, delegate: StayPut(), delegateQueue: nil)
    }

    /// Refuses to be sent on to any other address: the question goes to the service that was
    /// asked, or nowhere.
    private final class StayPut: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }

    /// What came back, if anything worth reading did.
    nonisolated private static func body(_ data: Data?, _ response: URLResponse?, _ error: Error?) -> Result<Data, Trouble> {
        guard error == nil, let data, let http = response as? HTTPURLResponse else { return .failure(.unreachable) }
        switch http.statusCode {
        case 200:
            return .success(data)
        case 408, 429:
            // Too slow, or asked too often: try again later.
            return .failure(.unreachable)
        case 400..<500:
            return .failure(.unreadable)
        default:
            return .failure(.unreachable)
        }
    }

    nonisolated private static func report(in data: Data) -> Result<WeatherReport, Trouble> {
        (try? OpenMeteo.report(from: data)).map { .success($0) } ?? .failure(.unreadable)
    }

    nonisolated private static func places(in data: Data) -> Result<[WeatherPlace], SearchFailure> {
        (try? OpenMeteo.places(from: data)).map { .success($0) } ?? .failure(.unreadable)
    }

    // MARK: - In words

    /// The separator between the parts of a place's name, in the language in use.
    private static var comma: String {
        Localizer.shared.language == .arabic ? "، " : ", "
    }

    /// The chosen town with its region and country, as the settings window names it.
    var placeLabel: String? {
        place?.label(separator: Self.comma)
    }

    /// One line on how things stand: the town, its weather and how warm it is; or what the
    /// trouble is.
    var statusLine: String {
        switch state {
        case .needsPlace:
            return L10n.text("real.status.noPlace", "No town chosen yet. Nothing is asked of the internet until one is.")
        case .asking:
            return L10n.text("real.status.asking", "Asking the weather service…")
        case .known(let report):
            return Self.summary(of: report, at: place)
        case .unreachable:
            return L10n.text(
                "real.status.unreachable",
                "The weather service could not be reached. The weather stays as it is, and Snowdrift will ask again in a few minutes."
            )
        case .unreadable:
            return L10n.text(
                "real.status.unreadable",
                "The weather service gave an answer Snowdrift could not read. The weather stays as it is, and Snowdrift will ask again later."
            )
        }
    }

    /// The same in fewer words, for the menu.
    var menuLine: String {
        switch state {
        case .needsPlace: return L10n.text("real.menu.noPlace", "Choose a Town in Settings…")
        case .asking: return L10n.text("real.status.asking", "Asking the weather service…")
        case .known(let report): return Self.summary(of: report, at: place)
        case .unreachable: return L10n.text("real.menu.unreachable", "Weather service not reached")
        case .unreadable: return L10n.text("real.menu.unreadable", "Weather service answer not understood")
        }
    }

    /// When the service last answered, as a line of its own; nil before it has.
    var lookedAtLine: String? {
        guard let lookedAt else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Localizer.shared.locale
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return L10n.format("real.lookedAt", "Last asked at %@", formatter.string(from: lookedAt))
    }

    /// "Berlin · overcast · 3°": the parts are set apart by dots, which read the same in
    /// either direction.
    ///
    /// A town's name can be in another script than the words round it, so each part is kept
    /// to itself, laid out its own way, and the line as a whole runs the way the language in
    /// use is read. Left alone, a line that mixes the two puts the degree sign at the far end
    /// from its number.
    private static func summary(of report: WeatherReport, at place: WeatherPlace?) -> String {
        let isolate = "\u{2068}", leftToRight = "\u{2066}", end = "\u{2069}"
        var parts: [String] = []
        if let place { parts.append(isolate + place.name + end) }
        if let condition = report.condition { parts.append(isolate + condition.localizedName + end) }
        parts.append(leftToRight + temperature(report.temperature) + end)
        let lineDirection = Localizer.shared.isRightToLeft ? "\u{200F}" : "\u{200E}"
        return lineDirection + parts.joined(separator: "  ·  ")
    }

    /// A temperature as the user reads them: in the scale chosen in System Settings.
    static func temperature(_ celsius: Double) -> String {
        let chosen = UserDefaults.standard.string(forKey: "AppleTemperatureUnit")
        let inFahrenheit = chosen.map { $0 == "Fahrenheit" } ?? (Locale.current.measurementSystem == .us)
        let degrees = RealWeather.shownDegrees(celsius: celsius, inFahrenheit: inFahrenheit)
        let formatter = NumberFormatter()
        formatter.locale = Localizer.shared.locale
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        return (formatter.string(from: NSNumber(value: degrees)) ?? "\(degrees)") + "°"
    }

    /// Developer aid: how things stand, on one line.
    var debugLine: String {
        let town = place.map { "\($0.name) \($0.latitude),\($0.longitude)" } ?? "no town"
        let what: String
        switch state {
        case .needsPlace: what = "needs a town"
        case .asking: what = "asking"
        case .known(let report):
            what = "code=\(report.code) temperature=\(report.temperature) wind=\(report.windSpeed) from=\(report.windDirection) gusts=\(report.gusts)"
        case .unreachable: what = "unreachable (failures=\(failures))"
        case .unreadable: what = "unreadable (failures=\(failures))"
        }
        let next = nextLook == .distantPast ? "now" : "\(Int(nextLook.timeIntervalSinceNow.rounded())) s"
        return "\(town): \(what); wanted=\(isWanted) next look in \(next)"
    }
}
