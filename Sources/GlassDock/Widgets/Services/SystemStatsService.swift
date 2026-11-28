import AppKit
import Darwin
import SwiftUI

// MARK: - System stats

@Observable
final class SystemStatsService {
    private(set) var cpu: Double = 0
    private(set) var memory: Double = 0
    private(set) var memoryUsedGB: Double = 0
    private(set) var memoryTotalGB: Double = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824
    private(set) var down: Double = 0
    private(set) var up: Double = 0
    private(set) var diskFree: Double = 0
    private(set) var diskTotal: Double = 0
    private(set) var cpuHistory: [Double] = Array(repeating: 0, count: 30)
    private(set) var netHistory: [Double] = Array(repeating: 0, count: 30)
    private(set) var memoryHistory: [Double] = Array(repeating: 0, count: 30)
    // メモリの内訳（GB）
    private(set) var appMemoryGB: Double = 0
    private(set) var wiredGB: Double = 0
    private(set) var compressedGB: Double = 0
    private(set) var cachedGB: Double = 0
    private(set) var swapUsedGB: Double = 0
    // 1: 正常 2: 注意 4: 逼迫（kern.memorystatus_vm_pressure_level）
    private(set) var pressureLevel: Int = 1

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var lastDiskSample: Date?
    @ObservationIgnored private var lastTicks: (busy: UInt64, total: UInt64)?
    @ObservationIgnored private var lastNet: (rx: UInt64, tx: UInt64, at: Date)?

    func setActive(_ on: Bool) {
        timer?.invalidate()
        timer = nil
        guard on else { return }
        sample()
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.sample() } }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func sample() {
        sampleCPU()
        sampleMemory()
        sampleNetwork()
        // 空き容量の取得は macOS の容量計算サービスに問い合わせるため重い。60 秒に1回、メインスレッドの外で行う
        if lastDiskSample.map({ Date().timeIntervalSince($0) > 60 }) ?? true {
            lastDiskSample = Date()
            sampleDisk()
        }
    }

    private func sampleCPU() {
        var info: processor_info_array_t?
        var count: mach_msg_type_number_t = 0
        var cpus: natural_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &cpus, &info, &count) == KERN_SUCCESS, let info else { return }
        defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(count) * vm_size_t(MemoryLayout<integer_t>.stride)) }
        var busy: UInt64 = 0, total: UInt64 = 0
        for i in 0..<Int(cpus) {
            let base = Int(CPU_STATE_MAX) * i
            let user = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_USER)]))
            let sys = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)]))
            let nice = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)]))
            let idle = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)]))
            busy += user + sys + nice
            total += user + sys + nice + idle
        }
        if let last = lastTicks, total > last.total, busy >= last.busy {
            cpu = Double(busy - last.busy) / Double(total - last.total)
            cpuHistory = Array((cpuHistory + [cpu]).suffix(30))
        }
        lastTicks = (busy, total)
    }

    private func sampleMemory() {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) }
        }
        guard result == KERN_SUCCESS else { return }
        let page = Double(vm_kernel_page_size)
        let used = (Double(stats.internal_page_count) - Double(stats.purgeable_count) + Double(stats.wire_count) + Double(stats.compressor_page_count)) * page
        memoryUsedGB = used / 1_073_741_824
        memory = min(1, memoryUsedGB / memoryTotalGB)
        memoryHistory = Array((memoryHistory + [memory]).suffix(30))
        let gb = page / 1_073_741_824
        appMemoryGB = max(0, Double(stats.internal_page_count) - Double(stats.purgeable_count)) * gb
        wiredGB = Double(stats.wire_count) * gb
        compressedGB = Double(stats.compressor_page_count) * gb
        cachedGB = (Double(stats.external_page_count) + Double(stats.purgeable_count)) * gb

        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 { swapUsedGB = Double(swap.xsu_used) / 1_073_741_824 }
        var level: Int32 = 1
        size = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 { pressureLevel = Int(level) }
    }

    private func sampleNetwork() {
        var ptr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ptr) == 0, let first = ptr else { return }
        defer { freeifaddrs(ptr) }
        var rx: UInt64 = 0, tx: UInt64 = 0
        for p in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let ifa = p.pointee
            guard let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK), let data = ifa.ifa_data else { continue }
            let name = String(cString: ifa.ifa_name)
            // VPN（utun）の通信は物理インターフェースでも数えられるため、二重に数えないよう含めない（システム概要の合計と同じ）
            guard name.hasPrefix("en") || name.hasPrefix("pdp") else { continue }
            let d = data.assumingMemoryBound(to: if_data.self).pointee
            rx += UInt64(d.ifi_ibytes)
            tx += UInt64(d.ifi_obytes)
        }
        let now = Date()
        if let last = lastNet, rx >= last.rx, tx >= last.tx {
            let dt = max(now.timeIntervalSince(last.at), 0.5)
            down = Double(rx - last.rx) / dt
            up = Double(tx - last.tx) / dt
            netHistory = Array((netHistory + [down]).suffix(30))
        }
        lastNet = (rx, tx, now)
    }

    private func sampleDisk() {
        Task.detached(priority: .utility) {
            let url = URL(fileURLWithPath: "/")
            guard let v = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]) else { return }
            let free = Double(v.volumeAvailableCapacityForImportantUsage ?? 0) / 1_000_000_000
            let total = Double(v.volumeTotalCapacity ?? 0) / 1_000_000_000
            await MainActor.run {
                self.diskFree = free
                self.diskTotal = total
            }
        }
    }

}
