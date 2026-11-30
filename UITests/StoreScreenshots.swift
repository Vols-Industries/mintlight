import XCTest

/// The App Store screenshots, taken on the demo photo (drawn in code, no third-party image).
/// Skipped unless asked for; the PNGs go to the folder in SCREENSHOT_DIR:
///
///   TEST_RUNNER_SCREENSHOT_DIR=/tmp/shots xcodebuild test -project Mintlight.xcodeproj -scheme Mintlight \
///     -destination 'platform=iOS Simulator,name=iPhone 18 Pro Max' -only-testing:MintlightUITests/StoreScreenshots
final class StoreScreenshots: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        guard let path = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !path.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_SCREENSHOT_DIR to take the store screenshots.")
        }
        folder = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        continueAfterFailure = false
    }

    private func shoot(_ name: String) throws {
        sleep(1) // let the preview render and the animations settle
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: folder.appendingPathComponent("\(name).png"))
    }

    func testHome() throws {
        let app = XCUIApplication(); app.launch()
        XCTAssertTrue(app.buttons["Choose a photo"].waitForExistence(timeout: 10))
        try shoot("mintlight-1")
    }

    func testEditor() throws {
        let app = XCUIApplication(); app.launchArguments = ["--demo-editor"]; app.launch()
        XCTAssertTrue(app.buttons["save-copy"].waitForExistence(timeout: 10))
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: app.buttons["save-copy"])
        waitForExpectations(timeout: 10)
        app.buttons["tool-Light"].tap()
        app.buttons["Warmth"].tap()
        app.sliders["Warmth"].adjust(toNormalizedSliderPosition: 0.7)
        try shoot("mintlight-2")
        app.buttons["tool-Filters"].tap()
        app.buttons["filter-Chrome"].tap()
        try shoot("mintlight-3")
        app.buttons["tool-Shape"].tap()
        app.buttons["Crop"].tap()
        XCTAssertTrue(app.buttons["4:3"].waitForExistence(timeout: 10))
        app.buttons["4:3"].tap()
        try shoot("mintlight-4")
    }
}
