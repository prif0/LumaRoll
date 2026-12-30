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

    private func waitForState(_ element: XCUIElement, _ predicate: String, timeout: TimeInterval) -> Bool {
        let condition = XCTNSPredicateExpectation(predicate: NSPredicate(format: predicate), object: element)
        return XCTWaiter.wait(for: [condition], timeout: timeout) == .completed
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

    func testCopyFallbackAppearsInEditor() {
        app.terminate()
        app.launchArguments = ["-isolated-library", "-share-sheet-test", "-paste-test"]
        app.launch()
        hit("share-import")
        let paste = app.buttons.matching(NSPredicate(format: "identifier == 'paste-shared' OR label == 'Paste'")).firstMatch
        guard paste.waitForExistence(timeout: 18) else {
            capture("PasteMissing")
            attachTree("Missing Paste")
            return XCTFail("Transfer control did not appear")
        }
        capture("46-Paste")
        paste.tap()
        let ready = app.staticTexts["import-ready"]
        XCTAssertTrue(ready.waitForExistence(timeout: 35))
        XCTAssertEqual(ready.label, "2 photos imported")
    }

    func testProLayersAndUndo() {
        hit("tool-Pro")
        XCTAssertTrue(app.buttons["pro-canopy"].waitForExistence(timeout: 8))
        capture("43-Pro")
        hit("new-Radial")
        let apply = app.buttons["pro-apply"]
        XCTAssertTrue(apply.waitForExistence(timeout: 8))
        waitUntilEnabled(apply)
        capture("44-Radial")
        hit("pro-refine")
        XCTAssertTrue(app.sliders["local-Feather"].waitForExistence(timeout: 6))
        app.sliders["local-Feather"].adjust(toNormalizedSliderPosition: 0.8)
        hit("pro-refine")
        hit("pro-add")
        hit("Linear")
        waitUntilEnabled(apply)
        capture("45-Layers")
        hit("pro-undo")
        waitUntilEnabled(apply)
        apply.tap()
        XCTAssertTrue(app.buttons["tool-Pro"].waitForExistence(timeout: 10))
        hit("undo")
        hit("tool-Pro")
        XCTAssertTrue(app.buttons["pro-canopy"].waitForExistence(timeout: 6))
    }

    func testShareImportOpensFramedMenu() {
        app.terminate()
        app.launchArguments = ["-isolated-library", "-share-sheet-test", "-import-test"]
        app.launch()
        hit("share-import")
        let ready = app.staticTexts["import-ready"]
        XCTAssertTrue(ready.waitForExistence(timeout: 25))
        XCTAssertEqual(ready.label, "2 photos imported")
        capture("38-ImportMenu")
        hit("Apply Framed")
        let done = app.buttons["smart-apply"]
        XCTAssertTrue(done.waitForExistence(timeout: 8))
        waitUntilEnabled(done)
        XCTAssertTrue(done.label.contains("2"))
        capture("39-Framed")
    }

    func testDrawerEffectsAndUpscale() {
        hit("workspace-menu")
        XCTAssertTrue(app.buttons["Smart mode"].waitForExistence(timeout: 6))
        capture("36-Drawer")
        hit("Full editor")
        hit("tool-Effects")
        hit("effect-presets")
        hit("Sun flare")
        waitUntilEnabled(app.buttons["undo"])
        capture("37-Effects")
        hit("undo")
        hit("workspace-menu")
        hit("AI Upscale")
        XCTAssertTrue(app.sliders["ai-detail"].waitForExistence(timeout: 10))
        hit("Restore")
        capture("40-AI")
        hit("Natural")
        hit("close-export")
        hit("export")
        XCTAssertTrue(app.buttons["photo-size"].waitForExistence(timeout: 6))
    }

    func testSmartModeAndBatchEdit() {
        hit("workspace-menu")
        hit("Smart mode")
        hit("smart-auto")
        hit("smart-lighter")
        hit("smart-soft")
        XCTAssertTrue(app.buttons["smart-soft"].isSelected)
        let strength = app.sliders["smart-strength"]
        XCTAssertTrue(strength.waitForExistence(timeout: 5))
        strength.adjust(toNormalizedSliderPosition: 0.6)
        capture("26-Smart")
        hit("smart-batch")
        hit("smart-all")
        hit("batch-bold")
        XCTAssertTrue(app.buttons["batch-bold"].isSelected)
        let batchStrength = app.sliders["batch-strength"]
        XCTAssertTrue(batchStrength.waitForExistence(timeout: 5))
        batchStrength.adjust(toNormalizedSliderPosition: 0.45)
        hit("batch-before")
        XCTAssertFalse(app.buttons["smart-apply"].isEnabled)
        hit("batch-before")
        waitUntilEnabled(app.buttons["smart-apply"])
        capture("27-Batch")
        hit("batch-more")
        hit("Export copies")
        XCTAssertTrue(app.buttons["share-files"].waitForExistence(timeout: 8))
        capture("28-Copies")
        hit("close-export")
        XCTAssertTrue(waitForState(app.buttons["close-export"], "exists == false", timeout: 12))
        let apply = app.buttons["smart-apply"]
        waitUntilEnabled(apply)
        XCTAssertTrue(app.buttons["batch-bold"].isSelected)
        capture("41-BeforeSave")
        apply.tap()
        let permission = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons
            .matching(NSPredicate(format: "label BEGINSWITH 'Allow'")).firstMatch
        if permission.waitForExistence(timeout: 12) { permission.tap() }
        // A sheet can expose elements of the underlying editor while it is
        // animating or saving. Wait for the transaction and dismissal first.
        let closed = waitForState(apply, "exists == false", timeout: 45)
        let bold = app.buttons["smart-bold"]
        let updated = waitForState(bold, "exists == true AND selected == true", timeout: 12)
        capture("42-AfterSave")
        if !closed || !updated { attachTree("Smart save result") }
        XCTAssertTrue(closed, "Batch sheet did not dismiss after saving")
        XCTAssertTrue(updated, "Saved Smart settings did not reach the editor")
        XCTAssertTrue(app.buttons["smart-batch"].isHittable)
        XCTAssertTrue(bold.isSelected)
        hit("workspace-menu")
        hit("Full editor")
        XCTAssertTrue(app.buttons["tool-Adjust"].waitForExistence(timeout: 5))
    }

    func testScreenshotProfileAndBatchSelection() {
        hit("tool-Crop")
        hit("crop-profiles")
        hit("screenshot-edges")
        let slider = app.sliders["edge-slider"]
        XCTAssertTrue(slider.waitForExistence(timeout: 6))
        slider.adjust(toNormalizedSliderPosition: 0.2)
        hit("Bottom")
        slider.adjust(toNormalizedSliderPosition: 0.14)
        capture("29-Edges")
        hit("use-edges")
        hit("save-profile")
        let field = app.textFields["profile-name"]
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        field.tap()
        field.typeText("Framed")
        hit("confirm-profile")
        XCTAssertTrue(app.buttons["profile-options"].waitForExistence(timeout: 6))
        capture("30-Profiles")
        hit("profile-options")
        hit("Batch Edit")
        hit("smart-all")
        capture("31-ProfileBatch")
        hit("batch-more")
        hit("Apply to projects only")
        XCTAssertTrue(app.buttons["save-profile"].waitForExistence(timeout: 8))
    }

    func testAppearanceAndCopiedBatch() {
        XCTAssertFalse(app.buttons["Studio & frames"].exists)
        for theme in ["Deep black", "Light charcoal", "Original dark"] {
            hit("workspace-menu")
            hit(theme)
            XCTAssertTrue(app.buttons["tool-Crop"].waitForExistence(timeout: 5))
            if theme != "Original dark" { capture(theme == "Deep black" ? "32-Black" : "33-Charcoal") }
        }
        hit("tool-Crop")
        hit("crop-1:1")
        hit("more")
        hit("Copy edits")
        hit("library")
        hit("select-items")
        hit("project-0")
        hit("roll-batch")
        XCTAssertTrue(app.buttons["batch-scope"].waitForExistence(timeout: 6))
        capture("34-Copied")
        hit("batch-more")
        hit("Apply to projects only")
        XCTAssertTrue(app.buttons["roll-done"].waitForExistence(timeout: 6))
    }

    func testZShareSheetFramedBatchSavesCopies() {
        app.terminate()
        app.launchArguments = ["-isolated-library", "-share-sheet-test"]
        app.launch()
        let done = app.buttons["share-batch-done"]
        XCTAssertTrue(done.waitForExistence(timeout: 16))
        func waitForProfile(_ name: String) {
            if !app.buttons["share-profile-" + name].waitForExistence(timeout: 12) {
                attachTree("Share profile")
                XCTFail("Profile selection did not stay on " + name)
            }
            waitUntilEnabled(done)
        }
        waitForProfile("Framed")
        hit("share-profile-Framed")
        hit("Square")
        waitForProfile("Square")
        hit("share-profile-Square")
        hit("Framed")
        waitForProfile("Framed")
        hit("Next photo")
        XCTAssertTrue(app.staticTexts["2 of 2"].waitForExistence(timeout: 6))
        waitForProfile("Framed")
        capture("35-ShareBatch")
        done.tap()
        let permission = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons
            .matching(NSPredicate(format: "label BEGINSWITH 'Allow'")).firstMatch
        if permission.waitForExistence(timeout: 5) { permission.tap() }
        XCTAssertTrue(app.staticTexts["share-finished"].waitForExistence(timeout: 30))
    }

    func testPhotoBrushAndUndo() {
        hit("more")
        hit("Brush")
        let canvas = app.descendants(matching: .any)["brush-canvas"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 15))
        let start = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.66))
        let end = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.68, dy: 0.54))
        start.press(forDuration: 0.2, thenDragTo: end)
        waitUntilEnabled(app.buttons["brush-undo"])
        hit("brush-undo")
        hit("brush-redo")
        waitUntilEnabled(app.buttons["brush-apply"])
        capture("25-Brush")
        hit("brush-apply")
        waitUntilEnabled(app.buttons["undo"])
        hit("undo")
        waitUntilEnabled(app.buttons["redo"])
    }

    private func tapPickerTile(_ tile: XCUIElement) {
        // The out-of-process Photos grid exposes thumbnail frames even when its
        // containing accessibility group covers the cell's default tap point.
        let frame = tile.frame
        let window = app.frame
        XCTAssertGreaterThan(frame.width, 20)
        XCTAssertTrue(window.contains(CGPoint(x: frame.midX, y: frame.midY)))
        let point = CGVector(dx: (frame.midX - window.minX) / window.width,
                             dy: (frame.midY - window.minY) / window.height)
        app.coordinate(withNormalizedOffset: point).tap()
    }

    private func importFixture(withPhoto: Bool) {
        hit("import")
        let match = NSPredicate(format: "label BEGINSWITH[c] 'Video,' OR label BEGINSWITH[c] 'Video ' OR label CONTAINS[c] '0:03'")
        let clip = app.images.matching(match).firstMatch
        let ready = clip.waitForExistence(timeout: 24)
        if !ready { attachTree("Picker accessibility") }
        if !withPhoto { capture("06-Import") }
        XCTAssertTrue(ready, "The seeded video must be accessible in the picker")
        tapPickerTile(clip)
        // The Photos onboarding header can move the grid during its first layout.
        let selectedClip = XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true"), object: clip)
        if XCTWaiter.wait(for: [selectedClip], timeout: 3) != .completed && !clip.isSelected {
            tapPickerTile(clip)
        }
        let confirmedClip = XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true"), object: clip)
        XCTAssertEqual(XCTWaiter.wait(for: [confirmedClip], timeout: 6), .completed)
        if withPhoto {
            let photo = app.images.matching(NSPredicate(format: "label BEGINSWITH 'Photo,'")).firstMatch
            XCTAssertTrue(photo.waitForExistence(timeout: 6))
            tapPickerTile(photo)
            let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true"), object: photo)
            XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 6), .completed)
        }
        // The editor behind the system picker also has an "Add to Favorites" button.
        let add = app.buttons.matching(NSPredicate(format: "identifier == 'Add' OR label == 'Add' OR label == 'Done' OR label == 'Open'")).firstMatch
        if !add.waitForExistence(timeout: 6) { attachTree("Selection") }
        XCTAssertTrue(add.exists)
        waitUntilEnabled(add)
        add.tap()
        let play = app.buttons["play"]
        if !play.waitForExistence(timeout: 18) { attachTree("Import outcome") }
        XCTAssertTrue(play.exists)
        waitUntilEnabled(play)
    }

    func testImportMovieFromSystemPickerAndPlay() {
        importFixture(withPhoto: false)
        let play = app.buttons["play"]
        hit("tool-Video")
        XCTAssertGreaterThanOrEqual(play.frame.width, 44)
        XCTAssertGreaterThanOrEqual(play.frame.height, 44)
        hit("speed")
        let halfSpeed = app.buttons.matching(NSPredicate(format: "identifier == 'speed-0.5' OR label == '0.5×'")).firstMatch
        if !halfSpeed.waitForExistence(timeout: 6) { attachTree("Speed menu") }
        XCTAssertTrue(halfSpeed.exists)
        halfSpeed.tap()
        capture("08-Clip")
        hit("play")
        let started = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Pause clip'"), object: play)
        XCTAssertEqual(XCTWaiter.wait(for: [started], timeout: 12), .completed)
        let time = app.staticTexts["playback-time"]
        let advances = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label BEGINSWITH '0:01' OR label BEGINSWITH '0:02'"), object: time)
        XCTAssertEqual(XCTWaiter.wait(for: [advances], timeout: 8), .completed)
        // The 3-second clip may end while XCTest is resolving a fresh query.
        // Reuse the original control, and pause the replay if the tap landed after EOF.
        play.tap()
        if play.label == "Pause clip" { play.tap() }
        let paused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Play clip'"), object: play)
        XCTAssertEqual(XCTWaiter.wait(for: [paused], timeout: 9), .completed)
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    func testMixedMediaSelectionAndOrder() {
        importFixture(withPhoto: true)
        hit("library")
        hit("plan-mode")
        XCTAssertTrue(app.buttons["project-2"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.buttons["project-0"].label, "Video 1")
        XCTAssertEqual(app.buttons["project-1"].label, "Photo 2")
        capture("12-Planner")
    }

    func testShareSheetReceivesRenderedPhoto() {
        hit("export")
        hit("share-files")
        let systemAction = app.descendants(matching: .any).matching(NSPredicate(format:
            "label == 'Save to Files' OR label == 'Save Image' OR label == 'Copy Photo' OR label == 'Add to Album' OR label BEGINSWITH 'LumaRoll-001'")).firstMatch
        let ready = systemAction.waitForExistence(timeout: 20)
        if !ready { attachTree("Share sheet") }
        capture("13-Sharing")
        XCTAssertTrue(ready, "The system share sheet must present a rendered file")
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
        hit("workspace-menu")
        hit("Studio & frames")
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

    func testFavoriteAndTapTools() {
        hit("look-Apricot")
        hit("favorite-look")
        XCTAssertTrue(app.buttons["favorite-look"].isSelected)
        hit("family-Favorites")
        XCTAssertTrue(app.buttons["look-Apricot"].isSelected)
        XCTAssertFalse(app.buttons["look-Roma"].exists)
        let original = app.buttons["look-Original"].firstMatch
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: original)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed)
        capture("16-Favorites")
        original.tap()
        let restored = XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true"), object: original)
        XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 8), .completed)
        hit("tool-HSL")
        hit("pick-color")
        let picker = app.descendants(matching: .any)["point-picker"].firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        picker.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.23)).tap()
        XCTAssertTrue(app.buttons["channel-blue"].isSelected || app.buttons["channel-aqua"].isSelected)
        hit("tool-Adjust")
        hit("dial-subject")
        hit("place-light")
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        capture("17-Placement")
        picker.coordinate(withNormalizedOffset: CGVector(dx: 0.38, dy: 0.65)).tap()
        XCTAssertTrue(app.buttons["restore-focus"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.sliders["slider-Subject"].value as? String, "24")
        hit("undo")
        XCTAssertFalse(app.buttons["restore-focus"].exists)
    }

    func testMixComparisonAndSavedVersions() {
        hit("auto")
        hit("auto-amount")
        let mix = app.sliders["slider-Auto"]
        XCTAssertTrue(mix.waitForExistence(timeout: 6))
        mix.adjust(toNormalizedSliderPosition: 0.52)
        hit("auto-done")
        hit("tool-HSL")
        hit("mix-Fall")
        hit("hsl-Mix")
        let strength = app.sliders["slider-HSL mix"]
        XCTAssertTrue(strength.waitForExistence(timeout: 6))
        strength.adjust(toNormalizedSliderPosition: 0.64)
        hit("tool-Adjust")
        hit("quick-fixes")
        hit("Crisp detail")
        XCTAssertTrue(app.sliders["slider-Clarity"].waitForExistence(timeout: 6))
        hit("more")
        hit("Split view")
        let divider = app.sliders["compare-slider"]
        XCTAssertTrue(divider.waitForExistence(timeout: 12))
        divider.adjust(toNormalizedSliderPosition: 0.43)
        capture("18-Split")
        hit("exit-split")
        hit("more")
        hit("Versions")
        hit("save-version")
        XCTAssertFalse(app.buttons["save-version"].isEnabled)
        capture("19-Versions")
        hit("exit-versions")
    }

    func testPicksAndDetailInspection() {
        hit("family-Picks")
        XCTAssertTrue(app.buttons["look-Lido"].waitForExistence(timeout: 5) || app.buttons["look-Riviera"].exists)
        capture("20-Picks")
        hit("more")
        hit("Inspect detail")
        XCTAssertTrue(app.buttons["zoom-2"].waitForExistence(timeout: 14))
        hit("zoom-2")
        hit("range-warning")
        XCTAssertTrue(app.buttons["range-warning"].isSelected)
        XCTAssertTrue(app.buttons["zoom-2"].isSelected)
        capture("21-Inspect")
        hit("zoom-1")
        hit("exit-detail")
        XCTAssertTrue(app.buttons["export"].waitForExistence(timeout: 5))
    }

    func testMatchPhotoAndUndo() {
        hit("more")
        hit("Match photo")
        hit("match-sample")
        let strength = app.sliders["match-strength"].firstMatch
        XCTAssertTrue(strength.waitForExistence(timeout: 15))
        strength.adjust(toNormalizedSliderPosition: 0.86)
        hit("Color only")
        hit("match-compare")
        hit("match-compare")
        let apply = app.buttons["apply-match"]
        waitUntilEnabled(apply)
        capture("23-Match")
        apply.tap()
        waitUntilEnabled(app.buttons["undo"])
        hit("undo")
        waitUntilEnabled(app.buttons["redo"])
    }

    func testGraduatedExposureControls() {
        hit("tool-Adjust")
        hit("dial-sky")
        let sky = app.sliders["slider-Sky"]
        XCTAssertTrue(sky.waitForExistence(timeout: 5))
        sky.adjust(toNormalizedSliderPosition: 0.28)
        hit("region-Split")
        app.sliders["slider-Split"].adjust(toNormalizedSliderPosition: 0.32)
        hit("region-Feather")
        app.sliders["slider-Feather"].adjust(toNormalizedSliderPosition: 0.42)
        capture("24-Graduated")
        hit("dial-foreground")
        let foreground = app.sliders["slider-Foreground"]
        XCTAssertTrue(foreground.waitForExistence(timeout: 5))
        foreground.adjust(toNormalizedSliderPosition: 0.70)
        hit("undo")
        waitUntilEnabled(app.buttons["redo"])
        hit("region-balance")
        XCTAssertTrue(foreground.exists)
    }

    func testPlannerBatchAndRecipe() {
        hit("save-look")
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        field.tap()
        field.typeText("Test print")
        app.alerts.buttons["Save"].tap()
        hit("more")
        hit("My looks")
        hit("saved-options")
        hit("Use on new imports")
        XCTAssertTrue(app.buttons["stop-default"].waitForExistence(timeout: 6))
        capture("22-Saved")
        hit("stop-default")
        hit("exit-saved")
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
        hit("workspace-menu")
        hit("Studio & frames")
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
                           "tool-Adjust","tool-HSL","tool-Effects","tool-Crop","workspace-menu"] {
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
        for id in ["library", "import", "export", "look-Riviera", "tool-Adjust", "workspace-menu", "compare"] {
            let control = app.buttons[id].firstMatch
            XCTAssertTrue(control.waitForExistence(timeout: 8), id)
            XCTAssertTrue(control.isHittable, id)
            XCTAssertTrue(bounds.insetBy(dx: -1, dy: -1).contains(control.frame), id)
        }
        hit("family-Italia")
        hit("look-Capri")
        hit("auto")
        hit("Lighter")
        hit("Bold")
        hit("auto-low")
        XCTAssertTrue(app.buttons["auto-low"].isSelected)
        XCTAssertTrue(app.buttons["Lighter"].isSelected)
        XCTAssertTrue(app.buttons["Bold"].isSelected)
        capture("14-Auto")
        hit("auto-done")
        hit("tool-Adjust")
        XCTAssertNotEqual(app.sliders["slider-Exposure"].value as? String, "0")
        hit("dial-subject")
        XCTAssertTrue(app.sliders["slider-Subject"].waitForExistence(timeout: 4))
        hit("tool-HSL")
        hit("mix-Fall")
        XCTAssertTrue(app.buttons["mix-Fall"].isSelected)
        hit("mix-Winter")
        hit("mix-Spring")
        XCTAssertTrue(app.buttons["channel-green"].isSelected)
        capture("15-Seasons")
        hit("undo")
        XCTAssertTrue(app.buttons["mix-Winter"].isSelected)
        hit("reset-mix")
        hit("tool-Crop")
        hit("auto-crop")
        XCTAssertTrue(app.staticTexts["No solid black bars found"].waitForExistence(timeout: 5))
        hit("tool-Looks")
        hit("auto")
        XCTAssertTrue(app.buttons["auto-low"].isSelected)
        XCTAssertTrue(app.buttons["Bold"].isSelected)
        hit("Darker")
        hit("Soft")
        hit("auto-off")
        hit("family-Italia")
        XCTAssertTrue(app.buttons["look-Capri"].isSelected)
        hit("family-All")
        hit("look-Muse")
        waitUntilEnabled(app.buttons["undo"])
        capture("09-Workspace")
        hit("tool-Adjust")
        XCTAssertTrue(app.sliders["slider-Exposure"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.sliders["slider-Exposure"].isHittable)
        capture("10-Adjustments")
        hit("workspace-menu")
        hit("Studio & frames")
        hit("template-Instant")
        hit("add-text")
        XCTAssertTrue(app.textFields["caption"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["caption-done"].isHittable)
        capture("11-Caption")
    }
}
