import AppKit

final class Collector {
    static let day: TimeInterval = 86_400
    private let processes = ProcessProbe()
    private let system = SystemProbe()
    private let book = SessionBook()
    private let home = NSHomeDirectory()
    private let me = getuid()

    // Slow-changing facts, refreshed on slow ticks only.
    private var listeners: [pid_t: (ports: [Int], folder: String?)] = [:]
    private var containers: [Container] = []
    private var containerCPU: [String: (total: Double, at: Date)] = [:]
    private var dockerRunning = false
    private var ollamaModels: [LoadedModel] = []
    private var battery: Battery?

    private var responsible: [pid_t: String] = [:]
    private var activity: [pid_t: Double] = [:]
    private var watts: [String: Double] = [:]
    private var commandCheck: [pid_t: Bool] = [:]   // shells that Claude's Bash tool opened
    private var roots: [String: (name: String, folder: String)] = [:]

    private struct Container {
        let id, name, label, project: String
        let folder: String?
        let ports: [Int]
        let created: Int
        let needs: [String]          // compose services that have to be up first
        let uptime: TimeInterval
        let cores: Double
        let memory: UInt64
    }

    private static let tools: Set<String> = [
        "ffmpeg", "chrome-headless-shell", "playwright", "esbuild", "jupyter-lab", "jupyter", "vmware-vmx",
        "launchd_sim", "llama-server", "xcodebuild", "blender", "Blender",
    ]
    private static let shells: Set<String> = ["zsh", "bash"]
    static let otherOllama = "Another user's Ollama"

    func collect(slow: Bool) -> Snapshot {
        var s = Snapshot()
        s.cores = system.coreLoads()
        let gpu = system.gpu(), memory = system.memory()
        s.gpu = gpu.load; s.gpuMemory = gpu.memory
        s.usedMemory = memory.used; s.available = memory.available; s.swap = memory.swap; s.swapRate = memory.swapRate
        s.pressure = system.memoryPressure()
        s.thermal = ProcessInfo.processInfo.thermalState

        let all = processes.sample(full: slow)
        let byPid = Dictionary(all.map { ($0.pid, $0) }, uniquingKeysWith: { a, _ in a })
        let now = Date().timeIntervalSince1970
        if slow { refreshSlowFacts(all) }
        s.battery = battery
        s.dockerRunning = dockerRunning
        s.runningContainers = Set(containers.map(\.id))

        let sessionPids = Set(all.filter(isSession).map(\.pid))
        /// The Claude Code session a process runs under, if any.
        func session(above p: Proc) -> pid_t? {
            var next = p.ppid
            for _ in 0..<24 {
                if sessionPids.contains(next) { return next }
                guard let parent = byPid[next], parent.pid > 1 else { return nil }
                next = parent.ppid
            }
            return nil
        }

        var coresByApp: [String: Double] = [:], wattsByApp: [String: Double] = [:]
        var memoryByApp: [String: UInt64] = [:], gpuByApp: [String: Double] = [:], modelApps: Set<String> = [Self.otherOllama]
        var sessionCores: [pid_t: Double] = [:], sessionMemory: [pid_t: UInt64] = [:]
        var projects: [String: Project] = [:]     // by folder, so servers and containers of one project meet
        var others: [String: (item: Item, ids: [ProcessID])] = [:]
        var commands: [(age: TimeInterval, id: ProcessID, folder: String)] = []
        var ollamaServer: Proc?

        for p in all {
            if p.uid != me, p.name == "ollama" {
                s.otherOllama = true
                if !s.models.contains(where: { $0.title == Self.otherOllama }) {
                    s.models.append(Item(title: Self.otherOllama, detail: "Running",
                        tooltip: "It runs under a separate user, so its memory is not known here\nIt cannot be closed from here"))
                }
            }
            let graphics = gpu.byPid[p.pid] ?? 0
            guard p.uid == me else {
                if p.name == "ollama" { gpuByApp[Self.otherOllama, default: 0] += graphics } else { s.systemGPU += graphics }
                continue
            }
            let owner = app(owning: p, byPid)
            coresByApp[owner, default: 0] += p.cores
            wattsByApp[owner, default: 0] += p.watts

            let isModel = p.role == .modelRunner
            // A model server that was started from Claude is still a model.
            let runner = !isModel ? owner : p.name == "ollama" ? "Ollama" : Self.appName(p.path) ?? p.name
            if graphics > 0 { gpuByApp[runner, default: 0] += graphics }
            if !isModel { memoryByApp[owner, default: 0] += p.footprint }
            if isModel { s.modelMemory += p.footprint; modelApps.insert(runner) }
            else if owner == "Claude" { s.claudeMemory += p.footprint }
            else if owner == "Docker" { s.dockerMemory += p.footprint }

            // The short question of where a prompt belongs is this app's own, and no session.
            if sessionPids.contains(p.pid), p.ppid != getpid() {
                s.sessions += 1
                sessionCores[p.pid, default: 0] += p.cores
                sessionMemory[p.pid, default: 0] += p.footprint
                continue
            }
            if let parent = session(above: p) {
                sessionCores[parent, default: 0] += p.cores
                if owner == "Claude", !isModel { sessionMemory[parent, default: 0] += p.footprint }
            }

            let age = now - p.start, id = ProcessID(pid: p.pid, start: p.start)
            if p.name == "ollama", byPid[p.ppid]?.name != "ollama" { ollamaServer = p }
            if p.name == "Draw Things" {
                s.models.append(Item(title: "Draw Things", detail: gigabytes(p.footprint), tooltip: "The app is open, process \(p.pid)", stop: .quitApp(p.pid)))
            } else if isModel, p.name != "ollama" {
                s.models.append(Item(title: p.name, detail: gigabytes(p.footprint), tooltip: "process \(p.pid)", stop: .processes([id])))
            }

            if let listener = listeners[p.pid], !isModel {
                let isTunnel = p.name == "cloudflared" || p.name == "ngrok"
                if let folder = listener.folder, let root = projectRoot(folder) {
                    let port = listener.ports.first
                    let service = Service(
                        id: "\(p.pid):\(Int(p.start))", kind: isTunnel ? .tunnel : .server,
                        label: isTunnel ? "Public tunnel" : "server " + (port.map(String.init) ?? p.name), port: isTunnel ? nil : port,
                        age: age, cores: p.cores,
                        tooltip: isTunnel ? "Shows a local server to anyone who has the link\n\(p.name), process \(p.pid)"
                            : "\(p.name), process \(p.pid)\nPort " + listener.ports.map(String.init).joined(separator: ", "),
                        stop: .processes([id]))
                    projects[root.folder, default: Project(name: root.name, folder: root.folder, services: [])].services.append(service)
                } else {
                    var entry = others[p.name] ?? (Item(title: p.name, detail: "", age: 0, tooltip: ""), [])
                    entry.item.detail = "port " + listener.ports.prefix(2).map(String.init).joined(separator: ", ")
                    entry.item.age = max(entry.item.age ?? 0, age)
                    entry.item.cores += p.cores
                    entry.item.tooltip = "process \(p.pid)\nA permanent service of this Mac, not closed from here"
                    if isTunnel {
                        entry.ids.append(id)
                        entry.item.alert = .exposed; entry.item.title = "Public tunnel"; entry.item.stop = .processes(entry.ids)
                        entry.item.tooltip = "Shows a local server to anyone who has the link\n\(p.name), process \(p.pid)"
                    }
                    others[p.name] = entry
                }
            } else if Self.tools.contains(p.name), !isModel {
                let title = p.name == "launchd_sim" ? "iOS Simulator" : p.name == "vmware-vmx" ? "Virtual machine" : p.name
                var entry = others[title] ?? (Item(title: title, detail: "", age: 0, tooltip: ""), [])
                entry.ids.append(id)
                entry.item.age = max(entry.item.age ?? 0, age)
                entry.item.cores += p.cores
                if age > Self.day { entry.item.alert = .stale }
                entry.item.tooltip += (entry.item.tooltip.isEmpty ? "" : "\n") + "\(p.name), process \(p.pid)"
                if p.name != "vmware-vmx", p.name != "launchd_sim" { entry.item.stop = .processes(entry.ids) }
                others[title] = entry
            } else if Self.shells.contains(p.name), sessionPids.contains(p.ppid), age > 3600 {
                if commandCheck[p.pid] == nil { commandCheck[p.pid] = commandLine(of: p.pid).contains("shell-snapshots") }
                if commandCheck[p.pid] == true {
                    commands.append((age, id, workingDirectory(of: p.pid)?.replacingOccurrences(of: home, with: "~") ?? ""))
                }
            }
        }

        if let oldest = commands.map(\.age).max() {
            s.commands = Item(
                title: commands.count == 1 ? "Background command" : "\(commands.count) background commands", detail: "for " + duration(oldest),
                age: oldest, alert: oldest > Self.day ? .stale : .none,
                tooltip: "A command that a Claude Code session started and that still runs\n" + commands.map { "process \($0.id.pid)\n\($0.folder)" }.joined(separator: "\n"),
                stop: .processes(commands.map(\.id)))
        }

        // Claude Code writes down whether a session is working. Without that, fall back on CPU: an idle session uses
        // about 0.1% of a core and a working one several times that, in bursts, so smooth it.
        activity = Dictionary(uniqueKeysWithValues: sessionCores.map { ($0, (activity[$0] ?? $1) * 0.75 + $1 * 0.25) })
        s.sessionList = sessionPids.map { pid in
            let info = book.info(pid)
            return SessionUse(pid: pid, age: now - (byPid[pid]?.start ?? now), memory: sessionMemory[pid] ?? 0, info: info,
                              project: info.flatMap { projectRoot($0.folder) }?.name, isWorking: info.map { !$0.isIdle } ?? ((activity[pid] ?? 0) > 0.005))
        }
        s.workingSessions = s.sessionList.filter(\.isWorking).count
        if let top = coresByApp.max(by: { $0.value < $1.value }), top.value >= 1 { s.heaviest = (top.key, top.value) }
        watts = wattsByApp.reduce(into: [:]) { $0[$1.key] = (watts[$1.key] ?? $1.value) * 0.75 + $1.value * 0.25 }
        if let top = watts.max(by: { $0.value < $1.value }), top.value >= 0.3 { s.hungriest = (top.key, top.value) }

        if let top = gpuByApp.max(by: { $0.value < $1.value }), top.value >= 0.3 { s.heaviestGPU = (top.key, top.value) }

        s.apps = Set(memoryByApp.keys).union(coresByApp.keys).union(gpuByApp.keys).map {
            AppUse(name: $0, memory: memoryByApp[$0] ?? 0, cores: coresByApp[$0] ?? 0, watts: watts[$0] ?? 0, gpu: gpuByApp[$0] ?? 0, isModel: modelApps.contains($0))
        }
        s.containerList = containers.map { ContainerUse(name: $0.label, project: $0.folder.flatMap(projectRoot)?.name ?? $0.project, uptime: $0.uptime, memory: $0.memory, cores: $0.cores) }

        for m in ollamaModels {
            s.models.insert(Item(title: m.name, detail: gigabytes(m.size), tooltip: "In memory through Ollama\n" + (m.isSplit ? "It does not fit in the GPU as a whole, so it works slower\n" : "") + "Unloading frees the memory and does not delete the model",
                                 stop: .unloadModel(m.name), model: m), at: 0)
        }
        if let p = ollamaServer, ollamaModels.isEmpty {
            s.models.append(Item(title: "Ollama", detail: "Running, no model loaded", tooltip: "The local server, port 11434, process \(p.pid)",
                                 stop: .processes([ProcessID(pid: p.pid, start: p.start)])))
        }

        for c in startOrder(containers) {
            let root = c.folder.flatMap(projectRoot)
            let key = root?.folder ?? "docker:" + c.project
            let service = Service(
                id: c.id, kind: .container, label: c.label + (c.ports.first.map { " \($0)" } ?? ""), port: c.ports.first,
                age: c.uptime, cores: c.cores,
                tooltip: "Container \(c.name)" + (c.ports.isEmpty ? "" : "\nPort " + c.ports.map(String.init).joined(separator: ", "))
                    + "\nClosing stops it and deletes nothing",
                stop: .containers([c.id]))
            projects[key, default: Project(name: root?.name ?? c.project, folder: root?.folder, services: [])].services.append(service)
        }

        // Exposed first, then busy, then whatever has been open longest.
        func weight(_ p: Project) -> (Int, Int, TimeInterval) { (p.isExposed ? 1 : 0, p.cores >= 0.5 ? 1 : 0, p.age) }
        s.projects = projects.values.map { p in
            var p = p
            let order: [Service.Kind] = [.tunnel, .server, .container]
            p.services = p.services.enumerated().sorted {
                (order.firstIndex(of: $0.element.kind)!, $0.offset) < (order.firstIndex(of: $1.element.kind)!, $1.offset)
            }.map(\.element)
            return p
        }.sorted { weight($0) > weight($1) }
        s.others = others.values.map(\.item).sorted { ($0.alert == .none ? 0 : 1, $0.age ?? 0) > ($1.alert == .none ? 0 : 1, $1.age ?? 0) }
        return s
    }

    /// Everything worth saying about one part of the widget. Called only while the pointer rests on it.
    func detail(_ kind: Detail.Kind, _ s: Snapshot) -> Detail {
        Detail.make(kind, s) { [book] in $0.name ?? $0.record.flatMap(book.title) }
    }

    // MARK: Slow facts

    private func refreshSlowFacts(_ all: [Proc]) {
        let alive = Set(all.map(\.pid))
        responsible = responsible.filter { alive.contains($0.key) }
        commandCheck = commandCheck.filter { alive.contains($0.key) }
        book.forget(except: alive)
        battery = system.battery()

        listeners = [:]
        var ollamaRunning = false, docker = false
        for p in all where p.uid == me {
            if p.name == "ollama" { ollamaRunning = true }
            if p.name == "com.docker.backend" { docker = true }
            guard Self.mayBeService(p.path), !isSession(p) else { continue }
            let ports = listeningPorts(of: p.pid)
            if !ports.isEmpty { listeners[p.pid] = (ports, workingDirectory(of: p.pid)) }
        }

        ollamaModels = []
        if ollamaRunning, let reply = LocalHTTP.json("/api/ps", port: 11434) as? [String: Any],
           let models = reply["models"] as? [[String: Any]] {
            ollamaModels = models.map(Self.parseModel)
        }
        refreshContainers(running: docker)
    }

    private func refreshContainers(running: Bool) {
        guard running, let list = LocalHTTP.json("/containers/json", unixSocket: dockerSocket) as? [[String: Any]] else {
            containers = []; containerCPU = [:]; dockerRunning = false; return
        }
        dockerRunning = true
        var cpu: [String: (total: Double, at: Date)] = [:]
        containers = list.compactMap { c in
            guard let id = c["Id"] as? String else { return nil }
            let labels = c["Labels"] as? [String: String] ?? [:]
            let name = ((c["Names"] as? [String])?.first ?? id).trimmingCharacters(in: ["/"])
            let ports = Set((c["Ports"] as? [[String: Any]] ?? []).compactMap { ($0["PublicPort"] as? NSNumber)?.intValue })
            var cores = 0.0, memory: UInt64 = 0
            let stats = LocalHTTP.json("/containers/\(id)/stats?stream=false&one-shot=true", unixSocket: dockerSocket) as? [String: Any]
            if let m = stats?["memory_stats"] as? [String: Any], let used = (m["usage"] as? NSNumber)?.uint64Value {
                // Like `docker stats`: file cache that can be dropped at any time does not count.
                let cache = ((m["stats"] as? [String: Any])?["inactive_file"] as? NSNumber)?.uint64Value ?? 0
                memory = used - min(used, cache)
            }
            if let usage = (stats?["cpu_stats"] as? [String: Any])?["cpu_usage"] as? [String: Any],
               let total = (usage["total_usage"] as? NSNumber)?.doubleValue {
                let at = Date()
                if let before = containerCPU[id], total >= before.total {
                    cores = (total - before.total) / 1e9 / max(0.1, at.timeIntervalSince(before.at))
                }
                cpu[id] = (total, at)
            }
            return Container(id: id, name: name, label: labels["com.docker.compose.service"] ?? name,
                             project: labels["com.docker.compose.project"] ?? name,
                             folder: labels["com.docker.compose.project.working_dir"], ports: ports.sorted(),
                             created: (c["Created"] as? NSNumber)?.intValue ?? 0,
                             needs: (labels["com.docker.compose.depends_on"] ?? "").split(separator: ",").compactMap { $0.split(separator: ":").first.map(String.init) },
                             uptime: Self.parseUptime(c["Status"] as? String ?? ""), cores: cores, memory: memory)
        }
        containerCPU = cpu
    }

    /// Dependencies first, then oldest first. Docker lists the newest first, which settles containers made in the same second.
    private func startOrder(_ list: [Container]) -> [Container] {
        var waiting = list.reversed().enumerated().sorted { ($0.element.created, $0.offset) < ($1.element.created, $1.offset) }.map(\.element)
        var ordered: [Container] = []
        while !waiting.isEmpty {
            let next = waiting.firstIndex { c in
                !waiting.contains { $0.id != c.id && $0.project == c.project && c.needs.contains($0.label) }
            } ?? 0
            ordered.append(waiting.remove(at: next))
        }
        return ordered
    }

    // MARK: Classification

    private func isSession(_ p: Proc) -> Bool { p.role == .session && p.uid == me }

    /// System parts and ordinary apps are not development services. Python is an exception: it runs from inside a Python.app.
    private static func mayBeService(_ path: String) -> Bool {
        if path.isEmpty { return false }
        if path.contains("/Python.app/") { return true }
        if path.hasPrefix("/usr/local/") { return !path.contains(".app/") }
        return !path.hasPrefix("/System/") && !path.hasPrefix("/usr/") && !path.hasPrefix("/Library/") && !path.contains(".app/")
    }

    /// The app a process belongs to, so that Docker's and Claude's virtual machines are counted correctly.
    private func app(owning p: Proc, _ byPid: [pid_t: Proc]) -> String {
        if let known = responsible[p.pid] { return known }
        var name = Self.appName(p.path)
        if name == nil || p.path.hasPrefix("/System/") {
            let owner = responsiblePid(p.pid)
            if owner != p.pid, let o = byPid[owner] { name = Self.appName(o.path) ?? o.name }
        }
        if isSession(p) || name == "claude" { name = "Claude" }
        let result = name ?? p.name
        responsible[p.pid] = result
        return result
    }

    private static func appName(_ path: String) -> String? {
        for part in path.split(separator: "/") where part.hasSuffix(".app") { return String(part.dropLast(4)) }
        return nil
    }

    /// The project a folder belongs to: the nearest folder with a .git, otherwise the folder itself.
    private func projectRoot(_ folder: String) -> (name: String, folder: String)? {
        if let known = roots[folder] { return known }
        guard folder.hasPrefix(home + "/"), !folder.hasPrefix(home + "/."),
              !folder.hasPrefix(home + "/Library/") || folder.hasPrefix(home + "/Library/Mobile Documents/") else { return nil }
        // A Claude worktree belongs to the project it was cut from.
        let start = folder.range(of: "/.claude/worktrees/").map { String(folder[..<$0.lowerBound]) } ?? folder
        var found = start
        // macOS asks for permission before an app looks inside these, so there the path alone has to do.
        let guarded = ["/Desktop", "/Documents", "/Downloads", "/Library"].contains { start.hasPrefix(home + $0) }
        var url = URL(fileURLWithPath: start)
        while !guarded, url.path.hasPrefix(home + "/") {
            if FileManager.default.fileExists(atPath: url.appendingPathComponent(".git").path) { found = url.path; break }
            url.deleteLastPathComponent()
        }
        let root = ((found as NSString).lastPathComponent, found)
        roots[folder] = root
        return root
    }

    static func parseModel(_ m: [String: Any]) -> LoadedModel {
        LoadedModel(name: m["name"] as? String ?? "model", size: (m["size"] as? NSNumber)?.uint64Value ?? 0,
                    onGPU: (m["size_vram"] as? NSNumber)?.uint64Value, expires: (m["expires_at"] as? String).flatMap(parseDate))
    }

    private static func parseDate(_ text: String) -> Date? {
        // Ollama sends more fractional digits than ISO8601DateFormatter takes, so drop them.
        let clean = text.replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression)
        return ISO8601DateFormatter().date(from: clean)
    }

    /// "Up 3 days (healthy)" -> seconds.
    static func parseUptime(_ status: String) -> TimeInterval {
        let words = status.split(separator: " ")
        let scale: [(String, Double)] = [("second", 1), ("minute", 60), ("hour", 3600), ("day", 86_400), ("week", 604_800), ("month", 2_592_000), ("year", 31_536_000)]
        guard let unit = scale.first(where: { u in words.contains { $0.hasPrefix(u.0) } }) else { return 0 }
        return (words.compactMap { Double($0) }.first ?? 1) * unit.1
    }
}
