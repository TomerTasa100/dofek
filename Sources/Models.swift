import AppKit

enum Alert { case none, stale, exposed }

/// One closable thing inside a project: a server, a container or a tunnel.
struct Service {
    enum Kind { case server, container, tunnel }
    let id: String            // stable for as long as the same process or container lives
    let kind: Kind
    let label: String
    let port: Int?
    let age: TimeInterval
    let cores: Double
    let tooltip: String
    let stop: Stopper

    /// Databases listen on ports too, but a browser has nothing to show there.
    var page: URL? {
        guard kind != .tunnel, let port, ![3306, 5432, 6379, 27017, 9042, 5672, 1433].contains(port) else { return nil }
        return URL(string: "http://localhost:\(port)")
    }
}

struct Project {
    let name: String
    let folder: String?
    var services: [Service]

    var age: TimeInterval { services.map(\.age).max() ?? 0 }
    var cores: Double { services.map(\.cores).reduce(0, +) }
    var isStale: Bool { age >= Collector.day }
    var isExposed: Bool { services.contains { $0.kind == .tunnel } }

    /// Tunnels go first so nothing stays reachable from outside, and containers last, newest to oldest.
    var stop: Stopper {
        func rank(_ s: Service) -> Int { s.kind == .tunnel ? 0 : s.kind == .server ? 1 : 2 }
        return .all(services.enumerated().sorted { (rank($0.element), -$0.offset) < (rank($1.element), -$1.offset) }.map(\.element.stop))
    }
}

/// A line that is not part of a project: a model, a background command, a permanent service.
struct Item {
    var title: String
    var detail: String
    var age: TimeInterval?
    var alert: Alert = .none
    var cores: Double = 0
    var tooltip: String
    var stop: Stopper?
    var model: LoadedModel?    // adds a small second line: where it runs, and until when it stays
}

/// Something that was closed from the widget. Containers can be started again.
struct Closed: Codable, Equatable {
    var name: String
    var folder: String?
    var labels: [String]
    var containers: [String]   // oldest first, which is the order they need to start in
    var at: Date

    init(_ project: Project, only service: Service? = nil) {
        let services = service.map { [$0] } ?? project.services
        name = project.name; folder = project.folder; labels = services.map(\.label); at = Date()
        containers = services.compactMap { if case .containers(let ids) = $0.stop { return ids.first } else { return nil } }
    }

    mutating func absorb(_ older: Closed) {
        labels = older.labels.filter { !labels.contains($0) } + labels
        containers = older.containers.filter { !containers.contains($0) } + containers
    }
}

struct Battery {
    var percent: Int
    var onBattery: Bool
    var charging: Bool
    var minutesLeft: Int?
}

struct Disk {
    var total: Int64 = 0
    var free: Int64 = 0
    var trash: Int64?          // nil when macOS does not let us look
    var docker: Int64?
    var dockerParts: DockerDisk?
    var files: Int64 = 0       // the volume with everything that is not macOS itself
    var system: Int64 = 0
    var swap: Int64 = 0
}

struct DockerDisk {
    var images: Int64 = 0, cache: Int64 = 0, volumes: Int64 = 0, containers: Int64 = 0
    var spareCache: Int64 = 0  // build cache that no image shares, which is what clearing it would give back
    var biggest: [(name: String, size: Int64)] = []
}

/// What one app and its helpers use. Only our own processes can be read, so macOS itself is what is left over.
struct AppUse {
    let name: String
    var memory: UInt64 = 0
    var cores: Double = 0
    var watts: Double = 0
    var gpu: Double = 0        // share of the whole GPU
    var isModel = false
}

/// A model that Ollama holds in memory, and how much of it the GPU runs.
struct LoadedModel {
    let name: String
    let size: UInt64
    let onGPU: UInt64?         // nil when this version of Ollama does not say
    let expires: Date?

    /// Rounded the way `ollama ps` rounds it.
    var cpuPercent: Int? { onGPU.flatMap { size == 0 ? nil : Int((Double(size - min(size, $0)) / Double(size) * 100).rounded()) } }
    var isSplit: Bool { (cpuPercent ?? 0) > 0 }
    var place: String { cpuPercent.map { $0 == 0 ? "כולו על ה-GPU" : $0 == 100 ? "כולו על המעבד" : "\($0)% על המעבד" } ?? "" }
    var stay: String {
        guard let left = expires?.timeIntervalSinceNow else { return "" }
        return left > 86_400 * 30 ? "נשאר טעון" : left > 0 ? "ייפרק בעוד " + duration(left) : ""
    }
}

/// One open Claude Code conversation with everything it started.
struct SessionUse {
    let pid: pid_t
    let age: TimeInterval
    var memory: UInt64
    var info: SessionInfo?
    var project: String?
    var isWorking: Bool
}

struct ContainerUse {
    let name: String
    let project: String
    let uptime: TimeInterval
    let memory: UInt64
    let cores: Double
}

struct Snapshot {
    var cores: [Double] = []
    var gpu = 0.0
    var usedMemory: UInt64 = 0
    var gpuMemory: UInt64 = 0
    var systemGPU = 0.0        // the part of macOS itself, mostly drawing the screen
    var pressure = 1
    var available = 0.0        // share of memory that macOS can hand out right away
    var swap: UInt64 = 0       // memory that spilled over to the disk
    var swapRate = 0.0         // bytes a second going to the disk and back, now
    var thermal = ProcessInfo.ThermalState.nominal
    var battery: Battery?
    var disk = Disk()

    var claudeMemory: UInt64 = 0
    var modelMemory: UInt64 = 0
    var dockerMemory: UInt64 = 0

    var apps: [AppUse] = []
    var sessionList: [SessionUse] = []
    var containerList: [ContainerUse] = []

    var sessions = 0, workingSessions = 0
    var commands: Item?
    var models: [Item] = []
    var otherOllama = false
    var heaviest: (name: String, cores: Double)?
    var hungriest: (name: String, watts: Double)?
    var heaviestGPU: (name: String, share: Double)?

    var projects: [Project] = []
    var others: [Item] = []
    var dockerRunning = false
    var runningContainers: Set<String> = []

    /// Some swap is normal and harmless. Moving a lot of it right now is what makes everything slow.
    var isSwapping: Bool { swapRate >= 10_000_000 }

    var cpu: Double { cores.isEmpty ? 0 : cores.reduce(0, +) / Double(cores.count) }
}

// MARK: Hebrew wording

/// Keeps a number and its Latin unit in left-to-right order inside a Hebrew line.
func unit(_ text: String) -> String { "\u{2066}\(text)\u{2069}" }

func gigabytes(_ bytes: UInt64) -> String {
    let gb = Double(bytes) / 1_073_741_824
    return unit(gb < 1 ? "\(Int(gb * 1024)) MB" : gb < 9.95 ? String(format: "%.1f GB", gb) : "\(Int(gb.rounded())) GB")
}

/// Disks are sold and shown in decimal gigabytes.
func diskText(_ bytes: Int64) -> String {
    let gb = Double(bytes) / 1e9
    return unit(gb < 1 ? "\(Int(gb * 1000)) MB" : gb < 9.95 ? String(format: "%.1f GB", gb) : "\(Int(gb.rounded())) GB")
}

func duration(_ seconds: TimeInterval) -> String {
    let minutes = Int(seconds / 60), hours = minutes / 60, days = hours / 24
    if days >= 14 { return "\(days / 7) שבועות" }
    if days > 2 { return "\(days) ימים" }
    if days == 2 { return "יומיים" }
    if days == 1 { return "יום" }
    if hours > 2 { return "\(hours) שעות" }
    if hours == 2 { return "שעתיים" }
    if hours == 1 { return "שעה" }
    return minutes <= 1 ? "דקה" : "\(minutes) דקות"
}

func coresText(_ cores: Double) -> String {
    cores >= 0.95 && cores < 1.05 ? "ליבה אחת" : String(format: "%.1f ליבות", cores)
}
