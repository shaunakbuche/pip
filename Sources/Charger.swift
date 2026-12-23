import AppKit
import IOKit.ps

/// Lights up the notch when the charger goes in.
final class Charger {
    static let shared = Charger()
    private var plugged = false

    static func state() -> (plugged: Bool, percent: Int?) {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let plugged = (IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?) == kIOPSACPowerValue
        let all = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]
        let battery = all.compactMap { IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any] }.first
        return (plugged, battery?[kIOPSCurrentCapacityKey] as? Int)
    }

    func start() {
        plugged = Self.state().plugged
        guard let source = IOPSNotificationCreateRunLoopSource({ _ in Charger.shared.changed() }, nil)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    private func changed() {
        let now = Self.state()
        if now.plugged, !plugged { celebrate(now.percent) }
        plugged = now.plugged
    }

    func celebrate(_ percent: Int?) {
        Island.shared.say("bolt.fill", percent.map { "Charging, \($0)%" } ?? "Charging", for: 2.8)
        Island.shared.glow = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.8) { Island.shared.glow = false }
    }
}
