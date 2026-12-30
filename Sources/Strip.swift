import AppKit

/// The line of circles at the edge of the screen, standing or lying.
final class StripView: InkView {
    static let thickness: CGFloat = 60, edge: CGFloat = 11
    static let step: CGFloat = 50, seam: CGFloat = 13
    static let sizes: [(name: String, scale: CGFloat)] = [("קטן", 0.8), ("רגיל", 1), ("גדול", 1.25), ("גדול מאוד", 1.5)]
    enum Tool: Int, CaseIterable { case add, done }
    /// The free edges, which are pulled to make it larger or smaller: the one that faces the screen, and the two ends.
    enum Grip { case inner, first, last }

    var beads: [Bead] = [] { didSet { if beads != oldValue { needsDisplay = true } } }
    /// The circle before all the others, which opens everything that waits. It stands at place -1 and stays there.
    var queue: Queue.Mark? { didSet { if queue != oldValue { needsDisplay = true } } }
    var first: Int { queue == nil ? 0 : -1 }
    var isLying = false { didSet { if isLying != oldValue { needsDisplay = true } } }
    var isEditing = false { didSet { if isEditing != oldValue { needsDisplay = true } } }
    /// How large everything is. The drawing itself knows only the regular size.
    var scale: CGFloat = 1 { didSet { if scale != oldValue { fit(); needsDisplay = true } } }
    static func allowed(_ s: CGFloat) -> CGFloat { abs(s - 1) < 0.04 ? 1 : max(0.7, min(s, 1.8)) }
    var most = 14 { didSet { if most != oldValue { needsDisplay = true } } }        // how many fit on the screen
    var opened: Int? { didSet { if opened != oldValue { needsDisplay = true } } }
    var chosen: String? { didSet { if chosen != oldValue { needsDisplay = true } } }          // whose look is being changed
    private(set) var hovered: Int? { didSet { if hovered != oldValue { needsDisplay = true } } }

    var onHover: ((Int?) -> Void)?
    var onOpen: ((Int, Int) -> Void)?                   // which, and how many clicks
    var onHide: ((Int) -> Void)?
    var onTool: ((Tool) -> Void)?
    var onArrange: (([String]) -> Void)?
    var onDrag: ((NSPoint, CGFloat) -> Void)?           // the pointer on the screen, and where along the strip it holds
    var onDropped: (() -> Void)?
    var onResize: ((CGFloat, Bool) -> Void)?            // the new scale, and whether the hand let go
    var pointer = { NSEvent.mouseLocation }             // the checks have one of their own
    var menuFor: ((Bead?) -> NSMenu)?

    var shown: Int { beads.count > most ? most - 1 : beads.count }
    private var places: Int { max(1, min(beads.count, most)) }
    /// Where the chat side ends and the sessions of Claude Code begin.
    private var split: Int? { beads.firstIndex { $0.isCode }.flatMap { $0 > 0 && $0 < shown ? $0 : nil } }
    var length: CGFloat { Self.edge * 2 + CGFloat(places - first) * Self.step - (Self.step - Self.circle) + (split == nil ? 0 : Self.seam) + (isEditing ? Self.seam + 2 * Self.step : 0) }
    var needed: NSSize {
        let long = (length * scale).rounded(), wide = (Self.thickness * scale).rounded()
        return isLying ? NSSize(width: long, height: wide) : NSSize(width: wide, height: long)
    }
    override func setFrameSize(_ newSize: NSSize) { super.setFrameSize(newSize); fit() }
    private func fit() { setBoundsSize(NSSize(width: frame.width / scale, height: frame.height / scale)) }

    private func slot(_ along: CGFloat) -> NSRect {
        let across = (Self.thickness - Self.circle) / 2
        return NSRect(x: isLying ? bounds.width - along - Self.circle : across, y: isLying ? across : along, width: Self.circle, height: Self.circle)
    }
    /// Standing, the first is on top. Lying, it is on the right, as Hebrew reads.
    func rect(_ i: Int) -> NSRect { slot(Self.edge + CGFloat(i - first) * Self.step + (split.map { i >= $0 } == true ? Self.seam : 0)) }
    private func rect(_ t: Tool) -> NSRect { slot(Self.edge + CGFloat(places - first + t.rawValue) * Self.step + (split == nil ? 0 : Self.seam) + Self.seam) }
    /// Only the circle itself. Around it there is room to click twice, to drag and to pull an edge without a card opening.
    private func holds(_ r: NSRect, _ p: NSPoint) -> Bool { hypot(p.x - r.midX, p.y - r.midY) <= Self.circle / 2 }
    /// The minus stands on the corner of a circle, mostly outside it.
    private func minus(at p: NSPoint) -> Int? { isEditing && grip(at: p) == nil ? (0..<shown).first { Self.minus(rect($0)).insetBy(dx: -4, dy: -4).contains(p) } : nil }
    private func grip(at p: NSPoint) -> Grip? {
        let near = min(8, 6 / scale)
        guard bounds.contains(p) else { return nil }
        if side == .right && p.x < near || side == .left && p.x > bounds.width - near || side == .top && p.y > bounds.height - near { return .inner }
        let along = isLying ? bounds.width - p.x : p.y, all = isLying ? bounds.width : bounds.height
        return along < near ? .first : along > all - near ? .last : nil
    }
    private func place(at p: NSPoint) -> Int? { grip(at: p) != nil ? nil : (first..<places).first { holds(rect($0), p) } }

    // A place keeps its name when the list changes under the pointer.
    func name(_ i: Int) -> String { i < 0 ? "queue" : beads.isEmpty ? "none" : i < shown ? beads[i].key : "more" }
    func index(of name: String) -> Int? { (first..<places).first { self.name($0) == name } }

    override func draw(_ dirtyRect: NSRect) {
        drawing = true; defer { drawing = false }
        if let g = held?.grip ?? near ?? (isEditing ? .inner : nil) { handle(g) }
        if beads.isEmpty { disc(rect(0), hovered == 0); icon(queue?.isBlind == true ? "questionmark" : "checkmark", 14, Ink.soft, centerX: rect(0).midX, centerY: rect(0).midY) }
        if let queue { draw(queue, in: rect(-1), isHot: !isEditing && (hovered == -1 || opened == -1), marks: marks) }
        for i in 0..<shown where moving?.index != i {
            let b = beads[i], r = rect(i)
            // The lines of an open card start at the circle.
            if opened == i, !b.below.isEmpty, !isEditing { Ink.wire.withAlphaComponent(0.34).setFill(); stub(r, off: b.state.rim).fill() }
            draw(b, in: r, side: side, isHot: hovered == i || opened == i, isEditing: isEditing, marks: marks)
            if chosen == b.key { ring(r.insetBy(dx: -4, dy: -4), .labelColor, 2) }
        }
        if let split { line(before: rect(split)) }
        if beads.count > shown { disc(rect(shown), hovered == shown); centered("+\(beads.count - shown)", 13, in: rect(shown), .labelColor) }
        if isEditing {
            line(before: rect(Tool.add))
            for t in Tool.allCases {
                let r = rect(t)
                disc(r, false); icon(t == .add ? "plus" : "checkmark", 16, .labelColor, centerX: r.midX, centerY: r.midY)
            }
        }
        if let m = moving, m.index < shown {
            var r = rect(m.index)
            if isLying { r.origin.x = m.at.x - r.width / 2 } else { r.origin.y = m.at.y - r.height / 2 }
            draw(beads[m.index], in: r, side: side, isHot: true, isEditing: true)
        }
    }
    /// In a small strip the marks shrink less than the circles, so that a number can still be read.
    private var marks: CGFloat { max(1, min(1.2, 1 / scale)) }
    private func handle(_ g: Grip) {
        let long: CGFloat = 30 / scale, wide: CGFloat = 3 / scale, off = 2.5 / scale, isAcross = (g == .inner) == isLying
        let s = isAcross ? NSSize(width: long, height: wide) : NSSize(width: wide, height: long)
        var p = NSPoint(x: bounds.midX - s.width / 2, y: bounds.midY - s.height / 2)
        switch (g, side) {
        case (.inner, .right): p.x = off
        case (.inner, .left): p.x = bounds.width - off - s.width
        case (.inner, .top): p.y = bounds.height - off - s.height
        case (.first, .top): p.x = bounds.width - off - s.width
        case (.last, .top): p.x = off
        case (.first, _): p.y = off
        case (.last, _): p.y = bounds.height - off - s.height
        }
        fill(NSRect(origin: p, size: s), wide / 2, Ink.soft)
    }
    private func line(before r: NSRect) {
        let off = (Self.step - Self.circle + Self.seam) / 2
        fill(isLying ? NSRect(x: r.maxX + off - 0.5, y: r.midY - 13, width: 1, height: 26) : NSRect(x: r.midX - 13, y: r.minY - off - 0.5, width: 26, height: 1), 0.5, Ink.seam)
    }
    var side = Side.right
    private func stub(_ r: NSRect, off: CGFloat) -> NSRect {
        let w = 1.5 / scale          // as wide as the line it goes on into
        switch side {
        case .top: return NSRect(x: r.midX - w / 2, y: r.maxY + off, width: w, height: bounds.height - r.maxY - off)
        case .right: return NSRect(x: 0, y: r.midY - w / 2, width: r.minX - off, height: w)
        case .left: return NSRect(x: r.maxX + off, y: r.midY - w / 2, width: bounds.width - r.maxX - off, height: w)
        }
    }
    private func disc(_ r: NSRect, _ isHot: Bool) {
        clear(r, isHot: isHot)
    }

    // MARK: Mouse

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited, .mouseMoved], owner: self))
        super.updateTrackingAreas()
    }
    func point(at i: Int?) { if i != hovered { hovered = i; onHover?(i) } }
    /// When the strip goes away under the pointer, nothing was pointed at.
    func forget() { hovered = nil; opened = nil; reachFor(nil) }
    override func mouseMoved(with event: NSEvent) {
        guard !isBusy else { return }
        let p = convert(event.locationInWindow, from: nil)
        reachFor(grip(at: p)); point(at: place(at: p))
    }
    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseExited(with event: NSEvent) { if !isBusy { reachFor(nil); point(at: nil) } }

    /// The handle shows only when the pointer rests on an edge, and not on its way to the card.
    private var near: Grip? { didSet { if near != oldValue { needsDisplay = true; toolTip = near == nil ? nil : "גרירה לשינוי הגודל, לחיצה כפולה לגודל הרגיל" } } }
    private var reaching: (grip: Grip, work: DispatchWorkItem)?
    private func reachFor(_ g: Grip?) {
        guard g != reaching?.grip else { return }
        reaching?.work.cancel(); reaching = nil; near = nil
        guard let g else { return }
        let work = DispatchWorkItem { [weak self] in self?.near = g }
        reaching = (g, work)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }
    private var held: (grip: Grip, start: NSPoint, scale: CGFloat, half: CGFloat, isMoved: Bool)? { didSet { if (held == nil) != (oldValue == nil) { needsDisplay = true } } }
    private func pull(_ h: (grip: Grip, start: NSPoint, scale: CGFloat, half: CGFloat, isMoved: Bool)) -> CGFloat {
        let now = pointer(), dx = now.x - h.start.x, dy = now.y - h.start.y
        switch (h.grip, side) {
        case (.inner, .right): return Self.allowed(h.scale - dx / Self.thickness)
        case (.inner, .left): return Self.allowed(h.scale + dx / Self.thickness)
        case (.inner, .top): return Self.allowed(h.scale - dy / Self.thickness)
        // It grows from its middle, so an end moves by half.
        case (.first, .top): return Self.allowed(h.scale * (1 + dx / h.half))
        case (.last, .top): return Self.allowed(h.scale * (1 - dx / h.half))
        case (.first, _): return Self.allowed(h.scale * (1 + dy / h.half))
        case (.last, _): return Self.allowed(h.scale * (1 - dy / h.half))
        }
    }

    private var grabbed: (start: NSPoint, share: CGFloat, index: Int?)?
    private var isDragging = false
    private var moving: (index: Int, at: NSPoint)? { didSet { needsDisplay = true } }
    /// The list must not change under a hand that holds it.
    var isBusy: Bool { isDragging || moving != nil || held != nil }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let g = grip(at: p) { held = (g, pointer(), scale, max(40, (isLying ? frame.width : frame.height) / 2), false); point(at: nil); return }
        grabbed = (pointer(), isLying ? (bounds.width - p.x) / bounds.width : p.y / bounds.height, place(at: p))
    }
    override func mouseDragged(with event: NSEvent) {
        if let h = held {
            let now = pointer()
            guard h.isMoved || hypot(now.x - h.start.x, now.y - h.start.y) > 2 else { return }
            held?.isMoved = true
            onResize?(pull(h), false)
            return
        }
        guard let g = grabbed else { return }
        let p = convert(event.locationInWindow, from: nil)
        if isEditing, let i = moving?.index ?? g.index, (0..<shown).contains(i) {
            if moving == nil { let r = rect(i); guard hypot(p.x - r.midX, p.y - r.midY) > 6 else { return }; point(at: nil) }
            // It pushes the others aside, but stays on its own side of the line.
            let nearest = (0..<shown).filter { beads[$0].isCode == beads[i].isCode }.min { reach($0, p) < reach($1, p) } ?? i
            if nearest != i { beads.insert(beads.remove(at: i), at: nearest) }
            moving = (nearest, p)
            return
        }
        let now = pointer()
        guard isDragging || hypot(now.x - g.start.x, now.y - g.start.y) > 4 else { return }
        if !isDragging { point(at: nil); isDragging = true }
        onDrag?(now, g.share)
    }
    private func reach(_ i: Int, _ p: NSPoint) -> CGFloat { let r = rect(i); return isLying ? abs(r.midX - p.x) : abs(r.midY - p.y) }
    override func mouseUp(with event: NSEvent) {
        if let h = held {
            held = nil
            if h.isMoved { onResize?(scale, true) } else if event.clickCount == 2 { onResize?(1, true) }
            return
        }
        grabbed = nil
        if moving != nil { moving = nil; onArrange?(beads.map(\.key)); return }
        if isDragging { isDragging = false; onDropped?(); return }
        let p = convert(event.locationInWindow, from: nil)
        if isEditing, let t = Tool.allCases.first(where: { holds(rect($0), p) }) { onTool?(t) }
        else if let i = minus(at: p) { onHide?(i) }
        else if let i = place(at: p), i < shown, i >= 0 || !isEditing { onOpen?(i, event.clickCount) }
    }
    override func menu(for event: NSEvent) -> NSMenu? {
        let i = place(at: convert(event.locationInWindow, from: nil))
        return menuFor?(i.flatMap { (0..<shown).contains($0) ? beads[$0] : nil })
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The number in the menu bar, the floating strip it opens, and the card that hangs from a circle.
final class Strip: NSObject {
    private let book = TalkBook()
    private let queue = DispatchQueue(label: "dofek.talks", qos: .utility)
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let view = StripView(frame: NSRect(x: 0, y: 0, width: StripView.thickness, height: StripView.thickness))
    private let tree = TreePanel()
    private let window: WidgetWindow
    private var desk = Desk()
    private var picks = Picks()
    private var isPicking = false           // while its menu is open the card stays
    private var reading = Reading()
    private lazy var editor = LookPanel()
    private lazy var adder = AddPanel()
    private lazy var composer = ComposePanel()
    private var isComposing = false         // no card opens under the panel

    private var waiting = Queue()
    private var pointed: String?            // the circle of the strip whose card is open because of the pointer
    private var pinned: String?             // the one whose card stays open when the pointer leaves
    private var isEditing = false
    private var pending: DispatchWorkItem?
    private var pointer = { NSEvent.mouseLocation }     // the checks have one of their own
    private var timer: Timer?
    private let store = UserDefaults.standard
    private let margin: CGFloat = 4         // from the edge of the screen
    private var side = Side.right
    private var spot: NSPoint?              // the middle of the strip where it was last dropped

    private var handled: [String: String] { get { store.dictionary(forKey: "talksDone") as? [String: String] ?? [:] } set { store.set(newValue, forKey: "talksDone") } }

    /// What was opened from here counts as read at once.
    private var seen: [String: String] { get { store.dictionary(forKey: "talksSeen") as? [String: String] ?? [:] } set { store.set(newValue, forKey: "talksSeen") } }

    override init() {
        window = Self.floating(view.frame, level: .floating)
        super.init()
        if store.object(forKey: "stripMiddle") != nil { spot = NSPoint(x: store.double(forKey: "stripX"), y: store.double(forKey: "stripMiddle")) }
        side = store.string(forKey: "stripSide").flatMap(Side.init) ?? (spot.map { p in (screen(at: p)?.frame.midX ?? 0) > p.x } == true ? .left : .right)

        window.hasShadow = true
        window.title = "סשנים"
        window.contentView = Glass.wrap(view, radius: StripView.thickness / 2)
        if let s = store.object(forKey: "stripScale") as? Double { view.scale = StripView.allowed(s) }

        view.onHover = { [weak self] i in guard let self else { return }; self.point(at: i.map(self.view.name)) }
        view.onOpen = { [weak self] in guard let self else { return }; $0 < 0 ? self.pin("queue") : self.click(self.view.beads[$0], clicks: $1) }
        view.onHide = { [weak self] in self?.putAway(self!.view.beads[$0]) }
        view.onTool = { [weak self] in $0 == .add ? self?.addByHand() : self?.edit(false) }
        view.onArrange = { [weak self] in self?.desk.arrange($0); self?.dress() }
        view.onDrag = { [weak self] in self?.drag(to: $0, share: $1) }
        view.onDropped = { [weak self] in self?.dropped() }
        view.onResize = { [weak self] in self?.resize($0, isDone: $1) }
        view.menuFor = { [weak self] in self?.menu(for: $0) ?? NSMenu() }
        tree.view.onOpen = { [weak self] in self?.open($0.talk) }
        tree.view.onEdit = { [weak self] in self?.change($0) }
        tree.view.onDismiss = { [weak self] in self?.finish([$0.talk]) }
        tree.view.onHide = { [weak self] in self?.putAway($0) }
        tree.view.onFold = { [weak self] in self?.unfold() }
        tree.view.onArrange = { [weak self] in self?.desk.arrange($1, in: $0); self?.dress() }
        tree.view.onCompose = { [weak self] in self?.compose() }
        tree.view.pickFor = { [weak self] in Picks.isOn && Picks.fits($0) ? self?.picks.own($0) : nil }
        tree.view.onPick = { [weak self] in self?.pick(for: $0, $1, at: $2) }
        tree.view.onOutside = { [weak self] in self?.point(at: nil) }
        tree.view.menuFor = { [weak self] in self?.menu(for: $0) ?? NSMenu() }

        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.imagePosition = .imageLeading
        label()
    }
    static func floating(_ f: NSRect, level: NSWindow.Level) -> WidgetWindow {
        let window = WidgetWindow(contentRect: f, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.level = level
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        return window
    }

    func start() {
        if store.bool(forKey: "stripShown") { show() }
        picks.tidy()
        resume()
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(pause), name: NSWorkspace.screensDidSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(resume), name: NSWorkspace.screensDidWakeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(settle), name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    // MARK: Reading. A look at the files' dates every 3 seconds, and nothing while the screen is off.

    @objc private func resume() {
        guard timer == nil else { return }
        refresh()
        let t = Timer(timeInterval: 3, repeats: true) { [weak self] _ in self?.refresh() }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
    @objc private func pause() { timer?.invalidate(); timer = nil }

    private func refresh() {
        let handled = handled, seen = seen
        queue.async { [weak self] in
            guard let self else { return }
            guard let reading = autoreleasepool(invoking: { self.book.update(handled: handled, seen: seen) }) else { return }
            DispatchQueue.main.async { self.reading = reading; self.dress() }
        }
    }
    private func dress() {
        guard !view.isBusy, !tree.view.isBusy else { return }
        view.beads = desk.dress(reading)
        picks.write(reading.circles + reading.others)
        waiting = Queue(view.beads, gone: desk.shut(reading, but: view.beads), blind: reading.blind, version: reading.version)
        view.queue = view.beads.isEmpty && waiting.shut.isEmpty && waiting.blind.isEmpty ? nil : waiting.mark
        label()
        settle()
    }

    private func label() {
        let all = view.beads.flatMap(\.talk.all), asking = all.filter(\.needsYou).count, unread = all.filter { $0.state == .unread }.count
        let isBlind = !reading.blind.isEmpty, title = (asking > 0 ? " \(asking)" : "") + (isBlind ? " !" : "")
        let tip = [isBlind ? "לא מצליח לקרוא את Claude, הפירוט בעיגול האפור" : "", isBlind && asking == 0 ? "" : asking == 0 ? "אף סשן לא צריך אותך" : asking == 1 ? "סשן אחד צריך אותך" : "\(asking) סשנים צריכים אותך", unread == 0 ? "" : unread == 1 ? "הודעה אחת שלא נקראה" : "\(unread) הודעות שלא נקראו"].filter { !$0.isEmpty }.joined(separator: ", ")
        guard let button = item.button, button.toolTip != tip || button.title != title else { return }
        let image = NSImage(systemSymbolName: asking > 0 ? "ellipsis.bubble.fill" : "ellipsis.bubble", accessibilityDescription: "סשנים")
        image?.isTemplate = true
        button.image = image; button.title = title; button.toolTip = tip
    }

    // MARK: Place

    @objc private func toggle() { window.isVisible ? hide() : show() }
    private func show() { store.set(true, forKey: "stripShown"); settle(); window.orderFrontRegardless() }
    @objc private func hide() { store.set(false, forKey: "stripShown"); edit(false); if isComposing { composer.close() }; pointed = nil; pinned = nil; window.orderOut(nil); unfold() }

    private func screen(at p: NSPoint) -> NSScreen? { NSScreen.screens.first { $0.frame.insetBy(dx: -1, dy: -1).contains(p) } }
    private var area: NSRect { (window.screen ?? NSScreen.screens.first)?.visibleFrame ?? .zero }

    /// Kept as a side and the middle of the strip, because its length changes.
    @objc private func settle() {
        guard let screen = spot.flatMap(screen) ?? NSScreen.screens.first else { return }
        let area = screen.visibleFrame, middle = spot.flatMap { screen.frame.contains($0) ? $0 : nil } ?? NSPoint(x: area.midX, y: area.midY)
        turn()
        view.most = max(3, Int(((side == .top ? area.width : area.height) - 30 - 30 * view.scale) / (StripView.step * view.scale)) - (isEditing ? 3 : 0) + view.first)
        let size = view.needed
        var f = NSRect(origin: NSPoint(x: middle.x - size.width / 2, y: middle.y - size.height / 2), size: size)
        switch side {
        case .right: f.origin.x = area.maxX - margin - size.width
        case .left: f.origin.x = area.minX + margin
        case .top: f.origin.y = area.maxY - margin - size.height
        }
        set(window, Self.pushed(f, into: area.insetBy(dx: margin, dy: margin)))
        unfold()
    }
    private func turn() { view.side = side; view.isLying = side == .top }
    /// Only the strip itself. The card beside it is for reading and keeps its size.
    private func resize(_ s: CGFloat, isDone: Bool) {
        pointed = nil; pinned = nil
        view.scale = s
        settle()
        if isDone { saves ? store.set(Double(s), forKey: "stripScale") : (); dress() }
    }
    private var saves = true                // not while checking
    private static func pushed(_ f: NSRect, into area: NSRect) -> NSRect {
        NSRect(x: max(area.minX, min(f.minX, area.maxX - f.width)), y: max(area.minY, min(f.minY, area.maxY - f.height)), width: f.width, height: f.height)
    }
    private func set(_ w: NSWindow, _ f: NSRect) { Glass.round(w.contentView, min(f.width, f.height) / 2); if f != w.frame { w.setFrame(f, display: true); if w.hasShadow { w.invalidateShadow() } } }

    /// The strip follows the pointer, and turns as soon as another side of the screen is the nearest.
    private func drag(to p: NSPoint, share: CGFloat) {
        guard let area = screen(at: p)?.visibleFrame else { return }
        if tree.isShown { pointed = nil; pinned = nil; unfold() }
        let far: [(Side, CGFloat)] = [(.right, area.maxX - p.x), (.left, p.x - area.minX), (.top, area.maxY - p.y)]
        side = far.min { $0.1 < $1.1 }!.0
        turn()
        let size = view.needed
        let origin = view.isLying ? NSPoint(x: p.x + share * size.width - size.width, y: p.y - size.height / 2) : NSPoint(x: p.x - size.width / 2, y: p.y + share * size.height - size.height)
        set(window, NSRect(origin: origin, size: size))
    }
    private func dropped() { spot = NSPoint(x: window.frame.midX, y: window.frame.midY); savePlace(); settle() }
    private func stick(to s: Side) {
        guard let screen = window.screen ?? NSScreen.screens.first else { return }
        side = s; spot = NSPoint(x: screen.visibleFrame.midX, y: screen.visibleFrame.midY)
        savePlace(); settle()
    }
    private func savePlace() {
        store.set(side.rawValue, forKey: "stripSide")
        if let spot { store.set(spot.x, forKey: "stripX"); store.set(spot.y, forKey: "stripMiddle") }
    }

    // MARK: The card

    /// It opens a moment after the pointer rests, and closes a moment after it left. On the way from the strip to the card nothing closes.
    private func point(at name: String?) {
        pending?.cancel()
        if isPicking || name != nil && name == pointed { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.isPicking else { return }
            if name == nil {
                guard self.view.hovered == nil else { return }
                let p = self.pointer()
                if self.tree.isShown, self.tree.window.frame.insetBy(dx: -4, dy: -4).contains(p) {
                    // Inside the card itself its own view tells when the pointer leaves.
                    if !self.tree.card.contains(p) { self.point(at: nil) }
                    return
                }
            }
            self.pointed = name
            self.unfold()
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (name == nil ? 0.28 : 0.13), execute: work)
    }

    private func unfold() {
        guard window.isVisible, !isComposing, let i = (pointed ?? pinned).flatMap(view.index) else {
            if pinned.flatMap(view.index) == nil { pinned = nil }
            pointed = nil; view.opened = nil; tree.hide()
            return
        }
        let bead = (0..<view.shown).contains(i) ? view.beads[i] : nil
        // While arranging there is a card only where something can be arranged.
        guard !isEditing || bead?.below.isEmpty == false else { view.opened = nil; tree.hide(); return }
        view.opened = i
        let circle = window.convertToScreen(view.convert(view.rect(i), to: nil))
        tree.view.isEditing = isEditing; tree.view.order = desk.rows
        tree.show(i < 0 ? .queue(waiting) : bead.map { .tree($0) } ?? (view.beads.isEmpty ? .nothing : .rest(Array(view.beads.dropFirst(view.shown)))), from: circle, strip: window.frame, side: side, in: area)
    }

    // MARK: Actions

    /// A circle that holds others keeps its card open, and a second click lets it go. Two quick ones open it in Claude.
    private func click(_ b: Bead, clicks: Int) {
        if isEditing { pinned = b.below.isEmpty ? nil : b.key; pointed = nil; unfold(); change(b); return }
        guard !b.below.isEmpty else { if clicks == 1 { open(b.talk) }; return }
        if clicks == 2 { open(b.talk); return }
        if clicks == 1 { pin(b.key) }
    }
    private func pin(_ name: String) {
        // The panel took the place of the queue's card, so the queue's circle closes it too.
        if isComposing { composer.close(); if name == "queue" { pinned = nil; pointed = nil; unfold(); return } }
        if pinned == name { pinned = nil; pointed = nil } else { pinned = name; pointed = name }
        unfold()
    }
    private func putAway(_ b: Bead) { desk.hide(b); if view.chosen == b.key { editor.close() }; dress() }
    private func open(_ t: Talk) {
        pointed = nil; pinned = nil; unfold()
        if let url = URL(string: t.link) { NSWorkspace.shared.open(url) }
        guard t.state == .unread else { return }
        let known = Set((reading.circles + reading.others + reading.chats).flatMap(\.main.all).map(\.id))
        seen = seen.filter { known.contains($0.key) }.merging([t.id: t.answer]) { $1 }
        refresh()
    }

    private func edit(_ on: Bool) {
        guard isEditing != on else { return }
        isEditing = on; view.isEditing = on
        pointed = nil; pinned = nil
        if !on { editor.close(); adder.close() }
        settle()
    }
    private func change(_ b: Bead) {
        adder.close()
        view.chosen = b.key
        editor.onClose = { [weak self] in self?.view.chosen = nil }
        editor.under = tree.isShown ? tree.card : .zero
        editor.show(b, beside: beside, side: side, in: area) { [weak self] change in
            guard let self else { return }
            switch change {
            case .name(let s): self.desk.rename(b.key, s)
            case .symbol(let s): self.desk.set(b.key, symbol: s)
            case .tint(let s): self.desk.set(b.key, tint: s)
            case .reset: self.desk.reset(b.key); self.editor.close()
            case .hide: self.desk.hide(b); self.editor.close()
            }
            self.dress()
        }
    }
    /// What a panel must not cover.
    private var beside: NSRect { isEditing && tree.isShown ? window.frame.union(tree.card) : window.frame }
    private func addByHand() {
        editor.close()
        adder.under = tree.isShown ? tree.card : .zero
        adder.show(beside: beside, side: side, in: area, choices: { [weak self] in self?.choices() ?? [] }) { [weak self] c in
            guard let self else { return }
            if c.isShown, let b = self.view.beads.first(where: { $0.key == c.key }) { self.desk.hide(b) } else { self.desk.add(c.key, title: c.title) }
            self.dress()
        }
    }
    /// A prompt that is not an answer to anything. It opens where the card of the queue was.
    private func compose() {
        if isComposing { composer.close(); return }
        editor.close(); adder.close()
        pointed = nil; pinned = nil; isComposing = true; unfold()
        let c = window.convertToScreen(view.convert(view.rect(view.first), to: nil)), w = window.frame
        composer.onClose = { [weak self] in self?.isComposing = false }
        composer.show(beside: side == .top ? NSRect(x: c.minX, y: w.minY, width: c.width, height: w.height) : NSRect(x: w.minX, y: c.minY, width: w.width, height: c.height), side: side, in: area,
                      places: { [weak self] in Target.places(self?.view.beads ?? []) }) { [weak self] in self?.deliver($0, $1) }
    }
    private func deliver(_ t: Target, _ words: String) {
        let d = t.delivery(words)
        if let s = d.paste { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(s, forType: .string) }
        if let url = d.url { NSWorkspace.shared.open(url) }
    }
    private func choices() -> [AddPanel.Choice] { AddPanel.choices(reading, desk, shown: view.beads) }

    private func menu(for b: Bead?) -> NSMenu {
        let menu = NSMenu()
        menu.userInterfaceLayoutDirection = .rightToLeft
        if let b {
            menu.addItem(ActionItem("פתיחה ב-Claude") { [weak self] in self?.open(b.talk) })
            addPicks(menu, b.talk)
            for r in b.requests.prefix(6) { menu.addItem(ActionItem("פתיחת בקשת המיזוג \(r.repo) מספר \(r.number)") { if let u = URL(string: r.url) { NSWorkspace.shared.open(u) } }) }
            let settled = b.talk.all.filter { $0.state != .working && !$0.isShut && !($0.isProject && $0.state == .done) }
            if !settled.isEmpty { menu.addItem(ActionItem("טופל, להסיר מהרשימה") { [weak self] in self?.finish(settled) }) }
            // What is older than that would not be shown as waiting anyway.
            let shut = b.talk.all.filter { $0.isShut && Date().timeIntervalSince($0.at) < TalkBook.patience }
            if !shut.isEmpty { menu.addItem(ActionItem("סגרת כאן, להחזיר לרשימה") { [weak self] in self?.bringBack(shut) }) }
            menu.addItem(ActionItem("שם, סמל וצבע…") { [weak self] in self?.change(b) })
            menu.addItem(ActionItem("הסתרת העיגול") { [weak self] in self?.putAway(b) })
            menu.addItem(.separator())
        }
        menu.addItem(ActionItem("פרומפט חדש…") { [weak self] in self?.compose() })
        menu.addItem(ActionItem("הוספת סשן או שיחה…") { [weak self] in self?.addByHand() })
        menu.addItem(ActionItem(isEditing ? "סיום עריכה" : "מצב עריכה") { [weak self] in self.map { $0.edit(!$0.isEditing) } })
        if !desk.order.isEmpty || !desk.rows.isEmpty { menu.addItem(ActionItem("חזרה לסידור אוטומטי") { [weak self] in self?.desk.straighten(); self?.dress() }) }
        let i = NSMenuItem(title: "הצמדה לצד", action: nil, keyEquivalent: ""), sides = NSMenu()
        sides.userInterfaceLayoutDirection = .rightToLeft
        for s in Side.allCases {
            let i = ActionItem(s.title) { [weak self] in self?.stick(to: s) }
            i.state = s == side ? .on : .off
            sides.addItem(i)
        }
        i.submenu = sides; menu.addItem(i)
        let g = NSMenuItem(title: "גודל", action: nil, keyEquivalent: ""), sizes = NSMenu()
        sizes.userInterfaceLayoutDirection = .rightToLeft
        for (name, scale) in StripView.sizes {
            let i = ActionItem(name) { [weak self] in self?.resize(scale, isDone: true) }
            i.state = abs(scale - view.scale) < 0.01 ? .on : .off
            sizes.addItem(i)
        }
        g.submenu = sizes; menu.addItem(g)
        menu.addItem(ActionItem("הסתרת החלון") { [weak self] in self?.hide() })
        return menu
    }
    /// Two more lines in the menu of a circle or a line. What runs in the cloud can only be shown, and is changed in Claude.
    private func addPicks(_ menu: NSMenu, _ t: Talk) {
        guard Picks.isOn else { return }
        guard Picks.fits(t) else {
            if t.kind == .thread, !t.uses.isEmpty { menu.addItem(ActionItem("רץ בענן: \(t.uses.words). לשינוי ב-Claude\u{200F}") { [weak self] in self?.open(t) }) }
            return
        }
        for h in Pick.Half.allCases {
            let mine = picks.own(t).over(picks.above(t))[h], i = NSMenuItem(title: "\(h.title): \(Pick.name(h, mine))", action: nil, keyEquivalent: ""), sub = NSMenu()
            picks.fill(sub, t, [h]) { [weak self] in self?.picked() }
            i.submenu = sub; menu.addItem(i)
        }
    }
    private func pick(for b: Bead, _ halves: [Pick.Half], at p: NSPoint) {
        let menu = NSMenu()
        picks.fill(menu, b.talk, halves) { [weak self] in self?.picked() }
        isPicking = true
        menu.popUp(positioning: nil, at: p, in: tree.view)
        isPicking = false
        point(at: nil)
    }
    private func picked() { picks.write(reading.circles + reading.others); unfold() }

    private func finish(_ talks: [Talk]) {
        var h = handled
        for t in talks { h[t.id] = t.answer }
        handled = h
        refresh()
    }

    private func bringBack(_ talks: [Talk]) {
        var h = handled
        for t in talks { h[t.id] = nil }
        handled = h
        refresh()
    }

    // MARK: Checks

    /// Sticks the strip to every side, opens the card of every circle, clicks and drags with imaginary events, and looks for anything
    /// that is off the screen or covers something else. Saves nothing.
    func check() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [self] in
            timer?.invalidate()
            desk = Desk(from: UserDefaults(suiteName: "dofek.check")!, saves: false)     // as if nothing was arranged yet
            picks = Picks(store: nil, folder: NSTemporaryDirectory() + "dofek-check")
            dress()
            pointer = { NSPoint(x: -9999, y: -9999) }
            saves = false; let own = view.scale; view.scale = 1
            window.ignoresMouseEvents = true; tree.window.ignoresMouseEvents = true       // the real pointer must not take part
            let card = tree.view
            var failures = 0, stops = 0, deepest = 0
            func expect(_ name: String, _ ok: Bool) { if !ok { failures += 1 }; print(ok ? "ok  " : "FAIL", name) }
            print("menu bar:", item.button?.title ?? "", "|", item.button?.toolTip ?? "")
            let was = store.object(forKey: "stripShown"), before = window.isVisible
            item.button?.performClick(nil); item.button?.performClick(nil)
            expect("two clicks on the menu bar change nothing", window.isVisible == before)
            store.set(was, forKey: "stripShown")
            window.orderFrontRegardless()
            let area = NSScreen.screens.first?.visibleFrame ?? .zero
            func look(_ what: String) {
                stops += 1
                deepest = max(deepest, card.rows.map(\.level).max() ?? 0)
                var wrong: [String] = []
                if !tree.isShown { wrong.append("no card") }
                if !area.contains(window.frame) || !area.contains(tree.card) { wrong.append("off the screen") }
                if tree.card.intersects(window.frame) { wrong.append("covers the strip") }
                if let last = card.rows.last, last.y + last.height > tree.card.height { wrong.append("lines beyond the card") }
                if !zip(card.rows, card.rows.dropFirst()).allSatisfy({ abs($0.y + $0.height - $1.y) < 0.5 }) { wrong.append("lines cover each other") }
                if !wrong.isEmpty { failures += 1; print("  FAIL", what, side, pointed ?? "", wrong) }
            }
            for (s, scale) in Side.allCases.flatMap({ s in [0.7, 1, 1.8].map { (s, $0) } }) {
                view.scale = scale
                for middle in [NSPoint(x: area.midX, y: area.midY), NSPoint(x: area.maxX - 1, y: area.maxY - 1), NSPoint(x: area.minX + 1, y: area.minY + 1)] {
                    side = s; spot = middle; pointed = nil; settle()
                    for i in view.first..<max(1, min(view.beads.count, view.most)) {
                        pointed = view.name(i); unfold(); look("card")
                        while let r = card.rows.firstIndex(where: { $0.bead == nil && !$0.isCut && $0.fold > 0 }) {
                            let n = card.rows.count
                            press(card, card.convert(card.spot(r), to: nil)); look("unfolded")
                            if card.rows.count <= n && !card.rows.contains(where: \.isCut) { failures += 1; print("  FAIL nothing unfolded"); break }
                        }
                    }
                }
            }
            print(stops, "stops, up to", deepest, "levels, on every side:", failures == 0 ? "nothing covers and nothing sticks out" : "\(failures) FAILED")

            view.scale = 1
            // Imaginary clicks and drags.
            func event(_ type: NSEvent.EventType, _ p: NSPoint, in w: NSWindow, clicks: Int = 1) -> NSEvent {
                NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
            }
            func press(_ v: NSView, _ from: NSPoint, to: NSPoint? = nil) {
                v.mouseDown(with: event(.leftMouseDown, from, in: v.window!))
                if let to { for t in 1...8 { v.mouseDragged(with: event(.leftMouseDragged, NSPoint(x: from.x + (to.x - from.x) * CGFloat(t) / 8, y: from.y + (to.y - from.y) * CGFloat(t) / 8), in: v.window!)) } }
                v.mouseUp(with: event(.leftMouseUp, to ?? from, in: v.window!))
            }
            func middle(_ i: Int) -> NSPoint { let r = view.rect(i); return view.convert(NSPoint(x: r.midX, y: r.midY), to: nil) }
            pointed = nil; side = .top; spot = nil; settle()
            let one = view.rect(0), spare = (StripView.step - StripView.circle) / 2
            func rests(_ x: CGFloat, _ y: CGFloat) -> Int? { view.mouseMoved(with: event(.mouseMoved, view.convert(NSPoint(x: x, y: y), to: nil), in: window)); defer { view.point(at: nil) }; return view.hovered }
            expect("the pointer opens a circle only on the circle itself", rests(one.midX, one.midY) == 0 && rests(one.minX + 1, one.midY) == 0 && rests(one.minX - spare, one.midY) == nil && rests(one.minX + 2, one.minY + 2) == nil)
            guard let i = view.beads.firstIndex(where: { $0.below.count > 2 }) else { print("nothing holds circles now"); NSApp.terminate(nil); return }
            press(view, middle(i)); pointed = nil; unfold()
            expect("a click opens the card, and it stays when the pointer leaves", tree.isShown && card.root?.key == view.beads[i].key)
            press(view, middle(i)); pointed = nil; unfold()
            expect("another click closes it", !tree.isShown)

            if view.queue != nil {
                press(view, middle(-1)); pointed = nil; unfold()
                let wait = view.beads.flatMap(\.talk.all).filter { $0.needsYou || $0.state == .unread }.count
                expect("the first circle holds everything that waits: \(wait)", tree.isShown && card.root == nil && view.queue?.count == wait && (card.rows.filter { $0.bead != nil }.count == wait || card.rows.contains(where: \.isCut)))
                press(view, middle(-1)); pointed = nil; unfold()
                expect("and another click closes it", !tree.isShown)
                for s in Side.allCases {
                    side = s; spot = nil; settle(); pointed = "queue"; unfold()
                    press(card, card.convert(NSPoint(x: card.composer.midX, y: card.composer.midY), to: nil))
                    let f = composer.window.frame
                    expect("on the \(s), the line of a new prompt opens the panel in place of the card", composer.isReady && !tree.isShown && area.contains(f) && !f.intersects(window.frame))
                    pointed = view.name(0); unfold(); expect("no card opens under it", !tree.isShown)
                    composer.close(); pointed = view.name(0); unfold(); expect("and after it the cards are back", tree.isShown && !composer.window.isVisible)
                    pointed = nil; pinned = nil; unfold()
                    func again() { pointed = "queue"; unfold(); press(card, card.convert(NSPoint(x: card.composer.midX, y: card.composer.midY), to: nil)) }
                    again(); press(view, middle(-1)); expect("a click on the queue's circle closes the panel, and no card takes its place", !composer.window.isVisible && !isComposing && !tree.isShown)
                    again(); press(composer.header, composer.header.convert(NSPoint(x: composer.header.bounds.midX, y: composer.header.bounds.midY), to: nil)); expect("so does a click on its name", !composer.window.isVisible && !isComposing)
                    again(); compose(); expect("and choosing it again from the menu", !composer.window.isVisible && !isComposing)
                    if let i = view.beads.firstIndex(where: { !$0.below.isEmpty }) { again(); press(view, middle(i)); expect("another circle closes it and opens its own card", !composer.window.isVisible && tree.isShown); press(view, middle(i)) }
                    pointed = nil; pinned = nil; unfold()
                }
                side = .top; spot = nil; settle()
                let own = card.onDismiss; var closed: String?; card.onDismiss = { closed = $0.key }
                var tried = false
                for i in view.first..<view.shown where !tried {
                    pointed = view.name(i); unfold()
                    guard let r = card.rows.firstIndex(where: { $0.bead?.talk.state == .left }) else { continue }
                    tried = true; let k = card.closer(card.rows[r])
                    press(card, card.convert(NSPoint(x: k.midX, y: k.midY), to: nil))
                    expect("the button of an open line closes that line", closed == card.rows[r].bead?.key && tree.isShown)
                }
                if !tried { print("nothing is just open now") }
                card.onDismiss = own; pointed = nil; unfold()
            }

            // Pulling the edges.
            for s in Side.allCases {
                side = s; spot = nil; view.scale = 1; settle()
                func pull(_ p: NSPoint, by d: NSPoint, clicks: Int = 1) {
                    var at = window.convertPoint(toScreen: p); view.pointer = { at }
                    view.mouseDown(with: event(.leftMouseDown, p, in: window))
                    for _ in 0..<6 where clicks == 1 { at.x += d.x / 6; at.y += d.y / 6; view.mouseDragged(with: event(.leftMouseDragged, p, in: window)) }
                    view.mouseUp(with: event(.leftMouseUp, p, in: window, clicks: clicks))
                }
                func inner() -> NSPoint { let w = window.frame.size; return s == .right ? NSPoint(x: 2, y: w.height / 2) : s == .left ? NSPoint(x: w.width - 2, y: w.height / 2) : NSPoint(x: w.width / 2, y: 2) }
                let was = window.frame
                pull(inner(), by: NSPoint(x: s == .right ? -24 : 24, y: -24))
                let f = window.frame, wide = s == .top ? f.height : f.width
                expect("the \(s) strip follows a pulled edge: \(Int(wide)) wide", abs(view.scale - 1.4) < 0.01 && wide == 84 && area.contains(f) && !tree.isShown)
                expect("and stays on its side", s == .right ? f.maxX == was.maxX : s == .left ? f.minX == was.minX : f.maxY == was.maxY)
                expect("its circles are where they are drawn", abs(view.convert(view.rect(0), to: nil).width - StripView.circle * 1.4) < 0.6)
                pointed = view.name(0); unfold(); look("card of a large strip"); pointed = nil; unfold()
                pull(inner(), by: .zero, clicks: 2)
                expect("a double click brings the regular size back", view.scale == 1 && window.frame == was)
                pull(s == .top ? NSPoint(x: was.width - 2, y: was.height / 2) : NSPoint(x: was.width / 2, y: was.height - 2), by: s == .top ? NSPoint(x: -was.width * 0.1, y: 0) : NSPoint(x: 0, y: -was.height * 0.1))
                expect("an end pulled in makes it smaller", abs(view.scale - 0.8) < 0.02 && !window.frame.equalTo(was))
                resize(1, isDone: true)
            }
            view.pointer = { NSEvent.mouseLocation }
            side = .top; spot = nil; settle()

            edit(true)
            expect("editing adds two tools", view.needed.width > CGFloat(view.shown) * StripView.step + StripView.step)
            let order = view.beads.map(\.key), group = view.beads.indices.filter { !view.beads[$0].isCode && $0 < view.shown }
            if group.count > 2 {
                press(view, middle(group[0]), to: middle(group[2]))
                expect("a dragged circle takes the third place", view.beads[group[2]].key == order[group[0]] && desk.order == view.beads.map(\.key))
                desk.straighten(); dress()
                expect("back to the automatic order", view.beads.map(\.key) == order)
            }
            let b = view.beads[i]
            pinned = b.key; unfold()
            let brothers = card.rows.indices.filter { card.rows[$0].parent == b.key }
            expect("while editing every line is there", brothers.count == b.below.count || card.rows.contains(where: \.isCut))
            if brothers.count > 2 {
                let first = card.rows[brothers[0]].bead!.key
                press(card, card.convert(card.spot(brothers[0]), to: nil), to: card.convert(card.spot(brothers[2]), to: nil))
                expect("a dragged line takes the third place, and is remembered", card.rows[brothers[2]].bead?.key == first && desk.rows[b.key]?[2] == first)
                desk.straighten(); dress()
                let gone = card.rows[brothers[0]].bead!
                press(card, card.convert(card.corner(brothers[0]), to: nil))
                expect("a line's minus hides it", !card.rows.contains { $0.bead?.key == gone.key } && desk.hidden[gone.key] != nil)
                desk.add(gone.key, title: gone.title); dress()
                expect("and it can come back", card.rows.contains { $0.bead?.key == gone.key })
            }
            desk.rename(b.key, "שם חדש"); desk.set(b.key, symbol: "star"); desk.set(b.key, tint: "pink"); dress()
            expect("a new name, symbol and color", view.beads[i].title == "שם חדש" && view.beads[i].symbol == "star" && view.beads[i].tint == "pink")
            desk.reset(b.key); dress(); expect("and back", view.beads[i] == b)
            let r = InkView.minus(view.rect(i))
            press(view, view.convert(NSPoint(x: r.midX, y: r.midY), to: nil))
            expect("a circle's minus hides it, and it is offered in the list", !view.beads.contains { $0.key == b.key } && choices().contains { $0.key == b.key })
            desk.add(b.key, title: b.title); dress(); expect("and back again", view.beads.contains { $0.key == b.key })
            if let c = choices().first(where: { $0.key.hasPrefix("chat:") }) {
                desk.add(c.key, title: c.title); dress()
                let added = view.beads.first { $0.key == c.key }
                expect("a chat added by hand, on the chat side", added != nil && added?.isCode == false && added!.talk.link.hasPrefix("claude://claude.ai/chat/"))
                if let added { desk.hide(added); dress() }
            } else { print("no chats in the app's list") }
            func fits(_ name: String, _ p: ToolPanel) {
                let f = p.window.frame
                expect(name + " is on the screen and covers nothing", p.window.isVisible && area.contains(f) && !f.intersects(window.frame) && !(tree.isShown && f.intersects(tree.card)))
                expect(name + " takes typing", p.isReady)
            }
            for s in Side.allCases {
                side = s; spot = nil; settle(); pinned = b.key; unfold()
                change(b); fits("the editor on the \(s)", editor); editor.close()
                addByHand(); fits("the list on the \(s)", adder); adder.close()
            }
            edit(false); expect("editing ends", !view.isEditing && !tree.isShown && view.chosen == nil)

            // The pointer itself: from a circle to its card, and then away. The waits need the main queue, so each step comes after the one before.
            let nowhere = pointer
            let steps: [(Double, () -> Void)] = [
                (0, { self.view.point(at: i) }),
                (0.05, { expect("not at once", !self.tree.isShown) }),
                (0.3, { expect("a rest of the pointer opens the card", self.tree.isShown)
                        let c = self.tree.card, w = self.window.frame; self.pointer = { NSPoint(x: w.minX - 5, y: c.midY) }; self.view.point(at: nil) }),
                (0.6, { expect("between the strip and the card: it stays", self.tree.isShown); let c = self.tree.card; self.pointer = { NSPoint(x: c.midX, y: c.midY) } }),
                (0.6, { expect("over the card: it stays", self.tree.isShown); self.pointer = nowhere; card.onOutside?() }),
                (0.6, { expect("and then away: it closes", !self.tree.isShown); self.view.scale = own; print(failures == 0 ? "all fine" : "\(failures) FAILED"); fflush(stdout); NSApp.terminate(nil) }),
            ]
            var at = 0.0
            side = .right; spot = nil; settle()
            for (wait, step) in steps { at += wait; DispatchQueue.main.asyncAfter(deadline: .now() + at, execute: step) }
        }
    }
}

/// A menu line that runs a closure.
final class ActionItem: NSMenuItem {
    private let run: () -> Void
    init(_ title: String, _ run: @escaping () -> Void) { self.run = run; super.init(title: title, action: #selector(go), keyEquivalent: ""); target = self }
    required init(coder: NSCoder) { fatalError() }
    @objc private func go() { run() }
}
