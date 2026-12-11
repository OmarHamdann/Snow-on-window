import SnowCore
import SwiftUI

/// The search for a town, as far as it has got. It is kept outside the rows that show it, so
/// that it is still there when the window is drawn afresh.
@MainActor
final class TownFinder: ObservableObject {
    enum Search: Equatable {
        case idle
        case looking
        case found([WeatherPlace])
        case nothing
        case failed
    }

    /// What has been typed.
    @Published var query = ""
    /// Whether another town is being looked for while one is already chosen.
    @Published var isChoosing = false
    @Published private(set) var search: Search = .idle

    var canFind: Bool {
        search != .looking && query.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2
    }

    func find(with weather: RealWeatherService) {
        guard canFind else { return }
        search = .looking
        weather.search(for: query) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let places): self.search = places.isEmpty ? .nothing : .found(places)
            case .failure(.tooShort): self.search = .idle
            case .failure: self.search = .failed
            }
        }
    }

    func choose(_ place: WeatherPlace, with weather: RealWeatherService) {
        weather.choose(place)
        startOver()
    }

    /// Opens the search while a town is already chosen.
    func change() {
        query = ""
        search = .idle
        isChoosing = true
    }

    /// Puts the search away.
    func startOver() {
        query = ""
        search = .idle
        isChoosing = false
    }
}

/// The rows of the settings window that belong to Match Real Weather: which town, how its
/// weather stands, who supplies it, and what is sent to them.
struct RealWeatherSettings: View {
    @ObservedObject var weather: RealWeatherService
    @ObservedObject var finder: TownFinder

    private var comma: String { Localizer.shared.language == .arabic ? "، " : ", " }

    var body: some View {
        Group {
            if weather.place == nil || finder.isChoosing {
                townSearch
            } else {
                chosen
            }
            status
            note(L10n.text(
                "real.note",
                "While this is chosen, Snowdrift asks Open-Meteo, a free public weather service, about every twenty minutes what the weather is at that town, and shows it: snow, rain, fog, wind and the rest, with day and night by the town's real sunrise and sunset. All that is sent is the town's position, rounded to about ten kilometres; the name you search for is sent once, to find it. No account, no name and nothing else from this Mac goes with it, though like any website the service sees the internet address the question comes from. Snowdrift never asks macOS where you are, so there is no permission to give. Weather you choose by hand stays for twenty minutes, then the real weather comes back."
            ))
        }
    }

    /// The town in use, and a way to choose another.
    private var chosen: some View {
        LabeledContent(L10n.text("real.town", "Town")) {
            HStack(spacing: 10) {
                Text(weather.placeLabel ?? "")
                    .multilineTextAlignment(.trailing)
                Button(L10n.text("real.change", "Change…")) { finder.change() }
            }
        }
    }

    /// Somewhere to type a town's name, and the towns of that name to choose from.
    private var townSearch: some View {
        VStack(alignment: .leading, spacing: 8) {
            LabeledContent(L10n.text("real.town", "Town")) {
                HStack(spacing: 8) {
                    TextField(
                        L10n.text("real.town", "Town"), text: $finder.query,
                        prompt: Text(L10n.text("real.town.prompt", "Name of a town or city"))
                    )
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .frame(minWidth: 150)
                    .onSubmit { finder.find(with: weather) }
                    Button(L10n.text("real.find", "Find")) { finder.find(with: weather) }
                        .disabled(!finder.canFind)
                    if weather.place != nil {
                        Button(L10n.text("real.cancel", "Cancel")) { finder.startOver() }
                    }
                }
            }
            switch finder.search {
            case .idle:
                EmptyView()
            case .looking:
                note(L10n.text("real.search.looking", "Looking it up…"))
            case .nothing:
                note(L10n.text(
                    "real.search.none",
                    "No town of that name was found. Try another spelling, or a bigger town nearby."
                ))
            case .failed:
                note(L10n.text(
                    "real.search.failed",
                    "The search could not be carried out. Check the internet connection and try again."
                ))
            case .found(let places):
                note(L10n.text("real.search.choose", "Choose the one you mean:"))
                ForEach(Array(places.enumerated()), id: \.offset) { _, place in
                    Button(place.label(separator: comma)) { finder.choose(place, with: weather) }
                        .buttonStyle(.link)
                }
            }
        }
    }

    /// How the town's weather stands, when it was last asked about, and who said so.
    private var status: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(weather.statusLine)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if weather.place != nil {
                    Button(L10n.text("real.lookNow", "Ask Now")) { weather.lookNow() }
                }
            }
            if let line = weather.lookedAtLine { note(line) }
            if let address = URL(string: OpenMeteo.creditAddress) {
                // The service asks to be named, with its address, wherever its weather is shown.
                Link(L10n.text("real.credit", "Weather data by Open-Meteo.com"), destination: address)
                    .font(.callout)
            }
        }
    }

    /// Small grey explanatory text, starting at the same edge as the words above it.
    private func note(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
