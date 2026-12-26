import XCTest

/// Actual product route on the explicitly disposable simulator with synthetic Photos.
/// No device test, no live Photos, no deletes, no original transformations.
final class PhotoComparisonFlowTests: XCTestCase {
    private func requireFixture() throws {
        #if targetEnvironment(simulator)
        try XCTSkipUnless(ProcessInfo.processInfo.environment["SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS"] == "1",
                         "Run only in the explicitly seeded disposable simulator")
        #else
        throw XCTSkip("This fixture must never run on a real device")
        #endif
    }

    @MainActor
    private func openPair(_ app: XCUIApplication) throws -> (String?, String, String) {
        let queue = app.buttons["gallery-tools"]
        XCTAssertTrue(queue.waitForExistence(timeout: 10))
        let originalQueue = queue.value as? String
        // XCTest may use a cloned disposable app identity after the runner's
        // simctl grant. Exercise the actual in-app and system permission route
        // if needed; never assume a grant to another bundle opened this library.
        let access = app.buttons["Allow Photos access"]
        if access.waitForExistence(timeout: 5) {
            access.tap()
            let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            let fullAccess = springboard.buttons["Allow Full Access"]
            XCTAssertTrue(fullAccess.waitForExistence(timeout: 12),
                          "Disposable fixture requires explicit full Photos access")
            fullAccess.tap()
        }
        let media = app.descendants(matching: .any)["media"].firstMatch
        XCTAssertTrue(media.waitForExistence(timeout: 20), "Seeded native review media must load after authorization")
        XCTAssertFalse(access.exists, "Photos access must actually be granted before opening the gallery")
        let coach = app.buttons["skip-swipe-coach"]
        let coachGroup = app.descendants(matching: .any)["review-coach"]
        if coachGroup.exists || coach.exists {
            XCTAssertTrue(coachGroup.exists, "The coach group remains accessible")
            XCTAssertTrue(coach.waitForExistence(timeout: 5) && coach.isHittable,
                          "The group must not overwrite the Skip identifier")
            XCTAssertEqual(app.buttons.matching(identifier: "skip-swipe-coach").count, 1)
            coach.tap()
        }
        let tools = app.buttons["gallery-tools"]
        XCTAssertTrue(tools.waitForExistence(timeout: 10) && tools.isHittable)
        XCTAssertFalse(app.buttons["delete"].exists || app.buttons["keep"].exists || app.buttons["rate"].exists)
        assertNoReviewMenuDuplicates(app); inspectTool(app, "rate")
        let gallery = app.buttons["open-grid"]
        XCTAssertTrue(gallery.waitForExistence(timeout: 10) && gallery.isEnabled && gallery.isHittable,
                      "Real review tool gallery entry must be ready after loading fixture media")
        XCTAssertEqual(app.buttons.matching(identifier: "open-grid").count, 1)
        gallery.tap()
        XCTAssertTrue(app.buttons["gallery-tools"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.scrollViews["photo-grid"].exists, "Use the existing gallery")
        // In the grid (without bulk selection), the floating navigation dock
        // replaces the review action dock. The review tool gallery button is absent
        // and the Gallery navigation button intentionally uses the same ID.
        let navigation = app.descendants(matching: .any)["gallery-navigation-dock"]
        XCTAssertTrue(navigation.waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons.matching(identifier: "open-grid").count, 1)
        XCTAssertTrue(app.buttons["open-grid"].isSelected)
        XCTAssertEqual(app.buttons.matching(identifier: "Back to review").count, 1)
        // Keep the inherited explicit-confirmation contract independent of test ordering.
        setComparisonAutoStart(app, enabled: false)
        let normalPillHeight = navigation.frame.height
        let normalDockHeight = app.buttons["Back to review"].frame.height
        XCTAssertGreaterThanOrEqual(normalDockHeight, 44)
        tapTool(app, "open-fade-comparison")
        let start = app.buttons["start-fade-comparison"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertFalse(start.isEnabled, "Zero choices cannot compare")
        XCTAssertEqual(start.frame.height, normalDockHeight, accuracy: 2,
                       "Compare uses the same native action height as the existing gallery dock")
        // The disposable fixture includes a video newer than the stills.
        // Never silently omit the negative selection test if the gallery route is broken.
        let video = try visibleFixtureCells(app, prefix: "Video,", count: 1)[0]
        XCTAssertTrue(video.waitForExistence(timeout: 10) && video.isHittable, "Seeded video must be visible")
        XCTAssertFalse(video.isEnabled, "Video is explicitly unavailable for still comparison")
        video.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertFalse(start.isEnabled); XCTAssertFalse(video.isSelected, "No videos in still comparison")
        // The persistent Library preserves its scroll anchor. Resolve three distinct
        // visible seeded stills by label *after* entering the picker and testing
        // the video, not by arbitrary ordinal in the offscreen lazy AX tree.
        let visiblePhotos = try visibleFixtureCells(app, prefix: "Photo,", count: 3)
        let first = visiblePhotos[0], second = visiblePhotos[1], third = visiblePhotos[2]
        let entryA = first.label, entryB = second.label
        XCTAssertEqual(Set([entryA, entryB, third.label]).count, 3)
        first.tap()
        XCTAssertTrue(first.isSelected)
        requireValue(first,"Photo A")
        XCTAssertFalse(start.isEnabled, "One photo cannot compare")
        first.tap()
        XCTAssertFalse(first.isSelected, "Tapping A again deselects; cannot select same photo twice")
        first.tap(); second.tap()
        XCTAssertTrue(start.isEnabled)
        XCTAssertTrue(first.isSelected && second.isSelected)
        requireValue(first,"Photo A"); requireValue(second,"Photo B")
        third.tap()
        XCTAssertFalse(third.isSelected, "Exactly two photos, no implicit replacement")
        XCTAssertTrue(first.isSelected && second.isSelected)
        requireValue(first,"Photo A"); requireValue(second,"Photo B")
        start.tap()
        let stage = app.descendants(matching: .any)["hold-fade"].firstMatch
        XCTAssertTrue(stage.waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["comparison-toggle"].waitForExistence(timeout: 10))
        let compareDock = app.descendants(matching: .any)["comparison-action-dock"]
        XCTAssertTrue(compareDock.waitForExistence(timeout: 5))
        XCTAssertEqual(compareDock.frame.height, normalPillHeight, accuracy: 2,
                       "Compare uses the same canonical navigation pill height")
        for id in ["comparison-toggle","comparison-preview","comparison-options","comparison-export"] {
            let item = app.buttons[id]
            XCTAssertEqual(app.buttons.matching(identifier:id).count,1)
            XCTAssertTrue(item.isHittable)
            XCTAssertEqual(item.frame.height,normalDockHeight,accuracy:2)
            XCTAssertGreaterThanOrEqual(item.frame.width,44)
        }
        // Run #23 exposed a 14x14 glyph-only Close AX target despite a 44pt visual circle.
        // Verify all three actual header controls are independently hittable full touch targets.
        let headerIDs = ["comparison-close", "comparison-reset-zoom", "comparison-stage-swap", "comparison-toggle-hud"]
        let headerButtons = headerIDs.map { app.buttons[$0] }
        for (id, button) in zip(headerIDs, headerButtons) {
            XCTAssertTrue(button.waitForExistence(timeout: 5) && button.isEnabled && button.isHittable, "Header target unavailable: \(id)")
            XCTAssertGreaterThanOrEqual(button.frame.width, 44, "Header target is too narrow: \(id)")
            XCTAssertGreaterThanOrEqual(button.frame.height, 44, "Header target is too short: \(id)")
        }
        for i in headerButtons.indices {
            for j in headerButtons.indices where j > i {
                XCTAssertFalse(headerButtons[i].frame.intersects(headerButtons[j].frame),
                               "Header hit targets must not overlap")
            }
        }
        XCTAssertFalse(app.buttons["delete"].exists, "Comparison has no destructive review actions")
        XCTAssertFalse(app.buttons["bulk-keep"].exists)
        XCTAssertFalse(app.buttons["transform-media-copy"].exists)
        return (originalQueue,entryA,entryB)
    }

    @MainActor
    private func visibleFixtureCells(_ app: XCUIApplication, prefix: String, count: Int,
                                     exactLabel: String? = nil) throws -> [XCUIElement] {
        let grid = app.scrollViews["photo-grid"]
        XCTAssertTrue(grid.waitForExistence(timeout: 10) && grid.isHittable,
                      "The actual foreground Library must be reachable")
        XCTAssertEqual(app.scrollViews.matching(identifier: "photo-grid").count, 1)
        // The 72 date-stamped stills have distinct date labels. A persistent
        // scroll anchor can expose AX elements outside the visible viewport.
        // Scroll bounded in both directions; never choose a hidden ordinal
        // or fall back to a different media source.
        let cells = grid.descendants(matching: .any).matching(identifier: "grid-item")
        let predicate = exactLabel.map { NSPredicate(format: "label == %@", $0) }
            ?? NSPredicate(format: "label BEGINSWITH %@", prefix)
        let matching = cells.matching(predicate)
        for pass in 0...9 {
            var labels = Set<String>()
            var visible: [XCUIElement] = []
            let viewport = grid.frame
            for candidate in matching.allElementsBoundByIndex {
                let frame = candidate.frame
                let center = CGPoint(x: frame.midX, y: frame.midY)
                guard !frame.isEmpty, viewport.contains(center), candidate.isHittable else { continue }
                let label = candidate.label
                guard labels.insert(label).inserted else { continue }
                let stableCell = cells.matching(NSPredicate(format: "label == %@", label))
                // No ambiguous identity: the exact date label resolves to
                // one fixture and remains valid when the picker adds A/B.
                guard stableCell.count == 1 else { continue }
                let cell = stableCell.element
                guard cell.isHittable else { continue }
                visible.append(cell)
                if visible.count == count { return visible }
            }
            if pass < 3 { grid.swipeDown() }
            else if pass < 9 { grid.swipeUp() }
        }
        let message = "Expected \(count) distinct hittable seeded \(prefix) cells in foreground Library, label=\(exactLabel ?? "any")"
        XCTFail(message)
        return try XCTUnwrap(nil as [XCUIElement]?, message)
    }

    @MainActor
    private func requireValue(_ element: XCUIElement, _ expected: String, timeout: Double = 5) {
        let predicate = NSPredicate(format: "value == %@", expected)
        let wait = XCTNSPredicateExpectation(predicate: predicate, object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [wait], timeout: timeout), .completed, "Expected \(expected), got \(String(describing: element.value))")
    }

    @MainActor
    private func closeComparison(_ app: XCUIApplication) {
        let close = app.buttons["comparison-close"]
        XCTAssertTrue(close.exists && close.isEnabled && close.isHittable)
        close.tap()
        let gone = NSPredicate(format: "exists == false")
        let stage = app.descendants(matching: .any)["hold-fade"].firstMatch
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: gone, object: close),
                                             XCTNSPredicateExpectation(predicate: gone, object: stage)], timeout: 10),
                       .completed, "Comparison presentation must actually dismiss")
        let pickerStart = app.buttons["start-fade-comparison"]
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: gone, object: pickerStart)], timeout: 10),
                       .completed, "Dismissal must clear both A/B choices and picking state")
        XCTAssertTrue(app.scrollViews["photo-grid"].waitForExistence(timeout: 10))
        let back = app.buttons["Back to review"]
        XCTAssertTrue(back.waitForExistence(timeout: 5) && back.isHittable && back.isEnabled,
                      "Neutral gallery navigation must restore after closing comparison")
        XCTAssertEqual(app.buttons.matching(identifier: "Back to review").count, 1)
        let selected = app.descendants(matching: .any).matching(identifier: "grid-item").matching(NSPredicate(format: "selected == true"))
        XCTAssertEqual(selected.count, 0, "Comparison must not leak A/B selection into normal gallery")
    }

    @MainActor
    func testGalleryComparisonSelectionHoldAndCancelPreserveReview() throws {
        try requireFixture(); continueAfterFailure = false
        let app = XCUIApplication(); app.launch()
        let (queue, a, b) = try openPair(app)
        let stage = app.descendants(matching: .any)["hold-fade"].firstMatch
        // The native alternative is reachable without a long press/precise touch.
        requireValue(stage,"A")
        app.buttons["comparison-toggle"].tap(); requireValue(stage,"B")
        app.buttons["comparison-toggle"].tap(); requireValue(stage,"A")
        let stageFrame = stage.frame
        stage.press(forDuration: 0.4)
        requireValue(stage,"A") // XCTest press returns after lift: mid-touch verified manually, not inferred.
        XCTAssertEqual(stage.frame, stageFrame, "A and B use stable stage geometry")
        let swap = app.buttons["comparison-stage-swap"]
        requireValue(swap, "Original A then B")
        swap.tap()
        requireValue(swap, "Original B then A")
        requireValue(stage,"A")
        // Backgrounding clears transient full reveal and restores same view.
        app.buttons["comparison-toggle"].tap(); requireValue(stage,"B")
        XCUIDevice.shared.press(.home); app.activate(); requireValue(stage,"A")
        closeComparison(app)
        for label in [a, b] {
            let original = try visibleFixtureCells(app, prefix: "Photo,", count: 1, exactLabel: label)[0]
            XCTAssertEqual(original.label, label, "Original still remains in Photos")
            XCTAssertFalse(original.isSelected, "Both comparison selections clear")
        }
        XCTAssertFalse(app.buttons["start-fade-comparison"].exists)
        // Re-enter picker, select only A, then cancel and navigate back to Review.
        // The Review dock is deliberately hidden while picking, so use visible Cancel.
        tapTool(app, "open-fade-comparison")
        XCTAssertFalse(app.buttons["start-fade-comparison"].isEnabled)
        let photo = try visibleFixtureCells(app, prefix: "Photo,", count: 1)[0]
        photo.tap(); requireValue(photo,"Photo A")
        app.buttons["Cancel"].tap()
        XCTAssertFalse(app.buttons["start-fade-comparison"].exists)
        app.buttons["Back to review"].tap()
        XCTAssertTrue(app.buttons["gallery-tools"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["start-fade-comparison"].exists)
        XCTAssertFalse(app.buttons["comparison-export"].exists)
        XCTAssertEqual(app.buttons["gallery-tools"].value as? String,queue,"No queue changes without review action")
        app.buttons["open-grid"].tap()
        tapTool(app, "open-fade-comparison")
        XCTAssertFalse(app.buttons["start-fade-comparison"].isEnabled)
        let unselectedPhoto = try visibleFixtureCells(app, prefix: "Photo,", count: 1)[0]
        XCTAssertFalse(unselectedPhoto.isSelected)
        app.buttons["Cancel"].tap()
    }

    @MainActor
    func testGalleryComparisonExportsOneSilentCopyAndReturnsToReview() throws {
        try requireFixture(); continueAfterFailure = false
        let app = XCUIApplication(); app.launch()
        let (queue, a, b) = try openPair(app)
        let export = app.buttons["comparison-export"]
        XCTAssertTrue(export.waitForExistence(timeout: 5) && export.isEnabled)
        // Compare controls remain inline; no extra pop-up/sheet for slider controls.
        app.buttons["comparison-options"].tap()
        // Export the established defaults even if another independently failed test
        // left user-local timing preferences changed on this disposable simulator.
        let reset = app.buttons["comparison-reset-timing"]
        revealTiming(app, reset); reset.tap()
        for id in ["comparison-a-hold","comparison-fade-to-blend","comparison-blend-opacity","comparison-mid-hold","comparison-fade-to-full","comparison-final-hold","comparison-fade-back"] {
            XCTAssertTrue(app.sliders[id].waitForExistence(timeout: 5),"Missing phase slider: \(id)")
        }
        if app.buttons["comparison-options"].exists && app.sliders["comparison-a-hold"].exists {
            app.buttons["comparison-options"].tap()
        }
        export.tap()
        let status = app.descendants(matching: .any)["comparison-status"].firstMatch
        // The status appears after the actual operation. Await the exact
        // confirmed Photos receipt; "Cancelled. Nothing was saved." must fail.
        let saved = NSPredicate(format: "exists == true AND label == %@", "Video saved to Photos.")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: saved, object: status)],timeout:60),
                       .completed, status.exists ? status.label : "Missing Photos save receipt")
        XCTAssertEqual(status.label, "Video saved to Photos.")
        XCTAssertTrue(export.exists, "The same comparison export control remains visible")
        XCTAssertFalse(export.isEnabled, "Confirmed save prevents duplicate export")
        closeComparison(app)
        for label in [a, b] {
            let original = try visibleFixtureCells(app, prefix: "Photo,", count: 1, exactLabel: label)[0]
            XCTAssertEqual(original.label, label, "Original still remains in Photos")
            XCTAssertFalse(original.isSelected, "Both comparison selections clear")
        }
        app.buttons["Back to review"].tap()
        XCTAssertTrue(app.buttons["gallery-tools"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["gallery-tools"].value as? String,queue)
    }

    // Follow-up acceptance uses the same real permission and gallery route, without
    // duplicating the full inherited picker sequence in every independent case.
    @MainActor
    private func openFollowupGallery(_ app: XCUIApplication) -> String? {
        let queue = app.buttons["gallery-tools"]
        XCTAssertTrue(queue.waitForExistence(timeout: 10))
        let count = queue.value as? String
        let access = app.buttons["Allow Photos access"]
        if access.waitForExistence(timeout: 5) {
            access.tap()
            let fullAccess = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow Full Access"]
            XCTAssertTrue(fullAccess.waitForExistence(timeout: 12))
            fullAccess.tap()
        }
        XCTAssertTrue(app.descendants(matching: .any)["media"].firstMatch.waitForExistence(timeout: 20))
        let coach = app.buttons["skip-swipe-coach"]
        if coach.exists { coach.tap() }
        let gallery = app.buttons["open-grid"]
        XCTAssertTrue(gallery.waitForExistence(timeout: 10) && gallery.isEnabled && gallery.isHittable)
        gallery.tap()
        XCTAssertTrue(app.scrollViews["photo-grid"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["gallery-tools"].exists)
        XCTAssertFalse(app.buttons["open-fade-comparison"].exists)
        return count
    }

    @MainActor
    private func setComparisonAutoStart(_ app: XCUIApplication, enabled: Bool, initial: Bool? = nil) {
        let back = app.buttons["Back to review"]
        if back.exists { back.tap() }
        let settings = app.buttons["gallery-tools"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5) && settings.isHittable)
        tapTool(app, "gallery-settings")
        let toggle = app.switches["gallery-settings-comparison-skip-confirmation"]
        for _ in 0..<3 where !toggle.exists || !toggle.isHittable { app.swipeUp() }
        XCTAssertTrue(toggle.waitForExistence(timeout: 5) && toggle.isHittable)
        if let initial { requireValue(toggle, initial ? "1" : "0") }
        let expected = enabled ? "1" : "0"
        if toggle.value as? String != expected {
            // A labelled SwiftUI Toggle exposes the entire row to XCTest. Tap its actual
            // trailing switch, not the midpoint of the label. For a narrow native switch
            // accessibility frame the center is already the physical switch.
            let width = toggle.frame.width
            let x = width > 100 ? (width - 44) / width : 0.5
            toggle.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5)).tap()
        }
        requireValue(toggle, expected)
        app.buttons["Done"].tap()
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        app.buttons["open-grid"].tap()
        XCTAssertTrue(app.scrollViews["photo-grid"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func openFollowupPair(_ app: XCUIApplication, auto: Bool) throws {
        tapTool(app, "open-fade-comparison")
        let stage = app.descendants(matching: .any)["hold-fade"].firstMatch
        let video = try visibleFixtureCells(app, prefix: "Video,", count: 1)[0]
        XCTAssertTrue(video.waitForExistence(timeout: 5) && video.isHittable && !video.isEnabled)
        video.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertFalse(stage.exists || video.isSelected)
        let visiblePhotos = try visibleFixtureCells(app, prefix: "Photo,", count: 2)
        let first = visiblePhotos[0], second = visiblePhotos[1]
        XCTAssertNotEqual(first.label, second.label)
        first.tap()
        requireValue(first, "Photo A")
        XCTAssertFalse(stage.exists, "A single still must never open the stage")
        second.tap()
        if !auto {
            let start = app.buttons["start-fade-comparison"]
            XCTAssertTrue(start.waitForExistence(timeout: 5) && start.isEnabled)
            XCTAssertFalse(stage.exists, "Manual mode waits for explicit Compare")
            start.tap()
        }
        XCTAssertTrue(stage.waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["comparison-toggle"].waitForExistence(timeout: 10))
        requireValue(stage, "A")
    }

    @MainActor
    func testComparisonAutoStartHUDAndHoldDrag() throws {
        try requireFixture(); continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS"] = "1"
        app.launch()
        let queue = openFollowupGallery(app)
        setComparisonAutoStart(app, enabled: true, initial: false)
        // Demo reads the actual automatic comparison preference without
        // writing it or changing the mounted live Gallery state.
        tapTool(app, "gallery-settings")
        let demoEntry = app.buttons["gallery-settings-demo"]
        XCTAssertTrue(demoEntry.waitForExistence(timeout: 5) && demoEntry.isHittable)
        demoEntry.tap()
        let demo = app.descendants(matching: .any)["demo-gallery"].firstMatch
        XCTAssertTrue(demo.waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons.matching(identifier: "open-grid").count, 1,
                       "Only the foreground Demo Library action is accessible")
        let demoOpenGrid = demo.buttons["open-grid"]
        XCTAssertTrue(demoOpenGrid.waitForExistence(timeout: 5) && demoOpenGrid.isHittable)
        demoOpenGrid.tap()
        let demoGrid = app.scrollViews["photo-grid"]
        XCTAssertTrue(demoGrid.waitForExistence(timeout: 5))
        tapTool(app, "open-fade-comparison")
        let demoPhotos = demoGrid.descendants(matching: .any).matching(identifier: "grid-item")
        let demoA = demoPhotos.matching(NSPredicate(format: "label == %@", "Photo, Landscape before edit")).firstMatch
        let demoB = demoPhotos.matching(NSPredicate(format: "label == %@", "Photo, Landscape after edit")).firstMatch
        let demoHint = app.staticTexts["demo-gesture-hint"]
        XCTAssertTrue(demoHint.waitForExistence(timeout: 5))
        XCTAssertEqual(demoHint.label, "Choose photo A")
        XCTAssertFalse(app.buttons["start-fade-comparison"].exists, "Skip setting removes the extra Demo CTA")
        XCTAssertTrue(demoA.waitForExistence(timeout: 5) && demoA.isHittable && demoB.isHittable)
        demoA.tap(); requireValue(demoA, "Photo A")
        XCTAssertEqual(demoHint.label, "Choose photo B")
        demoA.tap()
        XCTAssertEqual(demoHint.label, "Choose photo A", "Changing an ordered pick updates instruction")
        demoA.tap(); requireValue(demoA, "Photo A")
        demoB.tap()
        let demoStage = app.descendants(matching: .any)["hold-fade"].firstMatch
        XCTAssertTrue(demoStage.waitForExistence(timeout: 15), "Automatic Demo starts when the second distinct still is picked")
        XCTAssertFalse(app.buttons["start-fade-comparison"].exists)
        requireValue(demoStage, "A")
        closeComparison(app)
        tapTool(app, "gallery-settings")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: demo)], timeout: 8), .completed)
        XCTAssertTrue(app.scrollViews["photo-grid"].waitForExistence(timeout: 5), "Exit restores live Gallery")
        XCTAssertEqual(app.buttons["gallery-tools"].value as? String, queue)
        try openFollowupPair(app, auto: true)
        let stage = app.descendants(matching: .any)["hold-fade"].firstMatch
        let frame = stage.frame
        let hud = app.buttons["comparison-toggle-hud"]
        XCTAssertTrue(hud.waitForExistence(timeout: 5) && hud.isHittable)
        requireValue(hud, "Visible")
        hud.tap(); requireValue(hud, "Hidden")
        for id in ["comparison-close", "comparison-reset-zoom", "comparison-stage-swap",
                   "comparison-toggle", "comparison-preview", "comparison-options", "comparison-export"] {
            XCTAssertFalse(app.buttons[id].exists, "Hidden HUD must not leave interactive ghost controls: \(id)")
        }
        XCTAssertEqual(stage.frame, frame, "HUD is an overlay, not a canvas layout change")
        // Actual native drag. The fixture-gated diagnostic begin/blend/end receipt
        // verifies a mid-contact transition; this assertion is the release result.
        let anchor = stage.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.50))
        let middle = stage.coordinate(withNormalizedOffset: CGVector(dx: 0.28, dy: 0.50))
        anchor.press(forDuration: 0.35, thenDragTo: middle)
        requireValue(stage, "A")
        XCTAssertEqual(stage.frame, frame)
        hud.tap(); requireValue(hud, "Visible")
        XCTAssertTrue(app.buttons["comparison-close"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["comparison-export"].exists)
        XCTAssertEqual(stage.frame, frame)
        closeComparison(app)
        // Reopening Settings verifies the preference really persisted; then restore
        // manual mode so the inherited explicit-confirmation tests remain strict.
        setComparisonAutoStart(app, enabled: false, initial: true)
        try openFollowupPair(app, auto: false)
        closeComparison(app)
        app.buttons["Back to review"].tap()
        XCTAssertEqual(app.buttons["gallery-tools"].value as? String, queue)
    }

    private var timingIDs: [String] {
        ["comparison-a-hold", "comparison-fade-to-blend", "comparison-blend-opacity",
         "comparison-mid-hold", "comparison-fade-to-full", "comparison-final-hold", "comparison-fade-back"]
    }

    @MainActor
    private func revealTiming(_ app: XCUIApplication, _ target: XCUIElement) {
        let scroll = app.scrollViews["comparison-timing-scroll"]
        XCTAssertTrue(scroll.waitForExistence(timeout: 5))
        // XCTest can mark a clipped child hittable. Require the whole control to
        // be within the actual scroll viewport before adjusting or tapping it.
        func fullyVisible() -> Bool {
            guard target.exists, target.isHittable else { return false }
            let viewport = scroll.frame.intersection(app.frame)
            let frame = target.frame
            return !viewport.isEmpty && !frame.isEmpty &&
                frame.minY >= viewport.minY - 1 && frame.maxY <= viewport.maxY + 1
        }
        for attempt in 0..<8 {
            if fullyVisible() { return }
            if target.exists {
                if target.frame.minY < scroll.frame.minY { scroll.swipeDown() }
                else { scroll.swipeUp() }
            } else if attempt < 4 { scroll.swipeUp() }
            else { scroll.swipeDown() }
        }
        XCTAssertTrue(fullyVisible(), "Timing control must be fully inside its scroll viewport: \(target.identifier)")
    }

    @MainActor
    private func timingValues(_ app: XCUIApplication) throws -> [String] {
        try timingIDs.map { id in
            let slider = app.sliders[id]
            revealTiming(app, slider)
            return try XCTUnwrap(slider.value as? String)
        }
    }

    @MainActor
    func testComparisonTimingPersistsResetAndBusyHUDRemainsAvailable() throws {
        try requireFixture(); continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS"] = "1"
        app.launch()
        let queue = openFollowupGallery(app)
        setComparisonAutoStart(app, enabled: false)
        try openFollowupPair(app, auto: false)
        app.buttons["comparison-options"].tap()
        let reset = app.buttons["comparison-reset-timing"]
        revealTiming(app, reset); reset.tap()
        let defaults = ["0.90 s", "0.24 s", "50%", "6.00 s", "0.32 s", "1.00 s", "0.16 s"]
        XCTAssertEqual(try timingValues(app), defaults)
        for id in timingIDs {
            let slider = app.sliders[id]
            revealTiming(app, slider)
            let previous = try XCTUnwrap(slider.value as? String)
            slider.adjust(toNormalizedSliderPosition: 0.8)
            let changed = NSPredicate(format: "value != %@", previous)
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: changed, object: slider)], timeout: 5), .completed,
                           "Visible timing slider must respond: \(id)")
        }
        let changed = try timingValues(app)
        for index in defaults.indices { XCTAssertNotEqual(changed[index], defaults[index], "Each timing control must actually change") }
        closeComparison(app)
        // New process, fresh comparison stage: the preferences are not session-only.
        app.terminate(); app.launch()
        _ = openFollowupGallery(app)
        try openFollowupPair(app, auto: false)
        app.buttons["comparison-options"].tap()
        XCTAssertEqual(try timingValues(app), changed, "All seven exact values must survive relaunch")
        revealTiming(app, reset); reset.tap()
        XCTAssertEqual(try timingValues(app), defaults, "Reset restores every default")
        // A deliberately long synthetic export exposes the real cancel/progress UI.
        for id in ["comparison-a-hold", "comparison-mid-hold", "comparison-final-hold"] {
            let slider = app.sliders[id]
            revealTiming(app, slider)
            slider.adjust(toNormalizedSliderPosition: 1)
        }
        app.buttons["comparison-options"].tap()
        app.buttons["comparison-export"].tap()
        let cancel = app.buttons["comparison-cancel-export"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 8) && cancel.isHittable,
                      "Busy export must supply a reachable cancellation action")
        XCTAssertTrue(app.descendants(matching: .any)["comparison-export-progress"].exists)
        let hud = app.buttons["comparison-toggle-hud"]
        XCTAssertTrue(hud.exists)
        requireValue(hud, "Visible")
        XCTAssertFalse(hud.isEnabled, "Busy export cannot hide critical controls")
        cancel.tap()
        let status = app.descendants(matching: .any)["comparison-status"].firstMatch
        let cancelled = NSPredicate(format: "exists == true AND label == %@", "Cancelled. Nothing was saved.")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: cancelled, object: status)],timeout:60), .completed)
        XCTAssertTrue(app.buttons["comparison-export"].isEnabled)
        app.buttons["comparison-options"].tap()
        revealTiming(app, reset); reset.tap()
        XCTAssertEqual(try timingValues(app), defaults)
        closeComparison(app)
        app.buttons["Back to review"].tap()
        XCTAssertEqual(app.buttons["gallery-tools"].value as? String, queue)
    }
}
