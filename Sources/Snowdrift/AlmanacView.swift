import AppKit
import SnowCore
import SwiftUI

/// What the almanac window shows. Read afresh when the window is opened and whenever
/// something new is written in the almanac while it is open.
@MainActor
final class AlmanacModel: ObservableObject {
    @Published private(set) var almanac = Almanac()
    @Published private(set) var tonight: String?
    @Published private(set) var coming: [SkyEvent] = []
    /// Whether the question "really start afresh?" is showing.
    @Published var isAskingToClear = false

    private let read: () -> Almanac
    private let readTonight: () -> String?
    private let readComing: () -> [SkyEvent]
    private let clearAll: () -> Void

    init(
        almanac: @escaping () -> Almanac, tonight: @escaping () -> String?,
        coming: @escaping () -> [SkyEvent], clear: @escaping () -> Void
    ) {
        read = almanac
        readTonight = tonight
        readComing = coming
        clearAll = clear
    }

    func refresh() {
        almanac = read()
        tonight = readTonight()
        coming = readComing()
    }

    func clear() {
        clearAll()
        refresh()
    }

    private var locale: Locale { Locale(identifier: Localizer.shared.language.rawValue) }

    /// A day, written out in the language the app is showing.
    func day(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        // The month by name in every language: "Dec 12, 2026", "12 ديسمبر 2026".
        formatter.setLocalizedDateFormatFromTemplate("dMMMy")
        return formatter.string(from: date)
    }

    /// A number, in that language's own digits.
    func number(_ value: Double, places: Int = 0) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = places
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }
}

@MainActor
extension Sighting {
    /// What was seen, as the almanac lists it.
    var localizedName: String {
        switch self {
        case .foxDive: return L10n.text("almanac.seen.foxDive", "The fox dives into the snow")
        case .ducks: return L10n.text("almanac.seen.ducks", "Ducks on a puddle")
        case .whirlwind: return L10n.text("almanac.seen.whirlwind", "A whirlwind")
        case .shootingStars: return L10n.text("almanac.seen.shootingStars", "Shooting stars of a yearly shower")
        case .longestNight: return L10n.text("almanac.seen.longestNight", "The stars of the longest night")
        case .moonlitSnow: return L10n.text("almanac.seen.moonlitSnow", "Snow in the light of the full moon")
        case .paperPlaneLoop: return L10n.text("almanac.seen.paperPlaneLoop", "A paper plane loops the loop")
        case .frozenBubble: return L10n.text("almanac.seen.frozenBubble", "A soap bubble freezes on the snow")
        case .snowLantern: return L10n.text("almanac.seen.snowLantern", "A snow lantern alight in the dark")
        }
    }
}

@MainActor
extension SkyEvent {
    /// What is coming, as the almanac lists it.
    var localizedName: String {
        switch kind {
        case .shower(let shower): return L10n.format("almanac.coming.shower", "The best night of %@", shower.localizedName)
        case .fullMoon: return L10n.text("almanac.coming.fullMoon", "The next full moon")
        case .longestNight: return L10n.text("almanac.coming.longestNight", "The longest night")
        }
    }
}

/// The almanac window's contents: tonight's sky and what is coming in it, the records, and the
/// uncommon things that have been seen.
struct AlmanacView: View {
    static let width: CGFloat = 430

    @ObservedObject var model: AlmanacModel
    /// Watched so the window redraws in the new language the moment it is chosen.
    @ObservedObject private var localizer = Localizer.shared

    var body: some View {
        Form {
            sky
            records
            seen
            keeping
        }
        .formStyle(.grouped)
        .id(localizer.language)
        .environment(\.layoutDirection, localizer.isRightToLeft ? .rightToLeft : .leftToRight)
        .environment(\.locale, Locale(identifier: localizer.language.rawValue))
        .frame(width: Self.width)
        .alert(
            L10n.text("almanac.clear.question", "Start the almanac afresh?"),
            isPresented: Binding(get: { model.isAskingToClear }, set: { model.isAskingToClear = $0 })
        ) {
            Button(L10n.text("almanac.clear", "Start Afresh"), role: .destructive) { model.clear() }
            Button(L10n.text("almanac.clear.cancel", "Cancel"), role: .cancel) {}
        } message: {
            Text(L10n.text(
                "almanac.clear.note",
                "Every record and everything seen is forgotten. This cannot be undone."
            ))
        }
    }

    private var sky: some View {
        Section(L10n.text("almanac.sky", "The Sky")) {
            Text(model.tonight ?? L10n.text("almanac.sky.ordinary", "Nothing out of the ordinary tonight."))
            ForEach(Array(model.coming.enumerated()), id: \.offset) { _, event in
                LabeledContent(event.localizedName) {
                    Text(model.day(event.date))
                }
            }
        }
    }

    private var records: some View {
        Section(L10n.text("almanac.records", "Records")) {
            LabeledContent(L10n.text("almanac.deepest", "Deepest snow")) {
                if model.almanac.deepestSnow > 0, let when = model.almanac.deepestSnowAt {
                    Text(L10n.format(
                        "almanac.deepest.value", "%@ points, on %@",
                        model.number(model.almanac.deepestSnow, places: 1), model.day(when)
                    ))
                } else {
                    Text(L10n.text("almanac.none", "Not yet"))
                }
            }
            LabeledContent(L10n.text("almanac.snowmen", "Snowmen built")) {
                if model.almanac.snowmenBuilt > 0, let when = model.almanac.lastSnowmanAt {
                    Text(L10n.format(
                        "almanac.snowmen.value", "%@, the last on %@",
                        model.number(Double(model.almanac.snowmenBuilt)), model.day(when)
                    ))
                } else {
                    Text(L10n.text("almanac.none", "Not yet"))
                }
            }
        }
    }

    private var seen: some View {
        Section(L10n.text("almanac.seen", "Seen")) {
            ForEach(Sighting.allCases, id: \.self) { sighting in
                let record = model.almanac.record(of: sighting)
                LabeledContent {
                    if let record {
                        if record.times == 1 {
                            Text(L10n.format("almanac.seen.once", "Once, on %@", model.day(record.last)))
                        } else {
                            Text(L10n.format(
                                "almanac.seen.times", "%@ times, the last on %@",
                                model.number(Double(record.times)), model.day(record.last)
                            ))
                        }
                    } else {
                        Text(L10n.text("almanac.none", "Not yet"))
                    }
                } label: {
                    // What has not been seen yet is there to look forward to, in grey.
                    Text(sighting.localizedName)
                        .foregroundStyle(record == nil ? .secondary : .primary)
                }
            }
        }
    }

    private var keeping: some View {
        Section {
            Text(sinceLine)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button(L10n.text("almanac.clear", "Start Afresh")) { model.isAskingToClear = true }
                .disabled(model.almanac.isEmpty)
        }
    }

    private var sinceLine: String {
        let where_ = L10n.text(
            "almanac.where", "The almanac is kept in a small file on this Mac and goes nowhere else."
        )
        guard let since = model.almanac.since else { return where_ }
        return L10n.format("almanac.since", "Kept since %@.", model.day(since)) + " " + where_
    }
}

/// The almanac window: made the first time it is asked for, then kept and shown again.
@MainActor
final class AlmanacWindowController: NSObject {
    private let model: AlmanacModel
    private var window: NSWindow?
    private var observer: NSObjectProtocol?

    init(
        almanac: @escaping () -> Almanac, tonight: @escaping () -> String?,
        coming: @escaping () -> [SkyEvent], clear: @escaping () -> Void
    ) {
        model = AlmanacModel(almanac: almanac, tonight: tonight, coming: coming, clear: clear)
        super.init()
        observer = NotificationCenter.default.addObserver(
            forName: Localizer.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.window?.title = Self.title }
        }
    }

    private static var title: String { L10n.text("almanac.title", "Snowdrift Almanac") }

    func show() {
        let window = self.window ?? makeWindow()
        model.refresh()
        if !window.isVisible { window.center() }
        window.makeKeyAndOrderFront(nil)
        // The app has no Dock icon and is rarely the active app, so make sure the window
        // really does come to the front where it can be seen.
        window.orderFrontRegardless()
        NSApp.activate()
    }

    func close() {
        window?.close()
    }

    /// Something new has been written in the almanac.
    func almanacDidChange() {
        guard window?.isVisible == true else { return }
        model.refresh()
    }

    private func makeWindow() -> NSWindow {
        let height: CGFloat = 560
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: AlmanacView.width, height: height),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: true
        )
        window.title = Self.title
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: AlmanacView(model: model))
        window.contentMinSize = NSSize(width: AlmanacView.width, height: 300)
        window.contentMaxSize = NSSize(width: AlmanacView.width, height: 1400)
        window.setContentSize(NSSize(width: AlmanacView.width, height: height))
        self.window = window
        return window
    }

    /// Developer aid: a picture of the window's contents, drawn without putting the window on screen.
    func debugSnapshot() -> (image: CGImage, backdrop: CGColor)? {
        let window = self.window ?? makeWindow()
        model.refresh()
        let wasVisible = window.isVisible
        let oldSize = window.contentLayoutRect.size
        if !wasVisible { window.setContentSize(NSSize(width: AlmanacView.width, height: 900)) }
        defer { if !wasVisible { window.setContentSize(oldSize) } }

        guard let view = window.contentView else { return nil }
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let image = bitmap.cgImage else { return nil }

        var backdrop = CGColor(gray: 0.93, alpha: 1)
        window.effectiveAppearance.performAsCurrentDrawingAppearance {
            backdrop = NSColor.windowBackgroundColor.usingColorSpace(.sRGB)?.cgColor ?? backdrop
        }
        return (image, backdrop)
    }
}
