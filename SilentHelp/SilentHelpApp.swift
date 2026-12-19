import AuthenticationServices
import MessageUI
import SwiftUI
import UserNotifications

@main
struct SilentHelpApp: App {
    @UIApplicationDelegateAdaptor(Notifications.self) private var notifications
    @StateObject private var state = AppState.shared

    var body: some Scene {
        WindowGroup { HomeView().environmentObject(state) }
    }
}

private struct HomeView: View {
    @EnvironmentObject private var state: AppState
    @AppStorage("onboardingComplete", store: AppState.defaults) private var onboardingComplete = false
    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack {
                List {
                    Section {
                        if !onboardingComplete {
                            NavigationLink("Turn on Quiet Checks") { OnboardingView() }
                        }
                        NavigationLink("Check Text") { ManualCheckView() }
                        Button("Quick Check-in") {
                            state.page = .checkIn
                        }
                        Button("Get Help Now") { state.page = .help }
                            .foregroundStyle(.red)
                    } header: { Text("Get support") }
                    Section("About SilentHelp") {
                        Text("A private check-in, not continuous monitoring. SilentHelp is not a medical device or an emergency service.")
                            .foregroundStyle(.secondary)
                    }
                }
                .navigationTitle("SilentHelp")
                .quietMarker()
            }
            .tabItem { Label("Home", systemImage: "heart") }.tag(0)
            NavigationStack { ActivityView() }
                .tabItem { Label("Activity", systemImage: "chart.bar") }.tag(1)
            NavigationStack { SettingsView() }
                .tabItem { Label("Settings", systemImage: "gearshape") }.tag(2)
        }
        .sheet(item: $state.page) { page in
            NavigationStack {
                Group {
                    switch page {
                    case .help: CrisisView(friend: false)
                    case .friend: CrisisView(friend: true)
                    case .talk: TalkView()
                    case .checkIn: MoodView()
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { state.page = nil }
                    }
                }
            }
        }
    }
}

private extension View {
    func quietMarker() -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            Text(AppState.screenMarker)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .background(.regularMaterial)
                .accessibilityHidden(true)
        }
    }
}

private struct OnboardingView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("onboardingComplete", store: AppState.defaults) private var completed = false
    @AppStorage("allowContext", store: AppState.defaults) private var allowContext = false
    @State private var notificationStatus: String?

    private let setup: [(String, [String], Bool)] = [
        ("Action Button or Back Tap", [
            "In Shortcuts, create a shortcut and add Take Screenshot → Extract Text from Image → SilentHelp: Check My Screen.",
            "Set Extracted text to the output of Extract Text from Image.",
            "Assign the shortcut under Settings → Action Button → Shortcut or Accessibility → Touch → Back Tap."
        ], false),
        ("Sleep or bedtime", [
            "In Shortcuts → Automation, add Sleep → Wind Down or Bedtime.",
            "Choose Run Immediately if available and add SilentHelp: Quick Check-in.",
            "Save it. A check-in opens SilentHelp; a locked iPhone may require unlocking."
        ], false),
        ("Share sheet", [
            "Create a shortcut named Check with SilentHelp; enable Show in Share Sheet in its details and accept Text.",
            "Add SilentHelp: Check Text with Shortcut Input as Text and Note or shared text as Source.",
            "Select text in another app, tap Share, then tap Check with SilentHelp."
        ], false),
        ("Incoming messages", [
            "In Shortcuts → Automation, choose Message and select a sender or use the filters your iOS version offers.",
            "Add SilentHelp: Check Text. Set Text to the incoming message text if Shortcuts supplies it; set Source to Incoming message.",
            "Choose Run Immediately if available, turn off Notify When Run if offered, and test with a consenting contact."
        ], true),
        ("App opened or closed", [
            "In Shortcuts → Automation, choose App, select apps other than SilentHelp, and choose Is Opened or Is Closed.",
            "Add Wait (3–5 seconds), then Take Screenshot → Extract Text from Image → SilentHelp: Check My Screen.",
            "Choose Run Immediately if available. If capture is blocked, substitute a Show Notification action reminding you to check in."
        ], true),
        ("Late-night rhythm", [
            "In Shortcuts → Automation, choose Time of Day and set a daily time such as 1 a.m.",
            "Add SilentHelp: Log Rhythm Signal with Kind set to Late night. A schedule records the trigger, not proof you were awake.",
            "Choose Run Immediately if available, and turn off Notify When Run if offered."
        ], false)
    ]

    var body: some View {
        List {
            Section {
                Text("You choose which checks to set up. SilentHelp can’t read other apps on its own. Only text you supply through Shortcuts or submit here is checked.")
                Toggle("Allow online context checks", isOn: $allowContext)
                Text("When enabled, candidate text may go to your configured server and its AI provider. Clear results and local crisis hits aren’t sent. Without online context, ambiguous candidates receive a cautious support result.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("Enable notifications") {
                    Task {
                        let allowed = (try? await UNUserNotificationCenter.current()
                            .requestAuthorization(options: [.alert, .sound])) ?? false
                        notificationStatus = allowed ? "Notifications enabled" : "You can enable notifications in iPhone Settings."
                    }
                }
                if let notificationStatus { Text(notificationStatus) }
            }
            Section("Set up in Apple Shortcuts") {
                ForEach(setup, id: \.0) { item in
                    DisclosureGroup(item.0) {
                        if item.2 { Text("Verify on your iPhone before relying on this automation.").font(.footnote) }
                        ForEach(Array(item.1.enumerated()), id: \.offset) { step in
                            Text("\(step.offset + 1). \(step.element)")
                        }
                    }
                }
            }
            Section {
                Button("Finish setup") {
                    completed = true
                    dismiss()
                }
            }
        }
        .navigationTitle("Turn on Quiet Checks")
        .quietMarker()
    }
}

private struct ManualCheckView: View {
    @EnvironmentObject private var state: AppState
    @State private var text = ""
    @State private var verdict: Verdict?
    @State private var working = false

    var body: some View {
        Form {
            Section("Text to check") {
                TextField("Type or paste text", text: $text, axis: .vertical)
                    .lineLimit(3...6)
                    .accessibilityIdentifier("check-input")
                Button("Run Check") {
                    let input = text
                    text = ""
                    working = true
                    verdict = nil
                    Task {
                        let result = await state.check(input, source: .note, notify: false)
                        verdict = result
                        working = false
                    }
                }
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || working)
                if working { ProgressView("Checking") }
            }
            if let verdict {
                let decision = ResponseDecision.decide(verdict.severity.rawValue)
                Section("Result") {
                    Text("Severity: \(verdict.severity.title)").accessibilityIdentifier("check-result")
                    Text(decision.message ?? "No check-in suggested for this text.")
                    if decision.routeToHuman {
                        NavigationLink("View crisis support") { CrisisView(friend: false) }
                    } else if verdict.severity != .none {
                        NavigationLink("Talk it through") { TalkView() }
                    }
                }
            }
        }
        .navigationTitle("Check Text")
        .quietMarker()
    }
}

private struct CrisisView: View {
    let friend: Bool
    @AppStorage("trustedContact", store: AppState.defaults) private var contact = ""
    @State private var showDraft = false
    @State private var draftComposer: Draft?

    private let draft = "Hi, I’m having a hard time and could use some support. Are you available to talk?"

    var body: some View {
        List {
            Section {
                Text(friend
                     ? "If someone’s message worried you, you can check in with them and offer to help them find support. If they’re in immediate danger, call local emergency services."
                     : "If you’re in immediate danger, call local emergency services. You don’t have to go through this alone.")
            }
            Section("U.S. crisis resources") {
                Link("Call 988", destination: URL(string: "tel:988")!)
                Link("Text 988", destination: URL(string: "sms:988")!)
                if MFMessageComposeViewController.canSendText() {
                    Button("Text HOME to 741741") { draftComposer = Draft(recipients: ["741741"], body: "HOME") }
                } else {
                    Link("Text HOME to 741741", destination: URL(string: "sms:741741")!)
                }
            }
            if !friend {
                Section("Someone you trust") {
                    Button("Prepare a message") { showDraft.toggle() }
                    if showDraft {
                        Text(draft)
                        if MFMessageComposeViewController.canSendText() {
                            Button("Open draft in Messages") {
                                let number = contact.filter { "0123456789+".contains($0) }
                                draftComposer = Draft(recipients: number.isEmpty ? [] : [number], body: draft)
                            }
                        }
                        Text("Nothing is sent until you tap Send in Messages.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle(friend ? "Help a Friend" : "Crisis support")
        .navigationBarTitleDisplayMode(.inline)
        .quietMarker()
        .sheet(item: $draftComposer) { DraftComposer(draft: $0) }
    }
}

private struct Draft: Identifiable {
    let id = UUID()
    let recipients: [String]
    let body: String
}

private struct DraftComposer: UIViewControllerRepresentable {
    let draft: Draft
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(dismiss: dismiss) }

    func makeUIViewController(context: Context) -> MFMessageComposeViewController {
        let controller = MFMessageComposeViewController()
        controller.messageComposeDelegate = context.coordinator
        controller.recipients = draft.recipients
        controller.body = draft.body
        return controller
    }

    func updateUIViewController(_ uiViewController: MFMessageComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMessageComposeViewControllerDelegate {
        let dismiss: DismissAction

        init(dismiss: DismissAction) { self.dismiss = dismiss }

        func messageComposeViewController(_ controller: MFMessageComposeViewController,
                                          didFinishWith result: MessageComposeResult) {
            dismiss()
        }
    }
}

private struct TalkView: View {
    var body: some View {
        List {
            Text("Take a quiet moment. If it feels right, reach out to someone you trust and tell them what would help today.")
            Link("Open SilentHelp on the web", destination: URL(string: "https://silenthelp.org/app#chat")!)
            NavigationLink("View crisis support") { CrisisView(friend: false) }
        }
        .navigationTitle("Talk it through")
        .quietMarker()
    }
}

private struct MoodView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        List {
            Button("Doing okay") { state.recordMood(.none) }
            Button("Having a hard time") { state.recordMood(.moderate) }
            Button("I need support now") { state.recordMood(.high) }
        }
        .navigationTitle("How are you right now?")
        .quietMarker()
    }
}

private struct ActivityView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        List {
            Section("Today’s activity") {
                LabeledContent("Checks", value: "\(state.countToday("check"))")
                LabeledContent("Online context attempts", value: "\(state.countToday("context_request"))")
                LabeledContent("Alerts posted", value: "\(state.countToday("alert"))")
            }
            Section("Shortcuts health") {
                ForEach(ShortcutAction.allCases, id: \.self) { action in
                    LabeledContent(action.rawValue) {
                        if let date = state.lastRun(action) { Text(date, style: .relative) }
                        else { Text("Not run yet") }
                    }
                }
                Text("Last run means the action was called, not that an automation is enabled.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Activity")
        .quietMarker()
    }
}

private struct SettingsView: View {
    @EnvironmentObject private var state: AppState
    @AppStorage("allowContext", store: AppState.defaults) private var allowContext = false
    @AppStorage("server", store: AppState.defaults) private var server = Backend.defaultServer
    @AppStorage("trustedContact", store: AppState.defaults) private var contact = ""
    @State private var draftServer = ""
    @State private var paired = false
    @State private var message = ""
    @State private var session: ASWebAuthenticationSession?
    @State private var presenter = PairingPresenter()

    var body: some View {
        Form {
            Section("Quiet Checks") {
                NavigationLink("Turn on Quiet Checks") { OnboardingView() }
                Toggle("Allow online context checks", isOn: $allowContext)
                if state.snoozedUntil > Date() { Button("Resume notifications") { state.resume() } }
            }
            Section("Server and pairing") {
                TextField("HTTPS server", text: $draftServer)
                    .keyboardType(.URL).textContentType(.URL)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Save server") {
                    guard let value = Backend.normalizedServer(draftServer) else {
                        message = "Enter an HTTPS server address without a path."
                        return
                    }
                    if value != server {
                        DeviceToken.disconnect()
                        allowContext = false
                        paired = false
                    }
                    server = value
                    draftServer = value
                    message = "Server saved."
                }
                if paired {
                    Button("Disconnect account", role: .destructive) {
                        DeviceToken.disconnect()
                        paired = false
                        message = "Disconnected on this device."
                    }
                } else {
                    Button("Pair account") { pair() }.disabled(session != nil)
                }
                if !message.isEmpty { Text(message).font(.footnote) }
                Text("Pairing is used for rhythm signals, not text checks.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("Trusted contact") {
                TextField("Phone number (optional)", text: $contact)
                    .keyboardType(.phonePad).textContentType(.telephoneNumber)
            }
        }
        .navigationTitle("Settings")
        .quietMarker()
        .onAppear {
            draftServer = server
            paired = DeviceToken.stored?.server == server
        }
    }

    private func pair() {
        guard let url = URL(string: server + "/pair-agent") else { return }
        let expected = server
        let flow = ASWebAuthenticationSession(url: url, callbackURLScheme: "silenthelp") { callback, _ in
            Task { @MainActor in
                defer { session = nil }
                guard server == expected, callback?.host == "pair", let callback,
                      let token = URLComponents(url: callback, resolvingAgainstBaseURL: false)?
                          .queryItems?.first(where: { $0.name == "token" })?.value, !token.isEmpty else {
                    message = "Pairing wasn’t completed. Sign in on the server and try again."
                    return
                }
                do {
                    try await Backend(server: expected).verifyPairing(token)
                    paired = server == expected && DeviceToken.save(token, server: expected)
                    message = paired ? "Account connected." : "Couldn’t store the pairing token."
                } catch { message = "The server couldn’t verify this pairing." }
            }
        }
        flow.presentationContextProvider = presenter
        session = flow
        if !flow.start() { session = nil; message = "Couldn’t open pairing." }
    }
}

private final class PairingPresenter: NSObject, ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow) ?? ASPresentationAnchor()
    }
}
