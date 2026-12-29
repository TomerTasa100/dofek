import AppKit

/// What pressing "close" on a row does. Everything asks politely first; force is a separate, explicit press.
indirect enum Stopper: Equatable {
    case processes([ProcessID])
    case containers([String])
    case unloadModel(String)
    case quitApp(pid_t)
    case all([Stopper])
}

/// A pid alone can be reused by another process, so it always travels with its start time.
struct ProcessID: Hashable {
    let pid: pid_t
    let start: TimeInterval
    var isAlive: Bool {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size
            && TimeInterval(info.pbi_start_tvsec) == start && info.pbi_uid == getuid() && info.pbi_status != UInt32(SZOMB)
    }
}

enum Closer {
    /// Blocking; call it off the main thread. Returns true when the thing is really gone.
    static func run(_ stopper: Stopper, force: Bool) -> Bool {
        switch stopper {
        case .all(let parts):
            return parts.map { run($0, force: force) }.allSatisfy { $0 }
        case .processes(let roots): return terminate(roots, force: force)
        case .containers(let ids):
            // "stop" keeps the container and its data; it can be started again.
            var stopped = true
            for id in ids {
                let status = LocalHTTP.send("POST", "/containers/\(id)/stop", unixSocket: dockerSocket, timeout: 30)?.status ?? 0
                stopped = stopped && (status == 204 || status == 304)
            }
            return stopped
        case .unloadModel(let name):
            guard let body = try? JSONSerialization.data(withJSONObject: ["model": name, "keep_alive": 0]) else { return false }
            return LocalHTTP.send("POST", "/api/generate", port: 11434, body: body, timeout: 30)?.status == 200
        case .quitApp(let pid):
            guard let app = NSRunningApplication(processIdentifier: pid) else { return true }
            _ = force ? app.forceTerminate() : app.terminate()
            return wait(5) { app.isTerminated }
        }
    }

    /// Starts containers in order. A container with a health check gets time to become healthy before the next one starts.
    static func start(containers ids: [String]) -> Bool {
        var started = true
        for id in ids {
            let status = LocalHTTP.send("POST", "/containers/\(id)/start", unixSocket: dockerSocket, timeout: 30)?.status ?? 0
            guard status == 204 || status == 304 else { started = false; continue }
            guard id != ids.last else { break }
            _ = wait(25) {
                let info = LocalHTTP.json("/containers/\(id)/json", unixSocket: dockerSocket) as? [String: Any]
                let health = ((info?["State"] as? [String: Any])?["Health"] as? [String: Any])?["Status"] as? String
                return health == nil || health == "healthy" || health == "none"
            }
        }
        return started
    }

    private static func terminate(_ roots: [ProcessID], force: Bool) -> Bool {
        let family = roots + descendants(of: roots)
        let signal = force ? SIGKILL : SIGTERM
        for p in roots where p.isAlive { kill(p.pid, signal) }
        if !wait(3, until: { !family.contains(where: \.isAlive) }) {
            for p in family where p.isAlive { kill(p.pid, signal) }
        }
        return wait(3) { !family.contains(where: \.isAlive) }
    }

    /// Child processes, so that a server does not leave its helpers behind.
    private static func descendants(of roots: [ProcessID]) -> [ProcessID] {
        var pids = [pid_t](repeating: 0, count: 4096)
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        var children: [pid_t: [ProcessID]] = [:]
        for pid in pids.prefix(max(0, count)) where pid > 1 && pid != getpid() {
            var info = proc_bsdinfo()
            let size = Int32(MemoryLayout<proc_bsdinfo>.size)
            guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size, info.pbi_uid == getuid() else { continue }
            children[pid_t(info.pbi_ppid), default: []].append(ProcessID(pid: pid, start: TimeInterval(info.pbi_start_tvsec)))
        }
        var found: [ProcessID] = [], queue = roots.filter(\.isAlive).map(\.pid), seen = Set(queue)
        while let next = queue.popLast() {
            for child in children[next] ?? [] where seen.insert(child.pid).inserted { found.append(child); queue.append(child.pid) }
        }
        return found
    }

    private static func wait(_ seconds: Double, until done: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end { if done() { return true }; usleep(150_000) }
        return done()
    }
}
