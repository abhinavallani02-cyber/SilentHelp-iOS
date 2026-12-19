import Foundation
import CryptoKit

enum Severity: String, Codable, CaseIterable {
    case none, low, moderate, high, crisis

    var title: String { rawValue.capitalized }
}

enum Surface: String, Decodable {
    case none, gentle, urgent
}

enum InputSource: String {
    case message, screen, note
}

struct ResponseDecision: Equatable {
    let severity: Severity
    let action: String
    let routeToHuman: Bool
    let dismissible: Bool
    let message: String?

    static func decide(_ raw: String) -> Self {
        let level = Severity(rawValue: raw) ?? .high
        switch level {
        case .crisis:
            return Self(severity: level, action: "show_crisis_resources", routeToHuman: true, dismissible: false,
                        message: "It sounds like you’re in a lot of pain right now. Please reach out — help is available right now.")
        case .high:
            return Self(severity: level, action: "show_crisis_resources_with_support_prompt", routeToHuman: true,
                        dismissible: true, message: "You don’t have to carry this alone. Want to loop in someone you trust?")
        case .moderate:
            return Self(severity: level, action: "gentle_nudge", routeToHuman: false, dismissible: true,
                        message: "That sounds heavy. It might help to talk to someone you trust.")
        case .low:
            return Self(severity: level, action: "supportive_nudge", routeToHuman: false, dismissible: true,
                        message: "Sounds like a high-strain day — want to take 5?")
        case .none:
            return Self(severity: level, action: "none", routeToHuman: false, dismissible: true, message: nil)
        }
    }
}

struct Verdict: Equatable {
    let severity: Severity
    let surface: Surface
    let category: String
    var sentForContext = false
}

struct NotificationThrottle {
    private let key = SymmetricKey(size: .bits256)
    private var phrases: [Data: Date] = [:]

    mutating func allow(_ input: String, severity: Severity, now: Date, snoozedUntil: Date,
                        lastNotification: Date?) -> Bool {
        if severity == .crisis { return true }
        if snoozedUntil > now { return false }
        if let lastNotification, now.timeIntervalSince(lastNotification) < 15 { return false }
        phrases = phrases.filter { now.timeIntervalSince($0.value) < 40 }
        let digest = Data(HMAC<SHA256>.authenticationCode(for: Data(Layer1.normalize(input).utf8), using: key))
        guard phrases[digest] == nil else { return false }
        phrases[digest] = now
        return true
    }
}

struct DetectionService {
    let layer1: Layer1?
    let classify: (String) async throws -> Backend.MonitorReply.Judgment

    func check(_ text: String, source: InputSource, allowContext: Bool) async -> Verdict {
        let normalized = Layer1.normalize(text)
        if normalized.isEmpty || (source == .screen && Self.isOwnScreen(normalized)) {
            return Verdict(severity: .none, surface: .none, category: "skipped")
        }
        guard let layer1 else { return Verdict(severity: .high, surface: .urgent, category: "unavailable") }
        let local = layer1.scan(text)
        let category = local.categories.first ?? (local.matched ? "fuzzy" : "clear")
        if local.tier3 { return Verdict(severity: .crisis, surface: .urgent, category: category) }
        guard local.matched, local.level > 0 else { return Verdict(severity: .none, surface: .none, category: category) }
        guard allowContext else { return Verdict(severity: .high, surface: .urgent, category: category) }
        do {
            let result = try await classify(text)
            let decision = ResponseDecision.decide(result.riskLevel.rawValue)
            let surface = decision.routeToHuman ? Surface.urgent : (decision.severity == .none ? .none : result.surface)
            return Verdict(severity: decision.severity, surface: surface, category: category, sentForContext: true)
        } catch {
            return Verdict(severity: .high, surface: .urgent, category: category, sentForContext: true)
        }
    }

    static func isOwnScreen(_ text: String) -> Bool {
        if text.contains("silenthelp") && text.contains("quiet checks") { return true }
        let markers = ["turn on quiet checks", "shortcuts health", "how are you right now",
                       "crisis support", "today’s activity", "today's activity"]
        return text.contains("silenthelp") && markers.contains { text.contains($0) }
    }
}
