import AppKit

/// Command line switches for checking the widget without touching the one on the desktop.
enum Diagnostics {
    static func run(_ arguments: [String]) -> Bool {
        func value(_ name: String) -> String? {
            guard let i = arguments.firstIndex(of: name), i + 1 < arguments.count else { return nil }
            return arguments[i + 1]
        }
        if arguments.contains("--dump") || value("--render") != nil {
            let s = live().1
            if arguments.contains("--dump") { dump(s) }
            if let path = value("--render") { render(s, closed: [], to: path) }
            return true
        }
        if let path = value("--details") {
            _ = NSApplication.shared
            let (collector, s) = live()
            for kind in Detail.Kind.allCases {
                let start = Date(), d = collector.detail(kind, s)
                print(kind, String(format: "%.1f ms", Date().timeIntervalSince(start) * 1000))
                for dark in [true, false] {
                    let view = DetailView(frame: NSRect(x: 0, y: 0, width: d.width, height: 100))
                    view.detail = d
                    renderPNG(view, height: view.neededHeight, dark: dark, to: "\(path)-\(kind.rawValue)-\(dark ? "dark" : "light").png")
                }
            }
            return true
        }
        if let path = value("--demo") { let d = demo(); render(d.0, closed: d.1, to: path); return true }
        if let id = value("--press") { press(id); return true }
        if let path = value("--talks") { talks(path); return true }
        if let path = value("--made") { _ = NSApplication.shared; pictures(path); return true }
        if arguments.contains("--talk-audit") { for a in TalkBook().audit() { print(a.verdict.padding(toLength: 12, withPad: " ", startingAt: 0), a.title.prefix(34), "|", a.ask.prefix(110)) }; return true }
        if arguments.contains("--talk-load") { talkLoad(); return true }
        if let i = arguments.firstIndex(of: "--talk-watch") { talkWatch(arguments.count > i + 1 ? Double(arguments[i + 1]) ?? 60 : 60); return true }
        if arguments.contains("--talk-rules") { talkRules(); return true }
        if arguments.contains("--rules") { rules(); return true }
        if arguments.contains("--model-rules") { modelRules(); return true }
        if arguments.contains("--pick-rules") { pickRules(); return true }
        if let path = value("--picks") { pickPictures(path); return true }
        if arguments.contains("--compose-rules") { composeRules(); return true }
        if let path = value("--compose") { composePictures(path); return true }
        if let words = value("--route") { route(words); return true }
        return false
    }

    /// Walks an invented session with a sub-session through every state, in a temporary folder.
    private static func talkRules() {
        let home = NSTemporaryDirectory() + "dofek-" + UUID().uuidString, files = FileManager.default
        let records = home + "/Library/Application Support/Claude/claude-code-sessions/a/b", live = home + "/.claude/sessions", words = home + "/.claude/projects/p"
        for f in [records, live, words] { try! files.createDirectory(atPath: f, withIntermediateDirectories: true) }
        defer { try? files.removeItem(atPath: home) }
        let now = Date(), ms = { (hours: Double) in now.timeIntervalSince1970 * 1000 - hours * 3_600_000 }
        func json(_ d: [String: Any]) -> Data { try! JSONSerialization.data(withJSONObject: d) }
        var shelf = Shelf()
        let book = TalkBook(home: home, shelf: { shelf })
        var turn = 0
        /// `need` is what the app wrote that it needs, `said` its last words, `tool` a tool it called at the end.
        func session(_ id: String, need: String = "", said: String = "Done.", tool: (String, [String: Any])? = nil, hours: Double = 5, seen: Double? = nil, stale: Bool = false, _ extra: [String: Any] = [:]) {
            turn += 1
            var d: [String: Any] = ["sessionId": id, "cwd": "/x/p", "title": id, "cliSessionId": id, "lastAssistantUuid": "\(turn)", "lastActivityAt": ms(hours),
                                    "postTurnSummary": ["status_category": need.isEmpty ? "completed" : "blocked", "needs_action": need, "status_detail": "topic"], "postTurnSummaryFor": stale ? "0" : "\(turn)"]
            if let seen { d["lastFocusedAt"] = ms(seen) }
            d.merge(extra) { $1 }
            try! json(d).write(to: URL(fileURLWithPath: "\(records)/local_\(id).json"))
            var parts: [[String: Any]] = [["type": "text", "text": said]]
            if let tool { parts.append(["type": "tool_use", "name": tool.0, "input": tool.1]) }
            let lines: [[String: Any]] = [["type": "user", "message": ["content": "go"]], ["type": "assistant", "message": ["content": [["type": "text", "text": "An old question?"]]]],
                                          ["type": "user", "message": ["content": "go on"]], ["type": "assistant", "message": ["content": parts]],
                                          ["type": "user", "message": ["content": [["type": "tool_result", "content": "ok"]]]]]
            try! Data(lines.map(json).joined(separator: [10])).write(to: URL(fileURLWithPath: "\(words)/\(id).jsonl"))
        }
        func status(_ s: String?) {
            let path = live + "/1.json"
            if let s { try! json(["pid": Int(getpid()), "hostSessionId": "kid", "status": s, "statusUpdatedAt": ms(0)]).write(to: URL(fileURLWithPath: path)) } else { try? files.removeItem(atPath: path) }
        }
        var failures = 0
        func expect(_ name: String, _ want: String, handled: [String: String] = [:], seen: [String: String] = [:]) {
            Thread.sleep(forTimeInterval: 0.01)
            func say(_ t: Talk) -> String { "\(t.isProject ? "PROJECT" : t.id):\(t.state)" + (t.isShut ? "+shut" : "") + (t.asOf == nil ? "" : "+old") + (t.requests.isEmpty ? "" : "+PR") + (t.children.isEmpty ? "" : "(" + t.children.map(say).joined(separator: " ") + ")") }
            let got = book.read(handled: handled, seen: seen, now: now).circles.map { say($0.main) }.joined(separator: " ")
            if got != want { failures += 1 }
            print(got == want ? "ok  " : "FAIL", name, "->", got.isEmpty ? "(nothing)" : got, got == want ? "" : "  wanted \(want)")
        }
        let kid: [String: Any] = ["spawnedFrom": ["sessionId": "top"]]
        session("top"); session("kid", kid); expect("both finished hours ago", "")
        session("kid", hours: 1, kid); expect("one finished an hour ago", "top:done(kid:done)")
        session("kid", need: "send the file", kid); expect("something is to be done", "top:done(kid:chore)")
        session("kid", need: "send the file", said: "Fine.\n\nWhich file?", kid); expect("something is to be done, and it ends with a question", "top:done(kid:chore)")
        session("kid", need: "the color", said: "Fine.\n\nWhich color?", kid); expect("the need says little, and it ends with a question", "top:done(kid:question)")
        session("kid", need: "When the file from Dana arrives, tell me", kid); expect("it waits for something else", "top:done(kid:left)")
        session("kid", need: "send the file", tool: ("mcp__x__wrap_up", ["ask": "Which?"]), kid); expect("it asks with a card", "top:done(kid:question)")
        session("kid", need: "send the file", tool: ("mcp__x__wrap_up", ["recap": "Done"]), kid); expect("a recap is not a question", "top:done(kid:chore)")
        session("kid", need: "Approve the wording", kid); expect("it needs an approval", "top:done(kid:question)")
        expect("marked as handled", "", handled: ["kid": "\(turn)"])
        session("kid", need: "Approve again", kid); expect("it asks again", "top:done(kid:question)", handled: ["kid": "\(turn - 1)"])
        session("kid", need: "Approve", tool: ("mcp__x__set_thread_resolved", ["resolved": true]), kid); expect("it closed itself", "")
        session("kid", need: "Approve", hours: 30, kid); expect("asked yesterday, never opened", "top:done(kid:question)")
        session("kid", need: "Approve", hours: 30, seen: 20, kid); expect("asked yesterday, seen and left", "top:done(kid:left)")
        session("kid", need: "Approve", hours: 5, seen: 4, kid); expect("asked today, seen", "top:done(kid:question)")
        session("kid", need: "Approve", hours: 80, kid); expect("more than three days ago", "")
        status("busy"); expect("it was answered and works", "top:done(kid:working)")
        status("permission"); expect("it stops in the middle to ask", "top:done(kid:question)")
        status("idle"); session("kid", need: "Approve", stale: true, kid); expect("the summary is of an earlier turn", "")
        status(nil); session("kid", kid); session("grandkid", need: "Approve", ["spawnedFrom": ["sessionId": "kid"]]); expect("a sub-session of a sub-session asks", "top:done(kid:done(grandkid:question))")
        session("grandkid", need: "Approve", ["spawnedFrom": ["sessionId": "kid"], "isArchived": true]); expect("archived", "")
        session("run1", hours: 30, ["scheduledTaskId": "t", "unansweredAsk": ["toolName": "Edit"]]); session("run2", ["scheduledTaskId": "t", "unansweredAsk": ["toolName": "Edit"]])
        expect("two runs of a daily task stopped on an approval", "run2:left")
        try? files.removeItem(atPath: records); try! files.createDirectory(atPath: records, withIntermediateDirectories: true)
        /// A session that Claude started for a thread of a project. The project and the thread are named at the head of its transcript.
        func threadSession(_ id: String, need: String = "", hours: Double, of thread: String = "") {
            session(id, need: need, hours: hours, ["remoteControlSpawn": ["ccrSessionId": "x"]])
            let path = "\(words)/\(id).jsonl", first = #"{"type":"system","content":"Project: \"Q\" (id: `chan_1`)"# + (thread.isEmpty ? "" : " https://claude.ai/code/project/chan_1?thread=\(thread)") + #""}"#
            try! (Data(first.utf8) + [10] + files.contents(atPath: path)!).write(to: URL(fileURLWithPath: path))
        }
        threadSession("t1", hours: 400); threadSession("t2", need: "Approve", hours: 3)
        expect("threads of one project, old ones too", "PROJECT:done(t2:question t1:done)")
        threadSession("t3", hours: 6, of: "cmsg_9"); threadSession("t4", hours: 2, of: "cmsg_9")
        expect("two sessions of one thread", "PROJECT:done(t2:question t4:done(t3:done) t1:done)")
        threadSession("t3", need: "Approve", hours: 6, of: "cmsg_9"); expect("the earlier one asked, and the thread went on", "PROJECT:done(t2:question t4:done(t3:done) t1:done)")
        session("code", need: "the size", said: "Which one?"); expect("projects first, then Claude Code", "PROJECT:done(t2:question t4:done(t3:done) t1:done) code:question")

        // What the app's own lists add.
        for f in [records, words] { try! files.removeItem(atPath: f); try! files.createDirectory(atPath: f, withIntermediateDirectories: true) }
        func cloud(_ id: String, _ status: String, ask: String = "", unread: Bool = false, hours: Double = 5, working: Bool = false, _ requests: [Request] = []) -> Shelf.Thread {
            Shelf.Thread(id: id, title: id, status: status, ask: ask, topic: "topic", last: "x", isUnread: unread, isWorking: working, at: now.addingTimeInterval(-hours * 3600), requests: requests)
        }
        func page(_ threads: [Shelf.Thread], unread: Bool = false) {
            shelf.channels = ["chan_1": Shelf.Channel(name: "Q", isUnread: unread, last: "y", at: now.addingTimeInterval(-3600))]
            shelf.projects = ["chan_1": Shelf.Project(id: "chan_1", readAt: now, threads: threads)]
        }
        let pull = Request(url: "https://github.com/a/b/pull/1", number: 1, repo: "b", title: "t")
        page([cloud("c1", "needs_input", ask: "Approve"), cloud("c2", "idle"), cloud("c3", "archived"), cloud("c4", "resolved", unread: true)]); expect("cloud threads: one asks, an archived one is gone", "PROJECT:done(c1:question c2:done c4:done)")
        page([cloud("c1", "needs_input", ask: "send the file")]); expect("a cloud thread waits for something to be done", "PROJECT:done(c1:chore)")
        page([cloud("c1", "needs_input")]); expect("it waits, and nobody knows for what", "PROJECT:done(c1:left)")
        page([cloud("c1", "needs_input", unread: true)]); expect("the same, and it was not read", "PROJECT:done(c1:unread)")
        expect("and once it was closed here", "PROJECT:done(c1:done+shut)", handled: ["c1": "x"])
        page([cloud("c1", "needs_input", ask: "when the file arrives, tell me")]); expect("it waits for something else", "PROJECT:done(c1:left)")
        page([cloud("c1", "needs_input", ask: "Approve", hours: 30)]); expect("asked yesterday and was read", "PROJECT:done(c1:left)")
        page([cloud("c1", "needs_input", ask: "Approve", unread: true, hours: 30)]); expect("asked yesterday and was not read", "PROJECT:done(c1:question)")
        page([cloud("c1", "needs_input", ask: "send the file", unread: true)]); expect("unread, and something is to be done", "PROJECT:done(c1:chore)")
        expect("and still after it was opened from the strip", "PROJECT:done(c1:chore)", seen: ["c1": "x"])
        page([cloud("c1", "needs_input", ask: "Approve")]); expect("a question that was opened still waits", "PROJECT:done(c1:question)", seen: ["c1": "x"])
        page([cloud("c1", "idle", unread: true), cloud("c2", "idle", working: true)]); expect("one unread, one works", "PROJECT:done(c1:unread c2:working)")
        expect("the unread one was handled", "PROJECT:done(c2:working c1:done)", handled: ["c1": "x"])
        page([cloud("c1", "idle")], unread: true); expect("unread in the project's own chat", "PROJECT:unread(c1:done)")
        page([cloud("c1", "idle", [pull])]); expect("an open pull request", "PROJECT:done(c1:done+PR)")
        shelf.projects["chan_1"]!.closed = [pull.url]; expect("which was merged, as another list says", "PROJECT:done(c1:done)")
        shelf.channels = ["chan_2": Shelf.Channel()]; expect("a project that is archived in the app", "")
        threadSession("t5", hours: 5, of: "cmsg_5"); page([cloud("cmsg_5", "idle")]); shelf.unread = ["t5"]
        expect("a thread that was opened since its last message", "PROJECT:done(t5:done)")
        shelf.projects["chan_1"]!.readAt = now.addingTimeInterval(-6 * 3600); expect("a message that came after the project was last opened", "PROJECT:done+old(t5:unread)")
        page([cloud("cmsg_5", "archived")]); expect("the thread was archived", "")
        try! files.removeItem(atPath: records + "/local_t5.json")
        // What the app knows of threads in the cloud is as old as its last visit to the project.
        func visited(_ ago: Double, active: Double) { shelf.projects["chan_1"]!.readAt = now.addingTimeInterval(-ago * 60); shelf.channels["chan_1"]!.at = now.addingTimeInterval(-active * 60) }
        page([cloud("c1", "working", working: true)]); visited(1, active: 2); expect("a cloud thread works, by a list that was just read", "PROJECT:done(c1:working)")
        visited(10, active: 12); expect("the same list ten minutes later", "PROJECT:done(c1:working+old)")
        visited(10, active: 3); expect("and something happened in the project since", "PROJECT:done+old(c1:working+old)")
        page([cloud("c1", "idle")]); visited(10, active: 3); expect("nothing worked, and something happened since", "PROJECT:done+old(c1:done)")
        visited(10, active: 9.5); expect("it happened while the list was read", "PROJECT:done(c1:done)")
        page([cloud("c1", "needs_input", ask: "to approve")]); visited(10, active: 3); expect("a question from an old list still asks", "PROJECT:done+old(c1:question)")
        threadSession("t6", hours: 0.05, of: "cmsg_6"); page([cloud("c1", "idle"), cloud("cmsg_6", "working", working: true)]); visited(10, active: 3.2); expect("a thread on this Mac did it, and finished", "PROJECT:done(t6:done c1:done)")
        visited(10, active: 0.5); expect("and something else happened after it", "PROJECT:done+old(t6:done c1:done)")
        try! json(["pid": Int(getpid()), "hostSessionId": "t6", "status": "busy", "statusUpdatedAt": ms(0.1)]).write(to: URL(fileURLWithPath: live + "/1.json")); expect("a thread on this Mac works now", "PROJECT:done(t6:working c1:done)")
        status(nil); try! files.removeItem(atPath: records + "/local_t6.json")
        for (words, d) in [("at 9:05", DateComponents(day: 30, hour: 9, minute: 5)), ("yesterday at 18:14", DateComponents(day: 29, hour: 18, minute: 14)), ("on Dec 22", DateComponents(day: 22, hour: 8))] {
            var d = d, noon = DateComponents(year: 2026, month: 12, day: 30, hour: 12); d.year = 2026; d.month = 12; noon.minute = 0
            let got = TalkBook.moment(Calendar.current.date(from: d)!, now: Calendar.current.date(from: noon)!)
            if got != words { failures += 1 }; print(got == words ? "ok  " : "FAIL", "a moment in words ->", got, got == words ? "" : "  wanted \(words)")
        }
        shelf = Shelf()
        session("s"); shelf.unread = ["s"]; expect("a Claude Code session with a blue dot", "s:unread")
        expect("handled", "", handled: ["s": "\(turn)"])
        expect("opened from the strip", "", seen: ["s": "\(turn)"])
        expect("a new message since it was opened", "s:unread", seen: ["s": "\(turn - 1)"])
        shelf.unread = []; session("s", ["prs": [["url": pull.url, "state": "OPEN", "prNumber": 1, "repo": "a/b"]]]); expect("a finished session with an open pull request", "s:done+PR")
        session("s", ["prs": [["url": pull.url, "state": "MERGED", "prNumber": 1, "repo": "a/b"]]]); expect("merged", "")
        // What was closed here and still waits in Claude.
        func shut(_ name: String, _ want: [String], handled: [String: String]) {
            Thread.sleep(forTimeInterval: 0.01)
            let r = book.read(handled: handled, now: now), desk = Desk(from: UserDefaults(suiteName: "dofek-none")!, saves: false), beads = desk.dress(r)
            let got = Queue(beads, gone: desk.shut(r, but: beads)).shut.map { $0.bead.key + ":" + $0.bead.talk.text }
            if got != want { failures += 1 }
            print(got == want ? "ok  " : "FAIL", name, "->", got, got == want ? "" : "  wanted \(want)")
        }
        shelf = Shelf()
        session("s", need: "Approve"); shut("closed here, and has no circle any more", ["s:Approve"], handled: ["s": "\(turn)"])
        shut("not closed", [], handled: [:]); shut("an earlier question was closed", [], handled: ["s": "\(turn - 1)"])
        session("s", need: "Approve", hours: 24 * 9); shut("closed here nine days ago", ["s:Approve"], handled: ["s": "\(turn)"])
        session("s", need: "Approve", tool: ("mcp__x__set_thread_resolved", ["resolved": true])); shut("and it closed itself since", [], handled: ["s": "\(turn)"])
        session("s", need: "Approve", ["isArchived": true]); shut("archived in Claude", [], handled: ["s": "\(turn)"])
        session("s", hours: 5); shut("it only finished", [], handled: ["s": "\(turn)"])
        try! files.removeItem(atPath: records); try! files.createDirectory(atPath: records, withIntermediateDirectories: true)
        page([cloud("c1", "resolved", ask: "Approve")]); shut("a cloud thread that was resolved", [], handled: ["c1": "x"])
        shelf = Shelf()

        // Files that changed their form must not look like a quiet day.
        func sight(_ name: String, _ want: [Blind]) {
            Thread.sleep(forTimeInterval: 0.01)
            let soon = book.read(handled: [:], now: now).blind, late = book.read(handled: [:], now: now.addingTimeInterval(TalkBook.doubt)).blind
            let isRight = soon.isEmpty && late == want
            if !isRight { failures += 1 }
            print(isRight ? "ok  " : "FAIL", name, "->", late, isRight ? "" : "  wanted \(want), at once \(soon)")
            _ = { shelf.isFound = true; shelf.isListed = true; shelf.wrote = now; shelf.broken = 0 }()
            for f in [records, live] { try! files.removeItem(atPath: f); try! files.createDirectory(atPath: f, withIntermediateDirectories: true) }
            _ = book.read(handled: [:], now: now)
        }
        func raw(_ path: String, _ d: [String: Any]) { try! json(d).write(to: URL(fileURLWithPath: path)) }
        shelf.isFound = true; shelf.isListed = true; shelf.wrote = now
        for i in 0..<9 { session("q\(i)") }; status("idle"); sight("everything can be read", [])
        sight("nothing was ever written", [])
        for i in 0..<9 { session("q\(i)") }; for i in 0..<3 { Thread.sleep(forTimeInterval: 0.01); raw("\(records)/local_q\(i).json", ["id": "q\(i)", "folder": "/x"]) }; sight("session files with other names inside", [.sessions])
        for i in 0..<9 { session("q\(i)") }; Thread.sleep(forTimeInterval: 0.01); try! Data("{".utf8).write(to: URL(fileURLWithPath: "\(records)/local_q1.json")); sight("one broken file is no alarm", [])
        for i in 0..<9 { session("q\(i)", ["postTurnSummary": NSNull()]) }; sight("no session says what it needs", [.asks])
        for i in 0..<9 { session("q\(i)", i < 8 ? ["postTurnSummary": NSNull()] : [:]) }; sight("one that does is enough", [])
        raw(live + "/1.json", ["process": 7, "state": "busy"]); session("q"); sight("running sessions with other names inside", [.live])
        shelf.isFound = false; sight("the pages are gone", [.pages])
        shelf.isListed = false; sight("the list of projects cannot be read", [.pages])
        shelf.broken = 1; sight("one page that cannot be read is no alarm", [])
        shelf.broken = 4; sight("many pages cannot be read", [.pages])
        shelf.wrote = now.addingTimeInterval(-3 * 86_400); session("t", ["remoteControlSpawn": ["ccrSessionId": "x"]]); sight("the pages stopped changing", [.pages])
        let missing = Logo.all.filter { NSImage(systemSymbolName: $0, accessibilityDescription: nil) == nil || NSImage(systemSymbolName: Logo.full($0), accessibilityDescription: nil) == nil }
        if !missing.isEmpty { failures += 1 }
        print(missing.isEmpty ? "ok   every symbol exists" : "FAIL no such symbols: \(missing)")
        print(failures == 0 ? "all passed" : "\(failures) FAILED")
    }

    /// The prompt panel, on invented circles and with invented answers. Opens nothing.
    private static func composeRules() {
        _ = NSApplication.shared
        var failures = 0
        func expect(_ name: String, _ ok: Bool) { if !ok { failures += 1 }; print(ok ? "ok  " : "FAIL", name) }
        func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
        func title(_ s: ComposePanel.Stage) -> String { switch s { case .empty: return "empty"; case .asking: return "asking"; case .chosen(let t, let why): return "\(t.title) | \(why)"; case .opened(let t, let p): return "opened \(t.title) \(p ? "pasted" : "ready")" } }
        func place(_ key: String, _ inside: String? = nil) -> Target { Target(kind: .place, key: key, title: key, note: "", about: "", link: "claude://claude.ai/code/project/\(key)", symbol: "star", tint: "red", inside: inside) }

        let hard = "What is the difference between a+b&c=d#1? 100% \u{1F600}\nUne deuxième ligne"
        func back(_ t: Target) -> String? { t.delivery(hard).url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems?.first { $0.name == "q" }?.value }
        expect("a new chat gets every sign as it was written", back(.chat) == hard && Target.chat.delivery(hard).paste == nil && Target.chat.delivery(hard).url!.absoluteString.hasPrefix("claude://claude.ai/new?q="))
        expect("and so does a new session of Claude Code", back(.code) == hard && Target.code.delivery(hard).url!.absoluteString.hasPrefix("claude://code/new?q="))
        let there = place("p").delivery(hard)
        expect("something that exists is opened by its own link, and the words are pasted", there.url?.absoluteString == "claude://claude.ai/code/project/p" && there.paste == hard)
        let long = String(repeating: "é", count: Target.longest + 1), far = Target.chat.delivery(long)
        expect("words that are too long for a link are pasted", far.url?.absoluteString == "claude://claude.ai/new" && far.paste == long)

        let beads = invented(), all = Target.places(beads.map { b in b })
        expect("without a link there is no place", all.isEmpty)
        let two = [place("a"), place("b", "a")]
        for (reply, want) in [("2", Router.Answer.place(two[1])), (" 1.\n", .place(two[0])), ("0", .nowhere), ("7", .failed), ("no idea", .failed), ("", .failed)] { expect("the reply \(reply.debugDescription)", Router.parse(reply, two) == want) }
        expect("a line break in a name does not add a line to the list", Router.question("x", [Target(kind: .place, key: "k", title: "a\n9. b", note: "n", about: "", link: "l", symbol: "", tint: "")]).contains("1. a 9. b (n)"))

        let p = ComposePanel(); var calls = 0, answer = Router.Answer.place(two[1]), sent: [String] = [], held: ((Router.Answer) -> Void)?, holds = false
        p.route = { _, _, done in calls += 1; if holds { held = done } else { done(answer) } }
        p.send = { sent.append($0.title + ": " + $1) }
        p.enter(); expect("nothing written: nothing happens", p.stage == .empty && calls == 0)
        p.write("Check the"); p.write("Check the stock of"); wait(0.4); expect("while writing there is no question", calls == 0)
        wait(1.2); expect("a rest in the writing brings a suggestion: \(title(p.stage))", calls == 1 && title(p.stage) == "b | Suggested" && sent.isEmpty)
        p.write("Check the stock of today"); wait(1.5); expect("a few more words do not ask again", calls == 1)
        p.write("Check the stock of today and make a list of everything that is missing for next week"); wait(1.5); expect("many more words do", calls == 2)
        p.pick(.code); p.write("Something else entirely that has nothing to do with anything"); wait(1.5); expect("a choice by hand stays: \(title(p.stage))", calls == 2 && title(p.stage) == "New Claude Code session | Your choice")
        p.enter(); expect("Enter opens it: \(title(p.stage))", sent == ["New Claude Code session: Something else entirely that has nothing to do with anything"] && title(p.stage).hasSuffix("ready") && p.words.isEmpty)
        p.enter(); expect("a second Enter does not open it again", sent.count == 1)
        answer = .nowhere; p.write("How much is 17 times 23"); p.enter(); expect("Enter before the rest asks at once, and opens nothing: \(title(p.stage))", calls == 3 && sent.count == 1 && title(p.stage) == "New chat | Fits nothing that exists")
        wait(1.5); expect("and does not ask twice", calls == 3)
        p.write(""); expect("without words there is no place", p.stage == .empty)
        answer = .failed; p.write("Something new"); p.enter(); expect("no answer: \(title(p.stage))", title(p.stage) == "New chat | Could not choose a place")
        p.write(""); holds = true; p.write("Another new thing"); p.enter(); p.enter(); expect("Enter while it chooses opens nothing", p.stage == .asking && sent.count == 1)
        p.pick(.chat); held?(.place(two[0])); expect("a late answer does not replace a choice", title(p.stage) == "New chat | Your choice")
        p.write(""); p.write("And one more"); p.enter(); p.close(); expect("closing keeps the words", p.words == "And one more" && p.stage == .empty)
        // The editing keys, on a pasteboard that is put back as it was.
        let board = NSPasteboard.general, kept = (board.pasteboardItems ?? []).map { old -> NSPasteboardItem in let n = NSPasteboardItem(); for t in old.types { if let d = old.data(forType: t) { n.setData(d, forType: t) } }; return n }
        func key(_ code: UInt16) { _ = p.window.performKeyEquivalent(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: p.window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!) }
        p.focus(); p.write("one"); key(0); key(8); p.write(""); key(9); key(9); expect("select all, copy and paste work: \(p.words)", p.words == "oneone")
        board.clearContents(); if !kept.isEmpty { board.writeObjects(kept) }
        let menu = p.menu([place("p1"), place("t1", "p1"), place("t2", "p1"), place("s1")])
        expect("the menu holds a project with its threads", menu.items.map(\.title) == ["p1", "s1"] && menu.items[0].submenu?.items.filter { !$0.isSeparatorItem }.map(\.title) == ["The project itself", "t1", "t2"])
        print(failures == 0 ? "all passed" : "\(failures) FAILED")
    }
    private static func composePictures(_ path: String) {
        _ = NSApplication.shared
        let shop = Target(kind: .place, key: "p", title: "Mac upkeep", note: "Project", about: "", link: "x", symbol: "laptopcomputer", tint: "olive")
        for dark in [true, false] {
            func shot(_ name: String, _ words: String, _ act: (ComposePanel) -> Void = { _ in }) {
                let p = ComposePanel(); p.route = { _, _, _ in }; p.write(words); act(p)
                renderPNG(p.body, height: p.body.frame.height, dark: dark, to: "\(path)-\(name)-\(dark ? "dark" : "light").png")
            }
            shot("empty", "")
            shot("asking", "Find out why iCloud is full again") { $0.enter() }
            shot("chosen", "Find out why iCloud is full again") { $0.route = { _, _, done in done(.place(shop)) }; $0.enter() }
            shot("general", "How long is the flight to Tokyo, and what is worth seeing there in three days? I am going in January, and I also want one day outside the city") { $0.route = { _, _, done in done(.nowhere) }; $0.enter() }
            shot("opened", "Find out why iCloud is full again") { $0.pick(shop); $0.enter() }
        }
    }
    /// Asks the real model about the real places. Opens nothing.
    private static func route(_ words: String) {
        _ = NSApplication.shared
        func marks(_ k: String) -> [String: String] { UserDefaults.standard.dictionary(forKey: k) as? [String: String] ?? [:] }
        let book = TalkBook(), places = Target.places(Desk(saves: false).dress(book.read(handled: marks("talksDone"), seen: marks("talksSeen"))))
        print(places.count, "places,", Router.question(words, places).count, "characters, command:", Router.command ?? "none")
        for w in words.components(separatedBy: "|") {
            let start = Date(), router = Router(); var isDone = false
            router.ask(w, places) { a in
                var said = "\(a)"; if case .place(let t) = a { said = t.title + " (" + t.note + ")" }
                print(String(format: "%.1f s", Date().timeIntervalSince(start)), "|", w, "->", said); isDone = true
            }
            while !isDone { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        }
    }

    /// Prints the sessions as they are now and draws the strip and every card.
    private static func talks(_ path: String) {
        _ = NSApplication.shared
        let book = TalkBook()
        func marks(_ k: String) -> [String: String] { UserDefaults.standard.dictionary(forKey: k) as? [String: String] ?? [:] }
        func timed(_ name: String) -> Reading {
            let start = Date(), before = book.parsed, c = book.read(handled: marks("talksDone"), seen: marks("talksSeen"))
            print(name, String(format: "%.1f ms,", Date().timeIntervalSince(start) * 1000), book.parsed - before, "files parsed")
            return c
        }
        _ = timed("first read:")
        let reading = timed("next read:"), desk = Desk(saves: false), beads = desk.dress(reading)
        let blind = book.read(handled: marks("talksDone"), seen: marks("talksSeen"), now: Date().addingTimeInterval(TalkBook.doubt + 5)).blind
        print("cannot be read:", blind.isEmpty ? "nothing" : "\(blind)")
        print("closed here, open in Claude:"); for e in Queue(beads, gone: desk.shut(reading, but: beads)).shut { print("-", e.bead.talk.text, "|", e.bead.title, "|", e.home.title) }
        func say(_ t: Talk, _ depth: Int) {
            print(String(repeating: "    ", count: depth) + "- \(t.state) | \(t.title) | \(t.label) | \(t.text) | \(t.link)")
            for c in t.children { say(c, depth + 1) }
        }
        for b in beads { print("\n[\(b.project)] \(b.symbol) \(b.tint) \(b.state)"); say(b.talk, 0) }
        print("\nto add by hand:")
        for c in AddPanel.choices(reading, desk, shown: beads) { print("- \(c.title) | \(c.note)") }
        picture(beads, path, gone: desk.shut(reading, but: beads))
        let adder = AddPanel(), editor = LookPanel()
        adder.fill(AddPanel.choices(reading, desk, shown: beads))
        if let b = beads.first { editor.fill(b) }
        for dark in [true, false] {
            for (name, p) in [("add", adder), ("editor", editor)] as [(String, ToolPanel)] { renderPNG(p.body, height: p.body.frame.height, dark: dark, to: "\(path)-\(name)-\(dark ? "dark" : "light").png") }
        }
    }

    /// Invented circles that show every mark, alone and together.
    static func invented() -> [Bead] {
        let now = Date(), pull = Request(url: "x", number: 12, repo: "site", title: "")
        func t(_ id: String, _ title: String, _ state: Talk.State, _ label: String, _ text: String = "", ago: Double = 0.4, kind: Talk.Kind = .thread, requests: [Request] = [], asked: Talk.State? = nil, asOf: Date? = nil, _ children: [Talk] = []) -> Talk {
            Talk(id: id, key: id, title: title, label: label, text: text, state: state, at: now.addingTimeInterval(-ago * 3600), answer: "a", children: children, link: "", kind: kind, requests: requests, asked: asked, asOf: asOf)
        }
        func bead(_ t: Talk, _ looks: [(String, String)], code: Bool = false) -> Bead {
            var i = 0
            func make(_ t: Talk) -> Bead { let l = looks[i % looks.count]; i += 1; return Bead(talk: t, project: t.title, title: t.title, symbol: l.0, tint: l.1, parent: nil, isCode: code, below: t.children.map(make)) }
            return make(t)
        }
        let looks = [("bag", "orange"), ("megaphone", "violet"), ("photo", "aqua"), ("envelope", "pink"), ("creditcard", "indigo"), ("map", "olive"), ("bell", "red"), ("doc.text", "brown")]
        return [
            bead(t("p1", "Online store", .done, "", kind: .project, [
                t("a", "Product page", .question, "A question for you", "Which headline goes above the photo, the short one or the one with the price?", [t("a1", "Copy review", .done, "Finished", ago: 2), t("a2", "Mobile screenshots", .working, "Working for 12 min")]),
                t("h", "Payment account", .chore, "A task for you", "Sign in to the payment site and upload the new logo", ago: 1.2),
                t("i", "Product photos", .left, "Stopped, no known question", ago: 0.9), t("j", "Button color", .left, "A question you left", "Blue or green?", ago: 40, asked: .question),
                t("b", "Holiday newsletter", .unread, "Unread message", "The draft is ready, with 3 subject lines", ago: 3), t("c", "Card payments", .working, "Working for 1 hour"),
                t("d", "Site map", .done, "Finished", ago: 6, requests: [pull]), t("e", "Reminders", .done, "Finished", ago: 30), t("f", "Terms of sale", .done, "Finished", ago: 50), t("g", "Logo", .done, "Finished", ago: 70)]), looks),
            bead(t("p2", "Biology course", .unread, "Unread message", "The project has a message you did not read", kind: .project), [("graduationcap", "indigo")]),
            bead(t("p3", "Mac upkeep", .working, "Working", kind: .project), [("laptopcomputer", "olive")]),
            bead(t("p4", "Website", .done, "", kind: .project, asOf: now.addingTimeInterval(-900), [
                t("o1", "Payment security", .working, "Was working " + TalkBook.moment(now.addingTimeInterval(-900)), asOf: now.addingTimeInterval(-900)), t("o2", "Mobile menu", .working, "Working for 4 min"), t("o3", "Photos", .done, "Finished", ago: 3)]), [("globe", "aqua"), ("creditcard", "indigo"), ("map", "orange"), ("photo", "pink")]),
            bead(t("p5", "Cookbook", .done, "", kind: .project, asOf: now.addingTimeInterval(-86_400), [t("o4", "Table of contents", .done, "Finished", ago: 30)]), [("fork.knife", "brown"), ("doc.text", "violet")]),
            bead(t("s1", "Personal site", .done, "Finished", kind: .session, requests: [pull]), [("chevron.left.forwardslash.chevron.right", "aqua")], code: true),
            bead(t("s2", "Test lab", .left, "Waiting for something else", "It can go on when the file arrives", kind: .session), [("flask", "magenta")], code: true),
        ]
    }

    /// Draws the strip with the card of one circle, as they stand on the screen, over a plain background: a picture has no glass.
    static func scene(_ beads: [Bead], waiting: Queue? = nil, unfold: String? = nil, open i: Int, side: Side, isEditing: Bool, scale: CGFloat = 1, dark: Bool, picks: Picks? = nil, hover: String? = nil, to path: String) {
        final class Lines: InkView {
            var paths: [CGPath] = [], boxes: [(NSRect, CGFloat)] = [], isUnder = false
            override func draw(_ dirtyRect: NSRect) {
                if isUnder { for (r, radius) in boxes { fill(r, radius, adaptive(0xF4F4F6, 0x38383C)) }; return }
                guard let c = NSGraphicsContext.current?.cgContext else { return }
                let all = CGMutablePath(); paths.forEach { all.addPath($0) }
                c.addPath(all); c.setLineWidth(1.5); c.setLineCap(.round); c.setStrokeColor(Ink.wire.withAlphaComponent(0.34).cgColor); c.strokePath()
            }
        }
        let area = NSRect(x: 0, y: 0, width: 520, height: 760), strip = StripView(frame: .zero), tree = TreeView(frame: NSRect(x: 0, y: 0, width: TreeView.width, height: 100))
        strip.side = side; strip.isLying = side == .top; strip.isEditing = isEditing; strip.beads = beads; strip.queue = (waiting ?? Queue(beads)).mark; strip.opened = i; strip.scale = scale
        let n = strip.needed
        strip.frame = NSRect(x: side == .right ? area.maxX - 4 - n.width : side == .left ? 4 : area.midX - n.width / 2 - 40, y: side == .top ? area.maxY - 4 - n.height : area.midY - n.height / 2 + 60, width: n.width, height: n.height)
        let r = strip.rect(i).applying(CGAffineTransform(scaleX: scale, y: scale)), root = NSRect(x: strip.frame.minX + r.minX, y: strip.frame.maxY - r.maxY, width: r.width, height: r.height)
        if let picks { tree.pickFor = { Picks.fits($0) ? picks.own($0) : nil } }
        tree.isEditing = isEditing; tree.show(i < 0 ? .queue(waiting ?? Queue(beads)) : .tree(beads[i])); if let unfold { tree.unfold(unfold) }
        let p = TreePanel.place(tree, from: root, strip: strip.frame, side: side, in: area)
        tree.frame = p.card
        if let hover { tree.hover(hover) }
        let page = NSView(frame: area), under = Lines(frame: area), over = Lines(frame: p.window)
        func box(_ r: NSRect) -> NSRect { NSRect(x: r.minX, y: area.maxY - r.maxY, width: r.width, height: r.height) }
        under.isUnder = true; under.boxes = [(box(p.card), 24), (box(strip.frame), 30)]; over.paths = p.wires
        under.boxes[1].1 = min(strip.frame.width, strip.frame.height) / 2
        for v in [under, strip, tree, over] { page.addSubview(v) }
        renderPNG(page, height: area.height, dark: dark, to: path)
    }
    /// The strip and its cards with invented sessions only, so these pictures can be shown to anyone.
    private static func pictures(_ path: String) {
        let made = invented()
        for dark in [true, false] {
            let look = dark ? "dark" : "light"
            for side in Side.allCases { scene(made, open: -1, side: side, isEditing: false, dark: dark, to: "\(path)-made-queue-\(side)-\(look).png"); scene(made, open: 0, side: side, isEditing: false, dark: dark, to: "\(path)-made-\(side)-\(look).png") }
            scene(made, open: 0, side: .right, isEditing: true, dark: dark, to: "\(path)-made-edit-\(look).png")
            for (name, scale) in [("small", 0.7), ("large", 1.8)] { scene(made, open: 0, side: .right, isEditing: false, scale: scale, dark: dark, to: "\(path)-made-\(name)-\(look).png") }
            scene(made, open: 1, side: .right, isEditing: false, dark: dark, to: "\(path)-made-single-\(look).png")
            for (name, blind) in [("one", [Blind.pages]), ("all", Blind.allCases)] { scene(made, waiting: Queue(name == "all" ? [] : made, blind: blind, version: "20.4000.1"), open: -1, side: .top, isEditing: false, dark: dark, to: "\(path)-made-blind-\(name)-\(look).png") }
        }
    }
    /// The same for the sessions as they are. These show real names.
    private static func picture(_ beads: [Bead], _ path: String, gone: [Bead] = []) {
        for dark in [true, false] {
            let look = dark ? "dark" : "light"
            scene(beads, waiting: Queue(beads, gone: gone), open: -1, side: .right, isEditing: false, dark: dark, to: "\(path)-real-queue-\(look).png")
            scene(beads, waiting: Queue(beads, gone: gone), unfold: "shut", open: -1, side: .top, isEditing: false, dark: dark, to: "\(path)-real-shut-\(look).png")
            for (i, b) in beads.enumerated() where !b.below.isEmpty { scene(beads, open: i, side: .right, isEditing: false, dark: dark, to: "\(path)-real\(i)-\(look).png") }
        }
    }

    /// What reading the sessions costs by itself, the way the strip does it, for a minute.
    private static func talkLoad() {
        func used() -> Double { var r = rusage(); getrusage(RUSAGE_SELF, &r); return Double(r.ru_utime.tv_sec + r.ru_stime.tv_sec) + Double(r.ru_utime.tv_usec + r.ru_stime.tv_usec) / 1e6 }
        let book = TalkBook()
        _ = book.read(handled: [:])
        let first = used(), files = book.parsed
        for _ in 0..<20 { Thread.sleep(forTimeInterval: 3); autoreleasepool { _ = book.update(handled: [:], seen: [:]) } }
        print(String(format: "first read %.2f s of processor time, then %.3f s in a minute (%.2f%% of one core), %d files read again", first, used() - first, (used() - first) / 0.6, book.parsed - files))
    }

    /// Prints every change in what the Claude app wrote down, a second after it was written, and what following it costs.
    private static func talkWatch(_ seconds: Double) {
        func used() -> Double { var r = rusage(); getrusage(RUSAGE_SELF, &r); return Double(r.ru_utime.tv_sec + r.ru_stime.tv_sec) + Double(r.ru_utime.tv_usec + r.ru_stime.tv_usec) / 1e6 }
        func flat(_ s: Shelf) -> [String: String] {
            var d: [String: String] = [:]
            for (k, c) in s.channels { d["project " + c.name] = "unread \(c.isUnread), last \(c.last)"; d["name " + k] = c.name }
            for p in s.projects.values { for t in p.threads { d["thread \(t.title) \(t.id.suffix(6))"] = "\(t.status), unread \(t.isUnread), working \(t.isWorking), last \(t.last)" } }
            for p in s.projects.values { d["page \(s.channels[p.id]?.name ?? p.id)"] = "read at \(p.readAt.formatted(date: .omitted, time: .standard))" }
            for c in s.chats { d["chat " + c.title] = "unread \(c.isUnread), last \(c.last)" }
            for id in s.unread { d["blue " + id] = "yes" }
            return d
        }
        let vault = Vault(home: NSHomeDirectory())
        var was = flat(vault.read()), first = used(), n = 0
        print(String(format: "first read %.2f s of processor time", first)); first = used()
        while Double(n) < seconds {
            Thread.sleep(forTimeInterval: 1); n += 1
            let now = autoreleasepool { flat(vault.read()) }
            for k in Set(was.keys).union(now.keys).sorted() where was[k] != now[k] { print(Date().formatted(date: .omitted, time: .standard), k, "|", was[k] ?? "-", "=>", now[k] ?? "-") }
            was = now; fflush(stdout)
        }
        print(String(format: "%.2f s of processor time in %.0f s (%.2f%% of one core), looked %d times, %d values read", used() - first, seconds, (used() - first) / seconds * 100, vault.looks, vault.decoded))
    }

    private static func live() -> (Collector, Snapshot) {
        let collector = Collector()
        _ = collector.collect(slow: true)
        for _ in 0..<4 { Thread.sleep(forTimeInterval: 4); _ = collector.collect(slow: false) }
        Thread.sleep(forTimeInterval: 2)
        var s = collector.collect(slow: true)
        s.disk = DiskProbe().read(dockerRunning: s.dockerRunning)
        return (collector, s)
    }

    private static func render(_ s: Snapshot, closed: [Closed], to path: String) {
        _ = NSApplication.shared
        let project = s.projects.dropFirst().first ?? s.projects.first
        renderPNG(s, closed: closed, hover: project.map { ("project:" + ($0.folder ?? $0.name), false) }, dark: true, to: path + "-dark.png")
        renderPNG(s, closed: closed, hover: project?.services.first.map { ("service:" + $0.id, true) }, dark: false, to: path + "-light.png")
    }

    /// Closes or starts one target by id, in an invisible window. This is real: use it only on things made for testing.
    private static func press(_ id: String) {
        _ = NSApplication.shared
        let collector = Collector(), view = WidgetView(frame: NSRect(x: 0, y: 0, width: WidgetView.width, height: 1600))
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        view.onStop = { id, stopper, force, closed in
            let gone = Closer.run(stopper, force: force)
            print("  acted: force=\(force) gone=\(gone) remembered=\(closed.map { "\($0.name) \($0.labels) \($0.containers.map { $0.prefix(6) })" } ?? "-")")
            view.set(gone ? nil : .refused, for: id)
            if gone, let closed { view.closed = [closed] }
        }
        view.onClick = { id, click in
            print("  clicked: \(click)")
            if case .start(let c) = click { print("  started=\(Closer.start(containers: c.containers))"); view.set(nil, for: id) }
        }
        for round in 1...2 {
            view.snapshot = collector.collect(slow: true)
            print("round \(round), first press"); guard view.clickTarget(id) else { print("  no such target. known: \(view.targetIDs)"); break }
            print("round \(round), second press"); _ = view.clickTarget(id)
        }
        if let c = view.closed.first, !c.containers.isEmpty { print("start again"); _ = view.clickTarget("closed:" + c.name) }
    }

    /// Replies as Ollama sends them, and what the widget says about each.
    private static func modelRules() {
        var failures = 0
        func check(_ name: String, _ reply: [String: Any], _ want: String) {
            let m = Collector.parseModel(reply), got = "\(m.place) | \(m.stay) | \(m.isSplit)"
            if got != want { failures += 1 }
            print(got == want ? "ok  " : "FAIL", name, "->", got, got == want ? "" : "  wanted \(want)")
        }
        let soon = ISO8601DateFormatter().string(from: Date().addingTimeInterval(250)).replacingOccurrences(of: "Z", with: ".512286Z")
        check("all on the GPU", ["name": "a", "size": 16_152_662_392, "size_vram": 16_152_662_392, "expires_at": soon], "All on the GPU | Unloads in 4\u{00A0}min | false")
        check("split", ["name": "a", "size": 20_000, "size_vram": 12_400, "expires_at": "2318-01-01T00:00:00Z"], "38% on the CPU | Stays loaded | true")
        check("all on the processor", ["name": "a", "size": 20_000, "size_vram": 0], "All on the CPU |  | true")
        check("a hair on the processor", ["name": "a", "size": 20_000, "size_vram": 19_990], "All on the GPU |  | false")
        check("more on the GPU than its size", ["name": "a", "size": 20_000, "size_vram": 20_400], "All on the GPU |  | false")
        check("an Ollama that does not say", ["name": "a", "size": 20_000], " |  | false")
        print(failures == 0 ? "all passed" : "\(failures) FAILED")
    }

    private static func rules() {
        func service(_ id: String, _ kind: Service.Kind, hours: Double) -> Service {
            Service(id: id, kind: kind, label: id, port: nil, age: hours * 3600, cores: 0, tooltip: "", stop: .processes([]))
        }
        func check(_ name: String, _ hours: [(String, Service.Kind, Double)], _ told: inout [String: Date], _ now: Date) {
            var s = Snapshot()
            s.projects = [Project(name: "p", folder: nil, services: hours.map { service($0.0, $0.1, hours: $0.2) })]
            print(name, Notifier.messages(for: s, told: &told, now: now).map { $0.title + " | " + $0.body })
        }
        var told: [String: Date] = [:]
        let t = Date()
        check("young:", [("a", .server, 5), ("t", .tunnel, 0.5)], &told, t)
        check("tunnel 2h:", [("a", .server, 5), ("t", .tunnel, 2)], &told, t)
        check("same again:", [("a", .server, 5), ("t", .tunnel, 2)], &told, t.addingTimeInterval(600))
        check("server 25h:", [("a", .server, 25), ("t", .tunnel, 22)], &told, t.addingTimeInterval(72_000))
        check("next day:", [("a", .server, 49), ("t", .tunnel, 46)], &told, t.addingTimeInterval(160_000))
        check("restarted container:", [("a", .container, 1)], &told, t.addingTimeInterval(170_000))
        check("old again:", [("a", .container, 26)], &told, t.addingTimeInterval(260_000))
    }

    /// Invented data that shows every state at once.
    private static func demo() -> (Snapshot, [Closed]) {
        var s = Snapshot()
        s.cores = (0..<18).map { [0.9, 0.7, 0.62, 0.5, 0.35, 0.3][$0 % 6] * ($0 < 6 ? 1 : 0.4) }
        s.gpu = 0.62; s.usedMemory = 39 << 30; s.claudeMemory = 9 << 30; s.modelMemory = 14 << 30; s.dockerMemory = 7 << 30
        s.battery = Battery(percent: 31, onBattery: true, charging: false, minutesLeft: 116)
        s.thermal = .fair
        s.disk = Disk(total: 1_000_000_000_000, free: 420_000_000_000, trash: 61_000_000_000, docker: 18_600_000_000)
        s.sessions = 21; s.workingSessions = 3
        s.heaviest = ("Docker", 1.7); s.hungriest = ("Docker", 4.2)
        func model(_ name: String, _ size: UInt64, onGPU: UInt64, minutes: Double) -> Item {
            Item(title: name, detail: gigabytes(size << 30), tooltip: "", stop: .unloadModel("x"),
                 model: LoadedModel(name: name, size: size << 30, onGPU: onGPU << 30, expires: Date().addingTimeInterval(minutes * 60 + 5)))
        }
        s.models = [model("gemma4:26b", 16, onGPU: 16, minutes: 4), model("qwen3-coder:30b", 21, onGPU: 13, minutes: 1e7)]
        s.swap = 3_400_000_000; s.swapRate = 180_000_000; s.pressure = 2; s.heaviestGPU = ("Ollama", 0.92)
        s.commands = Item(title: "Background command", detail: "for 2 days", alert: .stale, tooltip: "", stop: .processes([]))
        func sv(_ id: String, _ k: Service.Kind, _ l: String, _ p: Int?, _ h: Double, _ c: Double = 0) -> Service {
            Service(id: id, kind: k, label: l, port: p, age: h * 3600, cores: c, tooltip: "", stop: .processes([]))
        }
        s.projects = [
            Project(name: "online-store", folder: "/x/store", services: [sv("1", .tunnel, "Public tunnel", nil, 58), sv("2", .server, "server 3000", 3000, 85), sv("3", .server, "server 5173", 5173, 68)]),
            Project(name: "todo-app", folder: "/x/todo", services: [sv("4", .container, "db", nil, 72), sv("5", .container, "api 8000", 8000, 72), sv("6", .container, "web 8080", 8080, 72)]),
            Project(name: "weather-bot", folder: "/x/weather", services: [sv("7", .container, "worker 9000", 9000, 22, 1.1)]),
        ]
        s.others = [Item(title: "caddy", detail: "port 443", age: 1_400_000, tooltip: "")]
        s.dockerRunning = true
        var blog = Closed(Project(name: "blog", folder: "/x/b", services: [Service(id: "9", kind: .container, label: "db 3306", port: 3306, age: 0, cores: 0, tooltip: "", stop: .containers(["9"]))]))
        blog.at = Date().addingTimeInterval(-420)
        var notes = Closed(Project(name: "notes", folder: "/x/n", services: [sv("10", .server, "server 3000", 3000, 3)]))
        notes.at = Date().addingTimeInterval(-7300)
        return (s, [blog, notes])
    }
}
