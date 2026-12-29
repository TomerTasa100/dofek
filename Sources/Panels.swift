import AppKit

/// A small glass card that takes typing without bringing the app forward.
class ToolPanel: NSObject, NSWindowDelegate {
    final class Window: NSPanel {
        override var canBecomeKey: Bool { true }
        override func cancelOperation(_ sender: Any?) { orderOut(nil); (delegate as? ToolPanel)?.closed() }
        /// The app has no menu bar of its own, and the usual editing keys come from there. By place on the keyboard, so that Hebrew works too.
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            let held = event.modifierFlags.intersection([.command, .shift, .option, .control])
            let action: Selector? = held == .command ? [0: #selector(NSText.selectAll(_:)), 6: Selector(("undo:")), 7: #selector(NSText.cut(_:)), 8: #selector(NSText.copy(_:)), 9: #selector(NSText.paste(_:))][event.keyCode]
                : held == [.command, .shift] && event.keyCode == 6 ? Selector(("redo:")) : nil
            if let action, firstResponder?.tryToPerform(action, with: nil) == true { return true }
            return super.performKeyEquivalent(with: event)
        }
    }
    let window: NSPanel
    let body = NSView()
    var onClose: (() -> Void)?
    var isReady: Bool { window.isVisible && window.isKeyWindow }

    init(_ title: String, _ size: NSSize) {
        window = Window(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        super.init()
        window.title = title
        window.level = .statusBar
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.isOpaque = false; window.backgroundColor = .clear; window.hasShadow = true
        window.isMovableByWindowBackground = true
        window.delegate = self
        body.frame.size = size
        window.contentView = Glass.wrap(body, radius: 26)
    }
    func close() { window.orderOut(nil); closed() }
    func closed() { onClose?() }
    func appear(beside r: NSRect, side: Side, in area: NSRect) {
        let s = window.frame.size, gap: CGFloat = 10
        var p: NSPoint
        switch side {
        case .right: p = NSPoint(x: r.minX - gap - s.width, y: r.midY - s.height / 2)
        case .left: p = NSPoint(x: r.maxX + gap, y: r.midY - s.height / 2)
        // Under a lying strip, or beside a card that leaves no room there.
        case .top: p = r.minY - gap - s.height >= area.minY + 8 ? NSPoint(x: r.midX - s.width / 2, y: r.minY - gap - s.height) : NSPoint(x: under.minX - gap - s.width, y: under.maxY - s.height)
            if p.x < area.minX + 8 { p.x = under.maxX + gap }
        }
        p = NSPoint(x: max(area.minX + 8, min(p.x, area.maxX - 8 - s.width)), y: max(area.minY + 8, min(p.y, area.maxY - 8 - s.height)))
        window.setFrameOrigin(p)
        window.makeKeyAndOrderFront(nil)
        window.invalidateShadow()
    }
    /// The card that hangs from a lying strip, when there is one.
    var under = NSRect.zero

    static func field(_ placeholder: String, _ frame: NSRect) -> NSTextField {
        let f = NSTextField(frame: frame)
        f.placeholderString = placeholder; f.alignment = .right; f.baseWritingDirection = .rightToLeft; f.font = .systemFont(ofSize: 13); f.bezelStyle = .roundedBezel
        return f
    }
    /// A capsule: blue for the main one, gray for the others.
    static func button(_ title: String, _ frame: NSRect, isMain: Bool, _ target: AnyObject, _ action: Selector) -> NSButton {
        let b = Capsule(title: title, target: target, action: action)
        b.isMain = isMain; b.isBordered = false; b.frame = frame
        b.attributedTitle = NSAttributedString(string: title, attributes: [.font: NSFont.systemFont(ofSize: 13.5, weight: .semibold), .foregroundColor: isMain ? NSColor.white : NSColor.labelColor])
        if isMain { b.keyEquivalent = "\r" }
        return b
    }
    private final class Capsule: NSButton {
        var isMain = false
        override func draw(_ dirtyRect: NSRect) {
            (isMain ? Ink.news : Ink.chipHover).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
            let s = attributedTitle.size()
            attributedTitle.draw(at: NSPoint(x: bounds.midX - s.width / 2, y: bounds.midY - s.height / 2))
            if isHighlighted { NSColor.black.withAlphaComponent(0.15).setFill(); NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill() }
        }
    }
}

/// Name, color and symbol of one circle, under a large picture of it. Every change shows at once.
final class LookPanel: ToolPanel, NSTextFieldDelegate {
    enum Change { case name(String), symbol(String), tint(String), reset, hide }
    private final class Preview: InkView {
        var symbol = "", tint = "gray"
        override func draw(_ dirtyRect: NSRect) { drawing = true; draw(symbol: symbol, tint: tint, in: bounds, glyph: 34); drawing = false }
    }
    private final class Grid: NSView { override var isFlipped: Bool { true } }
    private static let size = NSSize(width: 320, height: 474), columns = 6, cell: CGFloat = 48

    private var tell: (Change) -> Void = { _ in }
    private let preview = Preview(frame: NSRect(x: 122, y: 380, width: 76, height: 76))
    private let name = ToolPanel.field("שם", NSRect(x: 40, y: 338, width: 240, height: 30))
    private let scroll = NSScrollView(frame: NSRect(x: 16, y: 66, width: 296, height: 224))
    private var tint = "gray", symbol = ""
    private var swatches: [NSButton] = [], symbols: [NSButton] = []

    init() {
        super.init("עריכת עיגול", Self.size)
        let w = Self.size.width
        name.delegate = self; name.alignment = .center; name.font = .systemFont(ofSize: 15, weight: .semibold)
        body.addSubview(preview); body.addSubview(name)
        // The first is on the right, as Hebrew reads.
        for i in Tint.names.indices {
            let b = NSButton(title: "", target: self, action: #selector(pickTint))
            b.isBordered = false; b.tag = i; b.imagePosition = .imageOnly; b.toolTip = Tint.titles[i]; b.setAccessibilityLabel(Tint.titles[i])
            b.frame = NSRect(x: w - 16 - CGFloat(i + 1) * 22.15, y: 302, width: 22, height: 22)
            body.addSubview(b); swatches.append(b)
        }
        let all = Logo.choices, grid = Grid(frame: NSRect(x: 0, y: 0, width: CGFloat(Self.columns) * Self.cell, height: CGFloat((all.count + Self.columns - 1) / Self.columns) * Self.cell))
        for (i, s) in all.enumerated() {
            let b = NSButton(title: "", target: self, action: #selector(pickSymbol))
            b.isBordered = false; b.tag = i; b.imagePosition = .imageOnly; b.wantsLayer = true; b.layer?.cornerRadius = 20
            b.image = NSImage(systemSymbolName: Logo.full(s), accessibilityDescription: s); b.symbolConfiguration = .init(pointSize: 18, weight: .medium)
            b.frame = NSRect(x: grid.frame.width - CGFloat(i % Self.columns + 1) * Self.cell + 4, y: CGFloat(i / Self.columns) * Self.cell + 4, width: 40, height: 40)
            grid.addSubview(b); symbols.append(b)
        }
        scroll.documentView = grid; scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.scrollerStyle = .overlay; scroll.autohidesScrollers = true
        body.addSubview(scroll)
        body.addSubview(Self.button("סיום", NSRect(x: w / 2 + 5, y: 16, width: w / 2 - 21, height: 36), isMain: true, self, #selector(finish)))
        body.addSubview(Self.button("הסתרה", NSRect(x: 16, y: 16, width: w / 2 - 21, height: 36), isMain: false, self, #selector(hide)))
        let back = NSButton(title: "", target: self, action: #selector(reset))
        back.isBordered = false; back.imagePosition = .imageOnly; back.toolTip = "חזרה לשם, לצבע וללוגו המקוריים"; back.contentTintColor = .secondaryLabelColor
        back.image = NSImage(systemSymbolName: "arrow.uturn.backward", accessibilityDescription: "ברירת מחדל"); back.symbolConfiguration = .init(pointSize: 14, weight: .semibold)
        back.frame = NSRect(x: 14, y: Self.size.height - 44, width: 30, height: 30)
        body.addSubview(back)
    }

    func show(_ b: Bead, beside r: NSRect, side: Side, in area: NSRect, _ tell: @escaping (Change) -> Void) {
        self.tell = tell
        fill(b)
        appear(beside: r, side: side, in: area)
        window.makeFirstResponder(name)
    }
    func fill(_ b: Bead) {
        name.stringValue = b.title; name.placeholderString = b.talk.title
        tint = b.tint; symbol = b.symbol
        mark()
        if let i = Logo.choices.firstIndex(of: symbol) { symbols[i].scrollToVisible(symbols[i].bounds.insetBy(dx: 0, dy: -Self.cell)) }
    }
    private func mark() {
        preview.symbol = symbol; preview.tint = tint; preview.needsDisplay = true
        for (i, b) in swatches.enumerated() {
            let c = Tint.color(Tint.names[i]), isChosen = Tint.names[i] == tint
            b.image = NSImage(size: NSSize(width: 22, height: 22), flipped: false) { r in
                c.setFill(); NSBezierPath(ovalIn: r.insetBy(dx: isChosen ? 4.5 : 2.5, dy: isChosen ? 4.5 : 2.5)).fill()
                if isChosen { let o = NSBezierPath(ovalIn: r.insetBy(dx: 1.5, dy: 1.5)); o.lineWidth = 2; NSColor.labelColor.setStroke(); o.stroke() }
                return true
            }
        }
        for (i, b) in symbols.enumerated() {
            let isChosen = Logo.choices[i] == symbol
            b.contentTintColor = isChosen ? .white : .labelColor
            b.layer?.backgroundColor = isChosen ? Tint.color(tint).cgColor : nil
        }
    }
    func controlTextDidChange(_ n: Notification) { tell(.name(name.stringValue == name.placeholderString ? "" : name.stringValue)) }
    @objc private func pickTint(_ b: NSButton) { tint = Tint.names[b.tag]; mark(); tell(.tint(tint)) }
    @objc private func pickSymbol(_ b: NSButton) { symbol = Logo.choices[b.tag]; mark(); tell(.symbol(symbol)) }
    @objc private func finish() { close() }
    @objc private func hide() { tell(.hide) }
    @objc private func reset() { tell(.reset) }
}

/// The list to add from: chats, sessions that finished long ago, and what was hidden. A link to a chat can be pasted too.
final class AddPanel: ToolPanel, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    struct Choice { let key: String, title: String, note: String, symbol: String, isShown: Bool, at: Date }
    /// Everything that can be on the strip and is not there by itself, and what was hidden from it.
    static func choices(_ reading: Reading, _ desk: Desk, shown: [Bead]) -> [Choice] {
        let shown = Set(shown.map(\.key))
        var result: [Choice] = desk.hidden.map { Choice(key: $0.key, title: $0.value, note: "הוסתר מהחלון", symbol: "eye.slash", isShown: false, at: .distantFuture) }
        for c in reading.chats + reading.others + reading.circles where desk.hidden[c.main.key] == nil {
            let isHere = shown.contains(c.main.key)
            guard !isHere || desk.added[c.main.key] != nil else { continue }
            let kind = c.main.kind == .chat ? "שיחה בצ'אט" : c.main.isProject ? "פרויקט" : "סשן Claude Code"
            result.append(Choice(key: c.main.key, title: c.main.title, note: kind + (c.project.isEmpty || c.main.isProject ? "" : ", " + c.project) + ", לפני " + duration(max(60, Date().timeIntervalSince(c.main.at))),
                                 symbol: c.main.kind == .chat ? "bubble.left" : c.main.isProject ? "square.stack" : "chevron.left.forwardslash.chevron.right", isShown: isHere, at: c.main.at))
        }
        return result.sorted { $0.at > $1.at }
    }

    private var all: () -> [Choice] = { [] }, tell: (Choice) -> Void = { _ in }
    private var rows: [Choice] = []
    private let search = ToolPanel.field("חיפוש, או קישור לשיחה", NSRect(x: 18, y: 404, width: 324, height: 28))
    private let table = NSTableView()

    init() {
        super.init("הוספת סשן או שיחה", NSSize(width: 360, height: 482))
        let title = NSTextField(labelWithString: "הוספה")
        title.font = .systemFont(ofSize: 16, weight: .semibold); title.alignment = .right; title.frame = NSRect(x: 60, y: 444, width: 280, height: 22)
        body.addSubview(title)
        body.addSubview(Self.button("סיום", NSRect(x: 18, y: 441, width: 68, height: 28), isMain: true, self, #selector(finish)))
        search.delegate = self
        body.addSubview(search)
        let scroll = NSScrollView(frame: NSRect(x: 8, y: 14, width: 344, height: 380))
        let column = NSTableColumn(identifier: .init("all"))
        column.width = 340
        table.addTableColumn(column)
        table.headerView = nil; table.rowHeight = 42; table.style = .plain; table.backgroundColor = .clear; table.selectionHighlightStyle = .none
        table.dataSource = self; table.delegate = self; table.target = self; table.action = #selector(press)
        scroll.documentView = table; scroll.hasVerticalScroller = true; scroll.drawsBackground = false
        body.addSubview(scroll)
    }

    func show(beside r: NSRect, side: Side, in area: NSRect, choices: @escaping () -> [Choice], _ tell: @escaping (Choice) -> Void) {
        all = choices; self.tell = tell
        search.stringValue = ""
        fill()
        appear(beside: r, side: side, in: area)
        window.makeFirstResponder(search)
    }
    func fill(_ choices: [Choice]) { all = { choices }; fill() }
    private func fill() {
        let words = search.stringValue.trimmingCharacters(in: .whitespaces), known = all()
        if let m = words.lowercased().firstMatch(of: #/chat\/([0-9a-f]{8}-[0-9a-f-]{27})/#) {
            let key = "chat:" + m.1
            rows = [known.first { $0.key == key } ?? Choice(key: key, title: "שיחה מקישור", note: "אפשר לתת לה שם במצב עריכה", symbol: "link", isShown: false, at: Date())]
        } else {
            rows = known.filter { c in words.isEmpty || words.split(separator: " ").allSatisfy { (c.title + " " + c.note).localizedCaseInsensitiveContains($0) } }
        }
        table.reloadData()
    }
    func controlTextDidChange(_ n: Notification) { fill() }
    @objc private func finish() { close() }
    @objc private func press() {
        guard rows.indices.contains(table.clickedRow) else { return }
        tell(rows[table.clickedRow]); fill()
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let v = tableView.makeView(withIdentifier: .init("row"), owner: nil) as? ChoiceView ?? ChoiceView(frame: NSRect(x: 0, y: 0, width: 340, height: 42))
        v.identifier = .init("row"); v.choice = rows[row]
        return v
    }
    final class ChoiceView: InkView {
        var choice: Choice? { didSet { needsDisplay = true } }
        override func draw(_ dirtyRect: NSRect) {
            guard let c = choice else { return }
            drawing = true; defer { drawing = false }
            let right = bounds.width - 12
            icon(Logo.full(c.symbol), 13, Ink.soft, centerX: right - 9, centerY: 21)
            text(c.title.isEmpty ? "בלי שם" : c.title, .systemFont(ofSize: 13, weight: .medium), .labelColor, right: right - 28, y: 5, max: right - 28 - 44)
            text(c.note, .systemFont(ofSize: 11.5), Ink.soft, right: right - 28, y: 23, max: right - 28 - 44)
            fill(NSRect(x: 14, y: 10, width: 22, height: 22), 11, c.isShown ? Ink.chipHover : Ink.news)
            icon(c.isShown ? "checkmark" : "plus", 11, c.isShown ? .labelColor : .white, centerX: 25, centerY: 21, weight: .bold)
        }
    }
}
