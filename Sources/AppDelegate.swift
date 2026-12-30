import AppKit
import ServiceManagement

final class WidgetWindow: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let collector = Collector()
    private let diskProbe = DiskProbe()
    private let diskQueue = DispatchQueue(label: "dofek.disk", qos: .background)
    private let notifier = Notifier()
    private let panel = DetailPanel()
    private let strip = Strip()
    private var asked: (kind: Detail.Kind, rect: NSRect)?   // what the pointer rests on
    private var disk = Disk()
    private var diskRead = Date.distantPast
    private var watch: Timer?
    private let queue = DispatchQueue(label: "dofek.collect", qos: .utility)
    private let view = WidgetView(frame: NSRect(x: 0, y: 0, width: WidgetView.width, height: 420))
    private var window: WidgetWindow!
    private var timer: Timer?
    private var tick = 0
    private var asleep = false

    private let interval: TimeInterval = 5
    private let slowEvery = 6   // ports, Docker and Ollama every 30 seconds

    func applicationDidFinishLaunching(_ notification: Notification) {
        window = WidgetWindow(contentRect: view.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        // Just above the desktop icons, so it is part of the desktop and never covers a real window.
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.title = "דופק"

        let glass = NSVisualEffectView(frame: view.frame)
        glass.material = .popover
        glass.blendingMode = .behindWindow
        glass.state = .active
        glass.maskImage = Self.roundedMask(radius: 22)
        view.autoresizingMask = [.width, .height]
        glass.addSubview(view)
        window.contentView = glass

        let menu = NSMenu()
        menu.delegate = self
        view.menu = menu
        view.onDoubleClick = { Self.openActivityMonitor() }
        view.onDragEnded = { [weak self] in self?.dropped() }
        view.onResize = { [weak self] in self?.settle() }
        view.onStop = { [weak self] id, stopper, force, closed in self?.stop(id, stopper, force, closed) }
        view.onClick = { [weak self] id, click in self?.clicked(id, click) }
        view.onDetail = { [weak self] kind, rect in self?.explain(kind, rect) }
        view.closed = loadClosed()

        place()
        window.orderFrontRegardless()

        let center = NotificationCenter.default, workspace = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(visibilityChanged), name: NSWindow.didChangeOcclusionStateNotification, object: window)
        center.addObserver(self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        workspace.addObserver(self, selector: #selector(screensSlept), name: NSWorkspace.screensDidSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(screensWoke), name: NSWorkspace.screensDidWakeNotification, object: nil)
        resume()
        strip.start()

        // Things get forgotten exactly when the widget is out of sight, so this one light check keeps running.
        notifier.start()
        let w = Timer(timeInterval: 600, repeats: true) { [weak self] _ in self?.lookForForgotten() }
        w.tolerance = 60
        RunLoop.main.add(w, forMode: .common)
        watch = w

        // Apple's widgets survive a restart, so this one does too. Done once: turning it off in the menu sticks.
        if !UserDefaults.standard.bool(forKey: "loginOffered") {
            UserDefaults.standard.set(true, forKey: "loginOffered")
            do { try SMAppService.mainApp.register() } catch { NSLog("login item: %@", error.localizedDescription) }
        }
    }

    // MARK: Details beside the widget, read only while the pointer rests on something.

    private var pointer: () -> NSPoint = { NSEvent.mouseLocation }

    private func explain(_ kind: Detail.Kind?, _ rect: NSRect) {
        asked = kind.map { ($0, rect) }
        // A short wait before opening, so that passing over the widget shows nothing, and before closing, to cross gaps.
        DispatchQueue.main.asyncAfter(deadline: .now() + (kind == nil ? 0.12 : panel.isShown ? 0 : 0.25)) { [weak self] in
            guard let self, self.asked?.kind == kind else { return }
            kind == nil ? self.panel.hide() : self.showDetail()
        }
    }

    private func showDetail() {
        guard let (kind, rect) = asked else { return }
        // The pointer may be on a window that covers the widget, and then this is none of our business.
        let mouse = pointer()
        guard window.frame.contains(mouse), NSWindow.windowNumber(at: mouse, belowWindowWithWindowNumber: 0) == window.windowNumber else { panel.hide(); return }
        let snapshot = view.snapshot
        queue.async { [weak self] in
            guard let self else { return }
            let detail = autoreleasepool { self.collector.detail(kind, snapshot) }
            DispatchQueue.main.async {
                guard self.asked?.kind == kind else { return }
                let place = self.view.convert(rect, to: nil)
                self.panel.show(detail, beside: self.window.frame, top: self.window.frame.minY + place.maxY + 8)
            }
        }
    }

    /// Rests an imaginary pointer on each part and prints where the card opened, then checks that a window on top silences it.
    func checkHover() {
        let ids = ["#cpu", "זיכרון", "#pressure", "part:זיכרון:Claude", "part:זיכרון:Docker", "part:דיסק:Docker", "#power", "item:Claude Code"]
        let cover = NSWindow(contentRect: window.frame, styleMask: .borderless, backing: .buffered, defer: false)
        cover.isReleasedWhenClosed = false
        func step(_ i: Int) {
            guard i <= ids.count else { cover.orderOut(nil); print("left:", panel.isShown ? "STILL SHOWN" : "hidden"); fflush(stdout); NSApp.terminate(nil); return }
            let id = i < ids.count ? ids[i] : ids[3]
            if i == ids.count { view.point(at: nil); cover.orderFrontRegardless() }
            guard let r = view.rect(of: id) else { print(id, "no such target"); step(i + 1); return }
            let p = NSPoint(x: id.hasPrefix("part") ? r.midX : 60, y: r.midY)
            pointer = { [self] in window.convertPoint(toScreen: view.convert(p, to: nil)) }
            DispatchQueue.main.asyncAfter(deadline: .now() + (i == ids.count ? 0.4 : 0)) { [self] in
                view.point(at: p)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [self] in
                    print(i == ids.count ? "covered:" : id, panel.isShown ? "shown \(panel.frame)" : "hidden")
                    if i >= ids.count { view.point(at: nil) }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { step(i + 1) }
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { print("widget", self.window.frame); step(0) }
    }

    func checkStrip() { strip.check() }

    // MARK: Actions

    private func stop(_ id: String, _ stopper: Stopper, _ force: Bool, _ closed: Closed?) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let gone = Closer.run(stopper, force: force)
            DispatchQueue.main.async {
                guard let self else { return }
                if gone, let closed { self.remember(closed) }
                self.finish(id, gone ? nil : .refused)
            }
        }
    }

    private func clicked(_ id: String, _ click: Click) {
        switch click {
        case .page(let url): NSWorkspace.shared.open(url)
        case .folder(let path): NSWorkspace.shared.open(URL(fileURLWithPath: path, isDirectory: true))
        case .trashAccess: NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
        case .more: break
        case .start(let closed):
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let started = Closer.start(containers: closed.containers)
                DispatchQueue.main.async { self?.finish(id, started ? nil : .failed) }
            }
        }
    }

    /// Re-reads everything, then shows how it went. A failure stays visible for a while.
    private func finish(_ id: String, _ state: WidgetView.Progress?) {
        tick = 0
        sample { self.view.set(state, for: id) }
        guard let state else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { if self.view.progress[id] == state { self.view.set(nil, for: id) } }
    }

    // MARK: Recently closed

    private func loadClosed() -> [Closed] {
        UserDefaults.standard.data(forKey: "closed").flatMap { try? JSONDecoder().decode([Closed].self, from: $0) } ?? []
    }

    private func setClosed(_ list: [Closed]) {
        guard list != view.closed else { return }
        view.closed = list
        UserDefaults.standard.set(try? JSONEncoder().encode(list), forKey: "closed")
    }

    private func remember(_ closed: Closed) {
        var entry = closed
        if let older = view.closed.first(where: { $0.name == entry.name }) { entry.absorb(older) }
        setClosed(Array(([entry] + view.closed.filter { $0.name != entry.name }).prefix(8)))
    }

    /// Drops what is running again, and anything older than two days.
    private func tidyClosed(_ s: Snapshot) {
        setClosed(view.closed.compactMap { c in
            if Date().timeIntervalSince(c.at) > 2 * Collector.day { return nil }
            var c = c
            let back = c.containers.filter(s.runningContainers.contains)
            if !back.isEmpty {
                c.containers.removeAll(where: back.contains)
                if c.containers.isEmpty { return nil }
            }
            if c.containers.isEmpty, s.projects.contains(where: { $0.name == c.name }) { return nil }
            return c
        })
    }

    private func lookForForgotten() {
        guard !asleep else { return }
        queue.async { [weak self] in
            guard let self else { return }
            let snapshot = autoreleasepool { self.collector.collect(slow: true) }
            DispatchQueue.main.async { self.notifier.check(snapshot) }
        }
    }

    private func readDisk(dockerRunning: Bool) {
        guard Date().timeIntervalSince(diskRead) > 900 else { return }
        diskRead = Date()
        diskQueue.async { [weak self] in
            guard let self else { return }
            let disk = autoreleasepool { self.diskProbe.read(dockerRunning: dockerRunning) }
            DispatchQueue.main.async { self.disk = disk; self.view.snapshot.disk = disk; self.settle() }
        }
    }

    // MARK: Sampling. Nothing runs while the widget is covered or the screen is off.

    private func resume() {
        guard timer == nil, !asleep else { return }
        tick = 0
        sample()
        // CPU use needs two readings, so take the second one quickly.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in if self?.timer != nil { self?.sample() } }
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.sample() }
        t.tolerance = 1
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func pause() { timer?.invalidate(); timer = nil; panel.hide() }

    private func sample(then done: (() -> Void)? = nil) {
        let slow = tick % slowEvery == 0
        tick += 1
        queue.async { [weak self] in
            guard let self else { return }
            let snapshot = autoreleasepool { self.collector.collect(slow: slow) }
            DispatchQueue.main.async {
                done?()
                var snapshot = snapshot
                snapshot.disk = self.disk
                if slow {
                    self.tidyClosed(snapshot)
                    self.notifier.check(snapshot)
                    self.readDisk(dockerRunning: snapshot.dockerRunning)
                }
                self.view.snapshot = snapshot
                if !self.view.isDragging { self.settle() }
                if self.panel.isShown { self.showDetail() }
            }
        }
    }

    @objc private func visibilityChanged() { window.occlusionState.contains(.visible) ? resume() : pause() }
    @objc private func screensSlept() { asleep = true; pause() }
    @objc private func screensWoke() { asleep = false; if window.occlusionState.contains(.visible) { resume() } }

    // MARK: Position. The top-right corner is what we remember, because the height changes.

    private let gap: CGFloat = 16   // the spacing Apple uses between widgets

    private func place() {
        let d = UserDefaults.standard
        if d.object(forKey: "right") != nil { corner = NSPoint(x: d.double(forKey: "right"), y: d.double(forKey: "top")) }
        let probe = NSPoint(x: corner.x - 40, y: corner.y - 40)
        if !NSScreen.screens.contains(where: { $0.visibleFrame.insetBy(dx: -20, dy: -20).contains(probe) }) {
            let f = (NSScreen.screens.first ?? NSScreen.main!).visibleFrame
            corner = NSPoint(x: f.minX + gap + WidgetView.width, y: f.maxY - gap)
        }
        settle()
        corner = snapped(window.frame)
        settle()
    }
    private var corner = NSPoint(x: -100_000, y: -100_000)

    /// Sizes the window to its content, hanging from the remembered corner and never past the bottom of the screen.
    private func settle(animated: Bool = false) {
        let screenNow = NSScreen.screens.first { $0.frame.contains(NSPoint(x: corner.x - WidgetView.width / 2, y: corner.y - 20)) }
        if let screenNow { view.room = max(400, corner.y - screenNow.visibleFrame.minY - gap) }
        let height = ceil(view.neededHeight)
        var f = NSRect(x: corner.x - WidgetView.width, y: corner.y - height, width: WidgetView.width, height: height)
        if let screenNow {
            f.origin.y = max(f.origin.y, screenNow.visibleFrame.minY + gap)
        }
        guard f != window.frame else { return }
        window.setFrame(f, display: true, animate: animated)
    }

    private func dropped() {
        corner = snapped(window.frame)
        settle(animated: true)
        UserDefaults.standard.set(corner.x, forKey: "right")
        UserDefaults.standard.set(corner.y, forKey: "top")
    }

    /// Lines the widget up with the screen edges and with Apple's desktop widgets, and keeps it off them.
    private func snapped(_ start: NSRect) -> NSPoint {
        var f = start
        let center = NSPoint(x: f.midX, y: f.midY)
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(center) }) ?? NSScreen.screens.first else { return NSPoint(x: f.maxX, y: f.maxY) }
        let area = screen.visibleFrame.insetBy(dx: gap, dy: gap), others = appleWidgets().filter { screen.frame.intersects($0) }

        var lefts = [area.minX, area.maxX - f.width], tops = [area.maxY, area.minY + f.height]
        for r in others {
            lefts += [r.minX, r.maxX - f.width, r.maxX + gap, r.minX - gap - f.width]
            tops += [r.maxY, r.minY + f.height, r.minY - gap, r.maxY + gap + f.height]
        }
        func nearest(_ v: CGFloat, _ options: [CGFloat]) -> CGFloat {
            let best = options.min { abs($0 - v) < abs($1 - v) } ?? v
            return abs(best - v) <= 48 ? best : v
        }
        f.origin.x = min(max(nearest(f.minX, lefts), area.minX), area.maxX - f.width)
        f.origin.y = min(max(nearest(f.maxY, tops), area.minY + f.height), area.maxY) - f.height

        func isFree(_ c: NSRect) -> Bool { !others.contains { $0.insetBy(dx: 1 - gap, dy: 1 - gap).intersects(c) } }
        if !isFree(f) {
            var options: [NSRect] = []
            for r in others {
                for x in [r.maxX + gap, r.minX - gap - f.width] { options.append(NSRect(x: x, y: f.minY, width: f.width, height: f.height)) }
                for y in [r.minY - gap - f.height, r.maxY + gap] { options.append(NSRect(x: f.minX, y: y, width: f.width, height: f.height)) }
            }
            let fit = options.filter { area.insetBy(dx: -1, dy: -1).contains($0) && isFree($0) }
            func far(_ c: NSRect) -> CGFloat { hypot(c.minX - start.minX, c.minY - start.minY) }
            if let best = fit.min(by: { far($0) < far($1) }) { f = best }
        }
        return NSPoint(x: f.maxX, y: f.maxY)
    }

    /// Positions only, from the public window list; it needs no screen-recording permission.
    private func appleWidgets() -> [NSRect] {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { w in
            guard let layer = w[kCGWindowLayer as String] as? Int, layer == Int(CGWindowLevelForKey(.desktopIconWindow)) + 2,
                  let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != getpid(),
                  let dict = w[kCGWindowBounds as String] as? NSDictionary, let b = CGRect(dictionaryRepresentation: dict),
                  b.width < 1000, b.width > 100 else { return nil }
            // Apple's widget windows carry 8 points of empty space on every side.
            return NSRect(x: b.minX, y: top - b.maxY, width: b.width, height: b.height).insetBy(dx: 8, dy: 8)
        }
    }

    @objc private func screensChanged() { place() }

    static func roundedMask(radius: CGFloat) -> NSImage {
        let side = radius * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { r in
            NSColor.black.setFill(); NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).fill(); return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.userInterfaceLayoutDirection = .rightToLeft
        func add(_ title: String, _ action: Selector) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: ""); item.target = self; menu.addItem(item); return item
        }
        _ = add("פתיחת Activity Monitor", #selector(openMonitor))
        add("הפעלה עם הדלקת המק", #selector(toggleLogin)).state = SMAppService.mainApp.status == .enabled ? .on : .off
        if notifier.isOn, notifier.isBlocked { _ = add("התראות חסומות. פתיחת ההגדרה שמאשרת אותן", #selector(openNoticeSettings)) }
        else { add("התראות על דברים שנשכחו", #selector(toggleNotices)).state = notifier.isOn ? .on : .off }
        menu.addItem(.separator())
        _ = add("סגירת הווידג'ט", #selector(quit))
    }

    static func openActivityMonitor() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
    }
    @objc private func openMonitor() { Self.openActivityMonitor() }
    @objc private func openNoticeSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(Bundle.main.bundleIdentifier ?? "")")!)
    }
    @objc private func toggleNotices() { notifier.isOn.toggle() }
    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() }
        } catch { NSSound.beep() }
    }
    @objc private func quit() { NSApp.terminate(nil) }
}
