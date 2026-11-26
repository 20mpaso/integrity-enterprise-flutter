import UIKit
import UserNotifications
import BackgroundTasks
import CryptoKit

/// Local notifications plus OS-scheduled refresh; this is not an APNs push service.
/// All mutable state is confined to the main queue.
final class IOSNotifications: NSObject, UNUserNotificationCenterDelegate {
    static let shared = IOSNotifications()
    static let taskID = "mw.integrity.business.notifications"
    private let center = UNUserNotificationCenter.current()
    private let vault = SecureVault.shared
    private var tapped = false
    private var generation = UUID()
    private var queued = Set<String>()
    private var current = Set<String>()
    private var network: URLSessionDataTask?
    private let session = URLSession(configuration: .ephemeral)

    func register() {
        center.delegate = self
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.taskID, using: .main) { task in
            guard let refresh = task as? BGAppRefreshTask else { task.setTaskCompleted(success: false); return }
            self.refresh(refresh)
        }
    }
    private func config() throws -> [String: String]? {
        guard let raw = try vault.read("notification-config") else { return nil }
        return try JSONDecoder().decode([String: String].self, from: Data(raw.utf8))
    }
    func configure(token: String, scope: String) throws {
        guard token.range(of: "^[a-fA-F0-9]{64}$", options: .regularExpression) != nil, !scope.isEmpty, scope.count <= 180 else { throw DeviceError.message("Invalid notification configuration.") }
        if let old = try config(), old["scope"] != scope { try stop() }
        try vault.write("notification-config", String(decoding: JSONEncoder().encode(["token": token, "scope": scope]), as: UTF8.self))
        center.getNotificationSettings { settings in
            if settings.authorizationStatus == .notDetermined { self.center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in } }
        }
        schedule()
    }
    func schedule() {
        guard (try? config()) != nil else { return }
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.taskID)
        let request = BGAppRefreshTaskRequest(identifier: Self.taskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        // iOS decides when to run this and may reject when Background App Refresh is off.
        try? BGTaskScheduler.shared.submit(request)
    }
    func stop() throws {
        generation = UUID(); network?.cancel(); network = nil; queued.removeAll(); current.removeAll(); tapped = false
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.taskID)
        center.removeAllPendingNotificationRequests(); center.removeAllDeliveredNotifications()
        try vault.delete("notification-config"); try vault.delete("notification-seen")
    }
    func takeTap() -> Bool { let value = tapped; tapped = false; return value }
    func noteTap(_ response: UNNotificationResponse) {
        if response.notification.request.content.userInfo["integrity"] as? Bool == true { tapped = true }
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        DispatchQueue.main.async { self.noteTap(response); completionHandler() }
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }
    private func seen() -> Set<String> {
        guard let raw = try? vault.read("notification-seen"), let list = try? JSONDecoder().decode([String].self, from: Data(raw.utf8)) else { return [] }
        return Set(list)
    }
    private func saveSeen(_ values: Set<String>) {
        if let data = try? JSONEncoder().encode(values.sorted()) { try? vault.write("notification-seen", String(decoding: data, as: UTF8.self)) }
    }
    private func identifier(_ raw: String) -> String {
        "integrity." + SHA256.hash(data: Data(raw.utf8)).map { String(format: "%02x", $0) }.joined()
    }
    func show(_ items: [[String: String]], expectedToken: String? = nil, completion: @escaping () -> Void = {}) {
        guard items.count <= 500, let active = try? config(), let token = active["token"], expectedToken == nil || expectedToken == token else { completion(); return }
        let run = generation
        center.getNotificationSettings { settings in
            DispatchQueue.main.async {
                guard self.generation == run, (try? self.config())?["token"] == token,
                      settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { completion(); return }
                let valid = items.filter { !$0["id", default: ""].isEmpty && $0["id", default: ""].count <= 200 && $0["title"] != nil && $0["body"] != nil }
                self.current = Set(valid.map { self.identifier($0["id"]!) })
                let old = self.seen()
                let removed = Array(old.subtracting(self.current))
                self.center.removeDeliveredNotifications(withIdentifiers: removed); self.center.removePendingNotificationRequests(withIdentifiers: removed)
                self.saveSeen(old.intersection(self.current))
                let group = DispatchGroup()
                for item in valid {
                    let id = self.identifier(item["id"]!)
                    if old.contains(id) || self.queued.contains(id) { continue }
                    self.queued.insert(id)
                    let content = UNMutableNotificationContent()
                    content.title = String(item["title"]!.prefix(120)); content.body = String(item["body"]!.prefix(500))
                    content.sound = .default; content.userInfo = ["integrity": true]; content.threadIdentifier = "integrity-updates"
                    group.enter()
                    self.center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil)) { error in
                        DispatchQueue.main.async {
                            defer { group.leave() }
                            guard self.generation == run else { self.center.removeDeliveredNotifications(withIdentifiers: [id]); self.center.removePendingNotificationRequests(withIdentifiers: [id]); return }
                            self.queued.remove(id)
                            if error == nil && self.current.contains(id) { var saved = self.seen(); saved.insert(id); self.saveSeen(saved) }
                            else if !self.current.contains(id) { self.center.removeDeliveredNotifications(withIdentifiers: [id]); self.center.removePendingNotificationRequests(withIdentifiers: [id]) }
                        }
                    }
                }
                group.notify(queue: .main, execute: completion)
            }
        }
    }
    private func refresh(_ task: BGAppRefreshTask) {
        schedule()
        let done = BackgroundCompletion(task)
        guard let active = try? config(), let token = active["token"] else { done.finish(false); return }
        let run = generation
        var request = URLRequest(url: URL(string: "https://jpyudgybisrpojbatxuz.supabase.co/rest/v1/rpc/integrity_notification_poll")!)
        request.httpMethod = "POST"; request.timeoutInterval = 20
        request.setValue("sb_publishable_Wozr6D0vfnBk2rqC0SE6zg_l-Xt1PRe", forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONEncoder().encode(["p_token": token])
        let connection = session.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                guard !done.finished else { return }
                guard self.generation == run, (try? self.config())?["token"] == token else { done.finish(false); return }
                guard error == nil, (response as? HTTPURLResponse)?.statusCode == 200, let data = data, data.count <= 512 * 1024,
                      let result = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let active = result["active"] as? Bool else { done.finish(false); return }
                if !active { try? self.stop(); done.finish(true); return }
                guard let items = result["notifications"] as? [[String: String]] else { done.finish(false); return }
                self.show(items, expectedToken: token) { done.finish(true) }
            }
        }
        network = connection
        task.expirationHandler = { connection.cancel(); done.finish(false) }
        connection.resume()
    }
}
private final class BackgroundCompletion {
    private let lock = NSLock()
    private var completed = false
    private let task: BGTask
    init(_ task: BGTask) { self.task = task }
    var finished: Bool { lock.lock(); defer { lock.unlock() }; return completed }
    func finish(_ success: Bool) { lock.lock(); guard !completed else { lock.unlock(); return }; completed = true; lock.unlock(); task.setTaskCompleted(success: success) }
}
