import XCTest

final class EditorFlowTests: XCTestCase {
    func testEditCompareUndoCropAndSaveCopy() {
        let app = XCUIApplication(); app.launchArguments = ["--demo-editor"]; app.launch()
        continueAfterFailure = false
        XCTAssertTrue(app.buttons["save-copy"].waitForExistence(timeout: 10))
        let loaded = NSPredicate(format: "enabled == true")
        expectation(for: loaded, evaluatedWith: app.buttons["save-copy"])
        waitForExpectations(timeout: 10)
        capture("Editor - beauty")
        app.buttons["tool-Filters"].tap()
        app.buttons["filter-Mono"].tap()
        XCTAssertTrue(app.buttons["Undo"].isEnabled)
        app.buttons["Compare original"].tap()
        XCTAssertTrue(app.staticTexts["ORIGINAL"].exists)
        app.buttons["Compare original"].tap()
        app.buttons["Undo"].tap()
        XCTAssertTrue(app.buttons["Redo"].isEnabled)
        app.buttons["tool-Shape"].tap()
        app.buttons["Rotate"].tap()
        app.buttons["Crop"].tap()
        XCTAssertTrue(app.buttons["Square"].waitForExistence(timeout: 10))
        app.buttons["Square"].tap()
        capture("Crop - square")
        app.buttons["Apply"].tap()
        app.buttons["tool-Beauty"].tap()
        app.buttons["Smooth"].tap()
        app.sliders["Skin smoothing"].adjust(toNormalizedSliderPosition: 0.7)
        XCTAssertTrue(app.staticTexts["No face detected. Try a clearer, front-facing portrait."].waitForExistence(timeout: 10))
        app.buttons["tool-Repair"].tap()
        capture("Editor - repair")
        app.buttons["save-copy"].tap()
        XCTAssertTrue(app.alerts["Saved to Photos"].waitForExistence(timeout: 20))
        app.alerts["Saved to Photos"].buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Choose a photo"].waitForExistence(timeout: 5))
        capture("Gallery - home")
    }
    func testBodyReshapeAndLongLegs() {
        let app = XCUIApplication(); app.launchArguments = ["--demo-editor"]; app.launch()
        continueAfterFailure = false
        XCTAssertTrue(app.buttons["tool-Body"].waitForExistence(timeout: 10))
        app.buttons["tool-Body"].tap()
        app.buttons["Reshape"].tap()
        let strength = app.sliders["Body reshape strength"]
        XCTAssertTrue(strength.waitForExistence(timeout: 10))
        strength.adjust(toNormalizedSliderPosition: 0.65)
        app.segmentedControls.buttons["Long legs"].tap()
        app.sliders["Leg length"].adjust(toNormalizedSliderPosition: 0.45)
        let apply = app.buttons["Apply"]
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: apply)
        waitForExpectations(timeout: 10)
        capture("Body - long legs")
        apply.tap()
        XCTAssertTrue(app.buttons["Undo"].isEnabled)
        XCTAssertFalse(app.alerts["Couldn’t complete that edit"].exists)
        app.buttons["Undo"].tap()
        XCTAssertTrue(app.buttons["Redo"].isEnabled)
    }
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
    func testChooseFaceThenEditFeaturesAndSwitch() {
        let app = XCUIApplication(); app.launchArguments = ["--demo-faces"]; app.launch()
        continueAfterFailure = false
        let first = app.buttons["face-1"], second = app.buttons["face-2"]
        XCTAssertTrue(first.waitForExistence(timeout: 15)); XCTAssertTrue(second.exists)
        XCTAssertTrue(app.staticTexts["2 faces found. Tap a circle to choose."].exists)
        XCTAssertFalse(app.buttons["Natural"].isEnabled)
        capture("Choose a face")
        first.tap()
        XCTAssertTrue(app.buttons["Natural"].isEnabled)
        XCTAssertEqual(first.value as? String, "Selected")
        app.buttons["Natural"].tap()
        app.segmentedControls.buttons["Features"].tap()
        app.sliders["Eye size"].adjust(toNormalizedSliderPosition: 0.7)
        app.buttons["Nose size"].tap()
        app.sliders["Nose size"].adjust(toNormalizedSliderPosition: 0.35)
        app.buttons["Nose width"].tap()
        app.sliders["Nose width"].adjust(toNormalizedSliderPosition: 0.4)
        app.buttons["Lips"].tap()
        app.sliders["Lip fullness"].adjust(toNormalizedSliderPosition: 0.45)
        capture("Selected face feature controls")
        second.tap()
        XCTAssertEqual(second.value as? String, "Selected")
        app.buttons["Undo"].tap()
        XCTAssertEqual(first.value as? String, "Selected")
        app.buttons["Compare original"].tap()
        XCTAssertFalse(app.buttons["face-1"].exists)
        app.buttons["Compare original"].tap()
        XCTAssertTrue(first.exists)
    }
}
