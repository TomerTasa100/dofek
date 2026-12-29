import AppKit

/// A model and an effort, each picked by hand or not.
struct Pick: Equatable {
    static let auto = "auto"            // on purpose, where the project says something else
    var model = "", effort = ""         // empty: nothing was picked here

    /// The names are families, so that a new version of a model needs no change here.
    static let models = [("fable", "Fable"), ("opus", "Opus"), ("sonnet", "Sonnet"), ("haiku", "Haiku")]
    static let efforts = [("low", "נמוך"), ("medium", "בינוני"), ("high", "גבוה"), ("xhigh", "גבוה מאוד"), ("max", "מרבי")]

    enum Half: CaseIterable {
        case model, effort
        var title: String { self == .model ? "מודל" : "מאמץ" }
        var all: [(String, String)] { self == .model ? Pick.models : Pick.efforts }
    }
    subscript(_ h: Half) -> String {
        get { h == .model ? model : effort }
        set { if h == .model { model = newValue } else { effort = newValue } }
    }
    var isEmpty: Bool { model.isEmpty && effort.isEmpty }
    /// What is not picked here is taken from above.
    func over(_ p: Pick) -> Pick { Pick(model: model.isEmpty ? p.model : model, effort: effort.isEmpty ? p.effort : effort) }
    /// What the mod gets: automatic is nothing at all.
    var entry: [String: String] { ["model": model, "effort": effort].filter { !$0.value.isEmpty && $0.value != Self.auto } }

    /// `claude-opus-5-6[1m]` is Opus 5.6, and `opus` is Opus.
    static func name(_ h: Half, _ value: String) -> String {
        if value.isEmpty || value == auto { return "אוטומטי" }
        if let known = h.all.first(where: { $0.0 == value }) { return known.1 }
        let parts = value.prefix { $0 != "[" }.split(separator: "-").map(String.init).filter { $0 != "claude" }
        let words = parts.filter { Int($0) == nil }.map(\.capitalized), numbers = parts.filter { Int($0) != nil && $0.count < 3 }
        return ([words.joined(separator: " "), numbers.joined(separator: ".")]).filter { !$0.isEmpty }.joined(separator: " ")
    }
    var words: String {
        [model.isEmpty ? "" : model == Self.auto ? "מודל אוטומטי" : Self.name(.model, model), effort.isEmpty ? "" : "מאמץ " + Self.name(.effort, effort)].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// What was picked by hand, for sessions, threads and projects. The mod in `~/.claude/mods/dofek-picks` reads the file this writes before
/// every request of a session on this Mac. What is not in the file goes on as it would without Dofek.
final class Picks {
    private let store: UserDefaults?        // none while checking, so that nothing is saved
    private let folder: String
    private var all: [String: Pick] = [:]
    private var above: [String: Pick] = [:]         // what a thread gets from its project, by its key
    private var written: Data?

    init(store: UserDefaults? = .standard, folder: String = NSHomeDirectory() + "/.claude/dofek") {
        self.store = store; self.folder = folder
        for (key, s) in store?.dictionary(forKey: "talksPicks") as? [String: String] ?? [:] {
            let p = s.components(separatedBy: "|")
            if p.count == 2 { all[key] = Pick(model: p[0], effort: p[1]) }
        }
        written = FileManager.default.contents(atPath: folder + "/picks.json")
    }

    /// Something can be picked for a session that runs on this Mac, and for a project, whose threads may.
    static func fits(_ t: Talk) -> Bool { t.isProject || !t.run.isEmpty }
    /// Without the mod nothing reads the file, so there is nothing to offer.
    static let isOn = FileManager.default.fileExists(atPath: NSHomeDirectory() + "/.claude/mods/dofek-picks/hooks/register.ts")
    func own(_ t: Talk) -> Pick { all[t.key] ?? Pick() }
    func above(_ t: Talk) -> Pick { above[t.key] ?? Pick() }

    func set(_ t: Talk, _ half: Pick.Half, _ value: String) {
        var p = own(t); p[half] = value
        all[t.key] = p.isEmpty ? nil : p
        store?.set(all.mapValues { $0.model + "|" + $0.effort }, forKey: "talksPicks")
    }

    /// Every session by the id Claude Code knows it by. It changes when a thread goes on in a new session, so this runs after every reading.
    func write(_ circles: [Circle]) {
        var sessions: [String: [String: String]] = [:]
        above = [:]
        func walk(_ t: Talk, from up: Pick) {
            let pick = own(t).over(up)
            above[t.key] = up
            // An empty entry says that this thread was looked at, and what its project says is not for it.
            if !t.run.isEmpty, !pick.isEmpty { sessions[t.run] = pick.entry }
            // A project is for its threads, and a thread for the sessions it ran in. What a session started by itself has its own way.
            for c in t.children { walk(c, from: c.kind == .thread && t.kind != .session ? pick : Pick()) }
        }
        for c in circles { walk(c.main, from: Pick()) }
        let projects = all.filter { $0.key.hasPrefix("chan_") }.mapValues(\.entry).filter { !$0.value.isEmpty }
        guard written != nil || !sessions.isEmpty || !projects.isEmpty,
              let data = try? JSONSerialization.data(withJSONObject: ["sessions": sessions, "projects": projects], options: [.sortedKeys, .prettyPrinted]), data != written else { return }
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        if (try? data.write(to: URL(fileURLWithPath: folder + "/picks.json"), options: .atomic)) != nil { written = data }
    }

    /// What the mod wrote about the last answer of a session. Nothing when the session was opened before there was a mod.
    func used(_ t: Talk) -> Pick? {
        guard !t.run.isEmpty, let data = FileManager.default.contents(atPath: "\(folder)/used/\(t.run).json"),
              let d = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return Pick(model: d["model"] as? String ?? "", effort: d["effort"] as? String ?? "")
    }
    /// Those notes are only for show. The ones of sessions that are long over go.
    func tidy() {
        let notes = folder + "/used", files = FileManager.default
        for f in (try? files.contentsOfDirectory(atPath: notes)) ?? [] where f.hasSuffix(".json") {
            guard let at = (try? files.attributesOfItem(atPath: notes + "/" + f))?[.modificationDate] as? Date, Date().timeIntervalSince(at) > 30 * 86_400 else { continue }
            try? files.removeItem(atPath: notes + "/" + f)
        }
    }

    // MARK: Menus

    struct Choice: Equatable { let title: String, value: String, isOn: Bool }
    func choices(_ t: Talk, _ half: Pick.Half) -> [Choice] {
        let mine = own(t)[half], up = above(t)[half], isAuto = mine.isEmpty || mine == Pick.auto
        var list: [Choice] = []
        if !up.isEmpty, up != Pick.auto {
            list = [Choice(title: "כמו בפרויקט: " + Pick.name(half, up), value: "", isOn: mine.isEmpty), Choice(title: "אוטומטי", value: Pick.auto, isOn: mine == Pick.auto)]
        } else {
            let now = isAuto && !t.isProject ? (used(t) ?? t.uses)[half] : ""
            list = [Choice(title: "אוטומטי" + (now.isEmpty ? "" : ", עכשיו " + Pick.name(half, now)), value: "", isOn: isAuto)]
        }
        return list + half.all.map { Choice(title: half == .model ? $0.1 : "\($0.1) (\($0.0))", value: $0.0, isOn: mine == $0.0) }
    }
    /// What has to be known before picking.
    func note(_ t: Talk) -> String? {
        t.isProject ? "לחוטים שרצים במק, גם לחדשים. בענן קובעים ב-Claude\u{200F}" : used(t) == nil ? "יחול אחרי שהסשן ייטען מחדש" : nil
    }
    func fill(_ menu: NSMenu, _ t: Talk, _ halves: [Pick.Half], done: @escaping () -> Void) {
        menu.userInterfaceLayoutDirection = .rightToLeft
        for h in halves {
            if halves.count > 1 { menu.addItem(.sectionHeader(title: h.title)) }
            for c in choices(t, h) {
                let i = ActionItem(c.title) { [weak self] in self?.set(t, h, c.value); done() }
                i.state = c.isOn ? .on : .off
                menu.addItem(i)
            }
        }
        if let note = note(t) { menu.addItem(.separator()); menu.addItem(NSMenuItem(title: note, action: nil, keyEquivalent: "")) }
    }
}
