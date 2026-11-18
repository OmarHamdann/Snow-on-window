import Foundation
import IOKit.ps
import SnowCore

/// Watches whether the Mac is on battery and whether Low Power Mode is on.
///
/// Both come from the system's own power information; no permission is involved.
@MainActor
final class PowerMonitor {
    private(set) var state: PowerState
    /// Called when the power source or Low Power Mode changes.
    var onChange: (() -> Void)?

    private var runLoopSource: CFRunLoopSource?
    private var lowPowerObserver: NSObjectProtocol?

    init() {
        state = Self.readState()

        // The system calls back on the main run loop whenever a power source changes.
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let monitor = Unmanaged<PowerMonitor>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { monitor.refresh() }
        }, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = source
        }

        lowPowerObserver = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func stop() {
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
            self.runLoopSource = nil
        }
        if let lowPowerObserver {
            NotificationCenter.default.removeObserver(lowPowerObserver)
            self.lowPowerObserver = nil
        }
    }

    private func refresh() {
        let latest = Self.readState()
        guard latest != state else { return }
        state = latest
        onChange?()
    }

    private static func readState() -> PowerState {
        // Testing aid: SNOWDRIFT_FAKE_POWER=battery, lowpower or mains pretends, so each rule can be
        // tried whatever the Mac is really plugged into.
        switch ProcessInfo.processInfo.environment["SNOWDRIFT_FAKE_POWER"] {
        case "battery": return PowerState(isOnBattery: true, isLowPowerMode: false)
        case "lowpower": return PowerState(isOnBattery: false, isLowPowerMode: true)
        case "mains": return PowerState()
        default: break
        }

        var isOnBattery = false
        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let source = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() {
            isOnBattery = (source as String) == kIOPMBatteryPowerKey
        }
        return PowerState(
            isOnBattery: isOnBattery,
            isLowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled
        )
    }
}
