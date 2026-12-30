import Foundation

/// One session, thread, project or chat as the strip shows it, with what it holds or started.
struct Talk {
    /// In the order they are shown. The first two ask for attention, and only when it is known what they ask: a `question` is answered in
    /// a sentence, and a `chore` has to be done somewhere. `left` is something open that asks for nothing we know of, or that was left.
    enum State: Int { case question, chore, unread, working, left, done }
    enum Kind { case session, thread, project, chat }
    let id: String
    var key = ""              // what its look and its place are kept under. A thread keeps it when it goes on in a new session
    var title: String
    var label: String         // the state in words
    var text: String          // what it asks, or what it last did
    var state: State
    let at: Date
    let answer: String        // the reply this state comes from, so that "handled" holds only until the next one
    var children: [Talk] = []
    var link = ""             // opens it in the Claude app
    var kind = Kind.session
    var requests: [Request] = []      // its open pull requests
    var icon: String?, tint: String?  // a project's own, as chosen in Claude
    var asked: State?         // what it asked for, a question or a chore, also after it was left
    var isShut = false        // it was closed here, and in Claude it still waits
    var run = ""              // the session's id in Claude Code, only of what runs on this Mac
    var uses = Pick()         // the model and effort that Claude itself shows for it
    var asOf: Date?           // what is said here was so then, and something may have changed since

    var isProject: Bool { kind == .project }
    var all: [Talk] { [self] + children.flatMap(\.all) }
    var needsYou: Bool { state == .question || state == .chore }
    var isOld: Bool { state == .left && asked != nil }
    /// Something in it works now, and not only when the app last looked.
    var isAtWork: Bool { all.contains { $0.state == .working && $0.asOf == nil } }
    /// Asks for what it asked. What was seen and not answered in a day is still open, but it no longer calls.
    mutating func ask(_ a: State, isLeft: Bool) {
        asked = a; state = isLeft ? .left : a
        label = a == .question ? (isLeft ? "A question you left" : "A question for you") : isLeft ? "A task you left" : "A task for you"
    }
    /// There is a message that was not read. What it asks says more than that it is there.
    mutating func markUnread() { if let asked { ask(asked, isLeft: false) } else { state = .unread; label = "Unread message" } }
    mutating func shut(_ ask: String) { isShut = true; label = "Closed here, still open in Claude"; text = ask }
    var strongest: State { all.map(\.state).min { $0.rawValue < $1.rawValue }! }
}

/// A main session with everything it started, a Claude project with all its threads, or a chat. This is one circle.
struct Circle {
    var main: Talk
    let project: String       // the name shown on the card
    let mark: String          // what its first look comes from: sessions of one folder share it

    var state: Talk.State { main.strongest }
    var at: Date { main.all.filter { $0.state == state }.map(\.at).max() ?? main.at }
    /// The strip has two parts: what lives in the chat side of Claude, and Claude Code.
    var isCode: Bool { main.kind == .session }
}

/// What there is to show, and what else could be added by hand.
struct Reading {
    var circles: [Circle] = [], others: [Circle] = [], chats: [Circle] = []
    var blind: [Blind] = [], version = ""       // what could not be read, and the version of the Claude app then
}

/// A part of Claude's files that is there and cannot be understood. The files are internal and may change with any update of the app,
/// and without this the strip would only look calm.
enum Blind: Int, CaseIterable {
    case sessions, asks, live, pages
    var title: String {
        switch self {
        case .sessions: return "Claude Code sessions"
        case .asks: return "what each session needs from you"
        case .live: return "what is working now"
        case .pages: return "projects, threads and chats"
        }
    }
}

/// Reads what the Claude app and Claude Code write down about sessions. Both are internal files, so every field is optional,
/// and a file is parsed again only after it changed.
final class TalkBook {
    private struct Record: Equatable {
        var id = "", title = "", folder = "", transcript = ""
        var parent: String?, schedule: String?
        var at = Date.distantPast, seen = Date.distantPast
        var isThread = false, isArchived = false, isBlocked = false, asksUser = false
        var need = Need.unclear, isSummed = false
        var uses = Pick()
        var ask = "", topic = "", about = "", answer = ""
        var unanswered: String?       // the tool that asked for permission and never got a reply
        var requests: [Request] = [], closed: [String] = []
    }
    /// How the last turn ended, from the end of the transcript.
    private struct Ending { var asks = false, isCard = false, isClosed = false, question = "" }
    private struct Live: Equatable { var status = "", since = Date.distantPast, pid: pid_t = 0 }

    static let patience: TimeInterval = 3 * 86_400      // what was left open longer than this is not shown at all
    static let day: TimeInterval = 86_400               // a question that was seen and not answered for this long was left
    private static let week: TimeInterval = 7 * 86_400  // an unread message older than this is history
    private static let recent: TimeInterval = 2 * 3600  // finished sessions stay this long, to look back at them
    private static let month: TimeInterval = 30 * 86_400 // a project with no thread newer than this is not shown
    private static let fresh: TimeInterval = 120        // a list of threads that was read longer ago says what was, and not what is
    private let home: String
    private var records: [String: (stamp: timespec, record: Record?, isWhole: Bool)] = [:]     // by path
    private var strange: [String: (stamp: timespec, isStrange: Bool)] = [:]     // files of running sessions, and whether they said nothing we know
    private var blindSince: [Blind: Date] = [:]
    static let doubt: TimeInterval = 90                 // a file may be caught half written, so only what lasts is told
    private var lives: [String: (stamp: timespec, host: String, live: Live)] = [:]
    private var endings: [String: (answer: String, ending: Ending)] = [:]       // by session
    private var projects: [String: (key: String, name: String, thread: String)] = [:]           // by transcript
    private var names: [String: (name: String, at: Date)] = [:]                 // by project: a renamed one goes by its newest name
    private var nowhere: [String: Date] = [:]                                   // transcripts that name no project, by the time they were read
    private(set) var parsed = 0

    private let shelf: () -> Shelf

    init(home: String = NSHomeDirectory(), shelf: (() -> Shelf)? = nil) {
        self.home = home
        let vault = Vault(home: home)
        self.shelf = shelf ?? { vault.read() }
    }

    private struct Known: Equatable { let live: [String: Live], records: [String: Record], edition: Int, handled: [String: String], seen: [String: String] }
    private var last: (known: Known, at: Date)?

    /// Nothing when nothing was written since the last time. Every twenty seconds it reads anyway, because states also change with time.
    func update(handled: [String: String], seen: [String: String]) -> Reading? {
        let known = Known(live: readLive(), records: readRecords(), edition: shelf().edition, handled: handled, seen: seen), now = Date()
        if let last, last.known == known, abs(now.timeIntervalSince(last.at)) < 20 { return nil }
        last = (known, now)
        return read(handled: handled, seen: seen, now: now)
    }

    /// Must always be called from the same queue. `handled` maps a session to the answer that was marked as handled,
    /// and `seen` to the one that was opened from the strip: the app writes down what was read, but not at once.
    func read(handled: [String: String], seen: [String: String] = [:], now: Date = Date()) -> Reading {
        func isRead(_ id: String, _ answer: String) -> Bool { handled[id] == answer || seen[id] == answer }
        let live = readLive(), known = readRecords(), shelf = shelf()
        // A pull request can be written down in several places, and not all of them hear that it was merged.
        let closed = Set(known.values.flatMap(\.closed)).union(shelf.projects.values.flatMap(\.closed))
        func pending(_ all: [Request]) -> [Request] {
            var seen = closed
            return all.filter { seen.insert($0.url).inserted }
        }
        var latestRun: [String: Date] = [:]
        for r in known.values { if let s = r.schedule { latestRun[s] = max(latestRun[s] ?? .distantPast, r.at) } }
        for r in known.values where r.isThread && projects[r.transcript] == nil && nowhere[r.transcript] != r.at {
            guard let p = threadProject(r.transcript) else { nowhere[r.transcript] = r.at; continue }
            projects[r.transcript] = p
            if names[p.key].map({ $0.at < r.at }) ?? true { names[p.key] = (p.name, r.at) }
        }

        func talk(_ r: Record) -> Talk {
            let l = live[r.id], age = now.timeIntervalSince(r.at)
            var state = Talk.State.done, label = "Finished", text = r.topic, at = r.at, asked: Talk.State?, isLeft = false
            if let l, l.status == "busy" {
                state = .working; at = l.since; label = "Working for " + duration(max(60, now.timeIntervalSince(l.since))); text = ""
            } else if let l, l.status != "idle", !l.status.isEmpty {
                asked = .question; at = l.since; text = "Stopped in the middle, waiting for an approval or an answer"
            } else if age < Self.patience, handled[r.id] != r.answer, !r.isArchived {
                if r.unanswered != nil {
                    // Nobody can approve it any more, because the run is over. Of a daily task, only the last run matters.
                    if r.schedule.map({ latestRun[$0] == r.at }) ?? true { state = .left; label = "Stopped"; text = "Asked to approve an action, got no answer and stopped" }
                } else if r.isBlocked {
                    let end = ending(of: r)
                    // Opening the session after it asked means the question was seen. Threads are read elsewhere, so there only time tells.
                    let wasSeen = r.isThread || r.seen > r.at
                    if end.isClosed { text = "" }
                    else if r.need == .others, !end.asks { state = .left; label = "Waiting for something else"; text = r.ask }
                    else {
                        asked = end.isCard || r.need == .answer || r.need != .act && (end.asks || r.asksUser) ? .question : .chore
                        // What the app says it needs is not always what was asked.
                        text = asked == .chore || r.need == .answer || end.question.isEmpty ? r.ask : end.question
                        isLeft = age > Self.day && wasSeen
                    }
                }
            }
            if state == .done, r.isBlocked, age >= Self.patience, handled[r.id] != r.answer, !ending(of: r).isClosed { label = "Left open long ago"; text = r.ask }
            // Closing it here changed nothing in Claude, where it goes on waiting.
            var isShut = false
            if state == .done, r.isBlocked, !r.answer.isEmpty, handled[r.id] == r.answer, age < Self.month, !r.isArchived, r.schedule.map({ latestRun[$0] == r.at }) ?? true {
                let end = ending(of: r)
                if !end.isClosed { isShut = true; text = r.need == .answer || r.need == .act || end.question.isEmpty ? r.ask : end.question }
            }
            // The app's own blue dot. Of threads it does not know here, because they are read in their project.
            let isNews = state == .done || state == .left, isUnread = isNews && !r.isThread && shelf.unread.contains(r.id) && age < Self.patience && !isRead(r.id, r.answer) && !r.isArchived
                && r.schedule.map({ latestRun[$0] == r.at }) ?? true
            // Threads of a Claude project all carry the same made-up title, so their topic is a better name.
            var title = r.title
            if r.isThread, title.hasPrefix("Local session") || title.hasPrefix("Remote Control session") { title = r.topic == text && (state != .done || asked != nil) ? "" : r.topic }
            if title.isEmpty, r.isThread { title = r.about == text || r.about.isEmpty ? Self.nameless : r.about }
            if title == text { text = "" }
            let page = projects[r.transcript].map { "code/project/" + $0.key + ($0.thread.isEmpty ? "" : "?thread=" + $0.thread) } ?? "epitaxy/" + r.id
            var t = Talk(id: r.id, key: r.id, title: Self.plain(title), label: label, text: Self.plain(text), state: state, at: at, answer: r.answer,
                         link: "claude://claude.ai/" + page, kind: r.isThread ? .thread : .session, requests: pending(r.requests))
            t.run = r.transcript; t.uses = r.uses
            if let asked { t.ask(asked, isLeft: isLeft) }
            if isUnread { t.markUnread() }
            if isShut { t.shut(t.text) }
            return t
        }

        let open = known.values.filter { !$0.isArchived || live[$0.id]?.status == "busy" }
        let ids = Set(open.map(\.id))
        var started: [String: [Record]] = [:], tops: [Record] = []
        for r in open {
            // A sub-session whose parent is archived or deleted stands on its own.
            if let p = r.parent, p != r.id, ids.contains(p) { started[p, default: []].append(r) } else { tops.append(r) }
        }
        func tree(_ r: Record, depth: Int = 0) -> Talk {
            var t = talk(r)
            guard depth < 6 else { return t }
            t.children = (started[r.id] ?? []).map { tree($0, depth: depth + 1) }.sorted(by: Self.order)
            return t
        }
        endings = endings.filter { ids.contains($0.key) }

        var reading = Reading(), threads: [String: (name: String, talks: [String: [Talk]])] = [:]
        for top in tops {
            let main = tree(top)
            if top.isThread, let thread = projects[top.transcript]?.thread {
                let p = project(of: top)
                threads[p.key, default: (p.name, [:])].talks[thread.isEmpty ? top.id : thread, default: []].append(main)
                continue
            }
            let project = project(of: top), circle = Circle(main: main, project: project.name, mark: project.key)
            if main.all.contains(where: { $0.state != .done || !$0.requests.isEmpty || now.timeIntervalSince($0.at) < Self.recent && handled[$0.id] != $0.answer }) { reading.circles.append(circle) }
            // Of a daily task only the last run can be added.
            else if top.schedule.map({ latestRun[$0] == top.at }) ?? true { reading.others.append(circle) }
        }
        for id in shelf.projects.keys where threads[id] == nil { threads[id] = (shelf.channels[id]?.name ?? "", [:]) }
        for (key, p) in threads {
            let channel = shelf.channels[key], page = shelf.projects[key]
            var talks: [Talk] = []
            let rows = Dictionary((page?.threads ?? []).map { ($0.id, $0) }) { $1 }
            for (thread, runs) in p.talks where rows[thread]?.status != "archived" {
                // One thread may have run in several sessions. The newest stands for it, and the others open from it.
                let runs = runs.sorted { ($0.at, $0.id) > ($1.at, $1.id) }
                var t = runs[0]; t.key = thread
                // What an earlier one asked was answered, or the thread would not have gone on. Unless it stands and asks right now.
                t.children += runs.dropFirst().map { old in
                    var old = old
                    if old.needsYou || old.state == .left || old.isShut, ["", "idle"].contains(live[old.id]?.status ?? "") { old.state = .done; old.asked = nil; old.isShut = false; old.label = "Went on in a new session"; old.text = "" }
                    return old
                }
                if let row = rows[thread] {
                    t.requests = pending(t.requests + row.requests)
                    if !row.name.isEmpty { t.title = row.name } else if t.title == Self.nameless, !row.title.isEmpty { t.title = row.title }
                    if t.title == t.text { t.text = "" }
                    if row.status == "resolved" { if t.state != .working { t.state = .done; t.asked = nil; t.isShut = false; t.label = "Closed"; t.text = "" } }
                    else if t.state == .done || t.state == .left, !isRead(t.id, t.answer), now.timeIntervalSince(t.at) < Self.week,
                            // The list is as old as the last visit to the project. What came later has a mark on the session itself.
                            row.isUnread || t.at > page!.readAt.addingTimeInterval(60) && shelf.unread.contains(t.id) { t.markUnread() }
                }
                talks.append(t)
            }
            for row in rows.values where p.talks[row.id] == nil && row.status != "archived" { talks.append(remote(row, project: key, isHandled: handled[row.id] == row.last, isRead: isRead(row.id, row.last), readAt: page!.readAt, now: now, requests: pending(row.requests))) }
            guard let latest = talks.map(\.at).max(), let name = [channel?.name, p.name].compactMap({ $0 }).first(where: { !$0.isEmpty }) else { continue }
            var main = Talk(id: key, key: key, title: name, label: talks.count == 1 ? "1 thread" : "\(talks.count) threads", text: "", state: .done, at: channel.map { max($0.at, latest) } ?? latest,
                            answer: channel?.last ?? "", link: "claude://claude.ai/code/project/" + key, kind: .project, requests: pending(page?.requests ?? []), icon: channel?.icon, tint: channel?.tint)
            main.children = talks.sorted(by: Self.order)
            // The app reads a project's threads when it is opened, and hears of activity in it all the time. Activity that a thread on this Mac
            // explains is no news: such threads are read here from their own files.
            if let page, let channel, !p.talks.values.joined().contains(where: \.isAtWork) {
                let known = p.talks.values.joined().map(\.at).reduce(page.readAt, max)
                if channel.at > known.addingTimeInterval(60) { main.asOf = page.readAt }
            }
            // Something is unread in the project, and it is not in any thread we know: it is in the project's own chat.
            if channel?.isUnread == true, !isRead(key, main.answer), !talks.contains(where: { $0.state == .unread }) { main.state = .unread; main.text = "The project has a message you did not read" }
            let circle = Circle(main: main, project: name, mark: key)
            // A project that is not in the app's list was archived or deleted there.
            if now.timeIntervalSince(latest) < Self.month, shelf.channels.isEmpty || channel != nil { reading.circles.append(circle) } else { reading.others.append(circle) }
        }
        reading.chats = shelf.chats.map { c in
            let isUnread = c.isUnread && !isRead("chat:" + c.id, c.last)
            return Self.chat(c.id, title: c.title, label: isUnread ? "Unread message" : "No new message", state: isUnread ? .unread : .done, at: c.at, answer: c.last, project: c.project)
        }
        // The chat side first, then the sessions of Claude Code. The strip draws a line between them.
        reading.circles.sort { ($0.isCode ? 1 : 0, $0.state.rawValue, $1.at, $0.main.id) < ($1.isCode ? 1 : 0, $1.state.rawValue, $0.at, $1.main.id) }
        reading.others.sort { $0.main.at > $1.main.at }
        reading.blind = blind(shelf, now)
        if !reading.blind.isEmpty { reading.version = (NSDictionary(contentsOfFile: "/Applications/Claude.app/Contents/Info.plist")?["CFBundleShortVersionString"] as? String) ?? "" }
        return reading
    }

    /// Looks at the newest files only, because after an update of the app the old ones keep their old form.
    private func blind(_ shelf: Shelf, _ now: Date) -> [Blind] {
        let files = FileManager.default
        guard files.fileExists(atPath: home + "/Library/Application Support/Claude") else { return [] }
        func later(_ a: timespec, _ b: timespec) -> Bool { (a.tv_sec, a.tv_nsec) > (b.tv_sec, b.tv_nsec) }
        var bad: Set<Blind> = []
        let newest = records.values.sorted { later($0.stamp, $1.stamp) }, first = newest.prefix(3)
        if newest.isEmpty ? !strange.isEmpty : first.filter({ !$0.isWhole }).count * 2 > first.count { bad.insert(.sessions) }
        // Some sessions never get a summary, and those of daily tasks hardly ever do. Eight in a row without one is no chance.
        let ended = newest.compactMap(\.record).filter { $0.schedule == nil && now.timeIntervalSince($0.at) > 600 }.prefix(8)
        if ended.count == 8, !ended.contains(where: { $0.isSummed && !$0.answer.isEmpty }) { bad.insert(.asks) }
        let running = strange.values.sorted { later($0.stamp, $1.stamp) }.prefix(2)
        if !files.fileExists(atPath: home + "/.claude/sessions") || !running.isEmpty && running.allSatisfy(\.isStrange) { bad.insert(.live) }
        // Threads that ran here a day after the app last wrote its pages mean that it writes them somewhere else.
        let ran = records.values.compactMap(\.record).filter(\.isThread).map(\.at).max() ?? .distantPast
        if !shelf.isFound || !shelf.isListed || shelf.broken > 1 || ran > shelf.wrote.addingTimeInterval(Self.day) { bad.insert(.pages) }
        blindSince = blindSince.filter { bad.contains($0.key) }.merging(bad.map { ($0, now) }) { old, _ in old }
        return Blind.allCases.filter { blindSince[$0].map { now.timeIntervalSince($0) >= Self.doubt } ?? false }
    }

    static let nameless = "Unnamed thread"

    static func chat(_ id: String, title: String, label: String, state: Talk.State = .done, at: Date = .distantPast, answer: String = "", project: String = "") -> Circle {
        Circle(main: Talk(id: "chat:" + id, key: "chat:" + id, title: title.isEmpty ? "Unnamed chat" : title, label: label, text: "", state: state, at: at, answer: answer, link: "claude://claude.ai/chat/" + id, kind: .chat),
               project: project, mark: "chat:" + id)
    }

    /// A thread that ran only in the cloud. All that is known about it is what the app keeps for its own list.
    private func remote(_ row: Shelf.Thread, project: String, isHandled: Bool, isRead: Bool, readAt: Date, now: Date, requests: [Request]) -> Talk {
        let age = now.timeIntervalSince(row.at), isFresh = now.timeIntervalSince(readAt) < Self.fresh
        var state = Talk.State.done, label = "Finished", text = row.topic, asked: Talk.State?
        if row.isWorking { state = .working; label = isFresh ? "Working" : "Was working " + Self.moment(readAt, now: now); text = "" }
        else if row.status == "resolved" { label = "Closed"; text = "" }
        else if row.status == "needs_input", !isHandled {
            text = row.ask.isEmpty ? row.topic : row.ask
            if age >= Self.patience { label = "Left open long ago" }
            // The app only says that it waits. Without words for what it waits for, there is nothing to call for.
            else if row.ask.isEmpty { state = .left; label = "Stopped, no known question" }
            else {
                let need = Self.need(row.ask)
                if need == .others { state = .left; label = "Waiting for something else" } else { asked = need == .act ? .chore : .question }
            }
        }
        var t = Talk(id: row.id, key: row.id, title: Self.plain(row.title.isEmpty ? Self.nameless : row.title), label: label, text: Self.plain(text), state: state, at: row.at, answer: row.last,
                    link: "claude://claude.ai/code/project/\(project)?thread=\(row.id)", kind: .thread, requests: requests)
        t.uses = row.uses
        if state == .working, !isFresh { t.asOf = readAt }
        if let asked { t.ask(asked, isLeft: age > Self.day && !row.isUnread) }
        else if state == .done || state == .left, row.isUnread, row.status != "resolved", !isRead, age < Self.week { t.markUnread() }
        else if isHandled, state == .done, row.status == "needs_input", age < Self.month { t.shut(Self.plain(row.ask.isEmpty ? row.topic : row.ask)) }
        return t
    }

    /// When something was: at 10:16, yesterday at 18:14, on Dec 22. A bare one goes after "as of".
    static func moment(_ d: Date, isBare: Bool = false, now: Date = Date()) -> String {
        let days = Calendar.current, p = days.dateComponents([.day, .month, .hour, .minute], from: d), clock = String(format: "%d:%02d", p.hour!, p.minute!)
        if days.isDate(d, inSameDayAs: now) { return (isBare ? "" : "at ") + clock }
        if let y = days.date(byAdding: .day, value: -1, to: now), days.isDate(d, inSameDayAs: y) { return "yesterday at " + clock }
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        return (isBare ? "" : "on ") + "\(months[(p.month! - 1) % 12]) \(p.day!)"
    }

    private static func order(_ a: Talk, _ b: Talk) -> Bool { (a.strongest.rawValue, b.at, a.id) < (b.strongest.rawValue, a.at, b.id) }

    /// Every session the app calls blocked, however old, with what we make of it. For checking the rules against real sessions.
    func audit() -> [(title: String, ask: String, verdict: String)] {
        readRecords().values.filter { $0.isBlocked && !$0.isArchived }.sorted { $0.at > $1.at }.map {
            let e = ending(of: $0)
            let isQuestion = e.isCard || $0.need == .answer || $0.need != .act && (e.asks || $0.asksUser)
            return ($0.title, $0.ask, e.isClosed ? "closed" : $0.need == .others && !e.asks ? "waits" : isQuestion ? "QUESTION" : "CHORE")
        }
    }

    // MARK: Question or not

    /// What the words of a need ask for: an answer, something to be done by hand, or nothing before something else happens.
    enum Need { case answer, act, others, unclear }
    private static var needs: [String: Need] = [:]
    static func need(_ s: String) -> Need {
        if let known = needs[s] { return known }
        if needs.count > 2000 { needs = [:] }
        let n: Need
        if s.contains(#/(?i)(^|\W)(when .{0,40}(arrives|finishes|is ready|is back)|waiting (for|on) (CI|GitHub))/#) { n = .others }
        else if s.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("?") { n = .answer }
        else if s.contains(#/(?i)log ?in|sign in|upload|submit|enable|install|top up|(^|\W)run (the|this|it)|paste|scan|restart|plug|connect|in the open tab|merge PR|merge it yourself/#) { n = .act }
        else if s.contains(#/(?i)approv/#) { n = .answer }
        else if s.contains(#/(?i)(^|\W)(send|share|attach|provide)(\W|$)/#) { n = .act }
        else if s.contains(#/(?i)\?|confirm|answer|decide|choose|pick|reply/#) { n = .answer }
        else { n = .unclear }
        needs[s] = n
        return n
    }

    /// The app says "blocked" about anything unfinished. A question is one of: the session asked one with a tool, or what it needs is an
    /// approval, an answer or a decision. When the words do not tell, it is one if the app saw a question or the last words hold a question mark.
    private func ending(of r: Record) -> Ending {
        if let e = endings[r.id], e.answer == r.answer { return e.ending }
        let e = autoreleasepool { lastTurn(r.transcript) }
        endings[r.id] = (r.answer, e)
        return e
    }

    private func lastTurn(_ transcript: String) -> Ending {
        var e = Ending()
        guard let file = openTranscript(transcript) else { return e }
        defer { try? file.close() }
        let size = (try? file.seekToEnd()) ?? 0, tail: UInt64 = 300_000
        try? file.seek(toOffset: size > tail ? size - tail : 0)
        guard let data = try? file.readToEnd() else { return e }
        var words = ""      // the last thing it said, in the session and in a project thread
        var posted = ""
        for line in data.split(separator: 10).dropFirst(size > tail ? 1 : 0) {
            guard let d = try? JSONSerialization.jsonObject(with: line) as? [String: Any], let type = d["type"] as? String, type == "user" || type == "assistant",
                  d["isSidechain"] as? Bool != true, d["isMeta"] as? Bool != true, let message = d["message"] as? [String: Any] else { continue }
            let parts = message["content"] as? [[String: Any]] ?? []
            if type == "user" {
                // A new message starts a new turn. Results of tools come as user lines too.
                if message["content"] is String || parts.contains(where: { $0["type"] as? String == "text" }) { e = Ending(); words = ""; posted = "" }
                continue
            }
            for p in parts {
                if let t = p["text"] as? String { words = t }
                guard let tool = (p["name"] as? String)?.components(separatedBy: "__").last, let input = p["input"] as? [String: Any] else { continue }
                switch tool {
                case "AskUserQuestion", "request_decision":
                    e.asks = true; e.isCard = true
                    e.question = (input["questions"] as? [[String: Any]])?.first?["question"] as? String ?? input["question"] as? String ?? e.question
                case "wrap_up": if let ask = input["ask"] as? String, !ask.isEmpty { e.asks = true; e.isCard = true; e.question = ask }
                case "post_message": posted = input["text"] as? String ?? ""
                case "set_thread_resolved": e.isClosed = input["resolved"] as? Bool ?? false
                default: break
                }
            }
        }
        for said in [words, posted] {
            guard let line = said.split(whereSeparator: \.isNewline).suffix(2).last(where: { $0.contains("?") }), let end = line.lastIndex(of: "?") else { continue }
            e.asks = true
            // Only the sentence that asks, out of its paragraph.
            let before = line[..<end], start = before.range(of: ". ", options: .backwards)?.upperBound ?? before.startIndex
            if e.question.isEmpty { e.question = String(line[start...end]) }
        }
        return e
    }

    private func openTranscript(_ id: String) -> FileHandle? {
        let root = home + "/.claude/projects/"
        guard !id.isEmpty else { return nil }
        for folder in (try? FileManager.default.contentsOfDirectory(atPath: root)) ?? [] {
            if let file = FileHandle(forReadingAtPath: "\(root)\(folder)/\(id).jsonl") { return file }
        }
        return nil
    }

    private static func plain(_ s: String) -> String {
        s.replacingOccurrences(of: "`", with: "").replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Files

    private static func stamp(_ path: String) -> timespec? {
        var st = stat()
        return stat(path, &st) == 0 ? st.st_mtimespec : nil
    }
    private static func same(_ a: timespec, _ b: timespec) -> Bool { a.tv_sec == b.tv_sec && a.tv_nsec == b.tv_nsec }
    private static func json(_ path: String) -> [String: Any]? {
        FileManager.default.contents(atPath: path).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }
    private static func date(_ v: Any?) -> Date? { (v as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) } }

    private func readLive() -> [String: Live] {
        let folder = home + "/.claude/sessions/"
        var seen: Set<String> = [], result: [String: Live] = [:]
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [] where name.hasSuffix(".json") {
            guard let stamp = Self.stamp(folder + name) else { continue }
            seen.insert(name)
            if strange[name].map({ !Self.same($0.stamp, stamp) }) ?? true {
                let d = Self.json(folder + name) ?? [:], isApps = d["entrypoint"] as? String == "claude-desktop"
                strange[name] = (stamp, d["pid"] as? Int == nil || (d["status"] as? String ?? "").isEmpty || isApps && d["hostSessionId"] as? String == nil)
            }
            if lives[name].map({ !Self.same($0.stamp, stamp) }) ?? true, let d = Self.json(folder + name), let host = d["hostSessionId"] as? String {
                lives[name] = (stamp, host, Live(status: d["status"] as? String ?? "", since: Self.date(d["statusUpdatedAt"]) ?? Date(), pid: pid_t(d["pid"] as? Int ?? 0)))
            }
            if let l = lives[name], l.live.pid > 0, kill(l.live.pid, 0) == 0 { result[l.host] = l.live }
        }
        lives = lives.filter { seen.contains($0.key) }
        strange = strange.filter { seen.contains($0.key) }
        return result
    }

    private func readRecords() -> [String: Record] {
        let files = FileManager.default, root = home + "/Library/Application Support/Claude/claude-code-sessions"
        var paths: Set<String> = []
        for a in (try? files.contentsOfDirectory(atPath: root)) ?? [] {
            for b in (try? files.contentsOfDirectory(atPath: root + "/" + a)) ?? [] {
                for f in (try? files.contentsOfDirectory(atPath: "\(root)/\(a)/\(b)")) ?? [] where f.hasPrefix("local_") && f.hasSuffix(".json") {
                    paths.insert("\(root)/\(a)/\(b)/\(f)")
                }
            }
        }
        for path in paths {
            guard let stamp = Self.stamp(path) else { continue }
            if let k = records[path], Self.same(k.stamp, stamp) { continue }
            let fresh = autoreleasepool { Self.json(path).flatMap(Self.record) }
            parsed += 1
            records[path] = (stamp, fresh ?? records[path]?.record, fresh.map { $0.at > .distantPast } ?? false)     // caught in the middle of a write: keep what we had
        }
        records = records.filter { paths.contains($0.key) }
        return Dictionary(records.values.compactMap { $0.record.map { ($0.id, $0) } }) { $0.at > $1.at ? $0 : $1 }
    }

    private static func record(_ d: [String: Any]) -> Record? {
        guard let id = d["sessionId"] as? String, let folder = d["cwd"] as? String else { return nil }
        var r = Record()
        r.id = id; r.folder = folder
        r.title = d["title"] as? String ?? ""
        r.transcript = d["cliSessionId"] as? String ?? ""
        r.uses = Pick(model: d["model"] as? String ?? "", effort: d["effort"] as? String ?? "")
        r.parent = (d["spawnedFrom"] as? [String: Any])?["sessionId"] as? String
        r.schedule = d["scheduledTaskId"] as? String
        r.at = date(d["lastActivityAt"]) ?? .distantPast
        r.seen = date(d["lastFocusedAt"]) ?? .distantPast
        r.isThread = d["remoteControlSpawn"] != nil
        r.isArchived = d["isArchived"] as? Bool ?? false
        r.answer = d["lastAssistantUuid"] as? String ?? ""
        r.unanswered = (d["unansweredAsk"] as? [String: Any])?["toolName"] as? String
        for p in d["prs"] as? [[String: Any]] ?? [] {
            guard let url = p["url"] as? String, let state = p["state"] as? String else { continue }
            guard state == "OPEN" else { r.closed.append(url); continue }
            r.requests.append(Request(url: url, number: p["prNumber"] as? Int ?? 0, repo: (p["repo"] as? String ?? "").components(separatedBy: "/").last ?? "", title: ""))
        }
        r.about = (d["postTurnSummary"] as? [String: Any])?["status_detail"] as? String ?? ""
        r.isSummed = (d["postTurnSummary"] as? [String: Any])?["status_category"] is String
        // The app sums up every turn. A summary of an earlier turn says nothing about now.
        if let s = d["postTurnSummary"] as? [String: Any], d["postTurnSummaryFor"] as? String == r.answer {
            r.ask = s["needs_action"] as? String ?? ""
            r.topic = s["status_detail"] as? String ?? ""
            r.isBlocked = s["status_category"] as? String == "blocked" && !r.ask.isEmpty
            r.asksUser = s["asks_user"] as? Bool ?? false
            r.need = need(r.ask)
        }
        return r
    }

    // MARK: Projects

    private func project(of r: Record) -> (key: String, name: String) {
        if r.isThread, let p = projects[r.transcript] { return (p.key, names[p.key]?.name ?? p.name) }
        let name = Self.folderName(r.folder, home: home)
        return ("folder:" + name, name)
    }

    /// A thread's transcript opens with the Claude project it belongs to, within its first megabyte.
    private func threadProject(_ transcript: String) -> (key: String, name: String, thread: String)? {
        guard let file = openTranscript(transcript) else { return nil }
        defer { try? file.close() }
        return autoreleasepool { () -> (key: String, name: String, thread: String)? in
            guard let data = try? file.read(upToCount: 1 << 20) else { return nil }
            let text = String(decoding: data, as: UTF8.self)
            guard let m = text.firstMatch(of: #/Project: \\*"([^"\\]+)\\*" \(id: `(chan_\w+)`/#) else { return nil }
            let thread = text.firstMatch(of: #/code\/project\/chan_\w+\?thread=(cmsg_\w+)/#).map { String($0.1) } ?? ""
            return (String(m.2), String(m.1), thread)
        }
    }

    static func folderName(_ folder: String, home: String) -> String {
        if folder.contains("/scratch-workspaces/") { return "General" }
        let start = folder.range(of: "/.claude/worktrees/").map { String(folder[..<$0.lowerBound]) } ?? folder
        if start == home { return "General" }
        let parts = start.split(separator: "/").map(String.init)
        return parts.last ?? "General"
    }
}
