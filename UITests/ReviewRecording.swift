import XCTest

/// The screen recording App Review asks for (Guideline 2.1): the typical flow on a real iPhone, from launch.
/// XCTest records the device's screen while a UI test runs; keep the recording of a passing test with
/// `systemAttachmentLifetime = "keepAlways"` on the scheme's TestAction, then export it from the result bundle
/// (`xcrun xcresulttool export attachments`). Skipped unless TEST_RUNNER_REVIEW_RECORDING is set.
///
/// `test1Prepare` saves one portrait to Photos, so the picker has one to choose, and leaves the Home Screen on
/// the icon's page. Copy a portrait into the app's Documents as `test-group.png` first (the public-domain
/// Tests/Fixtures/astronaut.png works). The system picker shows the library: blur it before sharing the video.
final class ReviewRecording: XCTestCase {
    private let app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUpWithError() throws {
        guard ProcessInfo.processInfo.environment["REVIEW_RECORDING"] != nil else {
            throw XCTSkip("Set TEST_RUNNER_REVIEW_RECORDING=1 to run the review recording flow.")
        }
        continueAfterFailure = false
    }

    private func pause(_ seconds: Double = 1.2) { Thread.sleep(forTimeInterval: seconds) }

    private func waitEnabled(_ element: XCUIElement, _ timeout: TimeInterval = 20) {
        XCTAssertTrue(element.waitForExistence(timeout: timeout))
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: element)
        waitForExpectations(timeout: timeout)
    }

    private func allowIfAsked() {
        let alert = springboard.alerts.firstMatch
        guard alert.waitForExistence(timeout: 4) else { return }
        for label in ["Allow Full Access", "Allow", "OK"] where alert.buttons[label].firstMatch.exists {
            alert.buttons[label].firstMatch.tap(); return
        }
    }

    /// A notification banner covers the top of the screen and takes the taps: wait until it has gone.
    private func waitForNoBanner() {
        let banner = springboard.otherElements["NotificationShortLookView"]
        var waited = 0.0
        while banner.exists && waited < 12 { pause(0.5); waited += 0.5 }
    }

    private func findIcon(_ name: String) -> XCUIElement {
        let icon = springboard.icons[name]
        for direction in [0, 1] where !(icon.exists && icon.isHittable) {
            for _ in 0..<12 where !(icon.exists && icon.isHittable) {
                if direction == 0 { springboard.swipeLeft() } else { springboard.swipeRight() }
                pause(0.7)
            }
        }
        return icon
    }

    /// Home Screen, then the app's icon, as a person opens it. The icon's page is found by swiping.
    private func openFromHomeScreen(_ name: String) {
        app.terminate()
        XCUIDevice.shared.press(.home); pause(2.5)
        let icon = findIcon(name)
        if icon.exists && icon.isHittable { pause(1.5); icon.tap() } else { app.activate() }
    }

    func test0Explore() throws {
        guard ProcessInfo.processInfo.environment["REVIEW_EXPLORE"] != nil else { throw XCTSkip("explore only") }
        app.launch()
        XCTAssertTrue(app.buttons["Choose a photo"].waitForExistence(timeout: 15))
        app.buttons["Choose a photo"].tap(); pause(3)
        print("PICKER-TREE-BEGIN\n\(app.debugDescription)\nPICKER-TREE-END")
    }

    func test1Prepare() throws {
        app.launchArguments = ["--demo-faces"]; app.launch()
        let save = app.buttons["save-copy"]
        waitEnabled(save)
        save.tap()
        allowIfAsked()
        XCTAssertTrue(app.alerts["Saved to Photos"].waitForExistence(timeout: 30))
        app.alerts["Saved to Photos"].buttons["Done"].tap()
        app.terminate()
        // Leave the Home Screen on the icon's page for the take.
        XCUIDevice.shared.press(.home); pause(2)
        XCTAssertTrue(findIcon("Mintlight").isHittable)
    }

    /// Only the Home Screen page, when the portrait is in Photos already.
    func test1Position() throws {
        app.terminate()
        XCUIDevice.shared.press(.home); pause(2)
        XCTAssertTrue(findIcon("Mintlight").isHittable)
    }

    func test2Recording() throws {
        openFromHomeScreen("Mintlight")
        let choose = app.buttons["Choose a photo"]
        XCTAssertTrue(choose.waitForExistence(timeout: 15)); pause(2.5)
        waitForNoBanner()
        choose.tap(); pause(2)
        // The picker lists the newest first: the portrait test1Prepare saved (REVIEW_PHOTO_INDEX to pick another).
        let index = Int(ProcessInfo.processInfo.environment["REVIEW_PHOTO_INDEX"] ?? "") ?? 0
        let photos = app.images.matching(identifier: "PXGGridLayout-Info")
        XCTAssertTrue(photos.firstMatch.waitForExistence(timeout: 10)); pause(1.5)
        photos.element(boundBy: index).tap()

        let save = app.buttons["save-copy"]
        waitEnabled(save, 30); pause(2)

        app.buttons["tool-Beauty"].tap(); pause()
        if app.buttons["face-1"].exists { app.buttons["face-1"].tap(); pause() }
        app.buttons["Natural"].tap(); pause(2)
        app.buttons["Smooth"].tap(); pause(0.6)
        app.sliders["Skin smoothing"].adjust(toNormalizedSliderPosition: 0.75); pause(2)
        app.segmentedControls.buttons["Features"].tap(); pause()
        app.sliders["Eye size"].adjust(toNormalizedSliderPosition: 0.62); pause(2)

        app.buttons["tool-Light"].tap(); pause()
        app.buttons["Brightness"].tap(); pause(0.6)
        app.sliders["Brightness"].adjust(toNormalizedSliderPosition: 0.6); pause(2)

        app.buttons["tool-Filters"].tap(); pause()
        app.buttons["filter-Warm"].tap(); pause(2)

        waitForNoBanner()
        app.buttons["Compare original"].tap(); pause(2)
        app.buttons["Compare original"].tap(); pause(1.5)

        waitForNoBanner()
        save.tap()
        let saved = app.alerts["Saved to Photos"]
        XCTAssertTrue(saved.waitForExistence(timeout: 30)); pause(2.5)
        saved.buttons["Done"].tap(); pause(3)
    }
}
