import AppKit
import IOKit.ps
import SwiftUI

// MARK: - Battery

@Observable
final class BatteryService {
    private(set) var level: Double = 1
    private(set) var charging = false
    private(set) var pluggedIn = false
    private(set) var minutesLeft: Int?
    private(set) var hasBattery = true
    private(set) var cycleCount: Int?
    private(set) var designCycles: Int?
    // 設計容量に対する現在の最大容量（%）
    private(set) var healthPercent: Int?
    private(set) var temperature: Double?

    @ObservationIgnored private var source: CFRunLoopSource?

    func setActive(_ on: Bool) {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode) }
        source = nil
        guard on else { return }
        refresh()
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        if let src = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            let service = Unmanaged<BatteryService>.fromOpaque(ctx).takeUnretainedValue()
            MainActor.assumeIsolated { service.refresh() }
        }, ctx)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
            source = src
        }
    }

    func refresh() {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef],
              let ps = list.first,
              let desc = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any]
        else {
            hasBattery = false
            return
        }
        hasBattery = true
        let cur = desc[kIOPSCurrentCapacityKey] as? Double ?? 100
        let max = desc[kIOPSMaxCapacityKey] as? Double ?? 100
        level = cur / Swift.max(max, 1)
        charging = desc[kIOPSIsChargingKey] as? Bool ?? false
        pluggedIn = (desc[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
        let t = desc[kIOPSTimeToEmptyKey] as? Int ?? -1
        minutesLeft = t > 0 ? t : nil
        readSmartBattery()
    }

    // macOS 26 以降は容量などの値が BatteryData の中に移ったため、両方を見る
    private func readSmartBattery() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }
        var props: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let top = props?.takeRetainedValue() as? [String: Any] else { return }
        let nested = top["BatteryData"] as? [String: Any] ?? [:]
        func int(_ key: String) -> Int? { (top[key] as? NSNumber)?.intValue ?? (nested[key] as? NSNumber)?.intValue }
        cycleCount = int("CycleCount")
        designCycles = int("DesignCycleCount9C")
        // 100 以下の値は mAh ではなく % なので使わない
        if let design = int("DesignCapacity"), design > 100,
           let full = int("NominalChargeCapacity") ?? int("AppleRawMaxCapacity"), full > 100 {
            healthPercent = min(100, Int((Double(full) / Double(design) * 100).rounded()))
        }
        if let raw = int("Temperature") ?? int("VirtualTemperature"), raw > 0 {
            temperature = Double(raw) / 100
        }
    }

    var symbol: String {
        if charging { return "battery.100percent.bolt" }
        switch level {
        case ..<0.13: return "battery.0percent"
        case ..<0.38: return "battery.25percent"
        case ..<0.63: return "battery.50percent"
        case ..<0.88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }
}
