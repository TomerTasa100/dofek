import AppKit

/// The side of the screen the strip is stuck to.
enum Side: String, CaseIterable {
    case right, top, left
    var title: String { switch self { case .right: return "ימין"; case .top: return "למעלה"; case .left: return "שמאל" } }
}

/// The system's own glass, which fits itself to what is behind it, to light and dark, and to the accessibility settings.
enum Glass {
    static func wrap(_ content: NSView, radius: CGFloat) -> NSView {
        content.autoresizingMask = [.width, .height]
        if #available(macOS 26.0, *) {
            let g = NSGlassEffectView(frame: content.frame)
            g.cornerRadius = radius; g.contentView = content
            return g
        }
        let g = NSVisualEffectView(frame: content.frame)
        g.material = .popover; g.blendingMode = .behindWindow; g.state = .active
        g.maskImage = AppDelegate.roundedMask(radius: radius)
        g.addSubview(content)
        return g
    }
    static func round(_ glass: NSView?, _ radius: CGFloat) {
        if #available(macOS 26.0, *), let g = glass as? NSGlassEffectView { if g.cornerRadius != radius { g.cornerRadius = radius } }
        else if let g = glass as? NSVisualEffectView { g.maskImage = AppDelegate.roundedMask(radius: radius) }
    }
}

/// What a circle holds, as a list grouped by what is needed. A line that waits opens with what it asks, and then says who asks.
/// What is over, and what was left long ago, is folded into one line.
final class TreeView: InkView {
    static let width: CGFloat = 330
    enum Content { case tree(Bead), queue(Queue), rest([Bead]), nothing }
    struct Row {
        let bead: Bead?               // none in a heading, and in a line that unfolds the rest
        let parent: String
        let level: Int
        let up: Int?                  // the row it hangs on, or none for the strip
        var home: Bead?               // among all that waits: the circle it belongs to, whose look it has
        var fold = 0, isCut = false, isHead = false
        var title = "", words = "", lines = 1, isLoud = false
        var y: CGFloat = 0, height: CGFloat = 0
        var mid: CGFloat { y + (bead == nil ? height / 2 : level == 1 ? 24 : 19) }
    }

    private(set) var content = Content.nothing
    private(set) var rows: [Row] = []
    private(set) var height: CGFloat = 0
    var isMirrored = false            // on the left side of the screen the circles are on the left too
    var isEditing = false { didSet { if isEditing != oldValue { unfolded = [] } } }
    var most: CGFloat = 800
    var order: [String: [String]] = [:]     // what was arranged by hand, by the circle that holds them
    private var unfolded: Set<String> = []
    private var isOnCloser = false { didSet { if isOnCloser != oldValue { needsDisplay = true; toolTip = isOnCloser ? "מוריד את השורה מהחלון עד ההודעה הבאה. ב-Claude לא משתנה כלום" : hovered.flatMap(tip) } } }
    private(set) var hovered: Int? { didSet { if hovered != oldValue { needsDisplay = true; toolTip = hovered.flatMap(tip) } } }
    private var top: CGFloat = 0
    /// In the card of everything that waits: a line that opens a new prompt.
    private(set) var composer = NSRect.zero
    private var isOnComposer = false { didSet { if isOnComposer != oldValue { needsDisplay = true } } }

    var onOpen: ((Bead) -> Void)?
    var onEdit: ((Bead) -> Void)?
    var onHide: ((Bead) -> Void)?
    var onDismiss: ((Bead) -> Void)?
    var onFold: (() -> Void)?
    var onArrange: ((String, [String]) -> Void)?
    var onOutside: (() -> Void)?
    var onCompose: (() -> Void)?
    var menuFor: ((Bead) -> NSMenu)?
    /// What was picked by hand for one of these, or nothing where no model can be picked from here.
    var pickFor: ((Talk) -> Pick?)?
    var onPick: ((Bead, [Pick.Half], NSPoint) -> Void)?
    /// In the card of a project or a session: its model and its effort.
    private(set) var pickers: [(half: Pick.Half, area: NSRect)] = []
    private var hotPicker: Int? { didSet { if hotPicker != oldValue { needsDisplay = true } } }     // one of those, or -1 for the button of a line
    var root: Bead? { if case .tree(let b) = content { return b }; return nil }

    func show(_ c: Content) {
        let was = root?.key
        content = c
        if root?.key != was { unfolded = []; hovered = nil }
        layOut()
    }
    func forget() { hovered = nil; isOnCloser = false; isOnComposer = false; hotPicker = nil; unfolded = []; content = .nothing; rows = [] }

    // MARK: Lines

    private static let title = NSFont.systemFont(ofSize: 13, weight: .medium), loud = NSFont.systemFont(ofSize: 13, weight: .semibold), small = NSFont.systemFont(ofSize: 12), under = NSFont.systemFont(ofSize: 11.5, weight: .semibold)

    /// The distance from the side the wires come from.
    private func center(_ level: Int) -> CGFloat { 43 + 34 * CGFloat(min(level, 4) - 1) }
    private func size(_ level: Int) -> CGFloat { level == 1 ? 30 : 24 }
    private func edge(_ level: Int) -> CGFloat { center(level) + size(level) / 2 + 11 }
    private func x(_ d: CGFloat) -> CGFloat { isMirrored ? d : Self.width - d }

    func layOut() {
        rows = []; drawing = false
        composer = .zero; pickers = []
        top = header()
        switch content {
        case .tree(let b): add(b.below, of: b.key, level: 1, up: nil)
        case .queue(let q):
            for (title, all) in [("לענות", q.asks), ("לעשות", q.chores), ("לקרוא", q.news)] where !all.isEmpty {
                head(title, all.count)
                for e in all { append(e.bead, of: "", level: 1, up: nil, home: e.home) }
            }
            foldable(Self.old(q.old.map(\.bead)), q.old.count, "old", up: nil) { for e in q.old { self.append(e.bead, of: "", level: 1, up: nil, home: e.home) } }
            foldable("פתוחים, לא ידוע על שאלה", q.open.count, "open", up: nil) { for e in q.open { self.append(e.bead, of: "", level: 1, up: nil, home: e.home) } }
            foldable("סגרת כאן, עדיין פתוח ב-Claude\u{200F}", q.shut.count, "shut", up: nil) { for e in q.shut { self.append(e.bead, of: "", level: 1, up: nil, home: e.home) } }
        case .rest(let all): for b in all { append(b, of: "", level: 1, up: nil) }
        case .nothing: break
        }
        var y = top
        for i in rows.indices { rows[i].y = y; y += rows[i].height }
        // What does not fit on the screen is one click away in Claude.
        if y + 10 > most, let last = rows.lastIndex(where: { $0.y + $0.height + 46 <= most }) {
            let left = rows[(last + 1)...].filter { $0.bead != nil }.count
            rows.removeLast(rows.count - last - 1)
            while rows.last?.isHead == true { rows.removeLast() }
            y = rows.last.map { $0.y + $0.height } ?? top
            rows.append(Row(bead: nil, parent: root?.key ?? "", level: 1, up: nil, fold: max(1, left), isCut: true, y: y, height: 36)); y += 36
        }
        height = ceil(y + (rows.isEmpty ? 6 : 10))
        needsDisplay = true
    }
    private func add(_ all: [Bead], of parent: String, level: Int, up: Int?) {
        let place = Dictionary((order[parent] ?? []).enumerated().map { ($1, $0) }) { a, _ in a }
        let sorted = all.enumerated().sorted { a, b in
            // One that came after the arrangement goes first.
            place.isEmpty ? (a.element.state.rawValue, a.offset) < (b.element.state.rawValue, b.offset) : (place[a.element.key] ?? -1, a.offset) < (place[b.element.key] ?? -1, b.offset)
        }.map(\.element)
        if isEditing { for b in sorted { append(b, of: parent, level: level, up: up) }; return }
        var live = sorted.filter { $0.state != .done || !$0.requests.isEmpty }; let done = sorted.filter { $0.state == .done && $0.requests.isEmpty }
        let free = level == 1 && live.isEmpty ? (done.count <= 6 ? done.count : 5) : 0, isOpen = unfolded.contains(parent)
        if level == 1 {
            // By what is needed, and by hand only inside every group.
            for (title, state, works) in [("לענות", Talk.State.question, false), ("לעשות", .chore, false), ("לקרוא", .unread, false), ("עובד", .working, true), ("אולי עדיין עובד", .working, false), ("פתוח, לא ידוע על שאלה", .left, false), ("מחכה למיזוג", .done, false)] {
                let group = live.filter { $0.state == state && !$0.isOld && (state != .working || $0.talk.isAtWork == works) }
                guard !group.isEmpty else { continue }
                head(title, group.count)
                for b in group { append(b, of: parent, level: level, up: up) }
            }
            let old = live.filter(\.isOld)
            foldable(Self.old(old), old.count, parent + "/old", up: up) { for b in old { self.append(b, of: parent, level: level, up: up) } }
            live = []
        }
        for b in live + done.prefix(isOpen ? done.count : free) { append(b, of: parent, level: level, up: up) }
        if done.count > free { rows.append(Row(bead: nil, parent: parent, level: level, up: up, fold: isOpen ? 0 : done.count - free, title: isOpen ? "הצגת פחות" : done.count - free == 1 ? "עוד אחד שהסתיים" : "עוד \(done.count - free) שהסתיימו", height: 36)) }
    }
    private func head(_ title: String, _ count: Int) { rows.append(Row(bead: nil, parent: "", level: 1, up: nil, fold: 0, isHead: true, title: title, words: "\(count)", height: 30)) }
    private static func old(_ all: [Bead]) -> String { all.contains { $0.talk.asked == .chore } ? "בקשות ישנות" : "שאלות ישנות" }
    private func foldable(_ title: String, _ count: Int, _ key: String, up: Int?, _ add: () -> Void) {
        guard count > 0 else { return }
        let isOpen = unfolded.contains(key)
        if isOpen { head(title, count); add() }
        rows.append(Row(bead: nil, parent: key, level: 1, up: up, fold: isOpen ? 0 : count, title: isOpen ? "הצגת פחות" : "\(title): \(count)", height: 36))
    }
    private func append(_ b: Bead, of parent: String, level: Int, up: Int?, home: Bead? = nil) {
        var r = Row(bead: b, parent: parent, level: level, up: up, home: home)
        let t = b.talk, who = Self.name(b), ago = t.at > .distantPast ? ", לפני " + duration(max(60, Date().timeIntervalSince(t.at))) : ""
        // What it needs comes first, and then who needs it. While arranging it goes by its name.
        let leads = !isEditing && !t.text.isEmpty && !b.title.isEmpty && (t.needsYou || t.state == .unread || t.isOld || t.isShut && home != nil)
        r.isLoud = t.needsYou || t.state == .unread
        r.title = leads ? t.text : who
        r.lines = 2
        if let home {
            let place = home.title.isEmpty || home.key == b.key ? home.project : home.title
            r.words = [place, leads && who != TalkBook.nameless && who != place ? who : ""].filter { !$0.isEmpty }.joined(separator: " · ")
            r.lines = 1
        } else if leads { r.words = who; r.lines = 1 }
        else if t.state == .left { r.words = t.label + (t.text.isEmpty || b.title.isEmpty ? "" : ": " + t.text) }
        else { r.words = t.label; r.lines = 1 }
        if t.state == .left { r.words += ago }
        if !leads, home == nil, let q = t.requests.first { r.words = t.requests.count == 1 ? "מחכה למיזוג: \(q.repo) מספר \(q.number)" : "\(t.requests.count) בקשות מחכות למיזוג" }
        if !isEditing, let p = pickFor?(t), !p.isEmpty { r.words += (r.words.isEmpty ? "" : " · ") + p.words; r.lines = 2 }
        r.height = max(level == 1 ? 48 : 38, name(r, .labelColor, y: 0) + 1 + paragraph(r.words, Self.small, .labelColor, y: 0, from: edge(level), lines: r.lines) + 14)
        rows.append(r)
        // Among all that waits every line stands for itself: what hangs on it and waits has a line of its own.
        if home == nil, !isEditing || level < 2 { add(b.below, of: b.key, level: level + 1, up: rows.count - 1) }
    }
    /// The name in a line, or in two when it is long.
    private func name(_ r: Row, _ color: NSColor, y: CGFloat) -> CGFloat {
        let s = r.bead!.talk.state
        return paragraph(r.title, r.isLoud ? Self.loud : Self.title, color, y: y, from: edge(r.level), to: isEditing ? 70 : s == .left ? 78 : s == .unread ? 88 : 70, lines: r.isLoud ? 4 : 2)
    }
    static func name(_ b: Bead) -> String { !b.title.isEmpty ? b.title : !b.talk.text.isEmpty ? b.talk.text : b.project }

    static func summary(_ b: Bead) -> String {
        let all = b.talk.all
        func n(_ s: Talk.State) -> Int { all.filter { $0.state == s }.count }
        func many(_ n: Int, _ one: String, _ two: String, _ more: String) -> String? { n == 0 ? nil : n == 1 ? one : n == 2 ? two : more.replacingOccurrences(of: "#", with: "\(n)") }
        let words = [many(n(.question), "שאלה אחת מחכה לך", "שתי שאלות מחכות לך", "יש # שאלות שמחכות לך"),
                     many(n(.chore), "משימה אחת מחכה לך", "שתי משימות מחכות לך", "יש # משימות שמחכות לך"),
                     many(n(.unread), "הודעה אחת לא נקראה", "שתי הודעות לא נקראו", "יש # הודעות שלא נקראו"),
                     many(b.requests.count, "בקשת מיזוג אחת", "שתי בקשות מיזוג", "יש # בקשות מיזוג")].compactMap { $0 }
        return !words.isEmpty ? words.prefix(2).joined(separator: ", ") : b.talk.isAtWork ? "עובד, לא צריך אותך" : n(.working) > 0 ? "אולי עדיין עובד" : n(.left) > 0 ? "נשאר פתוח, לא ידוע על שאלה" : "הכול שקט"
    }

    // MARK: Drawing

    /// Wrapped text, cut after a few lines. Returns its height.
    private func paragraph(_ s: String, _ font: NSFont, _ color: NSColor, y: CGFloat, from edge: CGFloat, to end: CGFloat = 70, lines: Int) -> CGFloat {
        guard !s.isEmpty else { return 0 }
        let style = NSMutableParagraphStyle()
        style.baseWritingDirection = .rightToLeft; style.alignment = isMirrored ? .left : .right; style.lineBreakMode = .byWordWrapping
        let t = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
        let options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .truncatesLastVisibleLine], width = Self.width - edge - end
        let height = min(ceil(NSLayoutManager().defaultLineHeight(for: font)) * CGFloat(lines) + 1, ceil(t.boundingRect(with: NSSize(width: width, height: 1000), options: options).height))
        if drawing { t.draw(with: NSRect(x: isMirrored ? edge : bounds.width - edge - width, y: y, width: width, height: height), options: options) }
        return height
    }
    private func line(_ s: String, _ font: NSFont, _ color: NSColor, y: CGFloat, from edge: CGFloat, max: CGFloat) {
        if isMirrored { text(s, font, color, left: edge, y: y, max: max) } else { text(s, font, color, right: bounds.width - edge, y: y, max: max) }
    }

    /// The name and what it comes to. A circle that holds nothing says here everything it has to say.
    private func header() -> CGFloat {
        let from: CGFloat = 28, wide = Self.width - 28 - 18
        var y: CGFloat = 14
        switch content {
        case .nothing: line("אף סשן לא שואל אותך ולא עובד", Self.title, .labelColor, y: y, from: from, max: wide); return y + 28
        case .queue(let q):
            line(q.blind.isEmpty ? "מה מחכה לי" : "לא מצליח לקרוא את Claude", .systemFont(ofSize: 16, weight: .semibold), .labelColor, y: y, from: from, max: wide); y += 21
            if !q.blind.isEmpty {
                let what = "לא נקרא: " + q.blind.map(\.title).joined(separator: ", ") + ". ייתכן שעדכון של Claude שינה את הקבצים שלו" + (q.version.isEmpty ? "" : " (עכשיו גרסה \(q.version))")
                y += paragraph(what + ". עד שדופק יותאם, הרשימה כאן חלקית.", .systemFont(ofSize: 12.5), .labelColor, y: y, from: from, to: 18, lines: 6) + 6
            }
            let parts = [("לענות", q.asks.count), ("לעשות", q.chores.count), ("לקרוא", q.news.count)].filter { $0.1 > 0 }.map { "\($0): \($1)" }
            line(parts.isEmpty ? (q.blind.isEmpty ? "שום דבר לא מחכה לך" : "לא ידוע אם משהו מחכה לך") : parts.joined(separator: ", "), .systemFont(ofSize: 12.5), Ink.soft, y: y, from: from, max: wide)
            y += 26
            composer = NSRect(x: 14, y: y, width: Self.width - 28, height: 34)
            if drawing {
                fill(composer, 12, isOnComposer ? Ink.chipHover : Ink.chip)
                icon("square.and.pencil", 13, Ink.soft, centerX: x(from + 8), centerY: composer.midY - 1)
                line("פרומפט חדש…", Self.title, isOnComposer ? .labelColor : Ink.soft, y: composer.midY - 9, from: from + 25, max: wide - 40)
            }
            return y + 42
        case .rest(let all): line("עוד \(all.count) שלא נכנסו לחלון", .systemFont(ofSize: 15, weight: .semibold), .labelColor, y: y, from: from, max: wide); return y + 30
        case .tree(let b):
            let t = b.talk
            if b.below.isEmpty {
                let leads = t.needsYou && !t.text.isEmpty && !b.title.isEmpty
                y += paragraph(leads ? t.text : Self.name(b), .systemFont(ofSize: 15, weight: .semibold), .labelColor, y: y, from: from, to: 18, lines: leads ? 5 : 2) + 3
                if leads { y += paragraph(b.title, Self.small, .labelColor, y: y, from: from, to: 18, lines: 2) + 2 }
                let kind = t.kind == .chat ? "שיחה בצ'אט" : t.kind == .project ? "פרויקט ב-Claude" : "סשן Claude Code"
                line([kind, b.project == b.title ? "" : b.project, t.at > .distantPast && t.state != .working ? "לפני " + duration(max(60, Date().timeIntervalSince(t.at))) : ""].filter { !$0.isEmpty }.joined(separator: ", "), Self.small, Ink.soft, y: y, from: from, max: wide)
                y += 23
                if drawing, let c = Self.mark(t.state) { c.setFill(); NSBezierPath(ovalIn: NSRect(x: x(from + 8), y: y + 5, width: 8, height: 8).offsetBy(dx: isMirrored ? -8 : 0, dy: 0)).fill() }
                line(t.label, Self.loud, .labelColor, y: y, from: from + (Self.mark(t.state) == nil ? 0 : 14), max: wide - 14)
                y += 20
                if !b.title.isEmpty, !leads { y += paragraph(t.text, .systemFont(ofSize: 12.5), Ink.soft, y: y, from: from, to: 18, lines: 6) }
                for q in t.requests.prefix(3) { line("מחכה למיזוג: \(q.repo) מספר \(q.number)", Self.small, Ink.soft, y: y + 3, from: from, max: wide); y += 19 }
                return choosers(b, y + (t.requests.isEmpty ? 2 : 8)) + 8
            }
            line(Self.name(b), .systemFont(ofSize: 16, weight: .semibold), .labelColor, y: y, from: from, max: wide); y += 21
            line(Self.summary(b), .systemFont(ofSize: 12.5), Ink.soft, y: y, from: from, max: wide); y += 21
            if let d = t.asOf { y += paragraph("נכון " + TalkBook.moment(d, "ל") + ". מאז הייתה כאן פעילות חדשה.", .systemFont(ofSize: 12.5), Ink.soft, y: y, from: from, to: 18, lines: 2) + 3 }
            // What it says itself, and not what hangs on it.
            if t.state != .done, !t.text.isEmpty || !t.isProject { y += 3 + paragraph(t.text.isEmpty ? t.label : t.text, .systemFont(ofSize: 12.5, weight: t.needsYou ? .semibold : .regular), .labelColor, y: y + 2, from: from, to: 18, lines: 4) }
            return choosers(b, y + 7) + 7
        }
    }
    /// Two buttons that say what was picked for this one, and open the choice. Returns where they end.
    private func choosers(_ b: Bead, _ y: CGFloat) -> CGFloat {
        guard !isEditing, let p = pickFor?(b.talk) else { return y }
        let wide = (Self.width - 28 - 8) / 2
        pickers = Pick.Half.allCases.enumerated().map { i, h in
            let near = 14 + CGFloat(i) * (wide + 8)
            return (h, NSRect(x: isMirrored ? near : Self.width - near - wide, y: y, width: wide, height: 28))
        }
        if drawing {
            for (i, k) in pickers.enumerated() {
                let near = 14 + CGFloat(i) * (wide + 8)
                fill(k.area, 10, hotPicker == i ? Ink.chipHover : Ink.chip)
                line("\(k.half.title): \(Pick.name(k.half, p[k.half]))", p[k.half].isEmpty ? Self.small : Self.under, p[k.half].isEmpty ? Ink.soft : .labelColor, y: y + 6, from: near + 11, max: wide - 34)
                icon("chevron.down", 8.5, Ink.soft, centerX: x(near + wide - 13), centerY: k.area.midY, weight: .semibold)
            }
        }
        return y + 28
    }
    private static func mark(_ s: Talk.State) -> NSColor? { switch s { case .question, .chore: return Ink.needsYou; case .unread: return Ink.unread; case .working: return Ink.works; default: return nil } }

    override func draw(_ dirtyRect: NSRect) {
        drawing = true; defer { drawing = false }
        if hovered == -1, root != nil { fill(NSRect(x: isMirrored ? 14 : 8, y: 8, width: bounds.width - 22, height: top - 12), 14, Ink.chip) }
        _ = header()
        for i in rows.indices where moving?.key != rows[i].bead?.key || moving == nil { draw(rows[i], isHot: hovered == i) }
        if let m = moving, let i = rows.firstIndex(where: { $0.bead?.key == m.key }) { var r = rows[i]; r.y = m.y; draw(r, isHot: true) }
    }
    private func area(_ r: Row) -> NSRect {
        let near = center(r.level) - size(r.level) / 2 - 8
        return NSRect(x: isMirrored ? near : 8, y: r.y, width: bounds.width - near - 8, height: r.height)
    }
    private func disc(_ r: Row) -> NSRect { let d = size(r.level); return NSRect(x: x(center(r.level)) - d / 2, y: r.mid - d / 2, width: d, height: d) }

    private func draw(_ r: Row, isHot: Bool) {
        if isHot { fill(area(r), 13, Ink.chip) }
        let d = disc(r), from = edge(r.level)
        if r.isHead {
            fill(NSRect(x: isMirrored ? 28 : 18, y: r.y + 3, width: bounds.width - 46, height: 1), 0.5, Ink.track)
            line(r.title, Self.under, Ink.soft, y: r.y + 10, from: 28, max: Self.width - 80)
            if isMirrored { text(r.words, Self.under, Ink.soft, right: bounds.width - 18, y: r.y + 10, max: 40) } else { text(r.words, Self.under, Ink.soft, left: 18, y: r.y + 10, max: 40) }
            return
        }
        guard let b = r.bead else {
            clear(d.insetBy(dx: 2, dy: 2), isHot: isHot)
            icon(r.isCut ? "arrow.up.forward" : r.fold == 0 ? "chevron.up" : "chevron.down", 10.5, .labelColor, centerX: d.midX, centerY: d.midY, weight: .semibold)
            let words = !r.isCut ? r.title : root == nil ? "עוד \(r.fold) שלא נכנסו לכרטיס" : "עוד \(r.fold), לפתיחה ב-Claude"
            line(words, Self.title, .labelColor, y: r.mid - 9, from: from, max: Self.width - from - 20)
            return
        }
        let t = b.talk
        // Among all that waits the headings say what is needed, and the circle says whose it is.
        let look = r.home ?? b, asks = t.needsYou && r.home == nil, layer = asks ? NSGraphicsContext.current?.cgContext : nil
        layer?.beginTransparencyLayer(auxiliaryInfo: nil)
        draw(symbol: look.symbol, tint: look.tint, in: d, glyph: r.level == 1 ? 13.5 : 11)
        if asks { ring(d.insetBy(dx: -3.5, dy: -3.5), Ink.needsYou, 2); need(t.state, NSRect(x: d.minX - 6, y: d.maxY - 9, width: 15, height: 15)) }
        layer?.endTransparencyLayer()
        if t.state == .left, r.home == nil { dashes(d.insetBy(dx: -3.5, dy: -3.5)) }
        if !t.requests.isEmpty { pull(NSRect(x: d.maxX - 10, y: d.maxY - 11, width: 14, height: 14)) }
        if isEditing { minus(minus(of: r)) }
        // On the far side: how long ago, and the mark of what is new or at work.
        if !isEditing, t.state == .left {
            let k = closer(r)
            fill(k, k.height / 2, isHot && isOnCloser ? Ink.chipHover : Ink.chip)
            drawing = false; let w = text("סגירה", Self.under, .labelColor, left: 0, y: 0, max: 60); drawing = true
            text("סגירה", Self.under, .labelColor, left: k.midX - w / 2, y: k.midY - 8, max: 60)
        }
        let when = isEditing || t.state == .working || t.state == .left || t.at <= .distantPast ? "" : duration(max(60, Date().timeIntervalSince(t.at)))
        var far: CGFloat = 16
        // Under the pointer the far side is a button for the model and the effort.
        if isHot, moving == nil, picks(r) {
            let k = picker(r)
            fill(k, 13, hotPicker == -1 ? Ink.chipHover : Ink.chip)
            icon("slider.horizontal.3", 11.5, .labelColor, centerX: k.midX, centerY: k.midY)
        }
        else if !when.isEmpty { drawing = false; let w = text(when, Self.digits(11.5), Ink.soft, left: 0, y: 0, max: 80); drawing = true; text(when, Self.digits(11.5), Ink.soft, left: isMirrored ? bounds.width - far - w : far, y: r.mid - 8, max: 80); far += w + 8 }
        if isEditing { icon("line.3.horizontal", 12, Ink.soft, centerX: isMirrored ? bounds.width - 24 : 24, centerY: r.mid) }
        else if t.state == .unread || t.state == .working, !(isHot && picks(r)) { let k = NSRect(x: isMirrored ? bounds.width - far - 8 : far, y: r.mid - 4, width: 8, height: 8); if t.asOf == nil { fill(k, 4, Self.mark(t.state)!) } else { ring(k, Ink.soft, 1.5) } }
        drawing = false; let tall = name(r, .labelColor, y: 0) + 1 + paragraph(r.words, Self.small, Ink.soft, y: 0, from: from, lines: r.lines); drawing = true
        let y = r.y + ((r.height - tall) / 2).rounded(.down) - 1
        _ = paragraph(r.words, Self.small, Ink.soft, y: y + name(r, .labelColor, y: y) + 1, from: from, lines: r.lines)
    }
    /// The button of a line that is only open.
    func closer(_ r: Row) -> NSRect { NSRect(x: isMirrored ? bounds.width - 14 - 52 : 14, y: r.mid - 12, width: 52, height: 24) }
    private func closes(_ p: NSPoint) -> Bool { !isEditing && rows.contains { $0.bead?.talk.state == .left && closer($0).insetBy(dx: -4, dy: -4).contains(p) } }
    /// The button of the model and the effort. A line that is only open has its closing there, and picks from the menu.
    func picker(_ r: Row) -> NSRect { NSRect(x: isMirrored ? bounds.width - 12 - 26 : 12, y: r.mid - 13, width: 26, height: 26) }
    private func picks(_ r: Row) -> Bool { !isEditing && r.bead.map { $0.talk.state != .left && pickFor?($0.talk) != nil } ?? false }
    private func pick(at p: NSPoint) -> Int? { pickers.firstIndex { $0.area.contains(p) } ?? (rows.contains { picks($0) && picker($0).insetBy(dx: -4, dy: -4).contains(p) } ? -1 : nil) }
    private func minus(of r: Row) -> NSRect { let d = disc(r); return NSRect(x: d.minX - 5, y: d.minY - 5, width: 15, height: 15) }
    private func tip(_ i: Int) -> String? { rows.indices.contains(i) ? rows[i].bead.map { Self.name($0) + ($0.talk.text.isEmpty || $0.title.isEmpty ? "" : "\n" + $0.talk.text) } : nil }

    /// The thin lines from the strip to every circle. `start` is where they come in, in this view's own places.
    func wires(from start: NSPoint, lying: Bool, gap: CGFloat) -> [CGPath] {
        guard root != nil else { return [] }
        return rows.filter { !$0.isHead }.map { r in
            let d = disc(r), rim = r.bead?.talk.state.rim ?? 2, end = NSPoint(x: isMirrored ? d.minX - rim : d.maxX + rim, y: r.mid)
            // Almost level is level.
            let start = !lying && abs(start.y - r.mid) < 2 ? NSPoint(x: start.x, y: r.mid) : start
            var p: [NSPoint]
            if let up = r.up { let u = disc(rows[up]); p = [NSPoint(x: u.midX, y: u.maxY + (rows[up].bead?.talk.state.rim ?? 2)), NSPoint(x: u.midX, y: r.mid), end] }
            else if lying { p = abs(start.x - x(12)) < 1 ? [start, NSPoint(x: start.x, y: r.mid), end] : [start, NSPoint(x: start.x, y: start.y + gap / 2), NSPoint(x: x(12), y: start.y + gap / 2), NSPoint(x: x(12), y: r.mid), end] }
            else { p = [start, NSPoint(x: x(12), y: start.y), NSPoint(x: x(12), y: r.mid), end] }
            let path = CGMutablePath()
            path.move(to: p[0])
            for i in 1..<p.count - 1 {
                let radius = min(8, hypot(p[i].x - p[i - 1].x, p[i].y - p[i - 1].y) / 2, hypot(p[i + 1].x - p[i].x, p[i + 1].y - p[i].y) / 2)
                if radius < 0.5 { path.addLine(to: p[i]) } else { path.addArc(tangent1End: p[i], tangent2End: p[i + 1], radius: radius) }
            }
            path.addLine(to: end)
            return path
        }
    }

    // MARK: Mouse

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited, .mouseMoved], owner: self))
        super.updateTrackingAreas()
    }
    private func index(at p: NSPoint) -> Int? { p.y < top && p.y > 6 ? (root == nil || pickers.contains { $0.area.contains(p) } ? nil : -1) : rows.firstIndex { !$0.isHead && area($0).contains(p) } }
    override func mouseMoved(with event: NSEvent) { if moving == nil { let p = convert(event.locationInWindow, from: nil); hovered = index(at: p); isOnCloser = closes(p); isOnComposer = composer.contains(p); hotPicker = pick(at: p) } }
    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseExited(with event: NSEvent) { guard moving == nil else { return }; hovered = nil; isOnCloser = false; isOnComposer = false; hotPicker = nil; onOutside?() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var grabbed: (index: Int, at: NSPoint)?
    private var moving: (key: String, y: CGFloat)? { didSet { needsDisplay = true } }
    var isBusy: Bool { grabbed != nil }

    override func mouseDown(with event: NSEvent) { 
        let p = convert(event.locationInWindow, from: nil)
        // A menu opens on the press.
        if let i = pick(at: p) {
            if i >= 0 { root.map { onPick?($0, [pickers[i].half], NSPoint(x: pickers[i].area.minX, y: pickers[i].area.maxY + 4)) } }
            else if let r = rows.first(where: { picks($0) && picker($0).insetBy(dx: -4, dy: -4).contains(p) }) { onPick?(r.bead!, Pick.Half.allCases, NSPoint(x: picker(r).minX, y: picker(r).maxY + 4)) }
            hotPicker = nil
            return
        }
        grabbed = index(at: p).map { ($0, p) }; isPressed = grabbed == nil && composer.contains(p)
    }
    private var isPressed = false         // the line of a new prompt
    override func mouseDragged(with event: NSEvent) {
        guard isEditing, let g = grabbed, g.index >= 0, let b = rows[g.index].bead else { return }
        let p = convert(event.locationInWindow, from: nil), parent = rows[g.index].parent
        guard moving != nil || abs(p.y - g.at.y) > 4 else { return }
        if moving == nil { hovered = nil }
        // It takes the place of whichever of its brothers it is over.
        let brothers = rows.filter { $0.parent == parent && $0.bead != nil }
        if let to = brothers.min(by: { abs($0.mid - p.y) < abs($1.mid - p.y) })?.bead?.key, to != b.key {
            var keys = brothers.map { $0.bead!.key }
            let i = keys.firstIndex(of: b.key)!, j = keys.firstIndex(of: to)!
            keys.insert(keys.remove(at: i), at: j)
            order[parent] = keys
            layOut()
            grabbed?.index = rows.firstIndex { $0.bead?.key == b.key } ?? g.index
        }
        moving = (b.key, max(top - 8, min(p.y - 24, height - 48)))
    }
    override func mouseUp(with event: NSEvent) {
        guard let g = grabbed else {
            if isPressed, composer.contains(convert(event.locationInWindow, from: nil)) { onCompose?() }
            isPressed = false
            return
        }
        grabbed = nil
        if moving != nil {
            moving = nil
            if rows.indices.contains(g.index) { let parent = rows[g.index].parent; onArrange?(parent, order[parent] ?? []) }
            return
        }
        let p = convert(event.locationInWindow, from: nil)
        guard index(at: p) == g.index else { return }
        if g.index < 0 { root.map { isEditing ? onEdit?($0) : onOpen?($0) }; return }
        let r = rows[g.index]
        guard let b = r.bead else {
            if r.isCut { root.map { onOpen?($0) } } else { unfolded.formSymmetricDifference([r.parent]); layOut(); hovered = nil; onFold?() }
            return
        }
        if !isEditing { closes(g.at) && closes(p) ? onDismiss?(b) : onOpen?(b) } else if minus(of: r).insetBy(dx: -3, dy: -3).contains(p) { onHide?(b) } else { onEdit?(b) }
    }
    override func menu(for event: NSEvent) -> NSMenu? {
        index(at: convert(event.locationInWindow, from: nil)).flatMap { $0 < 0 ? root : rows[$0].bead }.flatMap { menuFor?($0) }
    }
    /// For the checks: as if the pointer were on a line.
    func hover(_ key: String) { hovered = rows.firstIndex { $0.bead?.key == key } }
    /// For the checks: opens a folded line.
    func unfold(_ key: String) { unfolded.insert(key); layOut() }
    /// For the checks: the middle of a line, and its minus.
    func spot(_ i: Int) -> NSPoint { NSPoint(x: bounds.width / 2, y: rows[i].mid) }
    func corner(_ i: Int) -> NSPoint { let m = minus(of: rows[i]); return NSPoint(x: m.midX, y: m.midY) }
}

/// The lines, on a layer above the glass, so that growing them costs nothing. Clicks go through.
private final class WireView: NSView {
    override var isFlipped: Bool { true }
    private var layers: [CAShapeLayer] = []
    private let host = CALayer()
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        // Solid lines on one faint layer, so that they do not add up where they run together.
        host.opacity = 0.34; host.allowsGroupOpacity = true
        layer?.addSublayer(host)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); paint() }
    private func paint() { effectiveAppearance.performAsCurrentDrawingAppearance { let c = Ink.wire.cgColor; layers.forEach { $0.strokeColor = c } } }

    func set(_ paths: [CGPath], growing: Bool) {
        CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
        while layers.count > paths.count { layers.removeLast().removeFromSuperlayer() }
        while layers.count < paths.count {
            let l = CAShapeLayer()
            l.fillColor = nil; l.lineWidth = 1.5; l.lineCap = .round
            host.addSublayer(l); layers.append(l)
        }
        host.frame = bounds
        for (l, p) in zip(layers, paths) {
            l.frame = bounds; l.path = p; l.contentsScale = window?.backingScaleFactor ?? 2
            guard growing else { continue }
            let a = CABasicAnimation(keyPath: "strokeEnd")
            a.fromValue = 0; a.duration = 0.32; a.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1)
            l.add(a, forKey: "grow")
        }
        paint()
    }
}

/// The card beside the strip. Its window reaches the strip, so that the lines can cross the gap between them.
final class TreePanel {
    static let gap: CGFloat = 10
    let view = TreeView(frame: NSRect(x: 0, y: 0, width: TreeView.width, height: 100))
    let window: WidgetWindow
    private let glass: NSView, wires = WireView(frame: .zero)
    private(set) var card = NSRect.zero
    var isShown: Bool { window.isVisible }

    init() {
        window = Strip.floating(view.frame, level: .floating)
        window.allowsToolTipsWhenApplicationIsInactive = true
        window.hasShadow = true
        glass = Glass.wrap(view, radius: 24)
        let all = NSView(frame: view.frame)
        all.addSubview(glass); all.addSubview(wires)
        window.contentView = all
    }

    /// Where the card goes, its window with the gap, and the lines in it. `root` is the circle of the strip that everything hangs on.
    static func place(_ view: TreeView, from root: NSRect, strip: NSRect, side: Side, in area: NSRect) -> (card: NSRect, window: NSRect, wires: [CGPath]) {
        // Under a lying strip there is less room.
        let room = side == .top ? strip.minY - gap - area.minY - 4 : area.height - 8
        view.isMirrored = side == .left; view.most = min(room, area.height - 2 * gap); view.layOut()
        // Level with the first line, or with the name when there are no lines.
        let s = NSSize(width: TreeView.width, height: min(view.height, room)), above: CGFloat = view.rows.first { !$0.isHead }.map { $0.mid } ?? 24
        var card = NSRect(origin: .zero, size: s)
        switch side {
        case .right: card.origin = NSPoint(x: strip.minX - gap - s.width, y: root.midY + above - s.height)
        case .left: card.origin = NSPoint(x: strip.maxX + gap, y: root.midY + above - s.height)
        case .top: card.origin = NSPoint(x: root.midX + (view.rows.isEmpty ? s.width / 2 : 12) - s.width, y: strip.minY - gap - s.height)
        }
        card.origin.x = max(area.minX + 4, min(card.minX, area.maxX - 4 - s.width)).rounded()
        card.origin.y = max(area.minY + 4, min(card.minY, area.maxY - 4 - s.height)).rounded()
        var f = card
        switch side { case .right: f.size.width += gap; case .left: f.origin.x -= gap; f.size.width += gap; case .top: f.size.height += gap }
        // The view is measured from its top.
        let start = NSPoint(x: side == .right ? card.width + gap : side == .left ? -gap : root.midX - card.minX, y: side == .top ? -gap : card.maxY - root.midY)
        var shift = CGAffineTransform(translationX: card.minX - f.minX, y: f.maxY - card.maxY)
        return (card, f, view.wires(from: start, lying: side == .top, gap: gap).compactMap { $0.copy(using: &shift) })
    }

    func show(_ content: TreeView.Content, from root: NSRect, strip: NSRect, side: Side, in area: NSRect) {
        view.show(content)
        let p = Self.place(view, from: root, strip: strip, side: side, in: area), f = p.window
        card = p.card
        let isNew = !window.isVisible, moves = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, isOther = isNew || wiredTo != view.root?.key
        wiredTo = view.root?.key
        let isMoved = f != window.frame
        if isMoved { window.setFrame(f, display: false) }
        glass.frame = NSRect(x: card.minX - f.minX, y: card.minY - f.minY, width: card.width, height: card.height)
        view.frame = glass.bounds
        wires.frame = NSRect(origin: .zero, size: f.size)
        wires.set(p.wires, growing: isOther && moves)
        view.needsDisplay = true
        if isMoved || isOther { DispatchQueue.main.async { [window] in window.invalidateShadow() } }
        guard isNew else { return }
        window.alphaValue = 0
        window.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = moves ? 0.16 : 0; window.animator().alphaValue = 1 }
    }
    private var wiredTo: String?
    func hide() { wiredTo = nil; view.forget(); if window.isVisible { window.orderOut(nil) } }
}
