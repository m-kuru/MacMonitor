import AppKit
import Darwin

struct AppUsageEntry: Sendable {
    let name: String
    let bundlePath: String
    let value: Double
}

struct AppUsageRanking: Sendable {
    let cpu: [AppUsageEntry]
    let memory: [AppUsageEntry]
    let hasCPUBaseline: Bool
}

final class AppUsageSampler {
    static let rankLimit = 3

    private struct Application {
        let id: String
        let name: String
        let bundlePath: String
        let bundlePrefix: String
        let isRegular: Bool
    }

    private struct ProcessRecord {
        let pid: pid_t
        let parent: pid_t
        let birth: UInt64
    }

    private struct ProcessMetadata {
        let birth: UInt64
        let coalition: UInt64?
        let bundledExecutable: String?
    }

    private struct ProcessUsage {
        let cpuTicks: UInt64
        let memoryBytes: UInt64
        let kernelBirth: UInt64?
    }

    private struct CPUReading {
        let birth: UInt64
        let kernelBirth: UInt64?
        let ownerID: String
        let ticks: UInt64
        let timestamp: UInt64
    }

    // Undocumented proc_pidinfo flavor that returns the process coalition ID.
    private static let pidCoalitionInfo: Int32 = 20
    private struct CoalitionInfo {
        var resource: UInt64 = 0
        var reserved: (UInt64, UInt64, UInt64, UInt64) = (0, 0, 0, 0)
    }

    private var processBuffer: [kinfo_proc] = []
    private var pathBuffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
    private var metadata: [pid_t: ProcessMetadata] = [:]
    private var previousCPU: [pid_t: CPUReading] = [:]

    func reset() {
        processBuffer = []
        metadata = [:]
        previousCPU = [:]
    }

    func sample() -> AppUsageRanking {
        let hasCPUBaseline = !previousCPU.isEmpty
        let running = NSWorkspace.shared.runningApplications.filter { !$0.isTerminated && $0.processIdentifier > 0 }
        let processes = processSnapshot() ?? running.compactMap { registeredProcess($0.processIdentifier) }
        let records = Dictionary(processes.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        refreshMetadata(for: records)
        let owners = applicationOwners(running: running, records: records)

        var currentCPU: [pid_t: CPUReading] = [:]
        var cpuTotals: [String: Double] = [:]
        var memoryTotals: [String: Double] = [:]
        var applications: [String: Application] = [:]
        for (pid, app) in owners {
            guard let process = records[pid], let usage = processUsage(process) else { continue }
            let reading = CPUReading(
                birth: process.birth,
                kernelBirth: usage.kernelBirth,
                ownerID: app.id,
                ticks: usage.cpuTicks,
                timestamp: mach_absolute_time()
            )
            currentCPU[pid] = reading
            applications[app.id] = app
            memoryTotals[app.id, default: 0] += Double(usage.memoryBytes)

            guard let previous = previousCPU[pid], previous.birth == reading.birth,
                  previous.kernelBirth == reading.kernelBirth, previous.ownerID == reading.ownerID,
                  reading.ticks >= previous.ticks, reading.timestamp > previous.timestamp else { continue }
            // Both values are in Mach ticks, so one fully busy core = 100%.
            cpuTotals[app.id, default: 0] += 100 * Double(reading.ticks - previous.ticks)
                / Double(reading.timestamp - previous.timestamp)
        }
        previousCPU = currentCPU

        return AppUsageRanking(
            cpu: top(cpuTotals, applications: applications),
            memory: top(memoryTotals, applications: applications),
            hasCPUBaseline: hasCPUBaseline
        )
    }

    private func top(_ totals: [String: Double], applications: [String: Application]) -> [AppUsageEntry] {
        Array(totals.compactMap { id, value in
            applications[id].map { AppUsageEntry(name: $0.name, bundlePath: $0.bundlePath, value: value) }
        }.sorted {
            $0.value == $1.value ? $0.name < $1.name : $0.value > $1.value
        }.prefix(Self.rankLimit))
    }

    private func applicationOwners(
        running: [NSRunningApplication], records: [pid_t: ProcessRecord]
    ) -> [pid_t: Application] {
        let candidates = running.compactMap { app -> (pid_t, Application)? in
            let pid = app.processIdentifier
            let policy = app.activationPolicy
            guard records[pid] != nil, policy != .prohibited, let bundle = app.bundleURL,
                  bundle.pathExtension.lowercased() == "app" else { return nil }
            let name = app.localizedName ?? bundle.deletingPathExtension().lastPathComponent
            return (pid, Application(
                id: app.bundleIdentifier ?? bundle.path,
                name: name,
                bundlePath: bundle.path,
                bundlePrefix: bundle.path + "/",
                isRegular: policy == .regular
            ))
        }.sorted { $0.1.bundlePrefix.count < $1.1.bundlePrefix.count }

        var roots: [Application] = []
        var owners: [pid_t: Application] = [:]
        var coalitionOwners: [UInt64: Application] = [:]
        var sharedCoalitions: Set<UInt64> = []
        for (pid, candidate) in candidates {
            let root = roots.first { candidate.bundlePrefix.hasPrefix($0.bundlePrefix) } ?? candidate
            if root.bundlePrefix == candidate.bundlePrefix && !roots.contains(where: { $0.bundlePrefix == root.bundlePrefix }) {
                roots.append(root)
            }
            owners[pid] = root

            guard let coalition = metadata[pid]?.coalition else { continue }
            if let other = coalitionOwners[coalition] {
                if root.isRegular && !other.isRegular {
                    coalitionOwners[coalition] = root
                    sharedCoalitions.remove(coalition)
                } else if root.isRegular == other.isRegular && root.id != other.id {
                    sharedCoalitions.insert(coalition)
                }
            } else {
                coalitionOwners[coalition] = root
            }
        }
        for coalition in sharedCoalitions { coalitionOwners.removeValue(forKey: coalition) }

        for (pid, info) in metadata {
            let coalitionOwner = info.coalition.flatMap { coalitionOwners[$0] }
            if let current = owners[pid] {
                if !current.isRegular, let coalitionOwner, coalitionOwner.isRegular {
                    owners[pid] = coalitionOwner
                }
            } else if let coalitionOwner {
                owners[pid] = coalitionOwner
            } else if let path = info.bundledExecutable {
                owners[pid] = roots.first { path.hasPrefix($0.bundlePrefix) }
            }
        }

        for process in records.values where owners[process.pid] == nil {
            var child = process
            while let parent = records[child.parent], parent.birth < child.birth {
                if let owner = owners[parent.pid] {
                    owners[process.pid] = owner
                    break
                }
                child = parent
            }
        }
        return owners
    }

    private func refreshMetadata(for processes: [pid_t: ProcessRecord]) {
        metadata = metadata.filter { processes[$0.key]?.birth == $0.value.birth }
        for (pid, process) in processes where metadata[pid] == nil {
            var info = CoalitionInfo()
            let size = Int32(MemoryLayout<CoalitionInfo>.size)
            let hasCoalition = proc_pidinfo(pid, Self.pidCoalitionInfo, 0, &info, size) == size && info.resource > 1
            let path = pathBuffer.withUnsafeMutableBufferPointer { buffer -> String? in
                guard let address = buffer.baseAddress,
                      proc_pidpath(pid, address, UInt32(buffer.count)) > 0 else { return nil }
                let path = String(cString: address)
                return path.contains(".app/") ? path : nil
            }
            metadata[pid] = ProcessMetadata(birth: process.birth, coalition: hasCoalition ? info.resource : nil, bundledExecutable: path)
        }
    }

    private func processSnapshot() -> [ProcessRecord]? {
        var mib = [CTL_KERN, KERN_PROC, KERN_PROC_UID, Int32(bitPattern: geteuid())]
        let mibCount = UInt32(mib.count)
        let stride = MemoryLayout<kinfo_proc>.stride
        for _ in 0..<2 {
            if processBuffer.isEmpty {
                var size = 0
                guard sysctl(&mib, mibCount, nil, &size, nil, 0) == 0, size > 0 else { return nil }
                processBuffer = [kinfo_proc](repeating: kinfo_proc(), count: size / stride + 32)
            }
            var size = processBuffer.count * stride
            let status = processBuffer.withUnsafeMutableBytes {
                sysctl(&mib, mibCount, $0.baseAddress, &size, nil, 0)
            }
            if status == 0 {
                guard size % stride == 0, size / stride <= processBuffer.count else { return nil }
                return processBuffer.prefix(size / stride).compactMap { entry in
                    let process = entry.kp_proc
                    let birth = process.p_un.__p_starttime
                    guard process.p_pid > 0, process.p_stat != SZOMB, birth.tv_sec > 0, birth.tv_usec >= 0 else { return nil }
                    return ProcessRecord(
                        pid: process.p_pid,
                        parent: entry.kp_eproc.e_ppid,
                        birth: UInt64(birth.tv_sec) * 1_000_000 + UInt64(birth.tv_usec)
                    )
                }
            }
            guard errno == ENOMEM else { return nil }
            processBuffer = []
        }
        return nil
    }

    private func registeredProcess(_ pid: pid_t) -> ProcessRecord? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size,
              info.pbi_uid == geteuid(), info.pbi_status != SZOMB, info.pbi_start_tvsec > 0 else { return nil }
        return ProcessRecord(
            pid: pid,
            parent: pid_t(bitPattern: info.pbi_ppid),
            birth: info.pbi_start_tvsec * 1_000_000 + info.pbi_start_tvusec
        )
    }

    private func processUsage(_ process: ProcessRecord) -> ProcessUsage? {
        var usage = rusage_info_v0()
        let result = withUnsafeMutablePointer(to: &usage) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(process.pid, RUSAGE_INFO_V0, $0)
            }
        }
        if result == 0 {
            guard usage.ri_proc_exit_abstime == 0 else { return nil }
            return ProcessUsage(
                cpuTicks: usage.ri_user_time + usage.ri_system_time,
                memoryBytes: usage.ri_phys_footprint > 0 ? usage.ri_phys_footprint : usage.ri_resident_size,
                kernelBirth: usage.ri_proc_start_abstime
            )
        }

        var info = proc_taskallinfo()
        let size = Int32(MemoryLayout<proc_taskallinfo>.size)
        guard proc_pidinfo(process.pid, PROC_PIDTASKALLINFO, 0, &info, size) == size,
              info.pbsd.pbi_status != SZOMB,
              info.pbsd.pbi_start_tvsec * 1_000_000 + info.pbsd.pbi_start_tvusec == process.birth else { return nil }
        return ProcessUsage(
            cpuTicks: info.ptinfo.pti_total_user + info.ptinfo.pti_total_system,
            memoryBytes: info.ptinfo.pti_resident_size,
            kernelBirth: nil
        )
    }
}
