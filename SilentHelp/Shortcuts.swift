import AppIntents

enum TextSource: String, AppEnum {
    case message, screen, note
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Text source"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] =
        [.message: "Incoming message", .screen: "Screen", .note: "Note or shared text"]
}

enum RhythmKind: String, AppEnum {
    case lateNight = "late_night", appOpen = "app_open", bedtime
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Rhythm signal"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] =
        [.lateNight: "Late night", .appOpen: "App opened", .bedtime: "Bedtime"]
}

struct CheckText: AppIntent {
    static let title: LocalizedStringResource = "Check Text"
    static let description = IntentDescription("Checks text you supply and returns its SilentHelp severity.")

    @Parameter(title: "Text", requestValueDialog: "What text would you like SilentHelp to check?")
    var text: String?
    @Parameter(title: "Source", default: .note) var source: TextSource
    static var parameterSummary: some ParameterSummary { Summary("Check \(\.$text) from \(\.$source)") }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let input = try await Self.resolveText(text) { try await $text.requestValue() }
        AppState.shared.recordRun(.text)
        let result = await AppState.shared.check(input, source: InputSource(rawValue: source.rawValue) ?? .note, notify: true)
        return .result(value: result.severity.rawValue)
    }

    static func resolveText(_ text: String?, request: () async throws -> String) async rethrows -> String {
        if let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return text }
        return try await request()
    }
}

struct CheckMyScreen: AppIntent {
    static let title: LocalizedStringResource = "Check My Screen"
    static let description = IntentDescription("Checks OCR text from a screenshot supplied by your shortcut.")
    @Parameter(title: "Extracted text") var text: String
    static var parameterSummary: some ParameterSummary { Summary("Check screen text \(\.$text)") }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        AppState.shared.recordRun(.screen)
        let result = await AppState.shared.check(text, source: .screen, notify: true)
        return .result(value: result.severity.rawValue)
    }
}

struct LogRhythmSignal: AppIntent {
    static let title: LocalizedStringResource = "Log Rhythm Signal"
    static let description = IntentDescription("Logs the kind of event, without text.")
    @Parameter(title: "Kind") var kind: RhythmKind
    static var parameterSummary: some ParameterSummary { Summary("Log \(\.$kind)") }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Bool> {
        AppState.shared.recordRun(.rhythm)
        return .result(value: await AppState.shared.logRhythm(kind.rawValue))
    }
}

struct QuickCheckIn: AppIntent {
    static let title: LocalizedStringResource = "Quick Check-in"
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppState.shared.recordRun(.checkIn)
        AppState.shared.page = .checkIn
        return .result()
    }
}

struct GetHelpNow: AppIntent {
    static let title: LocalizedStringResource = "Get Help Now"
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppState.shared.recordRun(.help)
        AppState.shared.page = .help
        return .result()
    }
}

struct SilentHelpShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: CheckText(), phrases: ["Check text with \(.applicationName)"],
                    shortTitle: "Check Text", systemImageName: "text.magnifyingglass")
        AppShortcut(intent: CheckMyScreen(), phrases: ["Check my screen with \(.applicationName)"],
                    shortTitle: "Check My Screen", systemImageName: "viewfinder")
        AppShortcut(intent: LogRhythmSignal(), phrases: ["Log a rhythm signal with \(.applicationName)"],
                    shortTitle: "Log Rhythm Signal", systemImageName: "moon")
        AppShortcut(intent: QuickCheckIn(), phrases: ["Check in with \(.applicationName)"],
                    shortTitle: "Quick Check-in", systemImageName: "heart")
        AppShortcut(intent: GetHelpNow(), phrases: ["Get help with \(.applicationName)"],
                    shortTitle: "Get Help Now", systemImageName: "lifepreserver")
    }
}
