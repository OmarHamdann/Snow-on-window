import AppKit
import Carbon.HIToolbox
import SnowCore

/// "SNOW": marks the app's own registrations among the system's.
private let hotKeySignature: OSType = 0x534E_4F57

/// Keyboard shortcuts that work whichever app is in front.
///
/// Each combination is registered with macOS, and macOS tells the app when one of them is
/// pressed. That is all the app is told: it is never shown any other key, which is why this asks
/// for no permission. Watching the keyboard itself would need Accessibility access, and the app
/// does not do that.
@MainActor
final class HotKeys {
    /// Called when a registered combination is pressed.
    var onPress: ((ShortcutAction) -> Void)?

    private var registered: [ShortcutAction: EventHotKeyRef] = [:]
    /// The combinations macOS would not hand over, and the error it gave for each.
    private(set) var refused: [ShortcutAction: OSStatus] = [:]
    private var modifiers = ShortcutModifiers.controlOption
    private var handler: EventHandlerRef?

    /// Registers exactly these, held with these keys, and lets go of every other.
    func set(_ wanted: Set<ShortcutAction>, modifiers newModifiers: ShortcutModifiers) {
        if newModifiers != modifiers {
            releaseAll()
            modifiers = newModifiers
        }
        for (action, reference) in registered where !wanted.contains(action) {
            UnregisterEventHotKey(reference)
            registered[action] = nil
        }
        refused = refused.filter { wanted.contains($0.key) }
        guard !wanted.isEmpty, installHandler() else { return }

        for action in ShortcutAction.allCases where wanted.contains(action) && registered[action] == nil {
            var reference: EventHotKeyRef?
            let status = RegisterEventHotKey(
                action.keyCode, Self.carbonFlags(for: modifiers),
                EventHotKeyID(signature: hotKeySignature, id: Self.number(of: action)),
                GetEventDispatcherTarget(), 0, &reference
            )
            if status == noErr, let reference {
                registered[action] = reference
                refused[action] = nil
            } else {
                refused[action] = status
            }
        }
    }

    /// Lets go of every combination, so the keys go back to whichever app is in front.
    func stop() {
        releaseAll()
        if let handler { RemoveEventHandler(handler) }
        handler = nil
    }

    private func releaseAll() {
        registered.values.forEach { UnregisterEventHotKey($0) }
        registered.removeAll()
        refused.removeAll()
    }

    /// The number macOS hands back when a combination is pressed. Never zero.
    private static func number(of action: ShortcutAction) -> UInt32 {
        UInt32((ShortcutAction.allCases.firstIndex(of: action) ?? 0) + 1)
    }

    private static func carbonFlags(for modifiers: ShortcutModifiers) -> UInt32 {
        var flags = controlKey | optionKey
        if modifiers.usesShift { flags |= shiftKey }
        if modifiers.usesCommand { flags |= cmdKey }
        return UInt32(flags)
    }

    /// Asks to be told when one of the app's combinations is pressed. Nothing else comes this way.
    private func installHandler() -> Bool {
        guard handler == nil else { return true }
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(
            GetEventDispatcherTarget(),
            { _, event, context -> OSStatus in
                guard let event, let context else { return OSStatus(eventNotHandledErr) }
                var identifier = EventHotKeyID()
                let found = GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                    MemoryLayout<EventHotKeyID>.size, nil, &identifier
                )
                guard found == noErr, identifier.signature == hotKeySignature else {
                    return OSStatus(eventNotHandledErr)
                }
                let hotKeys = Unmanaged<HotKeys>.fromOpaque(context).takeUnretainedValue()
                let number = identifier.id
                // These arrive on the main thread, where the app's event loop runs.
                if Thread.isMainThread {
                    MainActor.assumeIsolated { hotKeys.pressed(number) }
                } else {
                    DispatchQueue.main.async { hotKeys.pressed(number) }
                }
                return noErr
            },
            1, &kind, Unmanaged.passUnretained(self).toOpaque(), &handler
        )
        return status == noErr
    }

    private func pressed(_ number: UInt32) {
        let actions = ShortcutAction.allCases
        guard number >= 1, Int(number) <= actions.count else { return }
        let action = actions[Int(number) - 1]
        // One that was let go of a moment ago can still be on its way here.
        guard registered[action] != nil else { return }
        onPress?(action)
    }

    /// Developer aid: stands in for a press of a combination, through the same code a real one takes.
    func debugPress(_ action: ShortcutAction) {
        pressed(Self.number(of: action))
    }

    /// Developer aid: one line per shortcut saying whether macOS has it registered for the app.
    func debugLines() -> [String] {
        ShortcutAction.allCases.map { action in
            let state: String
            if registered[action] != nil {
                state = "registered"
            } else if let status = refused[action] {
                state = "refused by macOS (error \(status))"
            } else {
                state = "not registered"
            }
            return "hotkey \(action.rawValue) \(modifiers.label(for: action)): \(state)"
        }
    }
}
