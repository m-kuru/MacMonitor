import Darwin
import Foundation

struct MonitorSample: Sendable {
    let timestamp: Date
    let cpuPercent: Double?
    let memoryUsedBytes: UInt64?
    let memoryTotalBytes: UInt64?
    let diskUsedBytes: UInt64?
    let diskTotalBytes: UInt64?
    let downloadBps: Double?
    let uploadBps: Double?
    let uptime: TimeInterval
    let thermalState: ProcessInfo.ThermalState
    let temperatureC: Double?
    let appUsage: AppUsageRanking?
}

final class MetricSampler {
    private struct NetworkCounters {
        let received: UInt64
        let sent: UInt64
    }

    private struct NetworkSnapshot {
        let interfaces: [UInt16: NetworkCounters]
        let timestamp: TimeInterval
    }

    private let process = ProcessInfo.processInfo
    private let host = mach_host_self()
    private let temperature = TemperatureReader()
    private let applications = AppUsageSampler()
    private var previousCPULoad: host_cpu_load_info_data_t?
    private var previousNetwork: NetworkSnapshot?
    private var cachedDisk: (value: (used: UInt64, total: UInt64)?, time: TimeInterval)?

    deinit {
        mach_port_deallocate(mach_task_self_, host)
    }

    func sample(includeApplications: Bool) -> MonitorSample {
        let timestamp = Date()
        let cpu = cpuUsage()
        let physicalMemory = process.physicalMemory
        let disk = diskCapacity()
        let network = networkRates()

        return MonitorSample(
            timestamp: timestamp,
            cpuPercent: cpu,
            memoryUsedBytes: memoryUsed(total: physicalMemory),
            memoryTotalBytes: physicalMemory > 0 ? physicalMemory : nil,
            diskUsedBytes: disk?.used,
            diskTotalBytes: disk?.total,
            downloadBps: network?.download,
            uploadBps: network?.upload,
            uptime: uptime(at: timestamp),
            thermalState: process.thermalState,
            temperatureC: temperature.readCelsius(),
            appUsage: applicationUsage(included: includeApplications)
        )
    }

    private func applicationUsage(included: Bool) -> AppUsageRanking? {
        guard included else {
            applications.reset()
            return nil
        }
        return applications.sample()
    }

    private func uptime(at timestamp: Date) -> TimeInterval {
        // Includes time spent asleep.
        var bootTime = timeval()
        var size = MemoryLayout<timeval>.size
        var mib = [CTL_KERN, KERN_BOOTTIME]
        guard sysctl(&mib, u_int(mib.count), &bootTime, &size, nil, 0) == 0,
              size == MemoryLayout<timeval>.size, bootTime.tv_sec > 0 else {
            return Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1_000_000_000
        }

        let bootSeconds = Double(bootTime.tv_sec) + Double(bootTime.tv_usec) / 1_000_000
        let elapsed = timestamp.timeIntervalSince1970 - bootSeconds
        return max(0, elapsed)
    }

    private func cpuUsage() -> Double? {
        var load = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: load) / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &load) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else {
            previousCPULoad = nil
            return nil
        }

        defer { previousCPULoad = load }
        guard let previousCPULoad else { return nil }

        let (user, system, idle, nice) = load.cpu_ticks
        let (previousUser, previousSystem, previousIdle, previousNice) = previousCPULoad.cpu_ticks
        let busy = UInt64(user &- previousUser) + UInt64(system &- previousSystem) + UInt64(nice &- previousNice)
        let total = busy + UInt64(idle &- previousIdle)
        guard total > 0 else { return nil }
        return 100 * Double(busy) / Double(total)
    }

    private func memoryUsed(total: UInt64) -> UInt64? {
        var pageSize: vm_size_t = 0
        guard total > 0, host_page_size(host, &pageSize) == KERN_SUCCESS, pageSize > 0 else { return nil }

        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: stats) / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }

        // Like Activity Monitor's "Memory Used": app + wired + compressed.
        let appPages = max(0, Int64(stats.internal_page_count) - Int64(stats.purgeable_count))
        let usedPages = UInt64(appPages) + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)
        return min(total, usedPages * UInt64(pageSize))
    }

    private func diskCapacity() -> (used: UInt64, total: UInt64)? {
        let now = process.systemUptime
        if let cachedDisk, now - cachedDisk.time < 10 { return cachedDisk.value }
        let value = finderDiskCapacity() ?? statfsDiskCapacity()
        cachedDisk = (value, now)
        return value
    }

    // Counts purgeable space as free, like Finder does.
    private func finderDiskCapacity() -> (used: UInt64, total: UInt64)? {
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys),
              let total = values.volumeTotalCapacity, total > 0,
              let available = values.volumeAvailableCapacityForImportantUsage,
              available >= 0, available <= Int64(total) else { return nil }
        return (UInt64(Int64(total) - available), UInt64(total))
    }

    private func statfsDiskCapacity() -> (used: UInt64, total: UInt64)? {
        var stats = statfs()
        // The Data volume reports the whole APFS container.
        guard statfs("/System/Volumes/Data", &stats) == 0 || statfs("/", &stats) == 0,
              stats.f_bsize > 0, stats.f_blocks > 0, stats.f_bfree <= stats.f_blocks else { return nil }

        let blockSize = UInt64(stats.f_bsize)
        return ((stats.f_blocks - stats.f_bfree) * blockSize, stats.f_blocks * blockSize)
    }

    private func networkRates() -> (download: Double, upload: Double)? {
        guard let counters = networkCounters() else {
            previousNetwork = nil
            return nil
        }

        let current = NetworkSnapshot(interfaces: counters, timestamp: process.systemUptime)
        defer { previousNetwork = current }
        guard let previousNetwork, counters.count == previousNetwork.interfaces.count else { return nil }
        let interval = current.timestamp - previousNetwork.timestamp
        guard interval > 0 else { return nil }

        var received = 0.0
        var sent = 0.0
        for (index, next) in counters {
            guard let previous = previousNetwork.interfaces[index],
                  next.received >= previous.received, next.sent >= previous.sent else { return nil }
            received += Double(next.received - previous.received)
            sent += Double(next.sent - previous.sent)
        }
        return (received / interval, sent / interval)
    }

    private func networkCounters() -> [UInt16: NetworkCounters]? {
        // IFLIST2 gives 64-bit counters, so they don't wrap.
        var mib = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        let mibCount = u_int(mib.count)
        for _ in 0..<2 {
            var size = 0
            guard sysctl(&mib, mibCount, nil, &size, nil, 0) == 0, size > 0 else { return nil }
            var buffer = [UInt8](repeating: 0, count: size)
            let status = buffer.withUnsafeMutableBytes { sysctl(&mib, mibCount, $0.baseAddress, &size, nil, 0) }
            if status == 0 {
                guard size <= buffer.count else { return nil }
                return buffer.withUnsafeBytes {
                    parseInterfaceCounters(UnsafeRawBufferPointer(start: $0.baseAddress, count: size))
                }
            }
            guard errno == ENOMEM else { return nil }
        }
        return nil
    }

    private func parseInterfaceCounters(_ bytes: UnsafeRawBufferPointer) -> [UInt16: NetworkCounters]? {
        var counters: [UInt16: NetworkCounters] = [:]
        var offset = 0
        while offset < bytes.count {
            guard bytes.count - offset >= 4 else { return nil }
            let length = Int(bytes.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
            guard length >= 4, length <= bytes.count - offset else { return nil }
            defer { offset += length }

            guard bytes[offset + 2] == RTM_VERSION, bytes[offset + 3] == RTM_IFINFO2,
                  length >= MemoryLayout<if_msghdr2>.size else { continue }
            let message = bytes.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)

            guard (message.ifm_flags & (IFF_UP | IFF_RUNNING)) == (IFF_UP | IFF_RUNNING) else { continue }
            var name = [CChar](repeating: 0, count: Int(IFNAMSIZ))
            // Only Wi-Fi/Ethernet (en*), so VPN traffic isn't counted twice.
            let isEthernetOrWiFi = name.withUnsafeMutableBufferPointer { name in
                guard let interfaceName = if_indextoname(UInt32(message.ifm_index), name.baseAddress) else {
                    return false
                }
                return String(cString: interfaceName).hasPrefix("en")
            }
            guard isEthernetOrWiFi else { continue }

            counters[message.ifm_index] = NetworkCounters(
                received: message.ifm_data.ifi_ibytes,
                sent: message.ifm_data.ifi_obytes
            )
        }
        return counters
    }
}
