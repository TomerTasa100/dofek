import AppKit

/// Checks of the choice of a model and an effort, on invented sessions and in a temporary folder.
extension Diagnostics {
    private static func made() -> (circles: [Circle], beads: [Bead]) {
        func t(_ key: String, _ kind: Talk.Kind, run: String = "", uses: Pick = Pick(), _ children: [Talk] = []) -> Talk {
            var t = Talk(id: "id-" + key, key: key, title: key, label: "Finished", text: "", state: .done, at: Date().addingTimeInterval(-3600), answer: "a", children: children, link: "", kind: kind)
            t.run = run; t.uses = uses
            return t
        }
        let project = t("chan_1", .project, [
            t("one", .thread, run: "r1", [t("one-old", .thread, run: "r1-old"), t("one-kid", .session, run: "r1-kid")]),
            t("two", .thread, run: "r2", uses: Pick(model: "claude-sonnet-5-6[1m]", effort: "high")), t("cloud", .thread, uses: Pick(model: "claude-opus-5-6", effort: "xhigh"))])
        let session = t("s", .session, run: "rs", [t("s-kid", .session, run: "rs-kid")])
        func bead(_ t: Talk) -> Bead { Bead(talk: t, project: "", title: t.title, symbol: "star", tint: "red", parent: nil, isCode: !t.isProject, below: t.children.map(bead)) }
        return ([Circle(main: project, project: "p", mark: "p"), Circle(main: session, project: "f", mark: "f")], [bead(project), bead(session)])
    }

    static func pickRules() {
        _ = NSApplication.shared
        var failures = 0
        func expect(_ name: String, _ ok: Bool) { if !ok { failures += 1 }; print(ok ? "ok  " : "FAIL", name) }
        let folder = NSTemporaryDirectory() + "dofek-picks-" + UUID().uuidString, suite = "dofek.pickcheck", files = FileManager.default
        let store = UserDefaults(suiteName: suite)!; store.removePersistentDomain(forName: suite)
        defer { store.removePersistentDomain(forName: suite); try? files.removeItem(atPath: folder) }
        let (circles, beads) = made(), project = circles[0].main, one = project.children[0], two = project.children[1], cloud = project.children[2], s = circles[1].main
        var picks = Picks(store: store, folder: folder)
        func file() -> String {
            guard let d = files.contents(atPath: folder + "/picks.json"), let all = try? JSONSerialization.jsonObject(with: d) as? [String: [String: [String: String]]] else { return "none" }
            func say(_ e: [String: [String: String]]) -> String { e.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value["model"] ?? "-")/\($0.value["effort"] ?? "-")" }.joined(separator: " ") }
            return say(all["sessions"]!) + " | " + say(all["projects"]!)
        }
        func check(_ name: String, _ want: String) { picks.write(circles); let got = file(); expect(name + " -> " + got + (got == want ? "" : "   wanted " + want), got == want) }
        check("nothing was ever picked, and no file is made", "none")
        picks.set(s, .model, "opus"); check("a session, and not what it started", "rs=opus/- | ")
        picks.set(s, .effort, "max"); check("the other half too", "rs=opus/max | ")
        picks.set(s, .model, ""); check("one half back to automatic", "rs=-/max | ")
        picks.set(s, .effort, ""); check("and the other: nothing is left of it", " | ")
        picks.set(project, .model, "sonnet"); check("a project: all its threads here, the earlier run too, and new ones", "r1=sonnet/- r1-old=sonnet/- r2=sonnet/- | chan_1=sonnet/-")
        picks.set(one, .effort, "low"); check("a thread adds its own", "r1=sonnet/low r1-old=sonnet/low r2=sonnet/- | chan_1=sonnet/-")
        picks.set(one, .model, "haiku"); check("a thread wins over its project", "r1=haiku/low r1-old=haiku/low r2=sonnet/- | chan_1=sonnet/-")
        picks.set(two, .model, Pick.auto); check("a thread is automatic on purpose", "r1=haiku/low r1-old=haiku/low r2=-/- | chan_1=sonnet/-")
        let again = Picks(store: store, folder: folder); again.write(circles)
        expect("it is all there after a restart", again.own(one) == Pick(model: "haiku", effort: "low") && again.own(two).model == Pick.auto && again.own(project).model == "sonnet")
        func on(_ t: Talk, _ h: Pick.Half) -> String { picks.choices(t, h).filter(\.isOn).map(\.title).joined(separator: "+") }
        expect("the menu of a thread names its project's pick first", picks.choices(one, .model).prefix(2).map(\.title) == ["Same as the project: Sonnet", "Automatic"] && on(one, .model) == "Haiku" && on(two, .model) == "Automatic" && on(one, .effort) == "Low")
        picks.set(project, .model, ""); picks.set(two, .model, ""); picks.write(circles)
        expect("automatic says what Claude shows: \(on(two, .model)), \(on(two, .effort))", on(two, .model) == "Automatic, now Sonnet 5.6" && on(two, .effort) == "Automatic, now High")
        expect("and that an open session does not listen yet", picks.note(two) != nil)
        try! files.createDirectory(atPath: folder + "/used", withIntermediateDirectories: true)
        try! Data(#"{"model":"claude-fable-5-2","effort":"xhigh","picked":{}}"#.utf8).write(to: URL(fileURLWithPath: folder + "/used/r2.json"))
        expect("or what really answered: \(on(two, .model)), \(on(two, .effort))", on(two, .model) == "Automatic, now Fable 5.2" && on(two, .effort) == "Automatic, now Extra high" && picks.note(two) == nil)
        expect("nothing can be picked for the cloud: \(cloud.uses.words)", !Picks.fits(cloud) && cloud.uses.words == "Opus 5.6, extra high effort" && Picks.fits(one) && Picks.fits(project))
        let menu = NSMenu(); var done = 0
        picks.fill(menu, one, Pick.Half.allCases) { done += 1 }
        if let i = menu.items.firstIndex(where: { $0.title == "Opus" }) { menu.performActionForItem(at: i) }
        expect("a line of the menu picks", done == 1 && picks.own(one) == Pick(model: "opus", effort: "low") && menu.items.filter { $0.state == .on }.count == 2)
        try! Data("x".utf8).write(to: URL(fileURLWithPath: folder + "/used/old.json"))
        try! files.setAttributes([.modificationDate: Date().addingTimeInterval(-40 * 86_400)], ofItemAtPath: folder + "/used/old.json")
        picks.tidy(); expect("old notes go, and new ones stay", (try? files.contentsOfDirectory(atPath: folder + "/used")) == ["r2.json"])

        // The buttons, with imaginary events.
        picks = Picks(store: nil, folder: folder + "/none")
        let tree = TreeView(frame: NSRect(x: 0, y: 0, width: TreeView.width, height: 600)), window = NSWindow(contentRect: tree.frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.contentView = tree
        var asked: [String] = [], opened: [String] = []
        tree.pickFor = { Picks.fits($0) ? picks.own($0) : nil }
        tree.onPick = { asked.append($0.key + ":" + $1.map(\.title).joined(separator: "+")); _ = $2 }
        tree.onOpen = { opened.append($0.key) }
        func press(_ p: NSPoint) {
            func e(_ t: NSEvent.EventType) -> NSEvent { NSEvent.mouseEvent(with: t, location: tree.convert(p, to: nil), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)! }
            tree.mouseDown(with: e(.leftMouseDown)); tree.mouseUp(with: e(.leftMouseUp))
        }
        func middle(_ r: NSRect) -> NSPoint { NSPoint(x: r.midX, y: r.midY) }
        for isMirrored in [false, true] {
            tree.isMirrored = isMirrored; asked = []; opened = []; tree.show(.tree(beads[0]))
            expect("a project has two buttons, inside its card", tree.pickers.count == 2 && tree.pickers.allSatisfy { tree.bounds.insetBy(dx: 10, dy: 10).contains($0.area) } && !tree.pickers[0].area.intersects(tree.pickers[1].area) && tree.pickers[0].area.maxY < tree.rows[0].y)
            tree.pickers.forEach { press(middle($0.area)) }
            for (i, r) in tree.rows.enumerated() where r.bead?.key == "one" || r.bead?.key == "cloud" { press(middle(tree.picker(tree.rows[i]))) }
            expect("each button asks for its own, and where there is none the line opens: \(asked) \(opened)", asked == ["chan_1:Model", "chan_1:Effort", "one:Model+Effort"] && opened == ["cloud"])
            press(NSPoint(x: tree.bounds.midX, y: 20)); expect("the name still opens the project", opened.last == "chan_1" && opened.count == 2)
            tree.isEditing = true; tree.show(.tree(beads[0])); expect("while arranging there are none", tree.pickers.isEmpty); tree.isEditing = false
        }
        // The sessions of this Mac, by the ids Claude Code gave them. Reads only.
        let real = TalkBook().read(handled: [:]), known = (real.circles + real.others).flatMap(\.main.all), here = known.filter { !$0.run.isEmpty }
        let found = here.filter { t in ((try? files.contentsOfDirectory(atPath: NSHomeDirectory() + "/.claude/projects")) ?? []).contains { files.fileExists(atPath: NSHomeDirectory() + "/.claude/projects/\($0)/\(t.run).jsonl") } }
        print("on this Mac: \(here.count) sessions of \(known.count) can be picked for, \(found.count) of them have a transcript by that id; \(known.filter { $0.kind == .thread && $0.run.isEmpty && !$0.uses.isEmpty }.count) threads of the cloud say what they use")
        if CommandLine.arguments.contains("--ids") { here.forEach { print($0.run, $0.kind, $0.title.prefix(40)) } }
        print(failures == 0 ? "all passed" : "\(failures) FAILED")
    }

    static func pickPictures(_ path: String) {
        _ = NSApplication.shared
        let picks = Picks(store: nil, folder: NSTemporaryDirectory() + "dofek-none")
        var beads = invented()
        func local(_ b: Bead) -> Bead { var t = b.talk; if t.key != "h" { t.run = t.key }; return Bead(talk: t, project: b.project, title: b.title, symbol: b.symbol, tint: b.tint, parent: b.parent, isCode: b.isCode, below: b.below.map(local)) }
        beads = beads.map(local)
        let shop = beads[0].talk
        picks.set(shop, .effort, "high"); picks.set(beads[0].below[0].talk, .model, "opus"); picks.set(beads[0].below[0].talk, .effort, "xhigh"); picks.set(beads[3].talk, .model, "sonnet")
        if let b = beads[0].below.first(where: { $0.key == "b" }) { picks.set(b.talk, .effort, "low") }
        for dark in [true, false] {
            for side in Side.allCases { scene(beads, open: 0, side: side, isEditing: false, dark: dark, picks: picks, hover: "b", to: "\(path)-\(side)-\(dark ? "dark" : "light").png") }
            scene(beads, open: 3, side: .right, isEditing: false, dark: dark, picks: picks, to: "\(path)-session-\(dark ? "dark" : "light").png")
            scene(beads, open: 1, side: .right, isEditing: false, dark: dark, picks: picks, to: "\(path)-project-\(dark ? "dark" : "light").png")
        }
    }
}
