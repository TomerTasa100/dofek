import AppKit
import IOKit
import IOKit.ps

// Everything here reads kernel counters directly (libproc, Mach, IOKit) and never spawns a process.

struct Proc {
    let pid: pid_t, ppid: pid_t, uid: uid_t
    let path: String
    let name: String
    let role: Role
    let start: TimeInterval
    var cores: Double = 0          // CPU use in units of one core
    var footprint: UInt64 = 0
    var watts: Double = 0          // CPU energy only

    /// Worked out once per process, because comparing paths for hundreds of processes every few seconds adds up.
    enum Role { case session, modelRunner, other }
    static func role(_ path: String, _ name: String) -> Role {
        if name == "claude" && path.contains("/claude-code/") || path.contains("/share/claude/versions/") { return .session }
        if name == "ollama" || name.hasPrefix("llama-") || name.hasPrefix("mlx") || path.contains("/Draw Things.app/")
            || path.contains("/LM Studio.app/") { return .modelRunner }
        return .other
    }
}

final class ProcessProbe {
    private struct Identity {
        let start: TimeInterval; let path: String; let name: String; let role: Proc.Role; let ppid: pid_t; let uid: uid_t
        init(start: TimeInterval, path: String, ppid: pid_t, uid: uid_t) {
            self.start = start; self.path = path; self.ppid = ppid; self.uid = uid
            name = path.split(separator: "/").last.map(String.init) ?? ""
            role = Proc.role(path, name)
        }
    }
    private var identities: [pid_t: Identity] = [:]
    private var lastUse: [pid_t: (cpu: UInt64, energy: UInt64)] = [:]
    private static let ticksPerSecond: Double = {
        var t = mach_timebase_info_data_t(); mach_timebase_info(&t)
        return 1e9 * Double(t.denom) / Double(t.numer)
    }()
    private var lastTime: UInt64 = 0
    private var pids = [pid_t](repeating: 0, count: 4096)
    private var pathBuffer = [CChar](repeating: 0, count: 4096)
    private let me = getuid()

    /// A quick pass asks only for CPU and memory of our own processes; a full pass also re-reads who is who.
    func sample(full: Bool) -> [Proc] {
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        let now = mach_absolute_time()
        let elapsed = lastTime == 0 ? 0 : Double(now - lastTime)
        lastTime = now
        var result: [Proc] = []; result.reserveCapacity(count)
        var useNow: [pid_t: (cpu: UInt64, energy: UInt64)] = [:]; useNow.reserveCapacity(count)
        var seen: [pid_t: Identity] = [:]; seen.reserveCapacity(count)

        for pid in pids.prefix(max(0, count)) where pid > 0 {
            guard let id = (full ? nil : identities[pid]) ?? identify(pid) else { continue }
            seen[pid] = id
            var p = Proc(pid: pid, ppid: id.ppid, uid: id.uid, path: id.path, name: id.name, role: id.role, start: id.start)
            if id.uid == me {
                var usage = rusage_info_v6()
                let ok = withUnsafeMutablePointer(to: &usage) {
                    $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V6, $0) }
                }
                if ok == 0 {
                    let cpu = usage.ri_user_time + usage.ri_system_time
                    useNow[pid] = (cpu, usage.ri_energy_nj)
                    if elapsed > 0, let before = lastUse[pid], cpu >= before.cpu, usage.ri_energy_nj >= before.energy {
                        p.cores = Double(cpu - before.cpu) / elapsed
                        p.watts = Double(usage.ri_energy_nj - before.energy) / 1e9 / (elapsed / Self.ticksPerSecond)
                    }
                    p.footprint = usage.ri_phys_footprint
                }
            }
            result.append(p)
        }
        lastUse = useNow
        identities = seen
        return result
    }

    private func identify(_ pid: pid_t) -> Identity? {
        let known = identities[pid]
        var bsd = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        if proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, size) == size {
            let start = TimeInterval(bsd.pbi_start_tvsec), ppid = pid_t(bsd.pbi_ppid)
            if let known, known.start == start, known.ppid == ppid { return known }
            return Identity(start: start, path: path(of: pid), ppid: ppid, uid: bsd.pbi_uid)
        }
        // Other users' processes only give the short record: enough to know they exist.
        var short = proc_bsdshortinfo()
        let shortSize = Int32(MemoryLayout<proc_bsdshortinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &short, shortSize) == shortSize else { return nil }
        return Identity(start: 0, path: path(of: pid), ppid: pid_t(short.pbsi_ppid), uid: short.pbsi_uid)
    }

    private func path(of pid: pid_t) -> String {
        proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count)) > 0 ? String(cString: pathBuffer) : ""
    }
}

func workingDirectory(of pid: pid_t) -> String? {
    var info = proc_vnodepathinfo()
    let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
    guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
    return withUnsafePointer(to: &info.pvi_cdir.vip_path) {
        $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
    }
}

func listeningPorts(of pid: pid_t) -> [Int] {
    let bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
    guard bytes > 0 else { return [] }
    let stride = MemoryLayout<proc_fdinfo>.stride
    var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(bytes) / stride + 8)
    let got = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &fds, Int32(fds.count * stride))
    var ports = Set<Int>()
    for fd in fds.prefix(max(0, Int(got) / stride)) where fd.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
        var s = socket_fdinfo()
        let size = Int32(MemoryLayout<socket_fdinfo>.size)
        guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDSOCKETINFO, &s, size) == size,
              s.psi.soi_kind == Int32(SOCKINFO_TCP),
              s.psi.soi_proto.pri_tcp.tcpsi_state == Int32(TSI_S_LISTEN) else { continue }
        let raw = UInt16(truncatingIfNeeded: s.psi.soi_proto.pri_tcp.tcpsi_ini.insi_lport)
        ports.insert(Int(UInt16(bigEndian: raw)))
    }
    return ports.sorted()
}

/// The app macOS holds responsible for a process, e.g. Docker for its virtual machine.
let responsiblePid: (pid_t) -> pid_t = {
    typealias Fn = @convention(c) (pid_t) -> pid_t
    guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid")
    else { return { $0 } }
    let fn = unsafeBitCast(symbol, to: Fn.self)
    return { fn($0) }
}()

final class SystemProbe {
    private var lastTicks: [(busy: UInt32, idle: UInt32)] = []

    func coreLoads() -> [Double] {
        var n: natural_t = 0, info: processor_info_array_t?, infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &n, &info, &infoCount) == KERN_SUCCESS,
              let info else { return [] }
        defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(infoCount) * 4) }
        var ticks: [(busy: UInt32, idle: UInt32)] = []
        for c in 0..<Int(n) {
            let b = c * Int(CPU_STATE_MAX)
            func t(_ s: Int32) -> UInt32 { UInt32(bitPattern: info[b + Int(s)]) }
            ticks.append((t(CPU_STATE_USER) &+ t(CPU_STATE_SYSTEM) &+ t(CPU_STATE_NICE), t(CPU_STATE_IDLE)))
        }
        defer { lastTicks = ticks }
        guard lastTicks.count == ticks.count else { return [Double](repeating: 0, count: ticks.count) }
        return zip(ticks, lastTicks).map { now, old in
            let busy = Double(now.busy &- old.busy), idle = Double(now.idle &- old.idle)
            return busy + idle > 0 ? busy / (busy + idle) : 0
        }
    }

    static let totalMemory = ProcessInfo.processInfo.physicalMemory

    private var lastSwap: (pages: UInt64, at: Date)?

    /// `used` has the definition Activity Monitor uses for "Memory Used": app memory + wired + compressed.
    func memory() -> (used: UInt64, swap: UInt64, swapRate: Double, available: Double) {
        var v = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &v) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return (0, 0, 0, 0) }
        let app = UInt64(v.internal_page_count) - min(UInt64(v.internal_page_count), UInt64(v.purgeable_count))
        let page = UInt64(getpagesize()), used = (app + UInt64(v.wire_count) + UInt64(v.compressor_page_count)) * page

        let moved = (pages: v.swapins + v.swapouts, at: Date())
        var rate = 0.0
        if let before = lastSwap, moved.pages >= before.pages {
            rate = Double((moved.pages - before.pages) * page) / max(0.1, moved.at.timeIntervalSince(before.at))
        }
        lastSwap = moved
        var swap = xsw_usage(), swapSize = MemoryLayout<xsw_usage>.size
        sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0)
        var level: Int32 = 0, levelSize = MemoryLayout<Int32>.size
        sysctlbyname("kern.memorystatus_level", &level, &levelSize, nil, 0)
        return (used, swap.xsu_used, rate, Double(level) / 100)
    }

    /// 1 normal, 2 warning, 4 critical.
    func memoryPressure() -> Int {
        var level: Int32 = 1, size = MemoryLayout<Int32>.size
        sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0)
        return Int(level)
    }

    func battery() -> Battery? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            guard let d = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType, let now = d[kIOPSCurrentCapacityKey] as? Int else { continue }
            let onBattery = d[kIOPSPowerSourceStateKey] as? String == kIOPSBatteryPowerValue
            let left = d[kIOPSTimeToEmptyKey] as? Int ?? -1
            return Battery(percent: now, onBattery: onBattery, charging: d[kIOPSIsChargingKey] as? Bool ?? false,
                           minutesLeft: onBattery && left > 0 ? left : nil)
        }
        return nil
    }

    private var lastGPU: (time: [UInt64: UInt64], at: Date)?   // GPU nanoseconds of every open connection to it

    /// The load of the GPU, the memory it holds, and the share of each process. The driver counts all users' processes.
    func gpu() -> (load: Double, memory: UInt64, byPid: [pid_t: Double]) {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS
        else { return (0, 0, [:]) }
        defer { IOObjectRelease(iterator) }
        func property(_ entry: io_registry_entry_t, _ name: String) -> Any? { IORegistryEntryCreateCFProperty(entry, name as CFString, nil, 0)?.takeRetainedValue() }
        var load = 0.0, memory: UInt64 = 0, time: [UInt64: UInt64] = [:], byPid: [pid_t: Double] = [:]
        let now = Date(), elapsed = lastGPU.map { now.timeIntervalSince($0.at) * 1e9 } ?? 0
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            if let stats = property(service, "PerformanceStatistics") as? [String: Any] {
                load = max(load, ((stats["Device Utilization %"] as? NSNumber)?.doubleValue ?? 0) / 100)
                memory += (stats["In use system memory"] as? NSNumber)?.uint64Value ?? 0
            }
            var children: io_iterator_t = 0
            guard IORegistryEntryGetChildIterator(service, kIOServicePlane, &children) == KERN_SUCCESS else { continue }
            defer { IOObjectRelease(children) }
            while case let client = IOIteratorNext(children), client != 0 {
                defer { IOObjectRelease(client) }
                guard let uses = property(client, "AppUsage") as? [[String: Any]], !uses.isEmpty else { continue }
                var id: UInt64 = 0
                IORegistryEntryGetRegistryEntryID(client, &id)
                let spent = uses.reduce(UInt64(0)) { $0 + (($1["accumulatedGPUTime"] as? NSNumber)?.uint64Value ?? 0) }
                time[id] = spent
                // A connection that was not there before did all of its work since then.
                let before = lastGPU?.time[id] ?? 0
                guard elapsed > 0, spent > before, let creator = property(client, "IOUserClientCreator") as? String,   // "pid 225, ollama"
                      let pid = creator.split(separator: ",").first?.split(separator: " ").last.flatMap({ pid_t($0) }) else { continue }
                byPid[pid, default: 0] += min(1, Double(spent - before) / elapsed)
            }
        }
        lastGPU = (time, now)
        // The driver's own number is one short moment. The work of the processes since the last look is steadier.
        if elapsed > 0, !time.isEmpty { load = min(1, byPid.values.reduce(0, +)) }
        return (load, memory, byPid)
    }
}

/// Disk numbers change slowly and cost more to read, so this runs rarely and on its own queue. It only ever reads.
final class DiskProbe {
    private var trashStamp: Date?
    private var disk = Disk()

    func read(dockerRunning: Bool) -> Disk {
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        if let v = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: keys) {
            disk.total = Int64(v.volumeTotalCapacity ?? 0)
            disk.free = v.volumeAvailableCapacityForImportantUsage ?? 0
        }
        disk.files = Self.used("/System/Volumes/Data")
        disk.system = Self.used("/") + Self.used("/System/Volumes/Preboot")
        disk.swap = Self.used("/System/Volumes/VM")
        readTrash()
        if dockerRunning, let df = LocalHTTP.json("/system/df", unixSocket: dockerSocket, timeout: 60) as? [String: Any] {
            func sum(_ key: String, _ size: ([String: Any]) -> Any?) -> Int64 {
                (df[key] as? [[String: Any]] ?? []).reduce(0) { $0 + max(0, (size($1) as? NSNumber)?.int64Value ?? 0) }
            }
            let images = df["Images"] as? [[String: Any]] ?? []
            var d = DockerDisk()
            d.images = (df["LayersSize"] as? NSNumber)?.int64Value ?? 0
            d.cache = sum("BuildCache") { $0["Size"] }
            d.spareCache = sum("BuildCache") { $0["Shared"] as? Bool == true || $0["InUse"] as? Bool == true ? nil : $0["Size"] }
            d.volumes = sum("Volumes") { ($0["UsageData"] as? [String: Any])?["Size"] }
            d.containers = sum("Containers") { $0["SizeRw"] }
            d.biggest = images.map { image in
                let tag = (image["RepoTags"] as? [String])?.first ?? "unnamed"
                return (tag.hasSuffix(":latest") ? String(tag.dropLast(7)) : tag, (image["Size"] as? NSNumber)?.int64Value ?? 0)
            }.sorted { $0.1 > $1.1 }.prefix(4).map { $0 }
            disk.dockerParts = d
            disk.docker = d.images + d.cache + d.volumes + d.containers
        } else if !dockerRunning {
            disk.dockerParts = nil
        }
        return disk
    }

    /// APFS volumes share one pool of free space, so each one has to be asked what it takes itself.
    private static func used(_ volume: String) -> Int64 {
        var list = attrlist()
        list.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
        list.volattr = attrgroup_t(ATTR_VOL_INFO) | attrgroup_t(ATTR_VOL_SPACEUSED)
        var reply = [UInt8](repeating: 0, count: 64)
        guard getattrlist(volume, &list, &reply, reply.count, 0) == 0 else { return 0 }
        return reply.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: Int64.self) }
    }

    private func readTrash() {
        let url = URL(fileURLWithPath: NSHomeDirectory() + "/.Trash")
        guard (try? FileManager.default.contentsOfDirectory(atPath: url.path)) != nil else { disk.trash = nil; trashStamp = nil; return }
        let stamp = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        if stamp != nil, stamp == trashStamp { return }
        trashStamp = stamp
        var total: Int64 = 0
        let files = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.totalFileAllocatedSizeKey])
        while let file = files?.nextObject() as? URL {
            autoreleasepool { total += Int64((try? file.resourceValues(forKeys: [.totalFileAllocatedSizeKey]))?.totalFileAllocatedSize ?? 0) }
        }
        disk.trash = total
    }
}

/// The command line of one of our own processes.
func commandLine(of pid: pid_t) -> String {
    var mib = [CTL_KERN, KERN_PROCARGS2, pid], size = 0
    guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 0 else { return "" }
    var buffer = [UInt8](repeating: 0, count: size)
    guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0 else { return "" }
    return String(decoding: buffer.prefix(size).map { $0 == 0 ? 32 : $0 }, as: UTF8.self)
}

/// What Claude Code writes down about one running conversation.
struct SessionInfo {
    let name: String?
    let folder: String
    let isIdle: Bool
    let since: Date           // when it last went quiet or started working
    let record: String?       // the desktop app's own record, which has the title when the name is a made-up one
}

/// Reads Claude Code's small per-process files, and only again when they change.
final class SessionBook {
    private var known: [pid_t: (stamp: timespec, info: SessionInfo)] = [:]
    private var titles: [String: (title: String?, at: Date)] = [:]
    private let folder = NSHomeDirectory() + "/.claude/sessions/"

    func info(_ pid: pid_t) -> SessionInfo? {
        let path = folder + "\(pid).json"
        var st = stat()
        guard stat(path, &st) == 0 else { known[pid] = nil; return nil }
        if let k = known[pid], k.stamp.tv_sec == st.st_mtimespec.tv_sec, k.stamp.tv_nsec == st.st_mtimespec.tv_nsec { return k.info }
        guard let data = FileManager.default.contents(atPath: path),
              let d = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let status = d["status"] as? String else { return known[pid]?.info }
        let since = (d["statusUpdatedAt"] ?? d["updatedAt"] ?? d["startedAt"]) as? NSNumber
        let info = SessionInfo(name: d["nameSource"] as? String == "derived" ? nil : d["name"] as? String, folder: d["cwd"] as? String ?? "", isIdle: status == "idle",
                               since: Date(timeIntervalSince1970: (since?.doubleValue ?? 0) / 1000), record: d["hostSessionId"] as? String)
        known[pid] = (st.st_mtimespec, info)
        return info
    }

    func forget(except alive: Set<pid_t>) { known = known.filter { alive.contains($0.key) } }

    /// The title shown in the Claude app. These records are large, so this runs only when the list is open.
    func title(_ record: String) -> String? {
        if let t = titles[record], Date().timeIntervalSince(t.at) < 120 { return t.title }
        let files = FileManager.default, root = NSHomeDirectory() + "/Library/Application Support/Claude/claude-code-sessions"
        var title: String?
        search: for a in (try? files.contentsOfDirectory(atPath: root)) ?? [] {
            for b in (try? files.contentsOfDirectory(atPath: root + "/" + a)) ?? [] {
                guard let data = files.contents(atPath: "\(root)/\(a)/\(b)/\(record).json") else { continue }
                title = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["title"] as? String
                break search
            }
        }
        titles[record] = (title, Date())
        return title
    }
}

let dockerSocket = NSHomeDirectory() + "/.docker/run/docker.sock"

/// A tiny blocking HTTP client for local endpoints. It keeps URLSession (and its memory) out of the app.
enum LocalHTTP {
    struct Reply { let status: Int; let body: Data }

    static func json(_ path: String, unixSocket: String? = nil, port: UInt16 = 0, timeout: Int = 2) -> Any? {
        guard let r = send("GET", path, unixSocket: unixSocket, port: port, timeout: timeout), r.status == 200 else { return nil }
        return try? JSONSerialization.jsonObject(with: r.body)
    }

    static func send(_ method: String, _ path: String, unixSocket: String? = nil, port: UInt16 = 0,
                     body: Data = Data(), timeout: Int) -> Reply? {
        let fd = socket(unixSocket == nil ? AF_INET : AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var limit = timeval(tv_sec: timeout, tv_usec: 0), on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))

        let connected: Int32
        if let unixSocket {
            var addr = sockaddr_un(); addr.sun_family = sa_family_t(AF_UNIX)
            let capacity = MemoryLayout.size(ofValue: addr.sun_path)
            guard unixSocket.utf8.count < capacity else { return nil }
            withUnsafeMutablePointer(to: &addr.sun_path) {
                $0.withMemoryRebound(to: CChar.self, capacity: capacity) { _ = strlcpy($0, unixSocket, capacity) }
            }
            connected = withUnsafePointer(to: &addr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
            }
        } else {
            var addr = sockaddr_in(); addr.sin_family = sa_family_t(AF_INET)
            addr.sin_port = port.bigEndian; addr.sin_addr.s_addr = inet_addr("127.0.0.1")
            connected = withUnsafePointer(to: &addr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
            }
        }
        guard connected == 0 else { return nil }

        var request = Data("\(method) \(path) HTTP/1.0\r\nHost: localhost\r\nContent-Length: \(body.count)\r\n\r\n".utf8)
        request.append(body)
        guard request.withUnsafeBytes({ write(fd, $0.baseAddress, $0.count) }) == request.count else { return nil }
        var data = Data(), buffer = [UInt8](repeating: 0, count: 16384)
        while data.count < 4_000_000 {
            let n = read(fd, &buffer, buffer.count)
            if n <= 0 { break }
            data.append(contentsOf: buffer[0..<n])
        }
        guard let split = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let head = String(decoding: data[..<split.lowerBound], as: UTF8.self).split(separator: " ")
        return Reply(status: head.count > 1 ? Int(head[1]) ?? 0 : 0, body: Data(data[split.upperBound...]))
    }
}
