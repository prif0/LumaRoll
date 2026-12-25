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

    func testImportMovieFromSystemPickerAndPlay() {
        hit("import")
        let match = NSPredicate(format: "label BEGINSWITH[c] 'Video,' OR label BEGINSWITH[c] 'Video ' OR label CONTAINS[c] '0:03'")
        let clip = app.descendants(matching: .any).matching(match).firstMatch
        let ready = clip.waitForExistence(timeout: 24)
        attachTree("Picker accessibility")
        capture("06-Import")
        XCTAssertTrue(ready, "The seeded video must be accessible in the picker")
        clip.tap()
        let add = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Add' OR label BEGINSWITH 'Done' OR label == 'Open'")).firstMatch
        if !add.waitForExistence(timeout: 6) { attachTree("Selection") }
        XCTAssertTrue(add.exists)
        add.tap()
        let play = app.buttons["play"]
        if !play.waitForExistence(timeout: 18) { attachTree("Import outcome") }
        XCTAssertTrue(play.exists)
        waitUntilEnabled(play)
        hit("tool-Video")
        capture("08-Clip")
        hit("play")
        let started = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Pause clip'"), object: play)
        XCTAssertEqual(XCTWaiter.wait(for: [started], timeout: 12), .completed)
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    private func attachTree(_ title: String) {
        let tree = XCTAttachment(string: String(app.debugDescription.suffix(45000)))
        tree.name = title
        tree.lifetime = .keepAlways
        add(tree)
    }

    func testSavePNGThroughPhotosAndReturnToEditor() {
        hit("export")
        let png = app.buttons["PNG"].firstMatch
        XCTAssertTrue(png.waitForExistence(timeout: 5))
        png.tap()
        hit("save-photos")
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.alerts.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Allow'")).firstMatch
        if allow.waitForExistence(timeout: 6) { allow.tap() }
        let exported = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: app.buttons["export"])
        if XCTWaiter.wait(for: [exported], timeout: 16) != .completed {
            attachTree("Save outcome")
            XCTFail("Saving the edited PNG should return to the editor")
        }
        XCTAssertFalse(app.alerts.firstMatch.exists)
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

    func testTemplateGallery() {
        hit("tool-Studio")
        hit("templates")
        hit("story-1")
        hit("collection-Editorial")
        hit("story-0")
        capture("07-Templates")
        hit("apply-template")
        waitUntilEnabled(app.buttons["undo"])
        hit("undo")
        waitUntilEnabled(app.buttons["redo"])
    }

    func testKeyboardShortcutsAndTouchTargetSizes() throws {
        for identifier in ["library","export","import","undo","redo","compare","more","tool-Looks",
                           "tool-Adjust","tool-HSL","tool-Effects","tool-Crop","tool-Studio"] {
            let button = app.buttons[identifier].firstMatch
            XCTAssertGreaterThanOrEqual(button.frame.width, 43.5, identifier)
            XCTAssertGreaterThanOrEqual(button.frame.height, 43.5, identifier)
            XCTAssertFalse(button.label.isEmpty, identifier)
        }
        hit("look-Roma")
        waitUntilEnabled(app.buttons["undo"])
        app.typeKey("z", modifierFlags: .command)
        waitUntilEnabled(app.buttons["redo"])
        app.typeKey("z", modifierFlags: [.command, .shift])
        waitUntilEnabled(app.buttons["undo"])
        app.typeKey("e", modifierFlags: .command)
        XCTAssertTrue(app.buttons["share-files"].waitForExistence(timeout: 6))
        hit("close-export")
    }

    func testVisibleEditingControls() {
        let bounds = app.windows.firstMatch.frame
        for id in ["library", "import", "export", "look-Riviera", "tool-Adjust", "tool-Studio", "compare"] {
            let control = app.buttons[id].firstMatch
            XCTAssertTrue(control.waitForExistence(timeout: 8), id)
            XCTAssertTrue(control.isHittable, id)
            XCTAssertTrue(bounds.insetBy(dx: -1, dy: -1).contains(control.frame), id)
        }
        hit("look-Muse")
        waitUntilEnabled(app.buttons["undo"])
        capture("09-Workspace")
        hit("tool-Adjust")
        XCTAssertTrue(app.sliders["slider-Exposure"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.sliders["slider-Exposure"].isHittable)
        capture("10-Adjustments")
        hit("tool-Studio")
        hit("template-Instant")
        hit("add-text")
        XCTAssertTrue(app.textFields["caption"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["caption-done"].isHittable)
        capture("11-Caption")
    }
}
