import XCTest

/// Actual product route on the explicitly disposable simulator with synthetic Photos.
/// No device test, no live Photos, no deletes, no original transformations.
final class PhotoComparisonFlowTests: XCTestCase {
    private func requireFixture() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS"] == "1",
                         "Run only in the explicitly seeded disposable simulator")
    }

    @MainActor
    private func openPair(_ app: XCUIApplication) throws -> (String?, String, String) {
        let queue = app.buttons["queue"]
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
        let reviewDock = app.descendants(matching: .any)["review-dock"]
        XCTAssertTrue(reviewDock.waitForExistence(timeout: 10))
        for id in ["delete", "undo", "rate", "keep"] {
            XCTAssertEqual(app.buttons.matching(identifier: id).count, 1,
                           "Review dock must retain the unique child identifier: \(id)")
        }
        let gallery = app.buttons["open-grid"]
        XCTAssertTrue(gallery.waitForExistence(timeout: 10) && gallery.isEnabled && gallery.isHittable,
                      "Real header gallery entry must be ready after loading fixture media")
        XCTAssertEqual(app.buttons.matching(identifier: "open-grid").count, 1)
        gallery.tap()
        let open = app.buttons["open-fade-comparison"]
        XCTAssertTrue(open.waitForExistence(timeout: 10) && open.isEnabled)
        XCTAssertTrue(app.scrollViews["photo-grid"].exists, "Use the existing gallery")
        // In the grid (without bulk selection), the floating navigation dock
        // replaces the review action dock. The header gallery button is absent
        // and the Gallery navigation button intentionally uses the same ID.
        let navigation = app.descendants(matching: .any)["gallery-navigation-dock"]
        XCTAssertTrue(navigation.waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons.matching(identifier: "open-grid").count, 1)
        XCTAssertTrue(app.buttons["open-grid"].isSelected)
        XCTAssertEqual(app.buttons.matching(identifier: "Back to review").count, 1)
        let cells = app.descendants(matching: .any).matching(identifier: "grid-item")
        let photos = cells.matching(NSPredicate(format: "label BEGINSWITH 'Photo,'"))
        let first = photos.element(boundBy: 0), second = photos.element(boundBy: 1), third = photos.element(boundBy: 2)
        XCTAssertTrue(third.waitForExistence(timeout: 10) && third.isHittable)
        let entryA = first.label, entryB = second.label
        // Ordinal cells and explicit A/B values remain decisive even when date labels coincide.
        open.tap()
        let start = app.buttons["start-fade-comparison"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertFalse(start.isEnabled, "Zero choices cannot compare")
        // The disposable fixture includes a video newer than the stills.
        // Never silently omit the negative selection test if the gallery route is broken.
        let video = cells.matching(NSPredicate(format: "label BEGINSWITH 'Video,'")).firstMatch
        if !video.waitForExistence(timeout: 5) || !video.isHittable { app.scrollViews["photo-grid"].swipeDown() }
        XCTAssertTrue(video.waitForExistence(timeout: 10) && video.isHittable, "Seeded video must be visible")
        XCTAssertFalse(video.isEnabled, "Video is explicitly unavailable for still comparison")
        video.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertFalse(start.isEnabled); XCTAssertFalse(video.isSelected, "No videos in still comparison")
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
        // Run #23 exposed a 14x14 glyph-only Close AX target despite a 44pt visual circle.
        // Verify all three actual header controls are independently hittable full touch targets.
        let headerIDs = ["comparison-close", "comparison-reset-zoom", "comparison-stage-swap"]
        let headerButtons = headerIDs.map { app.buttons[$0] }
        for (id, button) in zip(headerIDs, headerButtons) {
            XCTAssertTrue(button.waitForExistence(timeout: 5) && button.isEnabled && button.isHittable, "Header target unavailable: \(id)")
            XCTAssertGreaterThanOrEqual(button.frame.width, 44, "Header target is too narrow: \(id)")
            XCTAssertGreaterThanOrEqual(button.frame.height, 44, "Header target is too short: \(id)")
        }
        XCTAssertFalse(headerButtons[0].frame.intersects(headerButtons[1].frame))
        XCTAssertFalse(headerButtons[0].frame.intersects(headerButtons[2].frame))
        XCTAssertFalse(headerButtons[1].frame.intersects(headerButtons[2].frame))
        XCTAssertFalse(app.buttons["delete"].exists, "Comparison has no destructive review actions")
        XCTAssertFalse(app.buttons["bulk-keep"].exists)
        XCTAssertFalse(app.buttons["transform-media-copy"].exists)
        return (originalQueue,entryA,entryB)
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
        let cells = app.descendants(matching: .any).matching(identifier: "grid-item")
        let originalA = cells.matching(NSPredicate(format:"label == %@",a)).firstMatch
        let originalB = cells.matching(NSPredicate(format:"label == %@",b)).firstMatch
        XCTAssertTrue(originalA.exists && originalB.exists, "Both original stills remain in Photos")
        XCTAssertFalse(originalA.isSelected || originalB.isSelected, "Both comparison selections clear")
        XCTAssertFalse(app.buttons["start-fade-comparison"].exists)
        // Re-enter picker, select only A, then cancel and navigate back to Review.
        // The Review dock is deliberately hidden while picking, so use visible Cancel.
        app.buttons["open-fade-comparison"].tap()
        XCTAssertFalse(app.buttons["start-fade-comparison"].isEnabled)
        let photo = cells.matching(NSPredicate(format: "label BEGINSWITH 'Photo,'")).firstMatch
        photo.tap(); requireValue(photo,"Photo A")
        app.buttons["Cancel"].tap()
        XCTAssertFalse(app.buttons["start-fade-comparison"].exists)
        app.buttons["Back to review"].tap()
        XCTAssertTrue(app.buttons["queue"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["start-fade-comparison"].exists)
        XCTAssertFalse(app.buttons["comparison-export"].exists)
        XCTAssertEqual(app.buttons["queue"].value as? String,queue,"No queue changes without review action")
        app.buttons["open-grid"].tap()
        app.buttons["open-fade-comparison"].tap()
        XCTAssertFalse(app.buttons["start-fade-comparison"].isEnabled)
        XCTAssertFalse(cells.matching(NSPredicate(format: "label BEGINSWITH 'Photo,'")).firstMatch.isSelected)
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
        let cells = app.descendants(matching: .any).matching(identifier: "grid-item")
        let originalA = cells.matching(NSPredicate(format:"label == %@",a)).firstMatch
        let originalB = cells.matching(NSPredicate(format:"label == %@",b)).firstMatch
        XCTAssertTrue(originalA.exists && originalB.exists, "Both original stills remain in Photos")
        XCTAssertFalse(originalA.isSelected || originalB.isSelected, "Both comparison selections clear")
        app.buttons["Back to review"].tap()
        XCTAssertTrue(app.buttons["queue"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["queue"].value as? String,queue)
    }
}
