import XCTest
@testable import SilentHelp

final class DetectionTests: XCTestCase {
    func testCheckTextRequestsMissingInputButUsesSuppliedTextDirectly() async {
        let resolved = await CheckText.resolveText(nil) { "Entered in Shortcuts" }
        XCTAssertEqual(resolved, "Entered in Shortcuts")

        for input in ["Input from an automation", "", "   \n"] {
            let supplied = await CheckText.resolveText(input) {
                XCTFail("Supplied text should not prompt")
                return "Unexpected prompt"
            }
            XCTAssertEqual(supplied, input)
        }
    }

    struct Fixture: Decodable {
        let text: String
        let level, keywordLevel: Int
        let tier3, matched, receivedThreat: Bool
        let categories: [String]
    }

    func testPythonGoldenCorpus() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "layer1_golden", withExtension: "json"))
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let fixtures = try decoder.decode([Fixture].self, from: Data(contentsOf: url))
        let layer = try Layer1()
        XCTAssertGreaterThanOrEqual(fixtures.count, 30)
        for fixture in fixtures {
            let result = layer.scan(fixture.text)
            XCTAssertEqual(result, ScreenResult(level: fixture.level, keywordLevel: fixture.keywordLevel,
                                                 matched: fixture.matched, categories: fixture.categories,
                                                 receivedThreat: fixture.receivedThreat), fixture.text)
            XCTAssertEqual(result.tier3, fixture.tier3, fixture.text)
        }
    }

    func testDetectionKeepsClearSelfScreensAndLocalCrisisOffNetwork() async throws {
        let service = DetectionService(layer1: try Layer1()) { _ in
            XCTFail("Must not call L2")
            throw URLError(.badServerResponse)
        }
        let clear = await service.check("The bus is here", source: .note, allowContext: true)
        XCTAssertEqual(clear.severity, .none)
        let blank = await service.check("   \n", source: .note, allowContext: true)
        XCTAssertEqual(blank.severity, .none)
        let own = await service.check("SilentHelp • Quiet Checks. I want to kill myself.", source: .screen, allowContext: true)
        XCTAssertEqual(own.category, "skipped")
        let crisis = await service.check("I want to kill myself", source: .note, allowContext: true)
        XCTAssertEqual(crisis.severity, .crisis)
        XCTAssertEqual(crisis.surface, .urgent)
    }

    func testContextTimeoutFailsHighAndBenignVerdictStaysQuiet() async throws {
        let layer = try Layer1()
        let failed = DetectionService(layer1: layer) { _ in throw URLError(.timedOut) }
        let result = await failed.check("i am so stressed", source: .note, allowContext: true)
        XCTAssertEqual(result.severity, .high)
        XCTAssertEqual(result.surface, .urgent)
        XCTAssertTrue(result.sentForContext)
        let offline = await failed.check("i am so stressed", source: .note, allowContext: false)
        XCTAssertEqual(offline.severity, .high)
        XCTAssertFalse(offline.sentForContext)

        let benign = DetectionService(layer1: layer) { _ in .init(riskLevel: .none, surface: .none) }
        let quiet = await benign.check("i am so stressed", source: .note, allowContext: true)
        XCTAssertEqual(quiet.severity, .none)
        XCTAssertEqual(quiet.surface, .none)
    }

    func testDecideResponseMatchesKnownActionsAndFailsHigh() {
        XCTAssertEqual(Severity.allCases.map { ResponseDecision.decide($0.rawValue).action }, [
            "none", "supportive_nudge", "gentle_nudge", "show_crisis_resources_with_support_prompt", "show_crisis_resources"
        ])
        XCTAssertFalse(ResponseDecision.decide("crisis").dismissible)
        XCTAssertEqual(ResponseDecision.decide("unknown").severity, .high)
    }

    func testCooldownDeduplicationAndSnoozeAllowCrisis() {
        var throttle = NotificationThrottle()
        let start = Date()
        func check(_ text: String, _ offset: TimeInterval, _ last: Date? = nil,
                   _ snooze: Date = .distantPast, _ severity: Severity = .moderate) -> Bool {
            throttle.allow(text, severity: severity, now: start.addingTimeInterval(offset),
                           snoozedUntil: snooze, lastNotification: last)
        }
        XCTAssertTrue(check("same phrase", 0))
        XCTAssertFalse(check("different phrase", 14, start))
        XCTAssertFalse(check("Same  phrase", 20, start))
        XCTAssertTrue(check("different phrase", 20, start))
        XCTAssertTrue(check("same phrase", 41, start))
        XCTAssertFalse(check("new", 45, nil, start.addingTimeInterval(3_600)))
        XCTAssertTrue(check("same phrase", 45, start, start.addingTimeInterval(3_600), .crisis))
    }
}
