import AppKit

enum Click: Equatable { case page(URL), folder(String), more, start(Closed), trashAccess }

/// Draws the whole widget in one pass, right to left. Every line that can be acted on leaves a Target behind,
/// and the mouse code only ever looks at those.
final class WidgetView: InkView, NSViewToolTipOwner {
    static let width: CGFloat = 344   // the same as a medium Apple widget, or two small ones side by side
    private let margin: CGFloat = 18

    var snapshot = Snapshot() { didSet { needsDisplay = true } }
    var closed: [Closed] = [] { didSet { needsDisplay = true } }
    var room: CGFloat = 800           // how tall the widget may get before it folds projects away

    var onStop: ((_ id: String, Stopper, _ force: Bool, Closed?) -> Void)?
    var onClick: ((_ id: String, Click) -> Void)?
    var onDragEnded: (() -> Void)?
    var onDoubleClick: (() -> Void)?
    var onResize: (() -> Void)?
    /// The pointer rests on something that has more to tell, or on nothing. The rectangle is in this view.
    var onDetail: ((Detail.Kind?, NSRect) -> Void)?
    private(set) var isDragging = false

    private struct Target {
        let id: String
        let rect: NSRect
        var tip = ""
        var click: Click?
        var stop: Stopper?
        var stopRect: NSRect?
        var closed: Closed?
        var detail: Detail.Kind?
    }
    private var targets: [Target] = []
    private var shownTips: [String] = []

    private var hovered: String?
    private var armed: String?
    private var expanded = false
    private var canFold = false       // open, and too tall to stay that way by default
    enum Progress { case closing, refused, starting, failed }
    private(set) var progress: [String: Progress] = [:]

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func set(_ state: Progress?, for id: String) { progress[id] = state; needsDisplay = true }

    // MARK: Mouse

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseMoved(with event: NSEvent) { hover(at: convert(event.locationInWindow, from: nil)) }
    override func mouseExited(with event: NSEvent) { hover(at: nil) }

    /// The innermost target: chips are recorded after the project they sit in.
    private func target(at p: NSPoint) -> Target? { targets.last { $0.rect.contains(p) } }

    private func hover(at point: NSPoint?) {
        let hit = point.flatMap { target(at: $0) }.flatMap { $0.stop != nil || $0.click != nil || $0.detail != nil ? $0 : nil }
        guard hit?.id != hovered else { return }
        hovered = hit?.id
        onDetail?(hit?.detail, hit?.rect ?? .zero)
        armed = nil   // moving elsewhere cancels a half-made decision
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        hover(at: p)
        onDetail?(nil, .zero)
        let hit = target(at: p)
        if let hit, let stop = hit.stop, armed == hit.id || hit.stopRect?.contains(p) == true { press(hit, stop); return }
        guard let window else { return }
        let start = NSEvent.mouseLocation, origin = window.frame.origin
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if next.type == .leftMouseUp { break }
            let now = NSEvent.mouseLocation
            if !isDragging, hypot(now.x - start.x, now.y - start.y) < 4 { continue }
            isDragging = true
            window.setFrameOrigin(NSPoint(x: origin.x + now.x - start.x, y: origin.y + now.y - start.y))
        }
        if isDragging { isDragging = false; onDragEnded?(); return }
        guard let hit, let click = hit.click else {
            if event.clickCount == 2, hit?.stop == nil { onDoubleClick?() }
            return
        }
        activate(hit, click)
    }

    private func activate(_ hit: Target, _ click: Click) {
        if click == .more { expanded.toggle(); needsDisplay = true; onResize?(); return }
        if case .start = click {
            guard progress[hit.id] != .starting else { return }
            set(.starting, for: hit.id)
        }
        onClick?(hit.id, click)
    }

    private func press(_ hit: Target, _ stop: Stopper) {
        guard progress[hit.id] != .closing else { return }
        if armed == hit.id {
            armed = nil
            let force = progress[hit.id] == .refused
            set(.closing, for: hit.id)
            onStop?(hit.id, stop, force, hit.closed)
        } else {
            armed = hit.id
            needsDisplay = true
        }
    }

    // MARK: Tooltips

    private func refreshTooltips() {
        let now = targets.map { "\($0.rect.minX),\($0.rect.minY)\($0.tip)" }
        guard now != shownTips else { return }
        shownTips = now
        removeAllToolTips()
        for (i, t) in targets.enumerated() where !t.tip.isEmpty { addToolTip(t.rect, owner: self, userData: UnsafeMutableRawPointer(bitPattern: i + 1)) }
    }
    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData: UnsafeMutableRawPointer?) -> String {
        target(at: point)?.tip ?? ""
    }

    // MARK: Layout

    private var y: CGFloat = 0
    private var left: CGFloat { margin }
    private var right: CGFloat { bounds.width - margin }

    var neededHeight: CGFloat { layout(projects: visibleProjects, draw: false) }

    private var visibleProjects: Int {
        var n = snapshot.projects.count
        canFold = false
        if expanded { canFold = n > 1 && layout(projects: n, draw: false) > room; return n }
        while n > 1, layout(projects: n, draw: false) > room { n -= 1 }
        return n
    }

    override func draw(_ dirtyRect: NSRect) {
        let n = visibleProjects
        targets = []
        _ = layout(projects: n, draw: true)
        refreshTooltips()
    }

    private func layout(projects shown: Int, draw: Bool) -> CGFloat {
        drawing = draw
        y = 16
        effort()
        memory()
        pressure()
        disk()
        condition()
        divider()
        activity()
        divider()
        openNow(shown)
        let recent = closed.prefix(4)
        if !recent.isEmpty { divider(); recentlyClosed(Array(recent)) }
        return y + 14
    }

    private func divider() {
        y += 8
        if drawing { Ink.track.setFill(); NSRect(x: left, y: y, width: right - left, height: 1).fill() }
        y += 12
    }

    private func heading(_ title: String) {
        text(title, .systemFont(ofSize: 11.5, weight: .semibold), Ink.note, right: right, y: y, max: 200)
        y += 22
    }

    // MARK: Effort

    private var verdict: (text: String, color: NSColor) {
        let s = snapshot
        if s.thermal.rawValue >= 2 { return ("המק מאט מחום", Ink.hard) }
        if s.pressure >= 4 { return ("הזיכרון נגמר", Ink.hard) }
        if s.pressure >= 2 { return ("הזיכרון צפוף", Ink.busy) }
        if s.cpu > 0.75 || s.gpu > 0.9 { return ("המק במאמץ", Ink.hard) }
        if s.cpu > 0.3 || s.gpu > 0.5 { return ("המק עובד", Ink.busy) }
        return ("המק רגוע", Ink.calm)
    }

    private func effort() {
        let s = snapshot, state = verdict
        if drawing { targets.append(Target(id: "#cpu", rect: NSRect(x: 0, y: 0, width: bounds.width, height: y + 50), detail: .cpu)) }
        text(state.text, .systemFont(ofSize: 21, weight: .semibold), .labelColor, right: right, y: y, max: 145)
        text("מעבד \(percent(s.cpu)), GPU \(percent(s.gpu))", Self.digits(12), .secondaryLabelColor, right: right, y: y + 27, max: 145)
        if drawing, !s.cores.isEmpty {
            let r = NSRect(x: left, y: y + 1, width: 150, height: 40), step = r.width / CGFloat(s.cores.count), w = min(5, step - 2)
            for (i, load) in s.cores.enumerated() {
                let x = r.minX + CGFloat(i) * step + (step - w) / 2, h = max(w, r.height * CGFloat(min(1, load)))
                fill(NSRect(x: x, y: r.minY, width: w, height: r.height), w / 2, Ink.track)
                fill(NSRect(x: x, y: r.maxY - h, width: w, height: h), w / 2, state.color)
            }
        }
        y += 60
    }

    // MARK: Memory and disk share one form: a title, a number, a bar and its legend.

    private struct Part { let name: String; let size: Double; let color: NSColor; var detail: Detail.Kind? }

    private func gauge(_ title: String, _ value: String, valueColor: NSColor = .secondaryLabelColor, _ parts: [Part], used: Double, total: Double, detail: Detail.Kind) {
        let top = y
        text(title, .systemFont(ofSize: 13, weight: .medium), .labelColor, right: right, y: y, max: 100)
        text(value, Self.digits(12), valueColor, left: left, y: y + 1, max: 190)
        y += 22
        if drawing {
            targets.append(Target(id: title, rect: NSRect(x: 0, y: top - 2, width: bounds.width, height: 56), detail: detail))
            let r = NSRect(x: left, y: y, width: right - left, height: 9)
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: r, xRadius: 4.5, yRadius: 4.5).addClip()
            Ink.track.setFill(); r.fill()
            // Memory counts compressed pages at full size, so the parts together can exceed what is really in use.
            let sum = parts.map(\.size).reduce(0, +), fit = min(1, used / max(1, sum))
            var x = r.maxX
            // The part under the pointer keeps its color and the others step back.
            let picked = parts.contains { hovered == partID(title, $0) }
            for part in parts {
                let w = r.width * CGFloat(part.size * fit / max(1, total))
                (picked && hovered != partID(title, part) ? part.color.withAlphaComponent(0.35) : part.color).setFill()
                targets.append(Target(id: partID(title, part), rect: NSRect(x: x - w, y: r.minY - 5, width: w, height: r.height + 9), detail: part.detail))
                NSRect(x: x - w + 1.5, y: r.minY, width: max(1, w - 1.5), height: r.height).fill()
                x -= w
            }
            NSGraphicsContext.restoreGraphicsState()
        }
        y += 15
        // Spread the legend a little tighter when there are four names to fit.
        let was = drawing
        drawing = false
        let widths = parts.map { text($0.name + " " + short($0.size), Self.digits(11), .secondaryLabelColor, right: 0, y: 0, max: 140) + 11 }
        drawing = was
        let gap = parts.count < 2 ? 0 : min(12, max(4, (right - left - widths.reduce(0, +)) / CGFloat(parts.count - 1)))
        var x = right
        for (part, w) in zip(parts, widths) {
            if drawing { dot(at: x, y + 4, part.color) }
            text(part.name + " " + short(part.size), Self.digits(11), hovered == partID(title, part) ? .labelColor : .secondaryLabelColor, right: x - 11, y: y, max: 140)
            if drawing { targets.append(Target(id: partID(title, part), rect: NSRect(x: x - w - gap / 2, y: y - 2, width: w + gap, height: 20), detail: part.detail)) }
            x -= w + gap
        }
        y += 25
    }

    private func partID(_ title: String, _ part: Part) -> String { "part:\(title):\(part.name)" }

    private func memory() {
        let s = snapshot, total = Double(SystemProbe.totalMemory), used = Double(s.usedMemory)
        let known = min(used, Double(s.claudeMemory + s.modelMemory + s.dockerMemory))
        let parts = [
            Part(name: "Claude", size: Double(s.claudeMemory), color: Ink.claude, detail: .claude),
            Part(name: "מודלים", size: Double(s.modelMemory), color: Ink.models, detail: .models),
            Part(name: "Docker", size: Double(s.dockerMemory), color: Ink.docker, detail: .docker),
            Part(name: "שאר המק", size: used - known, color: Ink.other, detail: .otherMemory),
        ].filter { $0.size > 200_000_000 }
        gauge("זיכרון", "\(short(used)) מתוך " + unit(short(total) + " GB"), parts, used: used, total: total, detail: .memory)
    }

    /// Whether the memory is really short. How full it is says little, because macOS always fills it.
    private func pressure() {
        let s = snapshot
        y -= 3
        if drawing { targets.append(Target(id: "#pressure", rect: NSRect(x: 0, y: y - 3, width: bounds.width, height: 22), detail: .memory)) }
        let (words, color) = s.pressure >= 4 ? ("לחץ זיכרון קריטי", Ink.hard) : s.pressure >= 2 ? ("לחץ זיכרון גבוה", Ink.busy) : ("לחץ זיכרון תקין", NSColor.secondaryLabelColor)
        icon("memorychip", 11, color, centerX: right - 7, centerY: y + 8)
        text(words, Self.digits(12), color, right: right - 19, y: y, max: 130)
        if s.isSwapping { text("גולש לדיסק עכשיו, " + unit("\(Int(s.swapRate / 1e6)) MB/s"), Self.digits(12), Ink.busy, left: left, y: y, max: 180) }
        else if s.swap > 50_000_000 { text("גלש לדיסק " + gigabytes(s.swap), Self.digits(12), .secondaryLabelColor, left: left, y: y, max: 180) }
        y += 27
    }

    private func disk() {
        let d = snapshot.disk
        guard d.total > 0 else { return }
        let gb = 1e9 / 1_073_741_824   // disks are sold and shown in decimal gigabytes; short() divides by binary ones
        let used = Double(d.total - d.free), docker = Double(d.docker ?? 0), trash = Double(d.trash ?? 0)
        let parts = [
            Part(name: "Docker", size: docker / gb, color: Ink.docker, detail: .dockerDisk), Part(name: "פח", size: trash / gb, color: Ink.trash),
            Part(name: "שאר הדיסק", size: max(0, used - docker - trash) / gb, color: Ink.other, detail: .otherDisk),
        ].filter { $0.size > 100_000_000 }
        let freeShare = Double(d.free) / Double(d.total)
        let start = y
        gauge("דיסק", "פנויים " + unit(short(Double(d.free) / gb) + " GB"), valueColor: freeShare < 0.05 ? Ink.hard : freeShare < 0.12 ? Ink.busy : .secondaryLabelColor,
              parts, used: used / gb, total: Double(d.total) / gb, detail: .disk)
        if d.trash == nil {
            let w = text("פח: בלי הרשאה", Self.digits(11), Ink.note, left: left, y: start + 37, max: 110)
            if drawing {
                targets.append(Target(id: "#trash", rect: NSRect(x: left - 4, y: start + 34, width: w + 8, height: 20),
                    tip: "לחיצה פותחת את ההגדרה שמאפשרת למדוד את הפח.\nההרשאה נקראת Full Disk Access, והיא רשות.", click: .trashAccess))
                if hovered == "#trash" { Ink.note.setFill(); NSRect(x: left, y: start + 52, width: w, height: 1).fill() }
            }
        }
    }

    // MARK: Heat and battery

    private func condition() {
        let s = snapshot
        if drawing { targets.append(Target(id: "#power", rect: NSRect(x: 0, y: y - 4, width: bounds.width, height: 24), detail: .power)) }
        let heat: (String, String, NSColor)
        switch s.thermal {
        case .nominal: heat = ("thermometer.low", "חום תקין", .secondaryLabelColor)
        case .fair: heat = ("thermometer.medium", "מתחמם מעט", Ink.busy)
        case .serious: heat = ("thermometer.high", "חם, המק מאט", Ink.hard)
        default: heat = ("thermometer.high", "חם מאוד, המק מאט", Ink.hard)
        }
        icon(heat.0, 13, heat.2, centerX: right - 6, centerY: y + 8)
        text(heat.1, Self.digits(12), heat.2, right: right - 17, y: y, max: 130)

        if let b = s.battery {
            let low = b.onBattery && b.percent <= 20
            let color = low ? Ink.hard : NSColor.secondaryLabelColor
            var words = "\(b.percent)%"
            if b.onBattery { words += b.minutesLeft.map { ", עוד " + ($0 < 60 ? duration(Double($0) * 60) : String(format: "%d:%02d שעות", $0 / 60, $0 % 60)) } ?? ", על סוללה" }
            else { words += b.charging ? ", נטען" : ", מחובר לחשמל" }
            let symbol = !b.onBattery ? "battery.100percent.bolt" : b.percent > 80 ? "battery.100percent" : b.percent > 60 ? "battery.75percent"
                : b.percent > 35 ? "battery.50percent" : b.percent > 12 ? "battery.25percent" : "battery.0percent"
            let w = text(words, Self.digits(12), color, left: left, y: y, max: 170)
            icon(symbol, 13, color, centerX: left + w + 16, centerY: y + 8)
        }
        y += 18
        if let b = s.battery, b.onBattery, let top = s.hungriest {
            y += 4
            row(Item(title: "מרוקן את הסוללה", detail: "\(top.name)\u{200F}, \(String(format: "%.1f", top.watts)) ואט", tooltip: ""), bold: false, detail: .power)
            y -= 2
        }
    }

    // MARK: Activity

    private func activity() {
        let s = snapshot
        if let top = s.heaviest {
            // The mark after the name keeps the number and the Hebrew in reading order next to an English name.
            row(Item(title: "הכי עמוס עכשיו", detail: "\(top.name)\u{200F}, \(coresText(top.cores))", tooltip: ""), valueColor: Ink.busy, detail: .cpu)
        }
        if let top = s.heaviestGPU {
            row(Item(title: "הכי עמוס ב-GPU", detail: "\(top.name)\u{200F}, \(percent(top.share))", tooltip: ""), valueColor: Ink.busy, detail: .cpu)
        }
        let working = s.workingSessions == 0 ? "אף אחת לא עובדת" : s.workingSessions == 1 ? "אחת עובדת" : "\(s.workingSessions) עובדות"
        row(Item(title: "Claude Code",
                 detail: s.sessions == 0 ? "אין שיחות פתוחות" : s.sessions == 1 ? "שיחה אחת, " + (s.workingSessions == 0 ? "לא עובדת" : "עובדת") : "\(s.sessions) שיחות, \(working)",
                 tooltip: ""), dot: Ink.claude, detail: .claude)
        if let c = s.commands { row(c, dot: Ink.claude, valueColor: c.alert == .stale ? Ink.busy : .secondaryLabelColor) }
        if s.models.isEmpty { row(Item(title: "מודלים", detail: "אין מודל טעון", tooltip: ""), dot: Ink.models) }
        for m in s.models { row(m, dot: Ink.models) }
        y -= 2
    }

    // MARK: Open now

    private func openNow(_ shown: Int) {
        let s = snapshot
        heading("פתוח עכשיו")
        if s.projects.isEmpty, s.others.isEmpty {
            text("שום פרויקט לא נשאר פתוח", .systemFont(ofSize: 13), .secondaryLabelColor, right: right, y: y, max: 280)
            y += 22
        }
        for p in s.projects.prefix(shown) { project(p) }
        if s.projects.count > shown || canFold {
            row(Item(title: canFold ? "הצגת פחות" : s.projects.count - shown == 1 ? "ועוד פרויקט אחד" : "ועוד \(s.projects.count - shown) פרויקטים", detail: "",
                     tooltip: s.projects.dropFirst(shown).map(\.name).joined(separator: "\n")), id: "#more", titleColor: .secondaryLabelColor, click: .more)
        }
        for item in s.others {
            let busy = item.cores >= 0.5
            var full = item
            full.detail = busy ? coresText(item.cores) : item.age.map(duration) ?? ""
            row(full, note: item.detail, titleColor: item.alert == .exposed ? Ink.hard : .labelColor,
                valueColor: item.alert == .exposed ? Ink.hard : busy || item.alert == .stale ? Ink.busy : .secondaryLabelColor)
        }
        y -= 2
    }

    private func project(_ p: Project) {
        let id = "project:" + (p.folder ?? p.name), top = y, busy = p.cores >= 0.5
        // Name, age, and on hover a button for the whole project.
        let single = p.services.count == 1
        let buttonWidth: CGFloat = single ? 62 : 96
        let valueWidth = control(id: id, value: busy ? coresText(p.cores) : duration(p.age), color: busy || p.isStale ? Ink.busy : .secondaryLabelColor,
                                 offer: single ? "סגירה" : "סגירת הכול", confirm: single ? "לסגור?" : "לסגור הכול?", buttonWidth: buttonWidth, canStop: true)
        let titleWidth = text(p.name, .systemFont(ofSize: 13, weight: .semibold), .labelColor, right: right, y: y, max: right - left - valueWidth - 30)
        if hovered == id, p.folder != nil { icon("folder", 11, .secondaryLabelColor, centerX: right - titleWidth - 13, centerY: y + 8) }
        if drawing {
            targets.append(Target(
                id: id, rect: NSRect(x: 0, y: top - 3, width: bounds.width, height: 22),
                tip: (p.folder.map { "לחיצה פותחת את התיקייה\n" + $0.replacingOccurrences(of: NSHomeDirectory(), with: "~") + "\n" } ?? "") + "פתוח כבר " + duration(p.age),
                click: p.folder.map(Click.folder), stop: p.stop, stopRect: NSRect(x: 0, y: top - 3, width: margin + buttonWidth + 4, height: 22), closed: Closed(p)))
        }
        y += 22
        var x = right
        for s in p.services {
            let w = chipWidth(s)
            if x - w < left, x < right { x = right; y += 26 }
            chip(s, of: p, at: NSRect(x: max(left, x - w), y: y, width: min(w, right - left), height: 21))
            x -= w + 6
        }
        y += 33
    }

    private func chipWidth(_ s: Service) -> CGFloat {
        let was = drawing
        drawing = false
        defer { drawing = was }
        return max(64, text(s.label, Self.digits(11.5), .labelColor, right: 0, y: 0, max: 220) + 32)
    }

    private func chip(_ s: Service, of p: Project, at r: NSRect) {
        let id = "service:" + s.id, isHovered = hovered == id, isArmed = armed == id, state = progress[id], isTunnel = s.kind == .tunnel
        guard drawing else { return }
        let ink: NSColor = isArmed ? .white : isTunnel ? Ink.hard : .labelColor
        fill(r, r.height / 2, isArmed ? Ink.stop : isHovered ? Ink.chipHover : isTunnel ? Ink.exposed : Ink.chip)
        let label = state == .closing ? "נסגר…" : isArmed ? (state == .refused ? "בכוח?" : "לסגור?") : state == .refused ? "לא נסגר" : s.label
        // The leading symbol says what it is; under the pointer it turns into the close button.
        let symbol = isHovered || isArmed ? "xmark" : isTunnel ? "globe" : s.kind == .server ? "terminal.fill" : "shippingbox.fill"
        icon(symbol, isHovered || isArmed ? 9.5 : 9, isArmed ? .white : isTunnel ? Ink.hard : isHovered ? .labelColor : s.kind == .container ? Ink.docker : Ink.note,
             centerX: r.maxX - 13, centerY: r.midY)
        text(label, Self.digits(11.5), ink, right: r.maxX - 23, y: r.minY + 3, max: r.width - 30)
        targets.append(Target(
            id: id, rect: r, tip: s.tooltip + "\nפתוח כבר " + duration(s.age) + (s.page != nil ? "\nלחיצה פותחת בדפדפן, והאיקס סוגר" : "\nהאיקס סוגר"),
            click: s.page.map(Click.page), stop: s.stop, stopRect: NSRect(x: r.maxX - 24, y: r.minY, width: 24, height: r.height), closed: Closed(p, only: s)))
    }

    // MARK: Recently closed

    private func recentlyClosed(_ list: [Closed]) {
        heading("נסגר לאחרונה")
        for c in list {
            let id = "closed:" + c.name, top = y, canStart = !c.containers.isEmpty
            var used: CGFloat = 0
            let ago = "לפני " + duration(max(60, Date().timeIntervalSince(c.at)))
            if canStart, snapshot.dockerRunning || progress[id] == .starting {
                switch progress[id] {
                case .starting: used = text("נדלק…", Self.digits(12), .secondaryLabelColor, left: left, y: y + 1, max: 90)
                case .failed: used = text("לא נדלק", Self.digits(12), Ink.hard, left: left, y: y + 1, max: 90)
                default: used = pill("הפעלה", width: 58, color: hovered == id ? Ink.chipHover : Ink.chip, ink: .labelColor)
                }
            } else if canStart {
                used = text("Docker כבוי", Self.digits(12), .secondaryLabelColor, left: left, y: y + 1, max: 110)
            } else if c.folder != nil {
                used = pill("לתיקייה", width: 58, color: hovered == id + "#folder" ? Ink.chipHover : Ink.chip, ink: .labelColor)
            }
            let w = text(c.name, .systemFont(ofSize: 13, weight: .medium), .labelColor, right: right, y: y, max: right - left - used - 12)
            let noteRoom = right - left - used - w - 18
            if noteRoom > 40 { text(ago, Self.digits(11), Ink.note, right: right - w - 7, y: y + 2, max: noteRoom) }
            if drawing {
                let folder = c.folder.map(Click.folder)
                targets.append(Target(id: id + "#folder", rect: NSRect(x: 0, y: top - 3, width: bounds.width, height: 22),
                                      tip: c.labels.joined(separator: ", ") + "\nנסגר " + ago + (folder == nil ? "" : "\nלחיצה פותחת את התיקייה") + (canStart ? "" : "\nשרת מפעילים שוב מתוך הפרויקט"), click: folder))
                if canStart, snapshot.dockerRunning {
                    targets.append(Target(id: id, rect: NSRect(x: 0, y: top - 3, width: margin + 64, height: 22),
                                          tip: c.containers.count == 1 ? "מפעיל שוב את הקונטיינר" : "מפעיל שוב \(c.containers.count) קונטיינרים", click: .start(c)))
                }
            }
            y += 24
        }
        y -= 4
    }

    // MARK: Building blocks

    private func row(_ item: Item, id given: String? = nil, dot color: NSColor? = nil, note: String = "", bold: Bool = true,
                     titleColor: NSColor = .labelColor, valueColor: NSColor = .secondaryLabelColor, click: Click? = nil, detail: Detail.Kind? = nil) {
        let id = given ?? "item:" + item.title
        var edge = right
        if let color { if drawing { dot(at: right, y + 5, color) }; edge -= 14 }
        let isModel = { if case .unloadModel = item.stop { return true } else { return false } }()
        let used = control(id: id, value: item.detail, color: valueColor, offer: isModel ? "פריקה" : "סגירה", confirm: isModel ? "לפרוק?" : "לסגור?",
                           buttonWidth: 62, canStop: item.stop != nil)
        let space = edge - left - used - 10
        let w = text(item.title, .systemFont(ofSize: bold ? 13 : 12, weight: bold ? .medium : .regular),
                     bold ? hovered == id && click != nil ? .labelColor : titleColor : .secondaryLabelColor, right: edge, y: y, max: space)
        if !note.isEmpty, space - w > 43 { text(note, Self.digits(11), Ink.note, right: edge - w - 7, y: y + 2, max: space - w - 7) }
        let place = item.model?.place ?? "", stay = item.model?.stay ?? "", height: CGFloat = place.isEmpty && stay.isEmpty ? 22 : 38
        if height > 22 {
            text(place, Self.digits(11), item.model?.isSplit == true ? Ink.busy : Ink.note, right: edge, y: y + 17, max: 130)
            text(stay, Self.digits(11), Ink.note, left: left, y: y + 17, max: 140)
        }
        if drawing {
            targets.append(Target(id: id, rect: NSRect(x: 0, y: y - 3, width: bounds.width, height: height), tip: item.tooltip, click: click,
                                  stop: item.stop, stopRect: NSRect(x: 0, y: y - 3, width: margin + 66, height: 22), detail: detail))
        }
        y += height
    }

    /// The left end of a line: its value, or the close button while the pointer is on it. Returns the width it took.
    private func control(id: String, value: String, color: NSColor, offer: String, confirm: String, buttonWidth: CGFloat, canStop: Bool) -> CGFloat {
        let state = progress[id], isArmed = armed == id
        if state == .closing { return text("נסגר…", Self.digits(12), .secondaryLabelColor, left: left, y: y + 1, max: 90) }
        if canStop, hovered == id {
            let label = state == .refused ? (isArmed ? "בכוח?" : "לא נסגר") : isArmed ? confirm : offer
            return pill(label, width: buttonWidth, color: isArmed ? Ink.stop : Ink.chipHover, ink: isArmed ? .white : .labelColor)
        }
        if state == .refused { return text("לא נסגר", Self.digits(12), Ink.hard, left: left, y: y + 1, max: 90) }
        return text(value, Self.digits(12), color, left: left, y: y + 1, max: 200)
    }

    private func pill(_ label: String, width: CGFloat, color: NSColor, ink: NSColor) -> CGFloat {
        guard drawing else { return width }
        fill(NSRect(x: left, y: y - 1, width: width, height: 19), 9.5, color)
        let font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        drawing = false
        let w = text(label, font, ink, left: 0, y: 0, max: width)
        drawing = true
        text(label, font, ink, left: left + (width - w) / 2, y: y + 1, max: width)
        return width
    }

    private func percent(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }
    private func short(_ bytes: Double) -> String {
        let gb = bytes / 1_073_741_824
        return gb < 9.95 ? String(format: "%.1f", gb) : "\(Int(gb.rounded()))"
    }

    // MARK: Diagnostics, used by --render and --press

    func pretend(hover id: String?, armed isArmed: Bool) { hovered = id; armed = isArmed ? id : nil }
    var targetIDs: [String] { targets.map(\.id) }

    func drawOffscreen() {
        if let rep = bitmapImageRepForCachingDisplay(in: bounds) { cacheDisplay(in: bounds, to: rep) }
    }

    /// Where a target is, for checking the detail card.
    func rect(of id: String) -> NSRect? { drawOffscreen(); return targets.last { $0.id == id }?.rect }
    func point(at p: NSPoint?) { hover(at: p) }

    /// Moves to a target and clicks it, through the same code a real mouse uses.
    func clickTarget(_ id: String) -> Bool {
        expanded = true
        drawOffscreen()
        guard let t = targets.last(where: { $0.id == id }), let window else { return false }
        let spot = t.stopRect ?? t.rect
        let at = convert(NSPoint(x: spot.minX + min(spot.width / 2, margin + 20), y: spot.midY), to: nil)
        func event(_ type: NSEvent.EventType) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                               context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        mouseMoved(with: event(.mouseMoved))
        if t.stop == nil, let click = t.click { activate(t, click) } else { mouseDown(with: event(.leftMouseDown)) }
        return true
    }
}

func renderPNG(_ snapshot: Snapshot, closed: [Closed], hover: (String, Bool)?, dark: Bool, to path: String) {
    let view = WidgetView(frame: NSRect(x: 0, y: 0, width: WidgetView.width, height: 100))
    view.snapshot = snapshot
    view.closed = closed
    view.pretend(hover: hover?.0, armed: hover?.1 ?? false)
    renderPNG(view, height: view.neededHeight, dark: dark, to: path)
}

func renderPNG(_ view: NSView, height: CGFloat, dark: Bool, to path: String) {
    view.frame.size.height = height
    let scale: CGFloat = 2, size = view.bounds.size
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = size
    let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)!
    view.appearance = appearance
    appearance.performAsCurrentDrawingAppearance {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        (dark ? NSColor(white: 0.15, alpha: 1) : NSColor(white: 0.95, alpha: 1)).setFill()
        view.bounds.fill()
        NSGraphicsContext.restoreGraphicsState()
        view.cacheDisplay(in: view.bounds, to: rep)
    }
    try? rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
