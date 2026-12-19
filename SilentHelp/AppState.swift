import SwiftUI
import UserNotifications

enum ShortcutAction: String, CaseIterable {
    case text = "Check Text", screen = "Check My Screen", rhythm = "Log Rhythm Signal"
    case checkIn = "Quick Check-in", help = "Get Help Now"
}

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()
    static let screenMarker = "SilentHelp • Quiet Checks"
    static var defaults: UserDefaults {
        if let name = Bundle.main.object(forInfoDictionaryKey: "SilentHelpAppGroup") as? String,
           !name.isEmpty, let group = UserDefaults(suiteName: name) {
            #if !targetEnvironment(simulator)
            return group
            #else
            _ = group
            #endif
        }
        return .standard
    }

    enum Page: String, Identifiable {
        case help, friend, talk, checkIn
        var id: String { rawValue }
    }

    private struct Event: Codable {
        let category: String
        let level: Severity
        let timestamp: Date
    }

    @Published var page: Page?
    @Published private(set) var changed = 0
    private let defaults = AppState.defaults
    private lazy var layer1 = try? Layer1()
    private var throttle = NotificationThrottle()
    private var pendingAlert = false
    private var events: [Event] {
        get {
            guard let data = defaults.data(forKey: "events") else { return [] }
            return (try? JSONDecoder().decode([Event].self, from: data)) ?? []
        }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: "events") }
    }

    var backend: Backend { Backend(server: defaults.string(forKey: "server") ?? Backend.defaultServer) }

    func recordRun(_ action: ShortcutAction) {
        defaults.set(Date(), forKey: "run." + action.rawValue)
        changed += 1
    }

    func lastRun(_ action: ShortcutAction) -> Date? {
        defaults.object(forKey: "run." + action.rawValue) as? Date
    }

    func countToday(_ category: String) -> Int {
        events.filter { $0.category == category && Calendar.current.isDateInToday($0.timestamp) }.count
    }

    private func record(_ category: String, _ level: Severity) {
        let now = Date()
        let recent = events.filter { now.timeIntervalSince($0.timestamp) < 2 * 24 * 60 * 60 }
        events = Array(recent.suffix(1_999)) + [Event(category: category, level: level, timestamp: now)]
        changed += 1
    }

    func check(_ text: String, source: InputSource, notify: Bool) async -> Verdict {
        let backend = backend
        let service = DetectionService(layer1: layer1, classify: backend.classify)
        let verdict = await service.check(text, source: source, allowContext: defaults.bool(forKey: "allowContext"))
        guard verdict.category != "skipped" else { return verdict }
        record("check", verdict.severity)
        if verdict.sentForContext { record("context_request", verdict.severity) }
        if notify && verdict.surface != .none {
            await notifyIfAllowed(text, source: source, verdict: verdict)
        }
        return verdict
    }

    func logRhythm(_ kind: String) async -> Bool {
        record("rhythm." + kind, .none)
        do {
            try await backend.logRhythm(kind)
            return true
        } catch { return false }
    }

    func recordMood(_ level: Severity) {
        record("check_in", level)
        if level == .high { page = .help }
        else { page = nil }
    }

    func snooze() {
        defaults.set(Date().addingTimeInterval(3_600), forKey: "snoozedUntil")
        changed += 1
    }

    var snoozedUntil: Date { defaults.object(forKey: "snoozedUntil") as? Date ?? .distantPast }
    func resume() {
        defaults.removeObject(forKey: "snoozedUntil")
        changed += 1
    }

    private func notifyIfAllowed(_ text: String, source: InputSource, verdict: Verdict) async {
        let now = Date()
        let last = defaults.object(forKey: "lastNotification") as? Date
        guard (!pendingAlert || verdict.severity == .crisis),
              throttle.allow(text, severity: verdict.severity, now: now,
                             snoozedUntil: snoozedUntil, lastNotification: last) else { return }
        let reservesSlot = verdict.severity != .crisis
        if reservesSlot { pendingAlert = true }
        defer { if reservesSlot { pendingAlert = false } }
        let content = UNMutableNotificationContent()
        content.title = source == .message ? "Help a friend" : "SilentHelp check-in"
        if source == .message {
            content.body = verdict.surface == .urgent ? "A message may need attention. Open for ways to help." :
                "A message sounded heavy. Open for ways to check in."
        } else {
            content.body = verdict.surface == .urgent ? "Support is available now. Open for crisis resources." :
                "Hey — that sounded heavy."
        }
        content.categoryIdentifier = Notifications.category
        content.userInfo = ["page": source == .message ? Page.friend.rawValue :
            (verdict.surface == .urgent ? Page.help.rawValue : Page.talk.rawValue)]
        content.interruptionLevel = verdict.surface == .urgent ? .timeSensitive : .active
        content.sound = .default
        let center = UNUserNotificationCenter.current()
        let authorization = await center.notificationSettings().authorizationStatus
        guard [.authorized, .provisional, .ephemeral].contains(authorization) else { return }
        do {
            try await center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
            defaults.set(now, forKey: "lastNotification")
            record("alert", verdict.severity)
        } catch {}
    }
}

final class Notifications: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    static let category = "SILENTHELP_CHECK_IN"

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let actions = [
            UNNotificationAction(identifier: "TALK", title: "Talk it through", options: .foreground),
            UNNotificationAction(identifier: "SNOOZE", title: "Ignore 1h"),
            UNNotificationAction(identifier: "DISMISS", title: "Dismiss")
        ]
        center.setNotificationCategories([UNNotificationCategory(identifier: Self.category, actions: actions,
                                                                   intentIdentifiers: [])])
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions { [.banner, .list, .sound] }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let action = response.actionIdentifier
        let destination = response.notification.request.content.userInfo["page"] as? String
        await MainActor.run {
            if action == "SNOOZE" { AppState.shared.snooze() }
            if action == "TALK" || action == UNNotificationDefaultActionIdentifier,
               let destination, let page = AppState.Page(rawValue: destination) {
                AppState.shared.page = page
            }
        }
    }
}
