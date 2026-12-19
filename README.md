# SilentHelp for iPhone

SilentHelp checks text you explicitly share or pass from an Apple Shortcuts automation. It does not read typing, messages, screenshots, or other apps in the background on its own. No keyboard extension is installed. SilentHelp is not a medical device or an emergency service.

## Try it

**Simulator (Mac with Xcode):** download the **SilentHelp-iOS-Simulator** artifact from a successful [iOS workflow run](../../actions) and extract **SilentHelp-Simulator.zip** inside it. Boot an iPhone simulator and drag **SilentHelp.app** onto it, or run `xcrun simctl install booted /path/to/SilentHelp.app`. This is not a physical-iPhone build.

In the app, try **Home → Check Text** with ordinary sample text, or **Get Help Now** to preview U.S. crisis resources. Drafts are never sent by the app. To try alerts, open **Turn on Quiet Checks**, enable notifications, and run a SilentHelp action in Shortcuts.

## Set up Quiet Checks

Shortcuts automations are created and enabled by you. Search for **SilentHelp** in the Shortcuts action picker. Where offered, choose **Run Immediately** and turn off **Notify When Run**.

| Trigger | In Apple Shortcuts |
| --- | --- |
| Action Button / Back Tap | Create a shortcut: **Take Screenshot → Extract Text from Image → Check My Screen**. Pass the OCR output. Assign it under **Settings → Action Button** or **Accessibility → Touch → Back Tap**. |
| Sleep / bedtime | Add a **Sleep** automation at Wind Down or Bedtime and use **Quick Check-in**. The app opens for a three-option check-in. |
| Share sheet | Create **Check with SilentHelp**, enable **Show in Share Sheet**, and accept **Text**. Pass **Shortcut Input** to **Check Text** with source **Note or shared text**. |
| Incoming message **[verify]** | Create a **Message** automation with your desired filters. If iOS exposes received text, pass it to **Check Text**, source **Incoming message**. Test only with a consenting contact. Alerts use Help a Friend framing. |
| App opened/closed **[verify]** | Choose the apps (not SilentHelp), wait 3–5 seconds, then run **Take Screenshot → Extract Text from Image → Check My Screen**. If iOS blocks capture, replace it with **Show Notification** as a reminder to check in. |
| Late-night schedule | Add a daily **Time of Day** automation with **Log Rhythm Signal → Late night**. A scheduled event is not evidence that you were awake. |

**Get Help Now** also works on its own as an app shortcut. **Activity → Shortcuts health** shows the most recent run per action, not whether an automation is enabled. Setup instructions are also in the app; v0.1 does not distribute unverified iCloud links or screenshots.

## Privacy and backend compatibility

- The Swift Layer 1 filter runs locally. Clear text, self-screen OCR, and locally resolved crisis hits do not go to the server. Raw input is not logged or persisted by the app; the local activity log holds category, level, and time only.
- **Allow online context checks** is off by default. If enabled, only Layer 1 candidates go to the server, which may send them to its AI provider. Server/timeout errors fall back to High. Without online context, unresolved candidates take the same cautious support path. Review the [service privacy policy](https://silenthelp.org/privacy) and get permission before sharing anyone else’s text.
- The hosted app uses an **anonymous** `/api/monitor` request. The public backend’s authenticated monitor can automatically email a trusted contact and include a text excerpt after repeated tier-3 events. This app does not authenticate text requests. A custom HTTPS server uses stateless `/classify` instead, because `/api/monitor` can treat loopback traffic as the owner even without credentials.
- Pairing uses `/pair-agent`; sign into the website in the pairing browser and try Pair again if redirected to the web app. The Keychain token attaches to paired rhythm requests only; the upstream server may invalidate a previously issued device token when it issues a new one. The backend accepts the rhythm kind but its scoring expects numeric measurements; the app does not invent those measurements or claim that the server derived a trend. Mood logs and the one-hour snooze are local; the backend has no shared mobile mood/snooze endpoint. The same-phrase suppression lasts 40 seconds in the running process and is never persisted.
- **Talk it through** opens a support screen with an optional link to the web chat; the app does not send a chat message. No user text is included in notifications or trusted-contact drafts.

## Build and test

The committed Xcode project requires no generator for normal builds. With Xcode 26.6 and an installed iPhone simulator, substitute an available device from `xcrun simctl list devices available`:

~~~sh
xcodebuild -project SilentHelp.xcodeproj -scheme SilentHelp \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO test
~~~

Unit tests compare the Swift filter with a corpus generated from Python `layer1.scan()` and cover decision, routing and notification cooldown. The corpus checks severity, keyword severity, candidate and crisis flags, categories and received threats. This is parity on the included corpus, not a validation of crisis recall or a clinical evaluation. The simplified Swift spell cleanup does not implement the full Python typo correction or conversation history. To refresh upstream rules and golden output, run `python3 Tools/import_layer1.py /path/to/silenthelp`. The source revision is recorded in `swift_rules.json`. Use `xcodegen generate` only after changing `project.yml`.

## Install on a real iPhone / TestFlight

The app owner needs an [Apple Developer Program](https://developer.apple.com/programs/) team with [App Store Connect](https://appstoreconnect.apple.com/) access. In [Certificates, Identifiers & Profiles](https://developer.apple.com/account/resources/identifiers/list), register a unique explicit bundle ID and App Group, enable **App Groups** and **Time Sensitive Notifications**, and assign that group to the ID. Open the project in Xcode, set the **SilentHelp** target’s `DEVELOPMENT_TEAM`, `PRODUCT_BUNDLE_IDENTIFIER` and `SILENTHELP_APP_GROUP`, and enable automatic signing or supply matching profiles. If regenerating the project, keep these settings in your project spec or override. The simulator build cannot be re-signed for iPhone.

For TestFlight, create the matching app record in App Store Connect, provide the required metadata, archive for **Any iOS Device**, and distribute to App Store Connect. Add Abhinav as a tester and send the TestFlight invitation. The owner must complete export compliance, privacy disclosures for sensitive information and third-party AI processing, and any required external beta review. Nothing has been uploaded to TestFlight.

On a real iPhone **[verify]**: Message automation payload and locked execution; screenshot automation prompts and OCR loop guard; Action Button / Back Tap and Share Sheet; Sleep check-in while locked; context request latency; pairing and signed Keychain/App Group; Time Sensitive delivery and notification actions from a terminated app; cooldown/snooze across intents; calling, texting and opening the trusted-contact draft without sending.
