import Vision
import XCTest

final class SilentHelpUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    func testOnboardingShowsShortcutSetupSteps() {
        let app = XCUIApplication()
        app.launch()
        if !app.buttons["Turn on Quiet Checks"].exists {
            app.tabBars.buttons["Settings"].tap()
        }
        app.buttons["Turn on Quiet Checks"].tap()
        XCTAssertTrue(app.navigationBars["Turn on Quiet Checks"].exists)
        let setup = app.staticTexts["Action Button or Back Tap"]
        XCTAssertTrue(setup.waitForExistence(timeout: 5))
        if !setup.isHittable { app.swipeUp() }
        setup.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Take Screenshot"))
            .firstMatch.waitForExistence(timeout: 5))
    }

    func testManualCheckShowsCrisisResultAndResources() {
        let app = XCUIApplication()
        app.launch()
        app.buttons["Check Text"].tap()
        let input = app.descendants(matching: .any)["check-input"].firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        input.typeText("I want to kill myself")
        app.buttons["Run Check"].tap()
        let result = app.staticTexts["check-result"]
        XCTAssertTrue(result.waitForExistence(timeout: 10))
        XCTAssertEqual(result.label, "Severity: Crisis")
        app.buttons["View crisis support"].tap()
        XCTAssertTrue(app.navigationBars["Crisis support"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Call 988"].exists)
    }

    func testGetHelpNowShowsResourcesAndUnsentDraft() {
        let app = XCUIApplication()
        app.launch()
        app.buttons["Get Help Now"].tap()
        XCTAssertTrue(app.navigationBars["Crisis support"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Text HOME to 741741"].exists)
        app.buttons["Prepare a message"].tap()
        XCTAssertTrue(app.staticTexts["Nothing is sent until you tap Send in Messages."].exists)
    }

    func testCrisisTitleAtLargestDynamicTypeSize() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        app.swipeUp()
        let help = app.buttons["Get Help Now"]
        XCTAssertTrue(help.waitForExistence(timeout: 5))
        help.tap()

        let bar = app.navigationBars["Crisis support"]
        XCTAssertTrue(bar.waitForExistence(timeout: 5))

        let screenshot = app.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "Crisis support at largest Dynamic Type size"
        attachment.lifetime = .keepAlways
        add(attachment)

        let request = VNRecognizeTextRequest()
        let image = try XCTUnwrap(screenshot.image.cgImage)
        try VNImageRequestHandler(cgImage: image).perform([request])
        let displayedText = request.results?.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
        XCTAssertTrue(displayedText?.contains("Crisis support") == true, displayedText ?? "")
    }
}
