import AppKit
import Combine
import Darwin
import IOKit.ps

struct SystemStatsSnapshot {
    var cpu: Double?
    var memory: Double?
    var memoryUsed: Double = 0
    var memoryTotal: Double = 0
    var download: Double?
    var upload: Double?
    var battery: Double?
    var charging = false
    struct AppUsage: Identifiable {
        let id: pid_t
        let name: String
        let cpu: Double
        let residentBytes: UInt64
    }
    var topApps: [AppUsage] = []
    var diskFree: Int64?
    var memoryHistory: [Double] = []
    var uptimeMinutes = 0
    var history: [Double] = []

    static func percent(_ value: Double?) -> String {
        value.map { String(format: "%.0f%%", $0 * 100) } ?? "—"
    }
    static func rate(_ value: Double?) -> String {
        guard let value else { return "—" }
        return ByteCountFormatter.string(fromByteCount: Int64(max(0, value)), countStyle: .binary) + "/s"
    }
}

/// One sampler shared by the tab and menu bar; system calls run off the main thread.
final class SystemStatsMonitor: ObservableObject {
    static let shared = SystemStatsMonitor()
    @Published private(set) var snapshot = SystemStatsSnapshot()
    private let queue = DispatchQueue(label: "DynamicIsland.systemStats", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var previousCPU: (total: UInt64, idle: UInt64)?
    private var previousNetwork: [String: (received: UInt64, sent: UInt64)] = [:]
    private var previousTime: TimeInterval?
    private var history: [Double] = []
    private var memoryHistory: [Double] = []
    private var indicators = Set<UUID>()
    private var stoppedAt: TimeInterval?
    private var diskFree: Int64?
    private var nextDiskCheck: TimeInterval = 0

    private var menuVisible = false
    private var detailsVisible = false
    private var appTimes: [pid_t: UInt64] = [:]
    private var appSampleTime: UInt64?

    private init() {}

    func setIndicator(_ id: UUID, visible: Bool) {
        queue.async {
            if visible { self.indicators.insert(id) }
            else { self.indicators.remove(id) }
            self.updateTimer()
        }
    }

    func setMenuVisible(_ visible: Bool) {
        queue.async {
            self.menuVisible = visible
            self.updateTimer()
        }
    }

    func setDetailsVisible(_ visible: Bool) {
        queue.async {
            self.detailsVisible = visible
            self.nextDiskCheck = 0
            self.appTimes.removeAll()
            self.appSampleTime = nil
            if visible && self.timer != nil { _ = self.sampleApps() }
            self.updateTimer()
        }
    }

    private func updateTimer() {
        guard menuVisible || detailsVisible || !indicators.isEmpty else {
            timer?.cancel()
            timer = nil
            if stoppedAt == nil { stoppedAt = ProcessInfo.processInfo.systemUptime }
            return
        }
        guard timer == nil else { return }
        // During a tab transition, SwiftUI can remove one consumer just before
        // the next appears. Keep the two-second cadence across this handoff.
        let now = ProcessInfo.processInfo.systemUptime
        let resuming = stoppedAt.map { now - $0 < 1 } ?? false
        stoppedAt = nil
        if !resuming {
            previousCPU = nil
            previousNetwork.removeAll()
            previousTime = nil
            history.removeAll()
            memoryHistory.removeAll()
        }
        let delay = previousTime.map { max(0, 2 - (now - $0)) } ?? 0
        if delay > 0 && detailsVisible { _ = sampleApps() }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + delay, repeating: 2, leeway: .milliseconds(250))
        timer.setEventHandler { [weak self] in self?.sample() }
        self.timer = timer
        timer.resume()
    }

    // Both counters use Mach ticks. One fully occupied core corresponds to 100%.
    private func sampleApps() -> [SystemStatsSnapshot.AppUsage] {
        let now = mach_absolute_time()
        var current: [pid_t: UInt64] = [:]
        var apps: [SystemStatsSnapshot.AppUsage] = []
        let size = Int32(MemoryLayout<proc_taskinfo>.size)
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            let pid = app.processIdentifier
            var task = proc_taskinfo()
            guard proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &task, size) == size else { continue }
            let ticks = task.pti_total_user + task.pti_total_system
            current[pid] = ticks
            guard let start = appSampleTime, now > start, let old = appTimes[pid], ticks >= old else { continue }
            let cpu = Double(ticks - old) / Double(now - start)
            apps.append(.init(id: pid, name: app.localizedName ?? "PID \(pid)", cpu: cpu,
                              residentBytes: task.pti_resident_size))
        }
        appTimes = current
        appSampleTime = now
        apps.sort { $0.cpu == $1.cpu ? $0.id < $1.id : $0.cpu > $1.cpu }
        return Array(apps.prefix(3))
    }

    private func sample() {
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        var value = SystemStatsSnapshot()
        if detailsVisible {
            value.topApps = sampleApps()
            let now = ProcessInfo.processInfo.systemUptime
            if now >= nextDiskCheck {
                let volume = FileManager.default.homeDirectoryForCurrentUser
                let space = try? volume.resourceValues(forKeys: [.volumeAvailableCapacityKey])
                diskFree = space?.volumeAvailableCapacity.map(Int64.init)
                nextDiskCheck = now + 30
            }
            value.diskFree = diskFree
        }
        var cpu = host_cpu_load_info()
        var cpuCount = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let cpuResult = withUnsafeMutablePointer(to: &cpu) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(cpuCount)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &cpuCount)
            }
        }
        if cpuResult == KERN_SUCCESS {
            let ticks = cpu.cpu_ticks
            let total = UInt64(ticks.0) + UInt64(ticks.1) + UInt64(ticks.2) + UInt64(ticks.3)
            let idle = UInt64(ticks.2)
            if let old = previousCPU, total > old.total, idle >= old.idle {
                value.cpu = min(1, max(0, 1 - Double(idle - old.idle) / Double(total - old.total)))
            }
            previousCPU = (total, idle)
        }
        var vm = vm_statistics64()
        var vmCount = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let vmResult = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(vmCount)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &vmCount)
            }
        }
        if vmResult == KERN_SUCCESS {
            value.memoryTotal = Double(ProcessInfo.processInfo.physicalMemory)
            // App memory + wired + compressed, excluding purgeable pages.
            let pages = max(0, Double(vm.active_count) + Double(vm.inactive_count)
                + Double(vm.wire_count) + Double(vm.compressor_page_count)
                - Double(vm.purgeable_count) - Double(vm.external_page_count))
            value.memoryUsed = min(value.memoryTotal, pages * Double(vm_kernel_page_size))
            value.memory = value.memoryUsed / value.memoryTotal
        }
        let now = ProcessInfo.processInfo.systemUptime
        value.uptimeMinutes = Int(now / 60)
        var addresses: UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&addresses) == 0 {
            defer { freeifaddrs(addresses) }
            var cursor = addresses
            var counters: [String: (received: UInt64, sent: UInt64)] = [:]
            while let entry = cursor {
                let interface = entry.pointee
                if let address = interface.ifa_addr, Int32(address.pointee.sa_family) == AF_LINK,
                   interface.ifa_flags & UInt32(IFF_UP) != 0,
                   interface.ifa_flags & UInt32(IFF_LOOPBACK) == 0,
                   let data = interface.ifa_data {
                    let name = String(cString: interface.ifa_name)
                    // Physical network interfaces; exclude VPN tunnels and peer-to-peer duplication.
                    if name.hasPrefix("en") {
                        let stats = data.assumingMemoryBound(to: if_data.self).pointee
                        counters[name] = (UInt64(stats.ifi_ibytes), UInt64(stats.ifi_obytes))
                    }
                }
                cursor = interface.ifa_next
            }
            if let oldTime = previousTime, now > oldTime {
                var received: UInt64 = 0
                var sent: UInt64 = 0
                for (name, current) in counters {
                    if let old = previousNetwork[name], current.received >= old.received, current.sent >= old.sent {
                        received += current.received - old.received
                        sent += current.sent - old.sent
                    }
                }
                value.download = Double(received) / (now - oldTime)
                value.upload = Double(sent) / (now - oldTime)
            }
            previousNetwork = counters
            previousTime = now
        }
        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] {
            for source in sources {
                guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                      description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                      let current = description[kIOPSCurrentCapacityKey] as? Double,
                      let maximum = description[kIOPSMaxCapacityKey] as? Double, maximum > 0 else { continue }
                value.battery = min(1, max(0, current / maximum))
                value.charging = description[kIOPSIsChargingKey] as? Bool ?? false
                break
            }
        }
        if let cpu = value.cpu {
            history.append(cpu)
            if history.count > 60 { history.removeFirst(history.count - 60) }
        }
        if let memory = value.memory {
            memoryHistory.append(memory)
            if memoryHistory.count > 60 { memoryHistory.removeFirst(memoryHistory.count - 60) }
        }
        value.memoryHistory = memoryHistory
        value.history = history
        let result = value
        DispatchQueue.main.async { [weak self] in self?.snapshot = result }
    }
}
