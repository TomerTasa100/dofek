import Foundation

/// A pull request that is still open.
struct Request: Equatable {
    let url: String, number: Int, repo: String, title: String
}

/// What the Claude app itself knows about projects, threads and chats, as it was when the app last looked.
struct Shelf {
    struct Channel { var name = "", icon: String?, tint: String?, isUnread = false, last = "", at = Date.distantPast }
    struct Thread {
        var id = "", title = "", name = "", status = "", ask = "", topic = "", last = ""
        var isUnread = false, isWorking = false
        var at = Date.distantPast
        var requests: [Request] = []
        var uses = Pick()
    }
    struct Project { var id = "", readAt = Date.distantPast, threads: [Thread] = [], requests: [Request] = [], closed: Set<String> = [] }
    struct Chat { var id = "", title = "", project = "", last = "", isUnread = false, at = Date.distantPast }

    var channels: [String: Channel] = [:]       // the projects in the app's sidebar
    var projects: [String: Project] = [:]
    var chats: [Chat] = []
    var unread: Set<String> = []                // Claude Code sessions with a blue dot in the sidebar
    var edition = 0                             // grows whenever it was read again
    // How the reading itself went, to tell a quiet day from files that changed their form.
    var isFound = false, isListed = false       // the storage is there, and so is the app's list of projects or chats
    var broken = 0                              // values that are surely a project or the list, and could not be understood
    var wrote = Date.distantPast                // when the app last wrote there
}

/// Reads the page storage of the Claude app, and never writes to it. The format is Chromium's and the content is internal to Claude,
/// so whatever cannot be read is simply missing.
final class Vault {
    private enum Piece { case project(Shelf.Project), lists([String: Shelf.Channel], [Shelf.Chat], at: Double), broken }
    private struct Find { let order: UInt64, value: Data }

    private let blobRoot: String, pages: String, local: String
    private var blobs: [String: (stamp: timespec, piece: Piece?)] = [:]
    private var tables: [String: (stamp: timespec, read: Int, finds: [Data: Find])] = [:]     // a log only grows, so it is read on from where it ended
    private var pieces: [Data: (order: UInt64, piece: Piece?)] = [:]
    private var folders: [String: (stamp: timespec, names: [String])] = [:]
    private var looked = Date.distantPast, shelf = Shelf()
    private var bell: Bell?
    private(set) var decoded = 0, looks = 0

    init(home: String) {
        let root = home + "/Library/Application Support/Claude/"
        blobRoot = root + "IndexedDB/https_claude.ai_0.indexeddb.blob"
        pages = root + "IndexedDB/https_claude.ai_0.indexeddb.leveldb"
        local = root + "Local Storage/leveldb"
    }

    /// Costs nothing until the system says that the app wrote something. Once a minute it looks anyway.
    func read(now: Date = Date()) -> Shelf {
        let isNew = bell == nil
        if isNew { bell = Bell([pages, local]) }
        guard bell!.rang() || isNew || abs(now.timeIntervalSince(looked)) >= 60 else { return shelf }
        looked = now
        autoreleasepool { look() }
        return shelf
    }

    private func look() {
        looks += 1
        var found: [Piece] = []
        // Big values are files of their own, and each is written once.
        var seen: Set<String> = []
        for path in files(blobRoot, depth: 3) {
            guard let stamp = Self.stamp(path) else { continue }
            seen.insert(path)
            if blobs[path].map({ !Self.same($0.stamp, stamp) }) ?? true { blobs[path] = (stamp, FileManager.default.contents(atPath: path).flatMap(piece)) }
            if let p = blobs[path]?.piece { found.append(p) }
        }
        blobs = blobs.filter { seen.contains($0.key) }

        var kept: Set<String> = []
        for (key, f) in newest(in: pages, keeping: { _, value in Chromium.contains(value, "project:chan_") }, &kept) {
            if pieces[key]?.order != f.order { pieces[key] = (f.order, piece(f.value)) }
            if let p = pieces[key]?.piece { found.append(p) }
        }
        let marks = newest(in: local, keeping: { key, _ in Chromium.contains(key, "epitaxy-unread-v1") }, &kept).values.max { $0.order < $1.order }
        tables = tables.filter { kept.contains($0.key) }

        var s = Shelf(), listed = 0.0
        s.isFound = FileManager.default.fileExists(atPath: pages)
        s.wrote = files(pages, depth: 1).compactMap(Self.stamp).map { Date(timeIntervalSince1970: Double($0.tv_sec)) }.max() ?? .distantPast
        for p in found {
            switch p {
            case .project(let q): if s.projects[q.id].map({ $0.readAt < q.readAt }) ?? true { s.projects[q.id] = q }
            case .lists(let channels, let chats, let at): if at > listed { listed = at; s.channels = channels; s.chats = chats }
            case .broken: s.broken += 1
            }
        }
        // The first byte says how the text is written: 1 is a byte for every letter, 0 is two.
        if let v = marks?.value, let first = v.first, let text = String(data: v.dropFirst(), encoding: first == 0 ? .utf16LittleEndian : .isoLatin1),
           let d = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any], let state = d["state"] as? [String: Any] {
            s.unread = Set(state["unreadIds"] as? [String] ?? [])
        }
        s.isListed = !s.channels.isEmpty || !s.chats.isEmpty
        s.edition = looks
        shelf = s
    }

    // MARK: Files

    private func files(_ folder: String, depth: Int) -> [String] {
        guard let stamp = Self.stamp(folder) else { return [] }
        if folders[folder].map({ !Self.same($0.stamp, stamp) }) ?? true { folders[folder] = (stamp, (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []) }
        let names = folders[folder]!.names
        return depth == 1 ? names.map { folder + "/" + $0 } : names.flatMap { files(folder + "/" + $0, depth: depth - 1) }
    }
    private static func stamp(_ path: String) -> timespec? { var st = stat(); return stat(path, &st) == 0 ? st.st_mtimespec : nil }
    private static func same(_ a: timespec, _ b: timespec) -> Bool { a.tv_sec == b.tv_sec && a.tv_nsec == b.tv_nsec }

    /// The last value of every key that is wanted, out of all the files of one database.
    private func newest(in folder: String, keeping wanted: (UnsafeRawBufferPointer, UnsafeRawBufferPointer) -> Bool, _ kept: inout Set<String>) -> [Data: Find] {
        var all: [Data: Find] = [:]
        for path in files(folder, depth: 1) where path.hasSuffix(".log") || path.hasSuffix(".ldb") {
            guard let stamp = Self.stamp(path) else { continue }
            kept.insert(path)
            if tables[path].map({ !Self.same($0.stamp, stamp) }) ?? true, let handle = FileHandle(forReadingAtPath: path) {
                var finds = tables[path]?.finds ?? [:], start = tables[path]?.read ?? 0
                try? handle.seek(toOffset: UInt64(start))
                let file = (try? handle.readToEnd()) ?? Data()
                try? handle.close()
                file.withUnsafeBytes { bytes in
                    let keep: Chromium.Each = { key, order, value in
                        guard wanted(key, value) else { return }
                        let k = Data(key)
                        if finds[k].map({ $0.order <= order }) ?? true { finds[k] = Find(order: order, value: Data(value)) }
                    }
                    if path.hasSuffix(".log") { start = Chromium.log(bytes, from: start, keep) } else { Chromium.table(bytes, keep) }
                }
                tables[path] = (stamp, start, finds)
            }
            for (k, f) in tables[path]?.finds ?? [:] where all[k].map({ $0.order <= f.order }) ?? true { all[k] = f }
        }
        return all
    }

    // MARK: Meaning

    private func piece(_ data: Data) -> Piece? {
        autoreleasepool {
            data.withUnsafeBytes { raw -> Piece? in
                var start = 0
                // A value kept in the database itself opens with its version. One in a file does not.
                if raw.first != 0xFF { guard Chromium.varint(raw, &start) != nil else { return nil } }
                let bytes = UnsafeRawBufferPointer(rebasing: raw[start...])
                guard bytes.count > 3 else { return nil }
                if bytes[0] == 0xFF, bytes[1] == 0x11, bytes[2] == 0x02 {
                    return Chromium.unsnappy(UnsafeRawBufferPointer(rebasing: bytes[3...]))?.withUnsafeBytes(meaning)
                }
                return meaning(bytes)
            }
        }
    }

    private func meaning(_ bytes: UnsafeRawBufferPointer) -> Piece? {
        let isProject = Chromium.contains(bytes, "project:chan_") && Chromium.contains(bytes, "threadList")
        guard isProject || Chromium.contains(bytes, "chat_conversation_list") else { return nil }
        guard let d = Chromium.object(bytes) as? [String: Any] else { return .broken }
        decoded += 1
        return isProject ? Self.project(d) ?? .broken : Self.lists(d)
    }

    private static func dict(_ v: Any?) -> [String: Any] { v as? [String: Any] ?? [:] }
    private static func dicts(_ v: Any?) -> [[String: Any]] { (v as? [Any] ?? []).compactMap { $0 as? [String: Any] } }
    private static func date(_ v: Any?) -> Date? {
        guard let s = v as? String else { return nil }
        let clean = s.replacing(#/\.\d+/#, with: "")
        return try? Date(clean, strategy: .iso8601)
    }

    private static func project(_ d: [String: Any]) -> Piece? {
        let tree = dict(d["tree"]), list = dict(tree["threadList"]), work = dict(tree["sessions"])
        guard let id = (d["conversationUuid"] as? String)?.components(separatedBy: ":").last, let readAt = list["readAt"] as? Double else { return nil }
        var p = Shelf.Project(id: id, readAt: Date(timeIntervalSince1970: readAt / 1000))
        let sessions = Dictionary(dicts(work["sessions"]).compactMap { s in (s["id"] as? String).map { ($0, s) } }) { $1 }
        var threadOf: [String: String] = [:], sessionOf: [String: String] = [:]
        for b in work["bindings"] as? [Any] ?? [] {
            guard let pair = b as? [Any], pair.count == 2, let thread = pair[0] as? String, let session = pair[1] as? String else { continue }
            threadOf[session] = thread; sessionOf[thread] = session
        }
        var requests: [String: [Request]] = [:]
        for b in dicts(dict(dict(tree["pullRequests"])["answer"])["branch_statuses"]) {
            let r = dict(b["pull_request"])
            guard let url = r["url"] as? String, let state = r["state"] as? String else { continue }
            guard state.lowercased() == "open" || state.lowercased() == "draft" else { p.closed.insert(url); continue }
            let request = Request(url: url, number: r["number"] as? Int ?? 0, repo: (r["repository"] as? String ?? "").components(separatedBy: "/").last ?? "", title: r["title"] as? String ?? "")
            if let t = (b["session_id"] as? String).flatMap({ threadOf[$0] }) { requests[t, default: []].append(request) } else { p.requests.append(request) }
        }
        for row in dicts(list["rows"]) {
            guard let key = row["id"] as? String else { continue }
            // A message of Claude's in the project's chat that got an answer is also a row here. It is a thread only once something works on it.
            guard sessionOf[key] != nil || row["author_account_id"] is String else { continue }
            var t = Shelf.Thread(id: key)
            let session = dict(sessionOf[key].flatMap { sessions[$0] }), summary = dict(session["post_turn_summary"])
            t.title = session["title"] as? String ?? ""
            if t.title.isEmpty || t.title.hasPrefix("Local session") || t.title.hasPrefix("Remote Control session") { t.title = opening(row["body"] as? String ?? "") }
            t.name = row["display_name"] as? String ?? ""
            if !t.name.isEmpty { t.title = t.name }
            t.status = row["thread_status"] as? String ?? ""
            t.ask = summary["needs_action"] as? String ?? ""
            t.topic = summary["status_detail"] as? String ?? ""
            t.isUnread = row["has_unread"] as? Bool ?? false
            t.isWorking = row["thread_any_session_working"] as? Bool ?? false || t.status == "working"
            t.last = row["last_reply_at"] as? String ?? row["created_at"] as? String ?? ""
            t.at = date(t.last) ?? .distantPast
            t.requests = requests[key] ?? []
            let context = dict(session["session_context"])
            t.uses = Pick(model: context["model"] as? String ?? "", effort: context["effort_level"] as? String ?? "")
            p.threads.append(t)
        }
        return .project(p)
    }

    /// The first words of the message a thread opened with.
    private static func opening(_ body: String) -> String {
        // Cards are written as code, and a path or a link by itself is no title.
        let lines = body.hasPrefix("{") ? [] : body.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let line = lines.first { $0.contains(" ") } ?? lines.first ?? "", words = line.split(separator: " ")
        var s = ""
        for w in words { if s.count + w.count > 48 { return s.isEmpty ? String(w.prefix(47)) + "…" : s + "…" }; s += (s.isEmpty ? "" : " ") + w }
        return s
    }

    private static func lists(_ d: [String: Any]) -> Piece? {
        var channels: [String: Shelf.Channel] = [:], chats: [String: Shelf.Chat] = [:]
        for q in dicts(dict(d["clientState"])["queries"]) {
            let name = (q["queryKey"] as? [Any])?.first as? String, data = dict(q["state"])["data"]
            if name == "cc-project-channels" {
                for c in dicts(data) where !(c["archived_at"] is String) && !(c["disabled_at"] is String) {
                    guard let id = c["id"] as? String else { continue }
                    let last = c["last_activity_at"] as? String ?? ""
                    channels[id] = Shelf.Channel(name: c["name"] as? String ?? "", icon: c["icon"] as? String, tint: c["color"] as? String,
                                                 isUnread: c["has_unread"] as? Bool ?? false, last: last, at: date(last) ?? .distantPast)
                }
            } else if name == "chat_conversation_list" {
                let pages = dicts(dict(data)["pages"]), rows = pages.isEmpty ? dicts(dict(data)["data"]) : pages.flatMap { dicts($0["data"]) }
                for c in rows where c["is_archived"] as? Bool != true {
                    guard let id = c["uuid"] as? String else { continue }
                    let settled = c["last_settled_at"] as? String ?? "", read = c["last_read_at"] as? String ?? ""
                    chats[id] = Shelf.Chat(id: id, title: c["name"] as? String ?? "", project: dict(c["project"])["name"] as? String ?? "", last: settled,
                                           isUnread: !settled.isEmpty && !read.isEmpty && settled > read, at: date(c["updated_at"]) ?? .distantPast)
                }
            }
        }
        return .lists(channels, chats.values.sorted { $0.at > $1.at }, at: d["timestamp"] as? Double ?? 0)
    }
}

/// Rings when something is written in one of the folders. The system does the waiting, so listening costs nothing.
private final class Bell {
    private let folders: [String], queue = DispatchQueue(label: "dofek.bell", qos: .utility)
    private var ears: [String: DispatchSourceFileSystemObject] = [:]
    private var hasRung = false

    init(_ folders: [String]) { self.folders = folders; queue.sync(execute: listen) }
    deinit { ears.values.forEach { $0.cancel() } }

    func rang() -> Bool { queue.sync { defer { hasRung = false }; return hasRung } }

    /// The folder tells of new files, and the log itself of what is added to it.
    private func listen() {
        let logs = folders.flatMap { f in ((try? FileManager.default.contentsOfDirectory(atPath: f)) ?? []).filter { $0.hasSuffix(".log") }.map { f + "/" + $0 } }
        let wanted = Set(folders + logs)
        for (path, ear) in ears where !wanted.contains(path) { ear.cancel(); ears[path] = nil }
        for path in wanted where ears[path] == nil {
            let file = open(path, O_EVTONLY)
            guard file >= 0 else { continue }
            let ear = DispatchSource.makeFileSystemObjectSource(fileDescriptor: file, eventMask: [.write, .extend, .delete, .rename], queue: queue)
            ear.setEventHandler { [weak self, weak ear] in
                guard let self, let ear else { return }
                self.hasRung = true
                if !ear.data.isDisjoint(with: [.delete, .rename]) { ear.cancel(); self.ears[path] = nil; self.listen() } else if self.folders.contains(path) { self.listen() }
            }
            ear.setCancelHandler { close(file) }
            ears[path] = ear
            ear.resume()
        }
    }
}

/// Only as much of Chromium's storage formats as is needed to read: Snappy, V8's object serializer, and LevelDB's two kinds of files.
enum Chromium {
    typealias Bytes = UnsafeRawBufferPointer
    typealias Each = (_ key: Bytes, _ order: UInt64, _ value: Bytes) -> Void

    static func contains(_ b: Bytes, _ word: StaticString) -> Bool {
        guard let base = b.baseAddress else { return false }
        return memmem(base, b.count, word.utf8Start, word.utf8CodeUnitCount) != nil
    }

    static func varint(_ b: Bytes, _ i: inout Int) -> Int? {
        var n = 0, shift = 0
        while i < b.count, shift < 63 {
            let c = Int(b[i]); i += 1
            n |= (c & 127) << shift; shift += 7
            if c < 128 { return n }
        }
        return nil
    }
    private static func number(_ b: Bytes, _ at: Int, _ bytes: Int) -> UInt64 { (0..<bytes).reduce(0) { $0 | UInt64(b[at + $1]) << (8 * UInt64($1)) } }

    static func unsnappy(_ b: Bytes) -> [UInt8]? {
        var i = 0, o = 0
        guard let n = varint(b, &i), n < 64 << 20 else { return nil }
        var out = [UInt8](repeating: 0, count: n)
        let isWhole = out.withUnsafeMutableBytes { w -> Bool in
            guard let to = w.baseAddress, let from = b.baseAddress else { return n == 0 }
            while i < b.count, o < n {
                let tag = Int(b[i]); i += 1
                var length = tag >> 2, back = 0
                switch tag & 3 {
                case 0:
                    if length >= 60 {
                        let extra = length - 59
                        guard i + extra <= b.count else { return false }
                        length = Int(number(b, i, extra)); i += extra
                    }
                    length += 1
                    guard i + length <= b.count, o + length <= n else { return false }
                    memcpy(to + o, from + i, length); i += length; o += length
                    continue
                case 1:
                    guard i < b.count else { return false }
                    length = (tag >> 2 & 7) + 4; back = (tag >> 5) << 8 | Int(b[i]); i += 1
                case 2:
                    guard i + 2 <= b.count else { return false }
                    length += 1; back = Int(number(b, i, 2)); i += 2
                default:
                    guard i + 4 <= b.count else { return false }
                    length += 1; back = Int(number(b, i, 4)); i += 4
                }
                guard back > 0, back <= o, o + length <= n else { return false }
                if back >= length { memcpy(to + o, to + o - back, length) } else { for k in 0..<length { w[o + k] = w[o - back + k] } }
                o += length
            }
            return o == n
        }
        return isWhole ? out : nil
    }

    // MARK: V8

    private struct Broken: Error {}

    static func object(_ b: Bytes) -> Any? {
        guard b.count > 16, b[0] == 0xFF else { return nil }
        var i = 1
        guard varint(b, &i) != nil else { return nil }
        if b[i] == 0xFE { i += 13 }
        if i + 1 < b.count, b[i] == 0xFF { i += 2 }
        var r = Reader(b: b, i: i)
        return try? r.value()
    }

    private struct Reader {
        let b: Bytes
        var i: Int
        var kept: [Any] = []        // objects can be mentioned again by their number

        private mutating func count() throws -> Int { guard let n = varint(b, &i) else { throw Broken() }; return n }
        private mutating func bytes(_ n: Int) throws -> Bytes {
            guard n >= 0, i + n <= b.count else { throw Broken() }
            defer { i += n }
            return Bytes(rebasing: b[i..<(i + n)])
        }
        private mutating func double() throws -> Double { Double(bitPattern: number(try bytes(8), 0, 8)) }
        private mutating func ends(_ tag: Character) throws -> Bool {
            while i < b.count, b[i] == 0 { i += 1 }
            guard i < b.count else { throw Broken() }
            guard b[i] == tag.asciiValue! else { return false }
            i += 1; return true
        }
        private mutating func name() throws -> String { let k = try value(); return k as? String ?? "\(k)" }

        mutating func value() throws -> Any {
            while i < b.count, b[i] == 0 { i += 1 }
            guard i < b.count else { throw Broken() }
            let tag = b[i]; i += 1
            switch Character(UnicodeScalar(tag)) {
            case "_", "0", "-": return NSNull()
            case "T": return true
            case "F": return false
            case "y": kept.append(true); return true
            case "x": kept.append(false); return false
            case "I": let n = try count(); return (n >> 1) ^ -(n & 1)
            case "U": return try count()
            case "N": return try double()
            case "D", "n": let v = try double(); kept.append(v); return v
            case "\"": let s = try bytes(try count()); return s.allSatisfy { $0 < 128 } ? String(decoding: s, as: UTF8.self) : String(String.UnicodeScalarView(s.map { UnicodeScalar($0) }))
            case "c": let s = try bytes(try count()); return String(data: Data(s), encoding: .utf16LittleEndian) ?? ""
            case "S": return String(decoding: try bytes(try count()), as: UTF8.self)
            case "^": let n = try count(); guard n < kept.count else { throw Broken() }; return kept[n]
            case "o":
                let me = kept.count; kept.append(NSNull())
                var d: [String: Any] = [:]
                while try !ends("{") { let k = try name(); d[k] = try value() }
                _ = try count(); kept[me] = d
                return d
            case "A":
                let me = kept.count; kept.append(NSNull())
                let n = try count(); var a: [Any] = []
                for _ in 0..<n { a.append(try value()) }
                while try !ends("$") { _ = try value(); _ = try value() }
                _ = try count(); _ = try count(); kept[me] = a
                return a
            case "a":       // a list with holes: the places are written in order
                let me = kept.count; kept.append(NSNull())
                _ = try count(); var a: [Any] = []
                while try !ends("@") { _ = try value(); a.append(try value()) }
                _ = try count(); _ = try count(); kept[me] = a
                return a
            case ";":
                let me = kept.count; kept.append(NSNull())
                var d: [String: Any] = [:]
                while try !ends(":") { let k = try name(); d[k] = try value() }
                _ = try count(); kept[me] = d
                return d
            case "'":
                let me = kept.count; kept.append(NSNull())
                var a: [Any] = []
                while try !ends(",") { a.append(try value()) }
                _ = try count(); kept[me] = a
                return a
            default: throw Broken()
            }
        }
    }

    // MARK: LevelDB

    /// The newest writes: records cut into blocks of 32 KB, each record a batch of puts and deletes.
    /// `start` is where these bytes begin in the file. Returns where the last whole record ended.
    static func log(_ b: Bytes, from start: Int, _ each: Each) -> Int {
        var i = 0, done = 0, part: [UInt8] = []
        while i + 7 <= b.count {
            let left = 32768 - (start + i) % 32768
            if left < 7 { i += left; continue }
            let n = Int(number(b, i + 4, 2)), kind = b[i + 6]
            guard i + 7 + n <= b.count, kind != 0 || n != 0 else { break }      // still being written
            let piece = Bytes(rebasing: b[(i + 7)..<(i + 7 + n)])
            i += 7 + n
            switch kind {
            case 1: batch(piece, each); done = i
            case 2: part = Array(piece)
            case 3: part += piece
            case 4: part += piece; part.withUnsafeBytes { batch($0, each) }; part = []; done = i
            default: i += (32768 - (start + i) % 32768) % 32768
            }
        }
        return start + done
    }
    private static func batch(_ r: Bytes, _ each: Each) {
        guard r.count > 12 else { return }
        let order = number(r, 0, 8), n = number(r, 8, 4)
        var i = 12
        for k in 0..<n {
            guard i < r.count else { return }
            let isPut = r[i] == 1; i += 1
            guard let key = slice(r, &i) else { return }
            guard isPut else { continue }
            guard let value = slice(r, &i) else { return }
            each(key, order + k, value)
        }
    }
    private static func slice(_ b: Bytes, _ i: inout Int) -> Bytes? {
        guard let n = varint(b, &i), i + n <= b.count else { return nil }
        defer { i += n }
        return Bytes(rebasing: b[i..<(i + n)])
    }

    /// The older writes: sorted tables, with an index block that says where every data block is.
    static func table(_ b: Bytes, _ each: Each) {
        guard b.count > 48 else { return }
        var i = b.count - 48
        guard varint(b, &i) != nil, varint(b, &i) != nil, let at = varint(b, &i), let size = varint(b, &i) else { return }
        block(b, at, size) { _, handle in
            var j = 0
            guard let at = varint(handle, &j), let size = varint(handle, &j) else { return }
            block(b, at, size) { key, value in
                guard key.count >= 8 else { return }
                let tail = number(key, key.count - 8, 8)
                if tail & 255 == 1 { each(Bytes(rebasing: key[..<(key.count - 8)]), tail >> 8, value) }
            }
        }
    }
    private static func block(_ b: Bytes, _ at: Int, _ size: Int, _ each: (Bytes, Bytes) -> Void) {
        guard at >= 0, size >= 4, at + size < b.count else { return }
        let raw = Bytes(rebasing: b[at..<(at + size)])
        if b[at + size] == 1 { unsnappy(raw)?.withUnsafeBytes { entries($0, each) } } else { entries(raw, each) }
    }
    private static func entries(_ d: Bytes, _ each: (Bytes, Bytes) -> Void) {
        guard d.count >= 4 else { return }
        let end = d.count - 4 - 4 * Int(number(d, d.count - 4, 4))
        var i = 0, key: [UInt8] = []
        while i < end {
            guard let shared = varint(d, &i), let more = varint(d, &i), let length = varint(d, &i), shared <= key.count, i + more + length <= end else { return }
            key.removeSubrange(shared...); key += d[i..<(i + more)]; i += more
            key.withUnsafeBytes { each($0, Bytes(rebasing: d[i..<(i + length)])) }
            i += length
        }
    }
}
