import UserNotifications

/// Tells about things that were left open. Each thing is mentioned once; an open tunnel is repeated daily.
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()
    private let store = UserDefaults.standard
    /// What macOS allows, which can differ from what the menu asks for.
    private(set) var isBlocked = false
    static let tunnelAfter: TimeInterval = 3600

    var isOn: Bool {
        get { store.object(forKey: "notify") as? Bool ?? true }
        set { store.set(newValue, forKey: "notify"); if newValue { askPermission() } }
    }

    func start() { center.delegate = self; if isOn { askPermission() } }

    private func askPermission() {
        center.requestAuthorization(options: [.alert, .sound]) { granted, error in
            DispatchQueue.main.async { self.isBlocked = !granted }
        }
    }

    func check(_ snapshot: Snapshot) {
        guard isOn else { return }
        center.getNotificationSettings { s in DispatchQueue.main.async { self.isBlocked = s.authorizationStatus == .denied } }
        // Nothing counts as told while macOS would swallow the message.
        guard !isBlocked else { return }
        let now = Date()
        var told = (store.dictionary(forKey: "told") as? [String: Date] ?? [:]).filter { now.timeIntervalSince($0.value) < 30 * Collector.day }
        let messages = Self.messages(for: snapshot, told: &told, now: now)
        store.set(told, forKey: "told")
        for m in messages { send(m.title, m.body, id: m.id) }
    }

    /// Pure, so it can be tested without sending anything.
    static func messages(for snapshot: Snapshot, told: inout [String: Date], now: Date) -> [(id: String, title: String, body: String)] {
        var result: [(id: String, title: String, body: String)] = []
        let tunnels = snapshot.projects.flatMap { p in p.services.filter { $0.kind == .tunnel }.map { (p.name, $0) } }
        for (project, tunnel) in tunnels where tunnel.age > tunnelAfter {
            if let last = told[tunnel.id], now.timeIntervalSince(last) < Collector.day { continue }
            told[tunnel.id] = now
            result.append((tunnel.id, "A public tunnel is still open", "\(project) has been exposed for \(duration(tunnel.age)). You can close the tunnel in the widget."))
        }
        var forgotten: [Project] = []
        for p in snapshot.projects {
            let old = p.services.filter { $0.kind != .tunnel && $0.age > Collector.day }
            // A container keeps its id when it is started again, so a young one counts as new.
            for s in p.services where s.kind != .tunnel && s.age < Collector.day { told[s.id] = nil }
            if old.contains(where: { told[$0.id] == nil }) { forgotten.append(p) }
            for s in old where told[s.id] == nil { told[s.id] = now }
        }
        if !forgotten.isEmpty {
            let list = forgotten.map { "\($0.name) (\(duration($0.age)))" }.joined(separator: ", ")
            result.append(("forgotten", forgotten.count == 1 ? "A project was left open" : "\(forgotten.count) projects were left open", "Open for more than a day: \(list)"))
        }
        return result
    }

    func send(_ title: String, _ body: String, id: String) {
        let content = UNMutableNotificationContent()
        content.title = title; content.body = body; content.sound = .default
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) { done([.banner, .list, .sound]) }
}
