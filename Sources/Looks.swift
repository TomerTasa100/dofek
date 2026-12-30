import AppKit

/// The colors a circle can have, each dark enough for a white symbol. The names of the first eight are the ones Claude uses for its projects.
enum Tint {
    private static let table: [(name: String, title: String, hex: Int)] = [
        ("blue", "כחול", 0x2F6FDE), ("aqua", "טורקיז", 0x148A98), ("green", "ירוק", 0x2F9E57), ("yellow", "חרדל", 0xA67C00), ("orange", "כתום", 0xDD6B20), ("red", "אדום", 0xCF3F45), ("magenta", "מג'נטה", 0xB2439A),
        ("violet", "סגול", 0x7D55D9), ("pink", "ורוד", 0xD0487A), ("indigo", "אינדיגו", 0x4F5BD0), ("brown", "חום", 0x8D5F43), ("olive", "זית", 0x7A7F22), ("gray", "אפור", 0x6E6E76),
    ]
    static let names = table.map(\.name), titles = table.map(\.title)
    private static let colors = Dictionary(uniqueKeysWithValues: table.map { ($0.name, adaptive($0.hex, $0.hex)) })
    /// Yellow, green and blue marks already mean something, so nobody gets these colors unless they were chosen.
    static let usual = ["orange", "violet", "aqua", "red", "magenta", "olive", "indigo", "brown", "pink"]
    static func color(_ name: String) -> NSColor { colors[name] ?? colors["gray"]! }
}

/// Symbols, one for every circle.
enum Logo {
    /// The full form of a symbol, which is clearer in white on a color. Some have none.
    static func full(_ name: String) -> String {
        if let known = fulls[name] { return known }
        let filled = name + ".fill", result = name.contains(".fill") || NSImage(systemSymbolName: filled, accessibilityDescription: nil) == nil ? name : filled
        fulls[name] = result
        return result
    }
    private static var fulls: [String: String] = [:]

    /// Claude's names for the icons of its projects.
    private static let claude: [String: String] = [
        "Hammer": "hammer", "Computer": "desktopcomputer", "ComputerClassic": "desktopcomputer", "Laptop": "laptopcomputer", "Beaker": "flask", "Workspace": "briefcase", "Key": "key", "Note": "note.text",
        "Chart": "chart.bar", "ChartLine": "chart.line.uptrend.xyaxis", "Activity": "waveform.path.ecg", "Archive": "archivebox", "Atom": "atom", "Bank": "building.columns", "Binoculars": "binoculars",
        "Book": "book", "BookClosed": "book.closed", "BookText": "text.book.closed", "Bookmark": "bookmark", "Box": "shippingbox", "Brush": "paintbrush", "Bug": "ladybug", "Bullhorn": "megaphone",
        "Calendar": "calendar", "Camera": "camera", "Chat": "bubble.left", "Chats": "bubble.left.and.bubble.right", "Checklist": "checklist", "Clipboard": "list.clipboard", "Clock": "clock", "Cloud": "cloud",
        "Code": "chevron.left.forwardslash.chevron.right", "CodeBlock": "curlybraces", "CodeBrackets": "curlybraces", "CoffeeCup": "cup.and.saucer", "CommandLine": "terminal", "CreditCard": "creditcard",
        "DNA": "allergens", "Database": "cylinder.split.1x2", "DollarSign": "dollarsign.circle", "Email": "envelope", "Eye": "eye", "File": "doc", "Files": "doc.on.doc", "Flag": "flag", "Folder": "folder", "Gift": "gift",
        "GitBranch": "arrow.triangle.branch", "Globe": "globe", "Goal": "target", "GraduationCap": "graduationcap", "Grid": "square.grid.2x2", "HandHeart": "heart", "Heart": "heart", "Home": "house", "Image": "photo",
        "Images": "photo.on.rectangle", "Library": "books.vertical", "Lightbulb": "lightbulb", "Lightning": "bolt", "Link": "link", "Location": "location", "Lock": "lock", "LockShield": "lock.shield", "Mailbox": "envelope",
        "MapPin": "mappin", "Memory": "memorychip", "Microphone": "mic", "MobilePhone": "iphone", "Moon": "moon", "Orbit": "globe", "Organization": "building.2", "Palette": "paintpalette", "PaperPlane": "paperplane",
        "Phone": "phone", "Plugin": "puzzlepiece", "Projects": "square.stack", "Research": "magnifyingglass", "Search": "magnifyingglass", "Scale": "scalemass", "Settings": "gearshape", "Shapes": "square.on.circle",
        "ShieldSearch": "shield", "Signpost": "signpost.right", "Slides": "rectangle.on.rectangle", "Speaker": "speaker.wave.2", "Spreadsheet": "tablecells", "Sprout": "leaf", "Star": "star", "Sun": "sun.max", "Table": "tablecells",
        "Tasks": "checklist", "Team": "person.2", "Ticket": "ticket", "Timer": "timer", "Tool": "wrench", "Trust": "checkmark.shield", "User": "person", "Users": "person.2", "Verified": "checkmark.seal", "Voice": "waveform", "Wrench": "wrench",
    ]
    static func ofClaude(_ name: String?) -> String? { name.flatMap { claude[$0] ?? claude[$0.replacingOccurrences(of: "Filled", with: "")] } }

    /// By what the title talks about. The first that fits wins, and the rest of the list is for when a neighbor already has it.
    private static let subjects: [(Regex<Substring>, [String])] = [
        (#/(?i)סשנים|sessions|widget|ווידג'ט/#, ["circle.grid.2x2", "gauge.with.dots.needle.33percent", "macwindow"]),
        (#/(?i)קורות.?ה?חיים|\bcv\b|resume/#, ["doc.text", "person.text.rectangle", "doc.richtext", "doc.badge.gearshape"]),
        (#/(?i)linkedin|לינקדאין|פוסט|\bpost\b|פרסום/#, ["megaphone", "text.bubble", "square.and.pencil"]),
        (#/(?i)הגש|מועמדות|משרות|משרה|\bjobs?\b|apply/#, ["paperplane", "briefcase", "building.2"]),
        (#/(?i)סרטו|וידאו|video|reel|עריכת יד|קליפ/#, ["film", "play.rectangle", "video", "movieclapper"]),
        (#/(?i)תמונ|צילום|photo|image/#, ["photo", "camera", "photo.on.rectangle"]),
        (#/(?i)תשלומ|payment|מחיר|כסף|price|checkout/#, ["creditcard", "banknote", "dollarsign.circle"]),
        (#/(?i)מייל|email|\bmail\b|gmail/#, ["envelope", "envelope.open"]),
        (#/(?i)וואטסאפ|whatsapp|הודעות/#, ["bubble.left.and.bubble.right", "text.bubble"]),
        (#/(?i)אבטחה|security|הקשח|pentest|login|סיסמ/#, ["lock.shield", "lock", "key"]),
        (#/(?i)מנהרה|tunnel|כתובת|network|sniffer|רשת/#, ["network", "antenna.radiowaves.left.and.right", "wifi"]),
        (#/(?i)server|שרת|docker|מכולה|proxmox|caddy/#, ["server.rack", "cube", "externaldrive.connected.to.line.below"]),
        (#/(?i)turtlesim|robot|רובוט|\bros\b/#, ["gearshape.2", "gearshape"]),
        (#/(?i)מודל|\bmodels?\b|ollama|\bai\b/#, ["brain", "cpu", "sparkles"]),
        (#/(?i)אחסון|storage|icloud|drive|דיסק|גיבוי|backup/#, ["internaldrive", "externaldrive", "cloud"]),
        (#/(?i)תיקיי?ת|סידור|folder|קבצים|files/#, ["folder", "tray.full", "archivebox"]),
        (#/(?i)תרגם|תרגום|translat|עברית/#, ["character.bubble", "globe"]),
        (#/(?i)תגובה|תגובות|comment|פידבק|feedback/#, ["text.bubble", "quote.bubble"]),
        (#/(?i)נעילה|לנעול|\block/#, ["lock", "key"]),
        (#/(?i)מחשבון|calculator|חישוב/#, ["plusminus", "percent"]),
        (#/(?i)לקוחות|customers?|משתמשים|users?\b/#, ["person.2", "person.crop.circle"]),
        (#/(?i)כפתור|button/#, ["hand.tap", "cursorarrow.click"]),
        (#/(?i)קרוסלה|carousel/#, ["rectangle.stack", "square.stack"]),
        (#/(?i)גרפים|\bgraphs?\b/#, ["point.3.connected.trianglepath.dotted", "chart.xyaxis.line"]),
        (#/(?i)סמפור|מקביל|תהליכים|i\/o|מערכות הפעלה/#, ["cpu", "memorychip"]),
        (#/(?i)העלא|upload/#, ["square.and.arrow.up", "arrow.up.circle"]),
        (#/(?i)טיפ\b|התייע|\btips?\b|רעיו|\bideas?\b/#, ["lightbulb", "person.2.wave.2"]),
        (#/(?i)מפה|\bmap\b|מיפוי/#, ["map", "point.topleft.down.to.point.bottomright.curvepath"]),
        (#/(?i)ערב|evening/#, ["moon.stars", "moon"]),
        (#/(?i)מסלול|subscription|\bplans?\b/#, ["ticket", "crown"]),
        (#/(?i)admin|אדמין|מנהלים/#, ["person.badge.key", "gearshape"]),
        (#/(?i)design|עיצוב|לעצב|נעצב|\bui\b|צבע|colou?r/#, ["paintpalette", "paintbrush", "paintbrush.pointed"]),
        (#/(?i)אתר|website|\bsite\b|עמוד|\bpage\b|\bseo\b/#, ["globe", "macwindow", "safari"]),
        (#/(?i)סטטיסטי|נתונים|analytics|דוח|report/#, ["chart.bar", "chart.pie", "chart.line.uptrend.xyaxis"]),
        (#/(?i)מוצר|store|product|חנות|\bsets?\b|הזמנ|order/#, ["shippingbox", "bag", "cart", "tag"]),
        (#/(?i)poker|פוקר|קלפים/#, ["suit.spade", "suit.club", "suit.diamond", "suit.heart"]),
        (#/(?i)לימוד|סיכום|מבחן|study|exam|קורס|course/#, ["book", "graduationcap", "text.book.closed"]),
        (#/(?i)בניית|להקים|set ?up|\bbuild\b|התקנ|install/#, ["hammer", "wrench"]),
        (#/(?i)אלגורית|מתמטי|תכנון דינ|math/#, ["function", "sum"]),
        (#/(?i)github|\bcode\b|קוד|\bpush\b|\bgit\b|deploy|\bapi\b/#, ["chevron.left.forwardslash.chevron.right", "terminal", "curlybraces"]),
        (#/(?i)\bbug\b|באג|תיקון|\bfix|לתקן|שגיאה/#, ["wrench", "ladybug", "bandage"]),
        (#/(?i)skill|סקייל|ספריי/#, ["puzzlepiece", "books.vertical", "square.stack"]),
        (#/(?i)בדיק|\btest|check|לוודא/#, ["checklist", "checkmark.seal", "magnifyingglass"]),
        (#/(?i)מחקר|research|חיפוש|השווא/#, ["magnifyingglass", "binoculars"]),
        (#/(?i)יומי|daily|תזכורת|calendar|לוח/#, ["calendar", "clock", "alarm"]),
    ]
    /// For titles that say nothing we know.
    private static let plain = ["star", "leaf", "flame", "bolt", "moon", "sun.max", "drop", "paperclip", "pin", "flag", "bell", "bookmark", "cube", "diamond", "hexagon", "scissors", "mappin", "seal", "triangle", "lightbulb", "square.on.circle", "ticket", "target", "umbrella"]

    static func automatic(_ title: String, seed: Int, taken: Set<String>) -> String {
        if title != TalkBook.nameless { for (subject, symbols) in subjects where title.contains(subject) { if let s = symbols.first(where: { !taken.contains($0) }) { return s } } }
        return pick(plain, seed, taken)
    }
    static func pick(_ from: [String], _ seed: Int, _ taken: Set<String>) -> String {
        (0..<from.count).lazy.map { from[(seed + $0) % from.count] }.first { !taken.contains($0) } ?? from[seed % from.count]
    }

    static let choices = [
        "macwindow", "desktopcomputer", "laptopcomputer", "iphone", "terminal", "chevron.left.forwardslash.chevron.right", "server.rack", "network", "globe",
        "briefcase", "doc.text", "person.text.rectangle", "paperplane", "envelope", "bubble.left", "megaphone", "calendar", "clock",
        "suit.spade", "suit.club", "suit.diamond", "suit.heart", "film", "camera", "photo", "paintpalette", "paintbrush.pointed",
        "gearshape.2", "cpu", "brain", "flask", "atom", "function", "hammer", "wrench", "puzzlepiece",
        "lock", "key", "shield.lefthalf.filled", "folder", "internaldrive", "shippingbox", "cart", "creditcard", "chart.bar",
        "graduationcap", "book", "book.closed", "note.text", "checklist", "lightbulb", "magnifyingglass", "star", "flag",
        "bolt", "flame", "leaf", "moon", "sun.max", "house", "building.columns", "airplane", "waveform.path.ecg",
    ]
    static var all: Set<String> { Set(choices + plain + claude.values + subjects.flatMap(\.1)) }
}

/// One circle as it is drawn: what the session says, dressed in its name, symbol and color.
struct Bead: Equatable {
    let talk: Talk
    let project: String
    let title: String, symbol: String, tint: String
    let parent: String?       // what it belongs to, in words
    let isCode: Bool
    let below: [Bead]

    var key: String { talk.key }
    var state: Talk.State { talk.strongest }
    var needsYou: Bool { state == .question || state == .chore }
    /// Nothing in it is open but what was seen and left.
    var isOld: Bool { state == .left && talk.all.allSatisfy { $0.state != .left || $0.isOld } }
    var requests: [Request] { talk.all.flatMap(\.requests) }
    var all: [Bead] { [self] + below.flatMap(\.all) }

    /// Alike enough not to be drawn again.
    static func == (a: Bead, b: Bead) -> Bool {
        a.key == b.key && a.state == b.state && a.talk.state == b.talk.state && a.talk.asOf == b.talk.asOf && a.symbol == b.symbol && a.tint == b.tint && a.title == b.title && a.requests == b.requests && a.below == b.below
    }
}

/// Everything that was arranged by hand: names, symbols, colors, order, places, and what was added or hidden.
final class Desk {
    private let store: UserDefaults?        // none while checking, so that nothing is saved
    private(set) var names: [String: String] { didSet { keep("stripNames", names) } }
    private(set) var symbols: [String: String] { didSet { keep("stripSymbols", symbols) } }
    private(set) var tints: [String: String] { didSet { keep("stripTints", tints) } }
    private(set) var order: [String] { didSet { keep("stripOrder", order) } }
    private(set) var hidden: [String: String] { didSet { keep("stripHidden", hidden) } }       // by key, with the title it had
    private(set) var added: [String: String] { didSet { keep("stripAdded", added) } }
    private(set) var rows: [String: [String]] { didSet { keep("stripRows", rows) } }           // the order inside a circle, by its key
    private var given: [String: String] { didSet { keep("stripGiven", given) } }               // what it got by itself stays the same for good

    init(from: UserDefaults = .standard, saves: Bool = true) {
        func texts(_ k: String) -> [String: String] { from.dictionary(forKey: k) as? [String: String] ?? [:] }
        store = saves ? from : nil
        names = texts("stripNames"); symbols = texts("stripSymbols"); tints = texts("stripTints"); hidden = texts("stripHidden"); added = texts("stripAdded")
        given = texts("stripGiven")
        order = from.stringArray(forKey: "stripOrder") ?? []
        rows = from.dictionary(forKey: "stripRows") as? [String: [String]] ?? [:]
        // Symbols that were chosen before there was an editor.
        let old = texts("talkSymbols").filter { symbols[$0.key] == nil }
        if !old.isEmpty { symbols.merge(old) { $1 }; keep("stripSymbols", symbols); store?.removeObject(forKey: "talkSymbols") }
    }
    private func keep(_ key: String, _ value: Any) { store?.set(value, forKey: key) }

    // MARK: Changes

    func rename(_ key: String, _ name: String) { names[key] = name.trimmingCharacters(in: .whitespaces).isEmpty ? nil : name }
    func set(_ key: String, symbol: String) { symbols[key] = symbol }
    func set(_ key: String, tint: String) { tints[key] = tint }
    func reset(_ key: String) { names[key] = nil; symbols[key] = nil; tints[key] = nil }
    func hide(_ b: Bead) { if added[b.key] != nil { added[b.key] = nil } else { hidden[b.key] = b.title } }
    func add(_ key: String, title: String) { if hidden[key] != nil { hidden[key] = nil } else { added[key] = title } }
    func arrange(_ keys: [String]) { order = keys }
    func arrange(_ keys: [String], in parent: String) { rows[parent] = keys }
    func straighten() { order = []; rows = [:] }

    // MARK: Dressing

    /// The circles of the strip, in their order.
    func dress(_ r: Reading) -> [Bead] {
        var circles = r.circles
        let shown = Set(circles.map(\.main.key))
        for (key, title) in added where !shown.contains(key) {
            if let c = (r.others + r.chats).first(where: { $0.main.key == key }) { circles.append(c) }
            // A chat that is no longer among the last ones in the app's list can still be opened.
            else if key.hasPrefix("chat:") { circles.append(TalkBook.chat(String(key.dropFirst(5)), title: title, label: "לא ברשימת השיחות האחרונות")) }
        }
        circles = circles.filter { hidden[$0.main.key] == nil }.map { var c = $0; c.main = visible(c.main); return c }
        let place = Dictionary(order.enumerated().map { ($1, $0) }) { a, _ in a }
        let sorted = circles.enumerated().sorted { a, b in
            func rank(_ x: (offset: Int, element: Circle)) -> (Int, Int, Int) { (x.element.isCode ? 1 : 0, place[x.element.main.key] ?? .max, x.offset) }
            return rank(a) < rank(b)
        }.map(\.element)
        var symbolsTaken: Set<String> = [], tintsTaken: Set<String> = []
        return sorted.map { bead($0.main, project: $0.project, mark: $0.mark, isCode: $0.isCode, parent: nil, &symbolsTaken, &tintsTaken) }
    }

    /// What was closed here and still waits in Claude, of sessions that have no circle any more.
    func shut(_ r: Reading, but shown: [Bead]) -> [Bead] {
        let known = Set(shown.map(\.key))
        return r.others.filter { hidden[$0.main.key] == nil && !known.contains($0.main.key) }.map { var c = $0; c.main = visible(c.main); return c }.filter { $0.main.all.contains(where: \.isShut) }.map {
            var symbols: Set<String> = [], tints: Set<String> = []
            return bead($0.main, project: $0.project, mark: $0.mark, isCode: $0.isCode, parent: nil, &symbols, &tints)
        }
    }

    /// What was hidden must not color the circle it hangs on.
    private func visible(_ t: Talk) -> Talk { var t = t; t.children = t.children.filter { hidden[$0.key] == nil }.map(visible); return t }

    private func bead(_ t: Talk, project: String, mark: String?, isCode: Bool, parent: String?, _ symbolsTaken: inout Set<String>, _ tintsTaken: inout Set<String>) -> Bead {
        let title = names[t.key] ?? t.title
        // Sessions of one folder look alike at first. Everything else gets its own look.
        let key = mark ?? t.key, seed = Self.number(key), was = given[key]?.components(separatedBy: "|") ?? []
        let own = Logo.ofClaude(t.icon)
        let symbol = own ?? (was.count == 2 ? was[0] : Logo.automatic(t.title, seed: seed, taken: symbolsTaken))
        let tint = t.tint.flatMap { Tint.names.contains($0) ? $0 : nil } ?? (was.count == 2 ? was[1] : Logo.pick(Tint.usual, seed / 31, tintsTaken))
        if was.isEmpty, t.title != TalkBook.nameless, !t.title.isEmpty { given[key] = symbol + "|" + tint }
        symbolsTaken.insert(symbol); tintsTaken.insert(tint)
        if tintsTaken.isSuperset(of: Tint.usual) { tintsTaken = [] }
        var below: Set<String> = [], belowTints: Set<String> = [tint]
        // Who comes first must not decide who gets which symbol, so they are dressed by age and put back in order.
        let dressed = t.children.enumerated().sorted { ($0.element.at, $0.element.key) < ($1.element.at, $1.element.key) }.map { i, c in
            (i, bead(c, project: project, mark: nil, isCode: isCode, parent: (t.isProject ? "שרשור בפרויקט " : t.kind == .thread ? "סשן של " : "תת סשן של ") + (title.isEmpty ? project : title), &below, &belowTints))
        }.sorted { $0.0 < $1.0 }.map(\.1)
        return Bead(talk: t, project: project, title: title, symbol: symbols[t.key] ?? symbol, tint: tints[t.key] ?? tint, parent: parent, isCode: isCode, below: dressed)
    }
    /// The same for the same text on every run, unlike Swift's own.
    private static func number(_ s: String) -> Int { Int(s.utf8.reduce(UInt32(2_166_136_261)) { ($0 ^ UInt32($1)) &* 16_777_619 } >> 1) }
}

/// Everything that waits, out of all the circles, by what it needs. Each one comes with the circle it belongs to.
struct Queue {
    struct Entry { let bead: Bead, home: Bead }
    var asks: [Entry] = [], chores: [Entry] = [], news: [Entry] = [], old: [Entry] = [], open: [Entry] = [], shut: [Entry] = []
    var blind: [Blind] = [], version = ""
    var count: Int { asks.count + chores.count + news.count }

    /// `gone` are circles that left the strip, of which only what was closed here matters.
    init(_ circles: [Bead] = [], gone: [Bead] = [], blind: [Blind] = [], version: String = "") {
        self.blind = blind; self.version = version
        let all = (circles + gone).flatMap { c in c.all.map { Entry(bead: $0, home: c) } }.sorted { ($1.bead.talk.at, $0.bead.key) < ($0.bead.talk.at, $1.bead.key) }
        for e in all {
            switch e.bead.talk.state {
            case .question: asks.append(e)
            case .chore: chores.append(e)
            case .unread: news.append(e)
            case .left: if e.bead.talk.isOld { old.append(e) } else { open.append(e) }
            case .done: if e.bead.talk.isShut { shut.append(e) }
            case .working: break
            }
        }
    }
    /// How its circle looks: a number, yellow when something asks.
    struct Mark: Equatable { let count: Int, asks: Bool; var isBlind = false }
    var mark: Mark { Mark(count: count, asks: !asks.isEmpty || !chores.isEmpty, isBlind: !blind.isEmpty) }
}

extension Talk.State {
    /// How far the marks around a circle reach. Lines stop there.
    var rim: CGFloat { switch self { case .question, .chore: return 6; case .left: return 5; default: return 2 } }
}

extension InkView {
    static let circle: CGFloat = 38

    /// Who it is: a white symbol on a lens of its color.
    func draw(symbol: String, tint: String, in r: NSRect, glyph: CGFloat) {
        lens(r, Tint.color(tint))
        icon(Logo.full(symbol), glyph, .white, centerX: r.midX, centerY: r.midY, weight: .semibold)
    }
    /// A drop of colored glass. The system's own glass loses its color in an app that is not in front, which this one never is, and glass
    /// inside glass is what Apple advises against. So this one is drawn: it lets the glass under it through, and costs nothing while it stands still.
    func lens(_ r: NSRect, _ color: NSColor, center: CGFloat? = nil, edge: CGFloat? = nil) {
        guard let g = NSGraphicsContext.current?.cgContext, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return }
        let look = NSWorkspace.shared
        if look.accessibilityDisplayShouldReduceTransparency || look.accessibilityDisplayShouldIncreaseContrast { color.withAlphaComponent(edge ?? 1).setFill(); NSBezierPath(ovalIn: r).fill(); return }
        let isDark = NSAppearance.currentDrawing().bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let center = center ?? (isDark ? 0.52 : 0.88), edge = edge ?? 0.95, c = color.usingColorSpace(.sRGB) ?? .gray
        // Made once for every color and size, and then only copied.
        let fine = max(1, abs(g.userSpaceToDeviceSpaceTransform.a)), spare = r.width / 4, all = r.insetBy(dx: -spare, dy: -spare), wide = Int((all.width * fine).rounded(.up))
        let key = "\(wide)|\(r.width)|\(center)|\(edge)|\(c.redComponent)|\(c.greenComponent)|\(c.blueComponent)"
        if Self.lenses[key] == nil, let own = CGContext(data: nil, width: wide, height: wide, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
            own.scaleBy(x: CGFloat(wide) / all.width, y: CGFloat(wide) / all.width)
            Self.grind(own, NSRect(x: spare, y: spare, width: r.width, height: r.width), c, center, edge, space, fine)
            if Self.lenses.count > 60 { Self.lenses.removeAll() }
            Self.lenses[key] = own.makeImage()
        }
        guard let image = Self.lenses[key] else { return }
        g.saveGState()
        if isFlipped { g.translateBy(x: 0, y: all.minY + all.maxY); g.scaleBy(x: 1, y: -1) }
        g.interpolationQuality = .high
        g.draw(image, in: all)
        g.restoreGState()
    }
    private static var lenses: [String: CGImage] = [:]
    private static func grind(_ g: CGContext, _ r: NSRect, _ c: NSColor, _ center: CGFloat, _ edge: CGFloat, _ space: CGColorSpace, _ fine: CGFloat) {
        let half = r.width / 2, white = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        let circle = CGPath(ellipseIn: r, transform: nil), m = CGPoint(x: r.midX, y: r.midY)
        func fade(_ stops: [(CGFloat, NSColor, CGFloat)]) -> CGGradient { CGGradient(colorsSpace: space, colors: stops.map { $0.1.withAlphaComponent($0.2).cgColor } as CFArray, locations: stops.map(\.0))! }
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: m.x + half * x, y: m.y + half * y) }
        // Its shadow falls only around it, or it would show through.
        g.saveGState()
        let around = CGMutablePath(); around.addRect(r.insetBy(dx: -half / 2, dy: -half / 2)); around.addPath(circle)
        g.addPath(around); g.clip(using: .evenOdd)
        g.setShadow(offset: CGSize(width: 0, height: -0.75 * fine * half / 19), blur: 2.5 * fine * half / 19, color: CGColor(gray: 0, alpha: 0.32))
        g.addPath(circle); g.setFillColor(CGColor(gray: 0, alpha: 1)); g.fillPath()
        g.restoreGState()
        // Thin in the middle and thick at the rim, where it also gathers light.
        g.saveGState(); g.addPath(circle); g.clip()
        g.drawRadialGradient(fade([(0, c, center), (0.45, c, center), (1, c, edge)]), startCenter: m, startRadius: 0, endCenter: m, endRadius: half, options: [])
        g.drawRadialGradient(fade([(0, white, 0), (0.7, white, 0), (1, white, 0.30)]), startCenter: at(0, 0.22), startRadius: 0, endCenter: at(0, 0.1), endRadius: half * 1.12, options: [])
        g.drawLinearGradient(fade([(0, white, 0.24), (1, white, 0)]), start: at(0, 1), end: at(0, 0.05), options: [])
        g.restoreGState()
        // Light catches the rim above on the left, and leaves below on the right.
        let line = max(0.8, half / 19)
        g.saveGState(); g.addPath(CGPath(ellipseIn: r.insetBy(dx: line / 2, dy: line / 2), transform: nil)); g.setLineWidth(line); g.replacePathWithStrokedPath(); g.clip()
        g.drawLinearGradient(fade([(0, white, 0.95), (0.42, white, 0.18), (0.6, white, 0.18), (1, white, 0.7)]), start: at(-0.6, 0.8), end: at(0.6, -0.8), options: [])
        g.restoreGState()
    }
    /// A clear one, for what is not a session.
    func clear(_ r: NSRect, isHot: Bool = false) { lens(r, Ink.wire, center: isHot ? 0.16 : 0.07, edge: isHot ? 0.24 : 0.14) }

    /// One circle of the strip. Every state has a mark of its own, in a place of its own, so that several can show together.
    func draw(_ b: Bead, in r: NSRect, side: Side, isHot: Bool = false, isEditing: Bool = false, marks m: CGFloat = 1) {
        let all = b.talk.all, asks = b.needsYou && !isEditing, r = isHot && !asks ? r.insetBy(dx: -1.5, dy: -1.5) : r
        // On a layer of its own, so that the mark can cut a gap for itself out of the ring.
        let layer = asks ? NSGraphicsContext.current?.cgContext : nil
        layer?.beginTransparencyLayer(auxiliaryInfo: nil)
        draw(symbol: b.symbol, tint: b.tint, in: r, glyph: isHot ? 18 : 17)
        if asks {
            ring(r.insetBy(dx: -4.5, dy: -4.5), Ink.needsYou, 2.5)
            need(b.state, NSRect(x: r.minX - 6, y: r.maxY + 6 - 17 * m, width: 17 * m, height: 17 * m))
        }
        layer?.endTransparencyLayer()
        if isEditing { minus(Self.minus(r)); return }
        if b.state == .left { dashes(r.insetBy(dx: -4, dy: -4)) }
        let works = b.talk.isAtWork
        if works || all.contains(where: { $0.asOf != nil }) {
            // Beside the circle, on the side of the screen's edge, like an open app in the Dock.
            let d: CGFloat = works ? (asks ? 5 : 5.5) : 6.5, c = StripView.thickness / 2 - (asks ? 3.5 : 5)
            let p: NSPoint
            switch side { case .right: p = NSPoint(x: r.midX + c, y: r.midY); case .left: p = NSPoint(x: r.midX - c, y: r.midY); case .top: p = NSPoint(x: r.midX, y: r.midY - c) }
            let k = NSRect(x: p.x - d / 2, y: p.y - d / 2, width: d, height: d)
            if works { fill(k, d / 2, Ink.works) } else { ring(k, Ink.soft, 1.5) }
        }
        let unread = all.filter { $0.state == .unread }.count
        if unread > 0 { number(unread, at: r, m, Ink.news, .white) }
        if !b.requests.isEmpty { pull(NSRect(x: r.maxX + 5 - 17 * m, y: r.maxY + 5 - 17 * m, width: 17 * m, height: 17 * m)) }
    }
    /// The circle that gathers what waits in all the others.
    func draw(_ q: Queue.Mark, in r: NSRect, isHot: Bool, marks m: CGFloat) {
        draw(symbol: q.isBlind ? "eye.slash" : "tray", tint: "gray", in: isHot ? r.insetBy(dx: -1.5, dy: -1.5) : r, glyph: isHot ? 18 : 17)
        if q.count > 0 { number(q.count, at: r, m, q.asks ? Ink.needsYou : Ink.news, q.asks ? Ink.onYellow : .white) }
        else if q.isBlind { let k = NSRect(x: r.minX - 5, y: r.minY - 5, width: 17 * m, height: 17 * m); fill(k, 8.5 * m, Ink.needsYou); centered("!", 11 * m, in: k, Ink.onYellow) }
    }
    private func number(_ n: Int, at r: NSRect, _ m: CGFloat, _ color: NSColor, _ ink: NSColor) {
        let s = n > 99 ? "99" : "\(n)", k = NSRect(x: r.minX - 5, y: r.minY - 5, width: (s.count > 1 ? 22 : 17) * m, height: 17 * m)
        fill(k, 8.5 * m, color); centered(s, 10.5 * m, in: k, ink)
    }
    /// What it needs: a question mark for an answer, a pointer for something to do.
    func need(_ s: Talk.State, _ k: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState(); g.setBlendMode(.clear); g.fillEllipse(in: k.insetBy(dx: -1.75, dy: -1.75)); g.restoreGState()
        fill(k, k.width / 2, Ink.needsYou)
        if s == .question { centered("?", k.width * 0.72, in: k, Ink.onYellow) } else { icon("cursorarrow", k.width * 0.62, Ink.onYellow, centerX: k.midX, centerY: k.midY, weight: .bold) }
    }
    /// Open, and calls for nothing.
    func dashes(_ r: NSRect) {
        let p = NSBezierPath(ovalIn: r.insetBy(dx: 0.75, dy: 0.75)), one = CGFloat.pi * (r.width - 1.5) / (2 * (r.width / 3.6).rounded())
        p.lineWidth = 1.5; p.setLineDash([one, one], count: 2, phase: 0); Ink.soft.setStroke(); p.stroke()
    }
    static func minus(_ r: NSRect) -> NSRect { NSRect(x: r.minX - 5, y: r.minY - 5, width: 17, height: 17) }
    func minus(_ k: NSRect) {
        fill(k, k.width / 2, Ink.knob)
        fill(NSRect(x: k.midX - 4, y: k.midY - 1, width: 8, height: 2), 1, NSColor(white: 0.12, alpha: 1))
    }
    /// A pull request waits.
    func pull(_ k: NSRect) { fill(k, k.width / 2, Ink.merge); icon("arrow.triangle.merge", k.width * 0.6, .white, centerX: k.midX, centerY: k.midY, weight: .bold) }
    func ring(_ r: NSRect, _ color: NSColor, _ width: CGFloat) {
        let ring = NSBezierPath(ovalIn: r.insetBy(dx: width / 2, dy: width / 2))
        ring.lineWidth = width; color.setStroke(); ring.stroke()
    }
    func centered(_ s: String, _ size: CGFloat, in r: NSRect, _ color: NSColor) {
        let t = NSAttributedString(string: s, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: .bold), .foregroundColor: color])
        let b = t.size()
        t.draw(at: NSPoint(x: r.midX - b.width / 2, y: r.midY - b.height / 2))
    }
}
