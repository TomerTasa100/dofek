import AppKit

/// What the card beside the widget says about the part under the pointer.
struct Detail {
    enum Kind: String, CaseIterable { case cpu, power, memory, claude, models, docker, otherMemory, disk, dockerDisk, otherDisk }

    struct Line {
        var name: String
        var note = ""
        var value = ""
        var share = 0.0               // of the longest line, drawn as a thin bar under the text
        var color: NSColor = Ink.other
        var isActive = false
    }
    struct Group { var title = ""; var lines: [Line] }

    var title: String
    var value = ""
    var groups: [Group] = []
    var notes: [String] = []
    var width: CGFloat = 320

    static func make(_ kind: Kind, _ s: Snapshot, sessionName: (SessionInfo) -> String?) -> Detail {
        switch kind {
        case .cpu: return cpu(s)
        case .power: return power(s)
        case .memory: return memory(s, all: true)
        case .otherMemory: return memory(s, all: false)
        case .claude: return claude(s, sessionName)
        case .models: return models(s)
        case .docker: return docker(s)
        case .disk: return disk(s, all: true)
        case .otherDisk: return disk(s, all: false)
        case .dockerDisk: return dockerDisk(s)
        }
    }

    // MARK: Apps

    private static let system = "macOS and system services"

    private static func color(_ app: AppUse) -> NSColor { app.isModel ? Ink.models : app.name == "Claude" ? Ink.claude : app.name == "Docker" ? Ink.docker : Ink.other }

    /// The biggest few, and one line for what cannot be read because it belongs to macOS.
    private static func ranked(_ apps: [AppUse], by size: (AppUse) -> Double, least: Double, rest: Double, text: (Double) -> String) -> [Line] {
        let sorted = apps.map { (name: $0.name, size: size($0), color: color($0)) }.sorted { $0.size > $1.size }
        var all = sorted.filter { $0.size >= least }.prefix(8).map { $0 }
        if rest >= least { all.append((system, rest, Ink.other)); all.sort { $0.size > $1.size } }
        let small = sorted.map(\.size).reduce(0, +) + max(0, rest) - all.map(\.size).reduce(0, +)
        let top = all.first?.size ?? 1
        // Everything too small to name still counts, or the lines would not add up to the total.
        return all.map { Line(name: $0.name, value: text($0.size), share: $0.size / top, color: $0.color) }
            + (small >= least && !all.isEmpty ? [Line(name: "Everything else together", value: text(small), share: min(1, small / top))] : [])
    }

    private static func cpu(_ s: Snapshot) -> Detail {
        let busy = s.cores.reduce(0, +)
        let lines = ranked(s.apps, by: \.cores, least: 0.05, rest: busy - s.apps.map(\.cores).reduce(0, +)) { String(format: "%.1f", max(0.1, $0)) }
        let graphics = ranked(s.apps, by: \.gpu, least: 0.01, rest: s.systemGPU) { "\(Int(($0 * 100).rounded()))%" }
        return Detail(title: "What keeps the CPU busy", value: "\(String(format: "%.1f", busy)) of \(s.cores.count) cores", groups: [Group(lines: lines), Group(title: "What keeps the GPU busy", lines: graphics)],
                      notes: [lines.isEmpty ? "Nothing keeps the CPU busy right now" : "The CPU numbers are cores: 1.0 is one whole core"]
                          + (graphics.isEmpty ? ["The GPU is idle"] : []) + (s.gpuMemory > 0 ? ["The GPU holds \(gigabytes(s.gpuMemory)) of memory now"] : []))
    }

    private static func power(_ s: Snapshot) -> Detail {
        let lines = ranked(s.apps, by: \.watts, least: 0.05, rest: 0) { String(format: "%.1f W", max(0.1, $0)) }
        return Detail(title: "What uses power", groups: [Group(lines: lines)],
                      notes: (lines.isEmpty ? ["No app uses much right now"] : []) + ["By CPU work only, without the screen and the GPU"])
    }

    private static func memory(_ s: Snapshot, all: Bool) -> Detail {
        let known = min(s.usedMemory, s.claudeMemory + s.modelMemory + s.dockerMemory)
        var apps = s.apps.filter { all || $0.name != "Claude" && $0.name != "Docker" }
        if all, s.modelMemory > 0 { apps.append(AppUse(name: "Models", memory: s.modelMemory)) }
        let total = Double(all ? s.usedMemory : s.usedMemory - known)
        var lines = ranked(apps, by: { Double($0.memory) }, least: 50_000_000, rest: total - apps.map { Double($0.memory) }.reduce(0, +)) { gigabytes(UInt64($0)) }
        for i in lines.indices where lines[i].name == "Models" { lines[i].color = Ink.models }
        if s.otherOllama { for i in lines.indices where lines[i].name == system { lines[i].name = "macOS, other users and system services" } }
        return Detail(title: all ? "What fills the memory" : "Other memory", value: gigabytes(UInt64(total)), groups: [Group(lines: lines)],
                      notes: all ? ["The Mac can free \(Int((s.available * 100).rounded()))% of the memory right away"] + (s.swap > 0 ? ["Swap on the disk: \(gigabytes(s.swap)), " + (s.isSwapping ? "moving right now" : "not moving right now")] : []) : [])
    }

    // MARK: Claude

    private static func claude(_ s: Snapshot, _ name: (SessionInfo) -> String?) -> Detail {
        struct Row { let line: Line; let project: String; let recency: Double }
        let now = Date()
        let rows = s.sessionList.map { u -> Row in
            let quiet = u.info.map { now.timeIntervalSince($0.since) } ?? u.age
            let line = Line(name: u.info.flatMap(name) ?? "Unnamed session", note: u.isWorking ? "working now" : duration(max(60, quiet)) + " ago",
                            value: gigabytes(u.memory), color: Ink.claude, isActive: u.isWorking)
            return Row(line: line, project: u.project ?? "No project", recency: u.isWorking ? -1 : quiet)
        }.sorted { $0.recency < $1.recency }
        // Projects in the order of their latest conversation, so the forgotten ones sink to the bottom.
        let shown = rows.prefix(26)
        var groups: [Group] = []
        for r in shown {
            if let i = groups.firstIndex(where: { $0.title == r.project }) { groups[i].lines.append(r.line) }
            else { groups.append(Group(title: r.project, lines: [r.line])) }
        }
        let inSessions = s.sessionList.map(\.memory).reduce(0, +)
        if s.claudeMemory > inSessions + 50_000_000 {
            groups.append(Group(title: "Outside the sessions", lines: [Line(name: "The Claude app", value: gigabytes(s.claudeMemory - inSessions), color: Ink.claude)]))
        }
        var notes = rows.isEmpty ? ["No open sessions"] : ["Time is counted from the last activity in the session", "Sessions are closed in the Claude app"]
        if rows.count > shown.count { notes.insert("And \(rows.count - shown.count) older sessions", at: 0) }
        return Detail(title: "Claude Code sessions", value: gigabytes(s.claudeMemory), groups: groups, notes: notes, width: 400)
    }

    // MARK: Models and Docker

    private static func models(_ s: Snapshot) -> Detail {
        Detail(title: "Models", value: s.modelMemory > 0 ? gigabytes(s.modelMemory) : "", groups: [Group(lines: s.models.map { Line(name: $0.title, note: $0.model?.place ?? "", value: $0.detail, color: Ink.models, isActive: $0.model?.isSplit == true) })],
               notes: s.models.isEmpty ? ["No model is loaded"] : s.models.contains { $0.model?.isSplit == true } ? ["A model that does not fit in the GPU as a whole works slower"] : [])
    }

    private static func docker(_ s: Snapshot) -> Detail {
        let list = s.containerList.sorted { $0.memory > $1.memory }, inside = list.map(\.memory).reduce(0, +)
        let engine = s.dockerMemory > inside ? s.dockerMemory - inside : 0
        let top = Double(max(list.first?.memory ?? 0, engine, 1))
        var groups: [Group] = []
        for c in list.prefix(14) {
            let line = Line(name: c.name, note: c.cores >= 0.05 ? coresText(max(0.1, c.cores)) : "", value: gigabytes(c.memory), share: Double(c.memory) / top, color: Ink.docker, isActive: c.cores >= 0.5)
            let title = c.project == c.name ? "Single containers" : c.project
            if let i = groups.firstIndex(where: { $0.title == title }) { groups[i].lines.append(line) } else { groups.append(Group(title: title, lines: [line])) }
        }
        if engine > 50_000_000 {
            groups.append(Group(title: list.isEmpty ? "" : "Outside the containers", lines: [Line(name: "The Docker engine", value: gigabytes(engine), share: Double(engine) / top)]))
        }
        var notes: [String] = []
        if !s.dockerRunning { notes = ["The details come from Docker, and it does not answer now"] }
        else if list.isEmpty { notes = ["No containers are running"] }
        else if list.count > 14 { notes = ["And \(list.count - 14) smaller containers"] }
        return Detail(title: "Docker in memory", value: gigabytes(s.dockerMemory), groups: groups, notes: notes)
    }

    // MARK: Disk

    private static func scaled(_ rows: [(String, String, Int64, NSColor)]) -> [Line] {
        let rows = rows.filter { $0.2 > 50_000_000 }.sorted { $0.2 > $1.2 }, top = Double(rows.first?.2 ?? 1)
        return rows.map { Line(name: $0.0, note: $0.1, value: diskText($0.2), share: Double($0.2) / top, color: $0.3) }
    }

    private static func disk(_ s: Snapshot, all: Bool) -> Detail {
        let d = s.disk, docker = d.docker ?? 0, trash = d.trash ?? 0, used = d.total - d.free
        var rows = [("Files and apps", "", max(0, d.files - docker - trash), Ink.other), ("macOS", "", d.system, Ink.other), ("Swap", "", d.swap, Ink.other)]
        if all { rows += [("Docker's data", "", docker, Ink.docker), ("Trash", "", trash, Ink.trash)] }
        // Space macOS frees by itself is counted as free above but still sits inside the volumes.
        let spare = d.files + d.system + d.swap - used
        var notes = spare > 1_000_000_000 ? ["macOS frees \(diskText(spare)) of this by itself when needed"] : []
        if d.trash == nil { notes.append("The Trash is counted with the files: no access to measure it") }
        notes.append("Updated every 15 minutes")
        return Detail(title: all ? "What fills the disk" : "Other disk space", value: all ? "\(diskText(used)) of \(diskText(d.total))" : diskText(used - docker - trash),
                      groups: [Group(lines: scaled(rows))], notes: notes)
    }

    private static func dockerDisk(_ s: Snapshot) -> Detail {
        guard let d = s.disk.dockerParts else { return Detail(title: "Docker on disk", notes: ["The details come from Docker, and it does not answer now"]) }
        let parts = scaled([("Images", "", d.images, Ink.docker), ("Build cache", "", d.cache, Ink.docker),
                            ("Volumes", "", d.volumes, Ink.docker), ("Containers", "", d.containers, Ink.docker)])
        var groups = [Group(lines: parts)]
        let big = d.biggest.filter { $0.size > 50_000_000 }
        if !big.isEmpty { groups.append(Group(title: "The largest images", lines: big.map { Line(name: $0.name, value: diskText($0.size)) })) }
        return Detail(title: "Docker on disk", value: diskText(s.disk.docker ?? 0), groups: groups,
                      notes: (d.spareCache > 500_000_000 ? ["Clearing the build cache would free \(diskText(d.spareCache))"] : []) + ["Updated every 15 minutes"])
    }
}

/// Draws a Detail with the same type and colors as the widget.
final class DetailView: InkView {
    var detail = Detail(title: "") { didSet { needsDisplay = true } }
    private let margin: CGFloat = 16

    var neededHeight: CGFloat { drawing = false; return arrange() }
    override func draw(_ dirtyRect: NSRect) { drawing = true; _ = arrange() }

    private func arrange() -> CGFloat {
        let d = detail, left = margin, right = d.width - margin
        var y: CGFloat = 13
        let used = text(d.value, Self.digits(12), .secondaryLabelColor, right: right, y: y + 1, max: 170)
        text(d.title, .systemFont(ofSize: 13, weight: .semibold), .labelColor, left: left, y: y, max: right - left - used - 10)
        y += 25
        // Numbers line up with each other down the whole card, and so do the notes beside them.
        let was = drawing, all = d.groups.flatMap(\.lines)
        drawing = false
        let values = all.map { text($0.value, Self.digits(12), .labelColor, left: 0, y: 0, max: 200) }.max() ?? 0
        let notes = all.map { text($0.note, Self.digits(11), .labelColor, left: 0, y: 0, max: 110) }.max() ?? 0
        drawing = was
        for g in d.groups where !g.lines.isEmpty {
            if !g.title.isEmpty {
                y += 5
                text(g.title, .systemFont(ofSize: 11, weight: .semibold), Ink.note, left: left, y: y, max: right - left)
                y += 19
            }
            for l in g.lines {
                if drawing, l.share > 0 {
                    let w = max(3, (right - left) * CGFloat(min(1, l.share)))
                    fill(NSRect(x: left, y: y + 19, width: right - left, height: 3), 1.5, Ink.track.withAlphaComponent(0.06))
                    fill(NSRect(x: left, y: y + 19, width: w, height: 3), 1.5, l.color)
                }
                text(l.value, Self.digits(12), .secondaryLabelColor, right: right, y: y + 1, max: 200)
                text(l.note, Self.digits(11), l.isActive ? Ink.busy : Ink.note, right: right - values - 12, y: y + 2, max: 110)
                let edge = right - values - 12 - (notes > 0 ? notes + 12 : 0)
                text(l.name, .systemFont(ofSize: 12.5, weight: l.isActive ? .semibold : .regular), .labelColor, left: left, y: y, max: edge - left)
                y += l.share > 0 ? 29 : 22
            }
        }
        if !d.notes.isEmpty {
            y += 5
            for n in d.notes { text(n, Self.digits(11), Ink.note, left: left, y: y, max: right - left); y += 17 }
        }
        return y + 9
    }
}

/// A tooltip-like window that never takes the mouse and opens beside whatever it explains.
class CardPanel {
    private let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 320, height: 100), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    var isShown: Bool { window.isVisible }
    var frame: NSRect { window.frame }

    init(_ view: NSView, level: NSWindow.Level = .floating, everywhere: Bool = false) {
        window.level = level
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        if everywhere { window.collectionBehavior.insert(.fullScreenAuxiliary) }
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.ignoresMouseEvents = true
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        let glass = NSVisualEffectView(frame: view.frame)
        glass.material = .popover
        glass.blendingMode = .behindWindow
        glass.state = .active
        glass.maskImage = AppDelegate.roundedMask(radius: 14)
        view.autoresizingMask = [.width, .height]
        glass.addSubview(view)
        window.contentView = glass
    }

    /// On whichever side has room, starting level with the part it explains.
    func open(_ size: NSSize, beside widget: NSRect, top: CGFloat) {
        let screen = (NSScreen.screens.first { $0.frame.contains(NSPoint(x: widget.midX, y: widget.midY)) } ?? NSScreen.screens.first)?.visibleFrame ?? widget
        var f = NSRect(x: widget.maxX + 8, y: top - size.height, width: size.width, height: size.height)
        if f.maxX > screen.maxX - 8 { f.origin.x = widget.minX - 8 - size.width }
        f.origin.y = max(min(f.origin.y, screen.maxY - 8 - size.height), screen.minY + 8)
        show(f)
    }

    func show(_ f: NSRect) {
        if f != window.frame { window.setFrame(f, display: true); window.invalidateShadow() }
        guard !window.isVisible else { return }
        window.alphaValue = 0
        window.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.12; window.animator().alphaValue = 1 }
    }

    func hide() { if window.isVisible { window.orderOut(nil) } }
}

/// The card of the desktop widget.
final class DetailPanel: CardPanel {
    private let view = DetailView(frame: NSRect(x: 0, y: 0, width: 320, height: 100))
    init() { super.init(view) }

    func show(_ detail: Detail, beside widget: NSRect, top: CGFloat) {
        view.detail = detail
        open(NSSize(width: detail.width, height: ceil(view.neededHeight)), beside: widget, top: top)
    }
}
