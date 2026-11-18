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
        Section(L10n.text("settings.section.weather", "Weather")) {
            Toggle(L10n.text("settings.showWeather", "Show weather"), isOn: model.binding(\.isEnabled))

            Picker(L10n.text("settings.kind", "Kind"), selection: model.binding(\.effect)) {
                ForEach(EffectKind.allCases, id: \.self) { kind in
                    Text(kind.localizedName).tag(kind)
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

            HStack {
                Button(L10n.text("winter.addSnowman", "Add Snowman")) { model.actions.addSnowman() }
                    .disabled(!model.isSnowing)
                Button(L10n.text("winter.removeSnowmen", "Remove All Snowmen")) { model.actions.removeAllSnowmen() }
                    .disabled(model.snowmanCount == 0)
                Spacer(minLength: 0)
            }
            HStack {
                Button(L10n.text("winter.sendPlough", "Send Snowplough Now")) { model.actions.sendSnowplough() }
                Button(L10n.text("winter.sendSleigh", "Send Sleigh Now")) { model.actions.sendSleigh() }
                Spacer(minLength: 0)
            }
            .disabled(!model.isSnowing)
        } header: {
            Text(L10n.text("settings.section.winter", "Winter Extras"))
        } footer: {
            note(L10n.text("settings.winter.note", "These work while it is snowing."))
        }
    }

    private var rain: some View {
        Section(L10n.text("settings.section.rain", "Rain")) {
            Toggle(L10n.text("menu.rainbow", "Rainbow After Rain"), isOn: model.binding(\.rainbowAfterRain))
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
