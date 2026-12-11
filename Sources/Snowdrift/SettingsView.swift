import SnowCore
import SwiftUI

/// The settings window's contents: everything the menu offers, with room to explain it.
struct SettingsView: View {
    static let width: CGFloat = 480

    @ObservedObject var model: SettingsModel
    /// Watched so the window redraws in the new language the moment it is chosen.
    @ObservedObject private var localizer = Localizer.shared

    var body: some View {
        Form {
            header
            weather
            screens
            winterExtras
            shortcuts
            rain
            wallpaper
            general
        }
        .formStyle(.grouped)
        // A change of language builds every control afresh. Controls that are merely told to flip
        // keep pieces of their old layout (pop-up arrows on both sides, switches facing the old way).
        .id(localizer.language)
        // Arabic reads right to left: labels on the right, switches on the left.
        .environment(\.layoutDirection, localizer.isRightToLeft ? .rightToLeft : .leftToRight)
        .environment(\.locale, Locale(identifier: localizer.language.rawValue))
        .frame(width: Self.width)
    }

    private var header: some View {
        Section {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 52, height: 52)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: "Snowdrift")
                        .font(.title2.weight(.semibold))
                    Text(model.statusText)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 2)
            .accessibilityElement(children: .combine)
        }
    }

    private var weather: some View {
        Section {
            Toggle(L10n.text("settings.showWeather", "Show weather"), isOn: model.binding(\.isEnabled))

            Picker(L10n.text("settings.kind", "Kind"), selection: model.binding(\.effect)) {
                ForEach(EffectKind.allCases, id: \.self) { kind in
                    Text(kind.localizedName).tag(kind)
                }
            }

            Picker(L10n.text("settings.scene", "Scene"), selection: model.scene) {
                // What shows when the settings are not any one of the scenes.
                Text(L10n.text("settings.scene.custom", "Custom")).tag(WeatherScene?.none)
                ForEach(WeatherScene.allCases, id: \.self) { scene in
                    Text(scene.localizedName).tag(WeatherScene?.some(scene))
                }
            }

            LabeledContent(L10n.text("menu.intensity", "Intensity")) {
                Slider(value: model.binding(\.intensity), in: Settings.intensityRange) {
                    EmptyView()
                } minimumValueLabel: {
                    endLabel(L10n.text("settings.less", "Less"))
                } maximumValueLabel: {
                    endLabel(L10n.text("settings.more", "More"))
                }
                .accessibilityLabel(L10n.text("menu.intensity", "Intensity"))
            }

            LabeledContent(L10n.text("menu.wind", "Wind")) {
                Slider(value: model.wind, in: Settings.windRange) {
                    EmptyView()
                } minimumValueLabel: {
                    endLabel(L10n.text("settings.wind.left", "Left"))
                } maximumValueLabel: {
                    endLabel(L10n.text("settings.wind.right", "Right"))
                }
                .accessibilityLabel(L10n.text("menu.wind", "Wind"))
                // Wind is a real direction on the screen, so this slider never mirrors:
                // dragging left blows the weather to the left in every language.
                .environment(\.layoutDirection, .leftToRight)
            }

            Toggle(isOn: model.binding(\.gustyWind)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.text("menu.gusts", "Gusty Wind"))
                    note(L10n.text(
                        "menu.gusts.tip",
                        "Every so often the wind rises for a few seconds and dies away again. While it blows, loose snow comes off the tops of windows and leaves are lifted from where they lie."
                    ))
                }
            }

            Toggle(isOn: model.binding(\.pointerPlay)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.text("menu.pointerPlay", "Weather Plays with the Pointer"))
                    note(L10n.text(
                        "menu.pointerPlay.tip",
                        "Leaves and petals are swept aside as the pointer passes, and fireflies gather where it rests."
                    ))
                }
            }

            Picker(L10n.text("menu.rhythm", "Automatic Weather"), selection: model.binding(\.weatherRhythm)) {
                ForEach(WeatherRhythm.allCases, id: \.self) { rhythm in
                    Text(rhythm.localizedName).tag(rhythm)
                }
            }
        } header: {
            Text(L10n.text("settings.section.weather", "Weather"))
        } footer: {
            note(L10n.text(
                "settings.rhythm.note",
                "Automatic weather changes the scene by itself. Following the seasons goes by the clock and calendar of this Mac and the region chosen in System Settings. It is not a forecast, and nothing is looked up on the internet."
            ))
        }
    }

    private var screens: some View {
        Section {
            ForEach(model.screens, id: \.identifier) { screen in
                Toggle(screen.name, isOn: model.isScreenEnabled(screen.identifier))
            }
        } header: {
            Text(L10n.text("settings.section.screens", "Screens"))
        } footer: {
            note(L10n.text("settings.screens.note", "Choose which screens show the weather."))
        }
    }

    private var winterExtras: some View {
        Section {
            Toggle(L10n.text("winter.snowballs", "Throw Snowballs on Click"), isOn: model.binding(\.throwsSnowballs))
            Toggle(
                L10n.text("winter.autoPlough", "Snowplough Clears the Dock"),
                isOn: model.binding(\.ploughsDockAutomatically)
            )
            Toggle(L10n.text("winter.sleigh", "Sleigh Fly-Bys"), isOn: model.binding(\.sleighVisits))
            Toggle(isOn: model.binding(\.sweepsSnowballs)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.text("winter.sweep", "Roll Snowballs with the Pointer"))
                    note(L10n.text(
                        "winter.sweep.tip",
                        "Sweep the pointer through settled snow and it rolls up into a snowball, which rolls on when you let it go. Pick one up and let go mid-swing to throw it. Dropped or thrown, it breaks where it lands and falls as snow again."
                    ))
                }
            }

            Toggle(isOn: model.binding(\.iceAndFrost)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.text("winter.ice", "Icicles and Frost"))
                    note(L10n.text(
                        "winter.ice.tip",
                        "While snow lies on a window, icicles grow along its bottom edge. Shake the window and they snap off; move it gently and they stay. In a heavy snowfall, frost creeps in from the corners of the screen."
                    ))
                }
            }

            HStack {
                actionButton(.buildSnowman)
                actionButton(.rollSnowball)
                Spacer(minLength: 0)
            }
            .disabled(!model.isSnowing)
            HStack {
                actionButton(.throwSnowball)
                actionButton(.snowballFlurry)
                Spacer(minLength: 0)
            }
            .disabled(!model.isSnowing)
            HStack {
                Button(L10n.text("winter.removeSnowmen", "Remove All Snowmen")) { model.actions.removeAllSnowmen() }
                    .disabled(model.snowmanCount == 0)
                Spacer(minLength: 0)
            }
            HStack {
                actionButton(.addPenguin)
                    .disabled(!model.isSnowing || model.penguinCount >= PenguinStage.limit)
                Button(L10n.text("winter.removePenguins", "Remove All Penguins")) { model.actions.removeAllPenguins() }
                    .disabled(model.penguinCount == 0)
                Spacer(minLength: 0)
            }
            HStack {
                actionButton(.sendSnowplough)
                actionButton(.sendSleigh)
                Spacer(minLength: 0)
            }
            .disabled(!model.isSnowing)
            HStack {
                actionButton(.clearSnow)
                Spacer(minLength: 0)
            }
            .disabled(!model.isSnowing)
        } header: {
            Text(L10n.text("settings.section.winter", "Winter Extras"))
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                note(L10n.text(
                    "settings.winter.note",
                    "These work while it is snowing. Drag a snowman to move it: let go over a window and it stands on the window and rides along with it. Click one for a wave; right-click to remove it. Hit one hard enough with a big snowball and it topples into snowballs, which you can stack again."
                ))
                note(L10n.text(
                    "winter.rollSnowball.tip",
                    "Drag the snowball along the snow and it grows. Stack three, biggest at the bottom, and they become a snowman."
                ))
                note(L10n.text(
                    "settings.penguin.note",
                    "A penguin waddles about on window tops, the Dock and the bottom of the screen. Drag it to move it, click it for a flap, and right-click to remove it. Jerk its window and it slides away on its belly. A snowball bowls it over."
                ))
                note(L10n.text(
                    "settings.handover.note",
                    "When the weather changes, what the old weather left behind stays and meets the new. Rain washes the snow away and melts snowmen down to their hats, a cold spell turns puddles to ice, and the first snow settles on fallen leaves. Snowmen grow back and penguins return when it is cold again."
                ))
            }
        }
    }

    private var shortcuts: some View {
        Section {
            Toggle(isOn: model.binding(\.keyboardShortcuts)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.text("settings.shortcuts.use", "Use keyboard shortcuts"))
                    note(L10n.text(
                        "settings.shortcuts.use.note",
                        "They work whichever app is in front. Snowballs and snowmen go where the pointer is."
                    ))
                }
            }

            Picker(L10n.text("settings.shortcuts.keys", "Keys to hold"), selection: model.binding(\.shortcutKeys)) {
                ForEach(ShortcutModifiers.allCases, id: \.self) { keys in
                    // The signs for keys are written the same way round in every language, so
                    // they are kept apart from the words beside them.
                    Text(verbatim: "\u{2066}\(keys.symbols)\u{2069}  \(keys.localizedName)").tag(keys)
                }
            }
            .disabled(!model.settings.keyboardShortcuts)

            ForEach(ShortcutAction.allCases, id: \.self) { action in
                LabeledContent(action.localizedName) {
                    Text(verbatim: "\u{2066}\(model.settings.shortcutKeys.label(for: action))\u{2069}")
                        .foregroundStyle(model.settings.keyboardShortcuts ? .primary : .tertiary)
                }
            }
        } header: {
            Text(L10n.text("settings.section.shortcuts", "Keyboard Shortcuts"))
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                note(L10n.text(
                    "settings.shortcuts.note",
                    "macOS tells Snowdrift when one of these is pressed, and nothing else you type. All but the first two work only while it is snowing. If one gets in the way of another app, hold different keys or switch them off."
                ))
                if !model.refusedShortcuts.isEmpty {
                    note(L10n.format(
                        "settings.shortcuts.refused",
                        "macOS would not give Snowdrift %@. Another app may be using it.",
                        model.refusedShortcuts.map { model.settings.shortcutKeys.label(for: $0) }.joined(separator: "  ")
                    ))
                }
            }
        }
    }

    private var rain: some View {
        Section(L10n.text("settings.section.rain", "Rain")) {
            Toggle(L10n.text("menu.rainbow", "Rainbow After Rain"), isOn: model.binding(\.rainbowAfterRain))
            Toggle(L10n.text("menu.lightning", "Lightning with Rain"), isOn: model.binding(\.lightning))
        }
    }

    private var wallpaper: some View {
        Section {
            Toggle(
                L10n.text("menu.wallpaper", "Change Wallpaper with the Weather"),
                isOn: model.binding(\.changesWallpaper)
            )
        } header: {
            Text(L10n.text("settings.section.wallpaper", "Wallpaper"))
        } footer: {
            note(L10n.text(
                "settings.wallpaper.note",
                "Shows a painted wallpaper that matches the weather. Your own wallpaper comes back when this is switched off."
            ))
        }
    }

    private var general: some View {
        Section {
            Toggle(L10n.text("settings.openAtLogin", "Open at Login"), isOn: model.opensAtLogin)
            if model.loginState == .needsApproval {
                VStack(alignment: .leading, spacing: 6) {
                    note(L10n.text(
                        "login.note.approval", "Allow Snowdrift in System Settings › General › Login Items."
                    ))
                    Button(L10n.text("login.openSettings", "Open Login Items Settings…")) {
                        model.openLoginItemsSettings()
                    }
                }
            }
            if let failure = model.loginFailure {
                note(L10n.format("login.note.failed", "macOS could not change this: %@", failure))
            }

            Toggle(L10n.text("menu.pauseOnBattery", "Pause on Battery"), isOn: model.binding(\.pausesOnBattery))

            Toggle(isOn: model.binding(\.hidesFromScreenCapture)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.text("settings.hideFromCapture", "Hide from screenshots and screen sharing"))
                    note(L10n.text("settings.hideFromCapture.note", "Where macOS allows it."))
                }
            }

            Picker(L10n.text("settings.language", "Language"), selection: model.binding(\.language)) {
                Text(L10n.text("language.system", "System")).tag(AppLanguage.Preference.system)
                // Each language is named in itself, so it can be found whatever the window is showing.
                Text(L10n.text("language.english", "English")).tag(AppLanguage.Preference.english)
                Text(L10n.text("language.arabic", "العربية")).tag(AppLanguage.Preference.arabic)
            }
        } header: {
            Text(L10n.text("settings.section.general", "General"))
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                note(L10n.text(
                    "settings.privacy", "Snowdrift works entirely on this Mac. It never connects to the internet."
                ))
                note(L10n.format("settings.version", "Version %@", model.version))
            }
        }
    }

    /// A button that does one of the things that also has a keyboard shortcut.
    private func actionButton(_ action: ShortcutAction) -> some View {
        Button(action.localizedName) { model.actions.perform(action) }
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

    /// The word at one end of a slider.
    private func endLabel(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
    }
}
