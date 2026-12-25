import XCTest

final class EditorTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-isolated-library"]
        app.launch()
        XCTAssertTrue(app.buttons["export"].waitForExistence(timeout: 15))
        waitUntilEnabled(app.buttons["export"])
    }

    private func waitUntilEnabled(_ control: XCUIElement) {
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: control)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 14), .completed, control.description)
    }

    private func hit(_ id: String) {
        let control = app.buttons[id].firstMatch
        XCTAssertTrue(control.waitForExistence(timeout: 8), "Missing \(id)")
        control.tap()
    }

    private func capture(_ label: String) {
        let file = XCTAttachment(screenshot: app.screenshot())
        file.name = label
        file.lifetime = .keepAlways
        add(file)
    }

    func testSystemPhotoPickerPresentation() {
        hit("import")
        let close = app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel","Close","Add"])).firstMatch
        let ready = close.waitForExistence(timeout: 12)
        let tree = XCTAttachment(string: String(app.debugDescription.prefix(35000)))
        tree.name = "Picker accessibility"
        tree.lifetime = .keepAlways
        add(tree)
        capture("06-Import")
        XCTAssertTrue(ready || app.collectionViews.firstMatch.exists || app.sheets.firstMatch.exists,
                      "The system media browser must open")
    }

    func testEditingFlow() {
        hit("look-Muse")
        waitUntilEnabled(app.buttons["undo"])
        hit("undo")
        waitUntilEnabled(app.buttons["redo"])
        hit("redo")
        hit("compare")
        XCTAssertTrue(app.staticTexts["original-badge"].waitForExistence(timeout: 3))
        hit("compare")
        capture("01-Looks")
        hit("tool-Adjust")
        let exposure = app.sliders["slider-Exposure"]
        XCTAssertTrue(exposure.waitForExistence(timeout: 5))
        exposure.adjust(toNormalizedSliderPosition: 0.62)
        hit("tool-HSL")
        hit("channel-blue")
        let hue = app.sliders["slider-Hue"]
        XCTAssertTrue(hue.waitForExistence(timeout: 4))
        hue.adjust(toNormalizedSliderPosition: 0.32)
        capture("02-Color")
        hit("tool-Effects")
        hit("dial-dust")
        app.sliders["slider-Dust"].adjust(toNormalizedSliderPosition: 0.36)
        hit("tool-Crop")
        hit("crop-1:1")
        hit("rotate")
        hit("undo")
        capture("03-Crop")
        hit("tool-Studio")
        hit("template-Instant")
        hit("add-text")
        let caption = app.textFields["caption"].firstMatch
        XCTAssertTrue(caption.waitForExistence(timeout: 5))
        caption.tap()
        caption.typeText("Amalfi")
        hit("caption-done")
        XCTAssertTrue(app.buttons["export"].waitForExistence(timeout: 5))
        capture("04-Studio")
        hit("export")
        XCTAssertTrue(app.buttons["save-photos"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["share-files"].exists)
        capture("05-Export")
        hit("close-export")
    }

    func testPlannerBatchAndRecipe() {
        hit("save-look")
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        field.tap()
        field.typeText("Test print")
        app.alerts.buttons["Save"].tap()
        hit("library")
        hit("plan-mode")
        XCTAssertTrue(app.buttons["project-0"].waitForExistence(timeout: 6))
        hit("select-items")
        hit("project-0")
        hit("batch-export")
        XCTAssertTrue(app.buttons["share-files"].waitForExistence(timeout: 7))
        hit("close-export")
        hit("roll-done")
        XCTAssertTrue(app.buttons["library"].waitForExistence(timeout: 6))
    }
}
