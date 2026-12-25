import XCTest

final class GalleryFlowTests: XCTestCase {
    @MainActor
    func testSampleBurstWorksWithoutGrantingPhotosAndLeavesQueueUnchanged() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let queue = app.buttons["queue"]
        XCTAssertTrue(queue.waitForExistence(timeout: 5))
        let count = queue.value as? String
        let demo = app.buttons["gallery-settings-demo"]
        XCTAssertFalse(demo.exists, "The review screen must not advertise practice tools")
        app.buttons["Review history"].tap()
        XCTAssertTrue(app.navigationBars["Review history"].waitForExistence(timeout: 5))
        XCTAssertFalse(demo.exists, "History must not advertise practice tools")
        app.buttons["Done"].tap()
        app.buttons["gallery-settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        let maintainer = app.descendants(matching: .any)["gallery-settings-maintainer"]
        let source = app.descendants(matching: .any)["gallery-settings-source"]
        if !maintainer.waitForExistence(timeout: 5) || !source.waitForExistence(timeout: 5) { app.swipeUp() }
        XCTAssertTrue(maintainer.waitForExistence(timeout: 5))
        XCTAssertEqual(maintainer.label, "Maintainer")
        XCTAssertEqual(maintainer.value as? String, "@Diddian")
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        XCTAssertEqual(source.label, "Source on GitHub")
        XCTAssertFalse(demo.exists, "Demo is under Advanced")
        let advanced = app.buttons["gallery-settings-advanced"]
        if !advanced.isHittable { app.swipeDown() }
        XCTAssertTrue(advanced.waitForExistence(timeout: 5))
        advanced.tap()
        XCTAssertTrue(demo.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["try-best-shot-sample"].exists)
        XCTAssertFalse(app.buttons["try-photo-sample"].exists)
        demo.tap()
        let stage = app.descendants(matching: .any)["review-canvas"]
        XCTAssertTrue(stage.waitForExistence(timeout: 12), "Demo opens the actual review stage without Photos permission")
        XCTAssertTrue(app.buttons["demo-guide"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["delete"].exists && app.buttons["keep"].exists && app.buttons["rate"].exists)
        let hint = app.staticTexts["demo-gesture-hint"]
        XCTAssertEqual(hint.label, "Swipe left to queue deletion")
        let media = app.descendants(matching: .any)["media"].firstMatch
        XCTAssertTrue(media.waitForExistence(timeout: 5))
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "100%"), object: media)], timeout: 5), .completed)
        media.swipeLeft()
        XCTAssertTrue(hint.waitForExistence(timeout: 5))
        XCTAssertEqual(hint.label, "Swipe right to keep", "Actual committed swipe advances the guide")
        XCTAssertEqual(queue.value as? String, "1")
        app.buttons["demo-guide"].tap()
        XCTAssertFalse(hint.exists)
        app.buttons["demo-guide"].tap()
        XCTAssertEqual(hint.label, "Swipe left to queue deletion", "Guide can replay without touching real decisions")
        app.buttons["queue"].tap()
        let deleteDemo = app.buttons["demo-delete-queue"]
        XCTAssertTrue(deleteDemo.waitForExistence(timeout: 5))
        deleteDemo.tap()
        let cancel = app.buttons["Cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        cancel.tap()
        XCTAssertTrue(deleteDemo.waitForExistence(timeout: 5), "Cancel preserves queued demo item")
        deleteDemo.tap()
        let confirmDelete = app.buttons["Delete demo samples"]
        XCTAssertTrue(confirmDelete.waitForExistence(timeout: 5))
        confirmDelete.tap()
        XCTAssertTrue(app.staticTexts["Nothing queued"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        XCTAssertEqual(queue.value as? String, "0")
        app.buttons["open-grid"].tap()
        let grid = app.scrollViews["photo-grid"]
        XCTAssertTrue(grid.waitForExistence(timeout: 5))
        let shot = grid.descendants(matching: .any).matching(identifier: "grid-item").matching(NSPredicate(format: "label == %@", "Photo, Burst 1")).firstMatch
        for _ in 0..<4 where !shot.isHittable { grid.swipeUp() }
        XCTAssertTrue(shot.waitForExistence(timeout: 5) && shot.isHittable)
        shot.tap()
        XCTAssertTrue(stage.waitForExistence(timeout: 5))
        app.buttons["open-best-shot"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["best-shot-stage"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["best-shot-load-missing"].exists, "Demo never requests a PhotoKit preview")
        XCTAssertFalse(app.progressIndicators["best-shot-preview-progress"].exists)
        let review = app.buttons["best-shot-review"]
        XCTAssertFalse(review.isEnabled)
        let previous = app.buttons["best-shot-previous"]
        XCTAssertTrue(previous.exists)
        XCTAssertEqual(previous.label, "Previous")
        XCTAssertFalse(previous.isEnabled)
        app.buttons["best-shot-frame-2"].tap()
        XCTAssertTrue(previous.isEnabled)
        let keep = app.buttons["best-shot-keeper"]
        XCTAssertTrue(keep.isEnabled)
        keep.tap()
        XCTAssertFalse(keep.isEnabled)
        app.buttons["best-shot-frame-3"].tap()
        XCTAssertTrue(keep.isEnabled, "Browsing does not replace the keeper")
        review.tap()
        XCTAssertTrue(app.staticTexts["Keep 1"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Queue 2"].exists)
        let confirm = app.buttons["best-shot-confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        app.buttons["best-shot-back"].tap()
        XCTAssertTrue(review.waitForExistence(timeout: 5))
        review.tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(stage.waitForExistence(timeout: 5), "Actual sample decisions return to the same review")
        XCTAssertEqual(queue.value as? String, "2", "Only the demo queue gains two samples")
        app.buttons["gallery-settings"].tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"), object: stage)], timeout: 8), .completed)
        XCTAssertTrue(queue.waitForExistence(timeout: 5))
        XCTAssertEqual(queue.value as? String, count)
        XCTAssertFalse(stage.exists, "The original no-permission review state is restored")
        XCTAssertFalse(XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow Full Access"].exists)
    }

    @MainActor
    func testPhotoPracticeUsesSwipesAndDoesNotTouchReviewQueue() throws {
        try requireDisposablePhotosFixture()
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS"] = "1"
        app.launchEnvironment["SWIPE_GALLERY_TEST_DEMO_ISOLATION"] = "1"
        app.launch()
        let count = openReviewForComparisonFollowup(app)
        let queue = app.buttons["queue"]
        let liveStage = app.descendants(matching: .any)["review-canvas"]
        XCTAssertTrue(liveStage.waitForExistence(timeout: 5))
        app.buttons["metadata"].tap()
        let filename = app.staticTexts["media-details-filename"]
        let date = app.staticTexts["media-details-created"]
        XCTAssertTrue(filename.waitForExistence(timeout: 5) && date.exists)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@ AND label != %@", "Photo", "Video"), object: filename)], timeout: 5), .completed)
        let identity = [filename.label, date.label]
        app.buttons["media-details-close"].tap()
        app.buttons["gallery-settings"].tap()
        app.buttons["gallery-settings-advanced"].tap()
        app.buttons["gallery-settings-demo"].tap()
        let demoView = app.descendants(matching: .any)["demo-gallery"].firstMatch
        XCTAssertTrue(demoView.waitForExistence(timeout: 12))
        let card = app.descendants(matching: .any)["media"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 12))
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "100%"), object: card)], timeout: 5), .completed)
        XCTAssertEqual(queue.value as? String, "0")
        card.swipeLeft()
        XCTAssertEqual(queue.value as? String, "1")
        card.swipeRight()
        XCTAssertEqual(queue.value as? String, "1")
        app.buttons["undo"].tap()
        XCTAssertEqual(queue.value as? String, "1")
        // Normal review cannot browse backwards into the already queued first photo.
        card.coordinate(withNormalizedOffset: .init(dx: 0.1, dy: 0.5)).tap()
        XCTAssertEqual(app.staticTexts["demo-review-title"].label, "Review")
        app.buttons["metadata"].tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Landscape before edit.jpg"), object: filename)], timeout: 5), .completed)
        app.buttons["media-details-close"].tap()
        card.coordinate(withNormalizedOffset: .init(dx: 0.9, dy: 0.5)).tap()
        app.buttons["metadata"].tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Landscape after edit.jpg"), object: filename)], timeout: 5), .completed)
        app.buttons["media-details-close"].tap()
        card.coordinate(withNormalizedOffset: .init(dx: 0.1, dy: 0.5)).tap()
        // Actual media hold opens compact information; swipe up expands it.
        card.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5)).press(forDuration: 0.65)
        let details = app.descendants(matching: .any)["media-details-panel"].firstMatch
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        details.swipeUp()
        XCTAssertTrue(app.scrollViews["media-details"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["media-details-more"].exists == false)
        app.buttons["media-details-close"].tap()
        let grid = app.scrollViews["photo-grid"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        card.pinch(withScale: 2, velocity: 1)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", "100%"), object: card)], timeout: 5), .completed)
        XCTAssertFalse(grid.exists, "Demo uses the same zoom-only Review recognizer")
        card.pinch(withScale: 0.25, velocity: -1)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "100%"), object: card)], timeout: 5), .completed)
        XCTAssertFalse(grid.exists)
        XCTAssertEqual(queue.value as? String, "1")

        // Rotate the actual synthetic poster and verify the resulting local dimensions.
        let dimensions = app.staticTexts["media-details-dimensions"]
        app.buttons["metadata"].tap()
        XCTAssertTrue(dimensions.waitForExistence(timeout: 5))
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Landscape before edit.jpg"), object: filename)], timeout: 5), .completed)
        XCTAssertEqual(dimensions.label, "900 × 680 px")
        app.buttons["media-details-close"].tap()
        app.buttons["transform-media-copy"].tap()
        app.buttons["metadata"].tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "680 × 900 px"), object: dimensions)], timeout: 8), .completed, "Demo Rotate changes its own actual poster")
        app.buttons["media-details-close"].tap()

        // Actual crop Cancel preserves dimensions; Save produces a changed local image.
        let crop = app.buttons["crop"], cropFrame = app.descendants(matching: .any)["crop-frame"]
        crop.tap()
        XCTAssertTrue(cropFrame.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["open-grid"].exists)
        app.buttons["crop-template"].tap()
        app.buttons["cancel-crop"].tap()
        XCTAssertTrue(crop.waitForExistence(timeout: 5))
        app.buttons["metadata"].tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "680 × 900 px"), object: dimensions)], timeout: 5), .completed)
        app.buttons["media-details-close"].tap()
        crop.tap()
        XCTAssertTrue(cropFrame.waitForExistence(timeout: 5))
        app.buttons["crop-template"].tap()
        app.buttons["save-crop"].tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: cropFrame)], timeout: 8), .completed)
        app.buttons["metadata"].tap()
        XCTAssertTrue(dimensions.waitForExistence(timeout: 5))
        XCTAssertNotEqual(dimensions.label, "680 × 900 px", "Actual local crop Save changes the rendered sample")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Landscape before edit.jpg"), object: filename)], timeout: 5), .completed)
        app.buttons["media-details-close"].tap()
        XCTAssertEqual(queue.value as? String, "1")

        app.buttons["open-grid"].tap()
        XCTAssertTrue(grid.waitForExistence(timeout: 5))
        // Same native rectangular selection owner as ordinary Gallery.
        app.buttons["Select"].tap()
        let tiles = grid.descendants(matching: .any).matching(identifier: "grid-item")
        let first = tiles.element(boundBy: 0), sixth = tiles.element(boundBy: 5)
        XCTAssertTrue(first.waitForExistence(timeout: 5) && first.isHittable && sixth.exists && sixth.isHittable)
        first.coordinate(withNormalizedOffset: .init(dx: 0.15, dy: 0.72)).press(forDuration: 0.05,
            thenDragTo: sixth.coordinate(withNormalizedOffset: .init(dx: 0.85, dy: 0.35)))
        for index in 0..<6 { XCTAssertTrue(tiles.element(boundBy: index).isSelected, "Demo rectangle includes off-trail corners") }
        XCTAssertEqual(app.staticTexts["gallery-selection-count"].label, "6 selected")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Select"].waitForExistence(timeout: 5))
        XCTAssertEqual(queue.value as? String, "1", "Cancelling selection does not commit a decision")

        // Gallery inspection can open already queued media; a decision returns to Gallery.
        let queuedPhoto = tiles.matching(NSPredicate(format: "label == %@", "Photo, Evening landscape")).firstMatch
        for _ in 0..<4 where !queuedPhoto.isHittable { grid.swipeDown() }
        XCTAssertTrue(queuedPhoto.waitForExistence(timeout: 5) && queuedPhoto.isHittable)
        queuedPhoto.tap()
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        app.buttons["metadata"].tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Evening landscape.jpg"), object: filename)], timeout: 5), .completed)
        app.buttons["media-details-close"].tap()
        app.buttons["delete"].tap()
        XCTAssertTrue(grid.waitForExistence(timeout: 5), "Gallery inspection returns to gallery after a decision")
        XCTAssertEqual(queue.value as? String, "1", "Re-queue does not duplicate items")
        // Generated local video is a real Review item with production transport.
        let video = tiles.matching(NSPredicate(format: "label == %@", "Video, Demo clip")).firstMatch
        for _ in 0..<4 where !video.exists || !video.isHittable { grid.swipeUp() }
        XCTAssertTrue(video.waitForExistence(timeout: 15) && video.isHittable)
        video.tap()
        let playback = app.buttons["video-playback"], scrubber = app.sliders["video-scrubber"]
        XCTAssertTrue(playback.waitForExistence(timeout: 12) && scrubber.waitForExistence(timeout: 5))
        if playback.label == "Pause video" { playback.tap() }
        XCTAssertEqual(playback.label, "Play video")
        scrubber.adjust(toNormalizedSliderPosition: 0.1)
        let beforeSeek = try XCTUnwrap(scrubber.value as? String)
        scrubber.adjust(toNormalizedSliderPosition: 0.7)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", beforeSeek), object: scrubber)], timeout: 5), .completed, "Demo scrubber changes native playhead")
        card.pinch(withScale: 2, velocity: 1)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", "100%"), object: card)], timeout: 5), .completed)
        XCTAssertFalse(grid.exists)
        app.buttons["crop"].tap()
        let videoMode = app.buttons["video-crop-ratio-mode"]
        XCTAssertTrue(videoMode.waitForExistence(timeout: 10))
        waitUntilEnabled(videoMode)
        videoMode.tap()
        app.buttons["cancel-media-copy"].tap()
        XCTAssertTrue(playback.waitForExistence(timeout: 8))
        XCTAssertEqual(queue.value as? String, "1")
        app.buttons["open-grid"].tap()
        XCTAssertTrue(grid.waitForExistence(timeout: 5))
        app.buttons["open-fade-comparison"].tap()
        let photos = grid.descendants(matching: .any).matching(identifier: "grid-item")
        let a = photos.matching(NSPredicate(format: "label == %@", "Photo, Landscape before edit")).firstMatch
        let b = photos.matching(NSPredicate(format: "label == %@", "Photo, Landscape after edit")).firstMatch
        for _ in 0..<4 where !a.isHittable || !b.isHittable { grid.swipeDown() }
        XCTAssertTrue(a.waitForExistence(timeout: 5) && a.isHittable && b.waitForExistence(timeout: 5) && b.isHittable)
        a.tap(); XCTAssertEqual(a.value as? String, "Photo A")
        b.tap(); XCTAssertEqual(b.value as? String, "Photo B")
        let compare = app.buttons["start-fade-comparison"]
        XCTAssertTrue(compare.waitForExistence(timeout: 5) && compare.isEnabled)
        compare.tap()
        let comparison = app.descendants(matching: .any)["hold-fade"].firstMatch
        XCTAssertTrue(comparison.waitForExistence(timeout: 10))
        app.buttons["comparison-toggle"].tap()
        XCTAssertEqual(comparison.value as? String, "B")
        app.buttons["comparison-toggle"].tap()
        XCTAssertEqual(comparison.value as? String, "A")
        let export = app.buttons["comparison-export"]
        XCTAssertTrue(export.waitForExistence(timeout: 5) && export.isEnabled)
        export.tap()
        let saved = app.descendants(matching: .any)["comparison-status"].firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 60))
        XCTAssertEqual(saved.label, "Demo video created. Nothing added to Photos.")
        XCTAssertFalse(XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"].exists, "Demo comparison does not request Photos permission")
        app.buttons["comparison-close"].tap()
        XCTAssertTrue(grid.waitForExistence(timeout: 8))
        app.buttons["gallery-settings"].tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: demoView)], timeout: 8), .completed)
        XCTAssertTrue(queue.waitForExistence(timeout: 5))
        XCTAssertEqual(queue.value as? String, count)
        app.buttons["metadata"].tap()
        XCTAssertTrue(filename.waitForExistence(timeout: 5) && date.exists)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", identity[0]), object: filename)], timeout: 5), .completed)
        XCTAssertEqual([filename.label, date.label], identity, "Exit restores the exact original live review item")
        app.buttons["media-details-close"].tap()
    }

    @MainActor
    func testQuickRotateKeepsReviewDockAndCanvasOnDisposableMedia() throws {
        guard ProcessInfo.processInfo.environment["SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS"] == "1" else {
            throw XCTSkip("Use a disposable Photos library; this test saves a rotated copy")
        }
        let app = XCUIApplication()
        app.launch()
        let media = app.descendants(matching: .any)["media"]
        guard media.waitForExistence(timeout: 5) else { throw XCTSkip("No seeded review photo or video") }
        let coach = app.buttons["skip-swipe-coach"]
        if coach.exists { coach.tap() }
        let rotate = app.buttons["transform-media-copy"]
        guard rotate.waitForExistence(timeout: 5) else { throw XCTSkip("No rotatable fixture") }
        let canvas = app.descendants(matching: .any)["review-canvas"]
        let queue = app.buttons["queue"]
        let dockIDs = ["delete", "undo", "rate", "keep"]
        let dockBefore = dockIDs.map { app.buttons[$0].frame }
        let canvasBefore = canvas.frame
        let queueBefore = queue.value as? String
        rotate.tap()
        XCTAssertEqual(canvas.value as? String, "90 degrees clockwise")
        XCTAssertEqual(canvas.frame, canvasBefore)
        XCTAssertEqual(dockIDs.map { app.buttons[$0].frame }, dockBefore)
        XCTAssertFalse(app.buttons["save-media-copy"].exists, "Quick rotate does not enter the crop dock")
        media.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(queue.value as? String, queueBefore, "Navigation during settlement has no queue effect")
    }

    @MainActor
    func testGalleryDragSelectsAcrossRowAndKeepsExistingSelection() throws {
        let app = XCUIApplication()
        app.launch()
        let open = app.buttons["open-grid"]
        guard open.waitForExistence(timeout: 5), open.isEnabled else { throw XCTSkip("No seeded media") }
        let queueCount = app.buttons["queue"].value as? String
        open.tap()
        let tiles = app.descendants(matching: .any).matching(identifier: "grid-item")
        let first = tiles.element(boundBy: 0)
        let second = tiles.element(boundBy: 1)
        guard second.waitForExistence(timeout: 5) else { throw XCTSkip("Seed at least two photos") }
        let third = tiles.element(boundBy: 2)
        let hasThird = third.exists
        let last = hasThird ? third : second
        app.buttons["Select"].tap()
        first.tap()
        let start = first.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.5))
        let end = last.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end)
        XCTAssertTrue(first.isSelected)
        XCTAssertTrue(second.isSelected, "A crossed photo must be selected even on a fast drag")
        if hasThird { XCTAssertTrue(third.isSelected) }
        XCTAssertTrue(app.staticTexts["gallery-selection-count"].label == (hasThird ? "3 selected" : "2 selected"))
        if ProcessInfo.processInfo.environment["SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS"] == "1" {
            let lastCell = tiles.element(boundBy: 5)
            XCTAssertTrue(lastCell.waitForExistence(timeout: 5) && lastCell.isHittable)
            let sweepStart = first.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.72))
            let sweepEnd = lastCell.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.35))
            sweepStart.press(forDuration: 0.05, thenDragTo: sweepEnd)
            for index in 0..<6 {
                XCTAssertTrue(tiles.element(boundBy: index).isSelected,
                              "Rectangle must include off-trail corners as well as touched cells")
            }
            XCTAssertTrue(app.staticTexts["gallery-selection-count"].label == "6 selected")
        }
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Select"].exists)
        if ProcessInfo.processInfo.environment["SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS"] == "1" {
            // A new selection session must not inherit cancelled ticks, and a
            // subsequent committed tap must never be removed by stale teardown.
            app.buttons["Select"].tap()
            XCTAssertEqual(app.staticTexts["gallery-selection-count"].label, "0 selected")
            last.tap()
            XCTAssertTrue(last.isSelected)
            XCTAssertFalse(first.isSelected)
            XCTAssertEqual(app.staticTexts["gallery-selection-count"].label, "1 selected")
            XCTAssertTrue(app.buttons["bulk-keep"].isEnabled)
            app.buttons["Cancel"].tap()
            app.buttons["Back to review"].tap()
            XCTAssertTrue(open.waitForExistence(timeout: 5))
            XCTAssertEqual(app.buttons["queue"].value as? String, queueCount)
            open.tap()
            XCTAssertTrue(app.buttons["Select"].exists)
            app.buttons["Select"].tap()
            XCTAssertEqual(app.staticTexts["gallery-selection-count"].label, "0 selected")
            app.buttons["Cancel"].tap()
        }
    }

    @MainActor
    func testVerticalFlicksScrollWithoutChangingSelection() throws {
        try requireDisposablePhotosFixture()
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let open = app.buttons["open-grid"]
        XCTAssertTrue(open.waitForExistence(timeout: 10) && open.isEnabled, "Disposable gallery permission was not prepared")
        open.tap()
        let grid = app.scrollViews["photo-grid"]
        XCTAssertTrue(grid.waitForExistence(timeout: 5))
        let tiles = grid.descendants(matching: .any).matching(identifier: "grid-item")
        app.buttons["Select"].tap()
        let before = tiles.allElementsBoundByIndex.filter { $0.isHittable && grid.frame.contains($0.frame) }
        XCTAssertGreaterThanOrEqual(before.count, 6, "At least two seeded rows must be visible")
        XCTAssertEqual(Set(before.map(\.label)).count, before.count, "The fixture must import uniquely dated media")
        let tile = try XCTUnwrap(before.last)
        let initialLabels = Set(before.map(\.label))
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let selected = tiles.matching(NSPredicate(format: "label == %@", tile.label)).firstMatch
        selected.tap()
        XCTAssertTrue(selected.isSelected)
        XCTAssertTrue(app.staticTexts["1 selected"].exists)
        let first = selected.frame
        let diagonal = CGVector(dx: min(45, first.width * 0.3), dy: -first.height * 1.65)
        origin.withOffset(CGVector(dx: first.midX, dy: first.midY)).press(
            forDuration: 0.03,
            thenDragTo: origin.withOffset(CGVector(dx: first.midX + diagonal.dx, dy: first.midY + diagonal.dy))
        )
        XCTAssertTrue(app.staticTexts["1 selected"].exists, "Starting on a selected tile must not grow the rectangle")
        let current = tiles.allElementsBoundByIndex.filter { $0.isHittable && grid.frame.contains($0.frame) }
        let currentLabels = Set(current.map(\.label))
        XCTAssertFalse(currentLabels.isSubset(of: initialLabels), "The selected-tile drag must reveal new rows")
        let unselected = try XCTUnwrap(current.last(where: { !$0.isSelected }))
        let start = unselected.frame
        origin.withOffset(CGVector(dx: start.midX, dy: start.midY)).press(
            forDuration: 0.03,
            thenDragTo: origin.withOffset(CGVector(dx: start.midX, dy: start.midY - start.height * 1.5))
        )
        XCTAssertTrue(app.staticTexts["1 selected"].exists, "A second flick from an unselected tile must also scroll")
        let after = tiles.allElementsBoundByIndex.filter { $0.isHittable && grid.frame.contains($0.frame) }
        XCTAssertFalse(Set(after.map(\.label)).isSubset(of: currentLabels), "Back-to-back flicks must keep scrolling")
        let afterLabels = Set(after.map(\.label))
        let leftTile = try XCTUnwrap(after.last {
            !$0.isSelected && $0.frame.midX < grid.frame.minX + grid.frame.width / 3
                && $0.frame.midY > grid.frame.midY
        })
        let thumb = leftTile.frame
        let up = thumb.height * 1.35
        let right = up * 1.12 // Slightly lateral, but nowhere near the 1.25:1 selection cutoff.
        origin.withOffset(CGVector(dx: thumb.midX, dy: thumb.midY)).press(
            forDuration: 0.03,
            thenDragTo: origin.withOffset(CGVector(dx: thumb.midX + right, dy: thumb.midY - up))
        )
        XCTAssertTrue(app.staticTexts["1 selected"].exists, "A thumb-angle scroll must not add selection")
        let final = tiles.allElementsBoundByIndex.filter { $0.isHittable && grid.frame.contains($0.frame) }
        XCTAssertFalse(Set(final.map(\.label)).isSubset(of: afterLabels), "The thumb-angle drag must keep scrolling")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Select"].exists)
    }

    @MainActor
    func testPhotoCropOrientationModesAndSaveStayInline() throws {
        try requireDisposablePhotosFixture()
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let open = app.buttons["open-grid"]
        XCTAssertTrue(open.waitForExistence(timeout: 10) && open.isEnabled)
        open.tap()
        let photo = app.descendants(matching: .any).matching(identifier: "grid-item")
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Photo,")).firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 10))
        photo.tap()
        let crop = app.buttons["crop"]
        XCTAssertTrue(crop.waitForExistence(timeout: 10))
        crop.tap()
        let preset = app.buttons["crop-template"], orientation = app.buttons["crop-orientation"]
        let mode = app.buttons["crop-ratio"], rotate = app.buttons["rotate-crop"]
        let frame = app.descendants(matching: .any)["crop-frame"]
        let canvas = app.descendants(matching: .any)["review-canvas"]
        XCTAssertTrue(frame.waitForExistence(timeout: 5) && preset.exists && orientation.exists)
        XCTAssertEqual(preset.value as? String, "3:2")
        XCTAssertGreaterThanOrEqual(orientation.frame.width, 44)
        XCTAssertGreaterThanOrEqual(orientation.frame.height, 44)
        retainScreenshot(app, as: "Photo Crop: locked 3 by 2")
        orientation.tap()
        XCTAssertEqual(preset.value as? String, "2:3")
        XCTAssertEqual(canvas.value as? String, "Original orientation", "Frame orientation must never rotate source pixels")
        mode.tap()
        XCTAssertTrue((preset.value as? String)?.contains("Freeform; next preset 4:5") == true)
        XCTAssertFalse(orientation.exists, "Freeform cannot expose a redundant orientation action")
        XCTAssertTrue(app.descendants(matching: .any)["crop-freeform-handle"].exists)
        retainScreenshot(app, as: "Photo Crop: Freeform with truthful next preset")
        mode.tap()
        XCTAssertTrue((preset.value as? String)?.contains("Original; next preset 4:5") == true)
        XCTAssertFalse(orientation.exists)
        preset.tap()
        XCTAssertEqual(preset.value as? String, "4:5", "The prospective number must be the preset that was actually applied")
        XCTAssertTrue(orientation.exists)
        rotate.tap()
        XCTAssertEqual(canvas.value as? String, "90 degrees clockwise")
        XCTAssertEqual(preset.value as? String, "5:4")
        let save = app.buttons["save-crop"]
        waitUntilEnabled(save)
        save.tap()
        let committed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !frame.exists }, object: frame)
        XCTAssertEqual(XCTWaiter.wait(for: [committed], timeout: 20), .completed, "Non-destructive Photos adjustment must finish")
        XCTAssertTrue(crop.waitForExistence(timeout: 5))
        XCTAssertFalse(app.alerts.firstMatch.exists)
        retainScreenshot(app, as: "Photo Crop: returned inline after confirmed Save")
        let identity = try currentSyntheticMedia(in: app)
        let grid = app.scrollViews["photo-grid"]
        let queueCount = app.buttons["queue"].value as? String
        let photoMedia = app.descendants(matching: .any)["media"]
        XCTAssertTrue(photoMedia.waitForExistence(timeout: 10))
        let originalScale = try XCTUnwrap(photoMedia.value as? String)
        photoMedia.pinch(withScale: 2.2, velocity: 1)
        XCTAssertNotEqual(photoMedia.value as? String, originalScale)
        XCTAssertFalse(grid.exists, "The pinch itself is not a Gallery action")
        let zoomedScale = photoMedia.value as? String
        photoMedia.press(forDuration: 0.6)
        let info = app.buttons["media-details-more"]
        XCTAssertTrue(info.waitForExistence(timeout: 5), "Stationary hold opens compact information from a zoomed photo")
        XCTAssertFalse(grid.exists)
        app.buttons["media-details-close"].tap()
        XCTAssertTrue(photoMedia.waitForExistence(timeout: 5))
        XCTAssertEqual(photoMedia.value as? String, zoomedScale)
        photoMedia.pinch(withScale: 0.35, velocity: -1)
        XCTAssertFalse(grid.exists, "Magnified pinch returns only to fit")
        XCTAssertEqual(photoMedia.value as? String, originalScale)
        photoMedia.pinch(withScale: 0.55, velocity: -1)
        XCTAssertFalse(grid.exists, "Fresh inward pinch at fit stays in Review")
        XCTAssertEqual(photoMedia.value as? String, originalScale)
        XCTAssertEqual(try currentSyntheticMedia(in: app), identity)
        XCTAssertEqual(app.buttons["queue"].value as? String, queueCount)
        try openGalleryFromReviewTools(app)
        XCTAssertTrue(grid.waitForExistence(timeout: 5))
        retainScreenshot(app, as: "Gallery reached by explicit right-side tool")
        let sameStill = grid.descendants(matching: .any).matching(identifier: "grid-item")
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Photo,")).firstMatch
        XCTAssertTrue(sameStill.waitForExistence(timeout: 5))
        sameStill.tap()
        XCTAssertEqual(try currentSyntheticMedia(in: app), identity, "Gallery preserves the photo anchor")
        XCTAssertEqual(app.buttons["queue"].value as? String, queueCount)
        XCTAssertEqual(photoMedia.value as? String, originalScale, "The new review card begins at its normal viewing scale")
    }

    @MainActor
    func testStillCropReceiptSurvivesRelaunchWithoutPhotosWrite() throws {
        try requireDisposablePhotosFixture()
        continueAfterFailure = false

        let key = "SWIPE_GALLERY_TEST_STILL_CROP_RECEIPT"
        let app = XCUIApplication()
        app.launchEnvironment["SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS"] = "1"
        app.launchEnvironment[key] = "preflight-rejected"
        app.launch()
        let initialHistory = countCropHistory(in: app)
        let identity = try openSyntheticStillAndCrop(in: app)
        let canvas = app.descendants(matching: .any)["review-canvas"]
        app.buttons["rotate-crop"].tap()
        let save = app.buttons["save-crop"]
        waitUntilEnabled(save)
        save.tap()

        let refused = app.staticTexts["photo-crop-preflight-feedback"]
        XCTAssertTrue(refused.waitForExistence(timeout: 20), "A rejected local reservation never reaches Photos")
        XCTAssertTrue(refused.label.contains("wasn’t sent to Photos"))
        XCTAssertTrue(save.isEnabled, "An actual pre-dispatch failure is explicitly retryable")
        XCTAssertFalse(app.buttons["check-photo-crop-receipt"].exists)
        XCTAssertEqual(canvas.value as? String, "90 degrees clockwise")
        XCTAssertFalse(app.alerts.firstMatch.exists)
        retainScreenshot(app, as: "Still Crop: local preflight rejected, same draft ready to retry")
        app.terminate()

        let interrupted = XCUIApplication()
        interrupted.launchEnvironment["SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS"] = "1"
        interrupted.launchEnvironment[key] = "interrupt-before-dispatch"
        interrupted.launch()
        XCTAssertEqual(try openSyntheticStillAndCrop(in: interrupted), identity)
        interrupted.buttons["rotate-crop"].tap()
        let submit = interrupted.buttons["save-crop"]
        waitUntilEnabled(submit)
        submit.tap()
        let unconfirmed = interrupted.staticTexts["photo-crop-receipt-unconfirmed"]
        XCTAssertTrue(unconfirmed.waitForExistence(timeout: 20), "The real local reservation must become visible")
        XCTAssertTrue(interrupted.buttons["check-photo-crop-receipt"].exists)
        XCTAssertFalse(submit.exists, "An unknown outcome cannot dispatch twice")
        XCTAssertEqual(interrupted.descendants(matching: .any)["review-canvas"].value as? String, "90 degrees clockwise")
        XCTAssertFalse(interrupted.alerts.firstMatch.exists)
        retainScreenshot(interrupted, as: "Still Crop: pending receipt, same visible 90° draft")
        interrupted.terminate()

        // No fault flag in this process. Blocking comes only from the file.
        let relaunched = XCUIApplication()
        relaunched.launch()
        XCTAssertEqual(try openSyntheticStillAndCrop(in: relaunched), identity)
        let checkAgain = relaunched.buttons["check-photo-crop-receipt"]
        XCTAssertTrue(checkAgain.waitForExistence(timeout: 10))
        checkAgain.tap()
        XCTAssertTrue(relaunched.staticTexts["photo-crop-receipt-unconfirmed"].exists)
        XCTAssertFalse(relaunched.buttons["save-crop"].exists)
        XCTAssertFalse(relaunched.buttons["reload-crop-source"].exists, "A read-only check cannot manufacture a new revision")
        XCTAssertFalse(relaunched.alerts.firstMatch.exists)
        retainScreenshot(relaunched, as: "Still Crop: same revision blocked after relaunch without injection")
        relaunched.buttons["cancel-crop"].tap()
        XCTAssertEqual(try currentSyntheticMedia(in: relaunched), identity)
        XCTAssertEqual(countCropHistory(in: relaunched), initialHistory, "No unconfirmed operation may add a Crop entry")
    }

    @MainActor
    private func openSyntheticStillAndCrop(in app: XCUIApplication) throws -> [String] {
        let skip = app.buttons["skip-swipe-coach"]
        if skip.exists { skip.tap() }
        let open = app.buttons["open-grid"]
        XCTAssertTrue(open.waitForExistence(timeout: 10) && open.isEnabled)
        open.tap()
        let still = app.descendants(matching: .any).matching(identifier: "grid-item")
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Photo,")).firstMatch
        XCTAssertTrue(still.waitForExistence(timeout: 10))
        still.tap()
        let identity = try currentSyntheticMedia(in: app)
        let crop = app.buttons["crop"]
        XCTAssertTrue(crop.waitForExistence(timeout: 10) && crop.isHittable)
        XCTAssertEqual(app.buttons.matching(identifier: "crop").count, 1, "Tool rail preserves the actual Crop button identifier")
        XCTAssertGreaterThanOrEqual(crop.frame.width, 44)
        XCTAssertGreaterThanOrEqual(crop.frame.height, 44)
        crop.tap()
        XCTAssertTrue(app.descendants(matching: .any)["crop-frame"].waitForExistence(timeout: 10))
        return identity
    }

    @MainActor
    private func countCropHistory(in app: XCUIApplication) -> Int {
        let history = app.buttons["Review history"]
        XCTAssertTrue(history.waitForExistence(timeout: 10))
        history.tap()
        XCTAssertTrue(app.navigationBars["Review history"].waitForExistence(timeout: 5))
        let count = app.staticTexts.matching(NSPredicate(format: "label == %@", "Cropped")).count
        app.buttons["Done"].tap()
        return count
    }

    @MainActor
    func testVideoTransportDoesNotResizeHeldCanvas() throws {
        try requireDisposablePhotosFixture()
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["SWIPE_GALLERY_TEST_HOLD_VIDEO"] = "1"
        app.launchEnvironment["SWIPE_GALLERY_TEST_HOLD_BLANK_VIDEO"] = "1"
        app.launch()
        openSyntheticVideo(in: app)
        let blankRelease = app.buttons["qa-release-synthetic-poster"]
        XCTAssertTrue(blankRelease.waitForExistence(timeout: 10))
        let blankQueueCount = app.buttons["queue"].value as? String
        for id in ["delete", "keep", "rate"] {
            XCTAssertFalse(app.buttons[id].isEnabled, "An unseen source must not be decided: \(id)")
        }
        let blankMedia = app.descendants(matching: .any)["media"]
        blankMedia.swipeLeft()
        blankMedia.swipeRight()
        XCTAssertTrue(blankRelease.exists)
        XCTAssertEqual(app.buttons["queue"].value as? String, blankQueueCount)
        retainScreenshot(app, as: "Blank video: review decisions unavailable")
        blankRelease.tap()
        let release = app.buttons["qa-release-synthetic-video"]
        XCTAssertTrue(release.waitForExistence(timeout: 10), "A fixture video thumbnail must actually be visible before measurement")
        for id in ["delete", "keep", "rate"] { waitUntilEnabled(app.buttons[id]) }
        let canvas = app.descendants(matching: .any)["review-canvas"]
        XCTAssertTrue(canvas.exists)
        let initial = canvas.frame
        XCTAssertGreaterThan(initial.height, 200)
        let slider = app.sliders["video-scrubber"]
        XCTAssertFalse(slider.exists, "The native transport must still be held for the first measurement")
        let media = app.descendants(matching: .any)["media"]
        let originalScale = try XCTUnwrap(media.value as? String)
        media.pinch(withScale: 2, velocity: 1)
        let posterScale = try XCTUnwrap(media.value as? String)
        XCTAssertNotEqual(posterScale, originalScale, "A loaded synthetic poster must already respond to pinch")
        XCTAssertTrue(release.exists, "Pinch must not change cards while the same video is held")
        retainScreenshot(app, as: "Synthetic video: thumbnail phase")
        release.tap()
        XCTAssertTrue(slider.waitForExistence(timeout: 15))
        XCTAssertEqual(media.value as? String, posterScale, "Mounting the AVPlayer must preserve poster zoom")
        let final = canvas.frame
        XCTAssertEqual(final.minX, initial.minX, accuracy: 1)
        XCTAssertEqual(final.minY, initial.minY, accuracy: 1)
        XCTAssertEqual(final.width, initial.width, accuracy: 1)
        XCTAssertEqual(final.height, initial.height, accuracy: 1)
        let play = app.buttons["video-playback"], mute = app.buttons["video-mute"]
        XCTAssertTrue(play.exists && mute.exists)
        XCTAssertLessThan(play.frame.midX, slider.frame.midX)
        XCTAssertLessThan(slider.frame.midX, mute.frame.midX)
        XCTAssertGreaterThan(slider.frame.width, play.frame.width + mute.frame.width)
        retainScreenshot(app, as: "Synthetic video: native controls ready")
        let queueCount = app.buttons["queue"].value as? String
        let identity = try currentSyntheticMedia(in: app)
        media.press(forDuration: 0.6)
        let gallery = app.scrollViews["photo-grid"]
        XCTAssertTrue(app.buttons["media-details-more"].waitForExistence(timeout: 5), "Video hold opens compact information")
        XCTAssertFalse(gallery.exists)
        app.buttons["media-details-close"].tap()
        XCTAssertTrue(media.waitForExistence(timeout: 5))
        XCTAssertEqual(media.value as? String, posterScale)
        media.pinch(withScale: 0.35, velocity: -1)
        XCTAssertFalse(gallery.exists, "Zoomed video returns to fit without leaving review")
        XCTAssertEqual(media.value as? String, originalScale)
        media.pinch(withScale: 0.55, velocity: -1)
        XCTAssertFalse(gallery.exists, "Fresh inward pinch from video fit stays in Review")
        XCTAssertEqual(media.value as? String, originalScale)
        XCTAssertEqual(try currentSyntheticMedia(in: app), identity)
        XCTAssertEqual(app.buttons["queue"].value as? String, queueCount)
        try openGalleryFromReviewTools(app)
        XCTAssertTrue(gallery.waitForExistence(timeout: 5))
        retainScreenshot(app, as: "Video Gallery reached by explicit right-side tool")
        let sameVideo = gallery.descendants(matching: .any).matching(identifier: "grid-item")
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Video,")).firstMatch
        XCTAssertTrue(sameVideo.waitForExistence(timeout: 5))
        sameVideo.tap()
        XCTAssertEqual(try currentSyntheticMedia(in: app), identity)
        XCTAssertEqual(app.buttons["queue"].value as? String, queueCount)
    }

    @MainActor
    func testVideoCropModeAndTemplateStayIndependent() throws {
        try requireDisposablePhotosFixture()
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        openSyntheticVideo(in: app)
        let identity = try currentSyntheticMedia(in: app)
        let queueCount = app.buttons["queue"].value as? String
        let canvas = app.descendants(matching: .any)["review-canvas"]
        let originalFrame = canvas.frame
        app.buttons["crop"].tap()
        let template = app.buttons["video-copy-ratio"]
        let mode = app.buttons["video-crop-ratio-mode"]
        let rotate = app.buttons["rotate-media-copy"]
        let reset = app.buttons["reset-media-copy"]
        let save = app.buttons["save-media-copy"]
        waitUntilEnabled(mode)
        waitUntilEnabled(template)
        XCTAssertEqual(mode.value as? String, "Original")
        XCTAssertTrue((template.value as? String)?.contains("1:1") == true)
        XCTAssertFalse(save.isEnabled, "Original mode needs no copy")
        mode.tap()
        XCTAssertEqual(mode.value as? String, "Lock ratio")
        XCTAssertEqual(template.value as? String, "1:1")
        template.tap()
        XCTAssertEqual(mode.value as? String, "Lock ratio")
        XCTAssertEqual(template.value as? String, "4:5")
        mode.tap()
        XCTAssertEqual(mode.value as? String, "Freeform")
        let guide = app.descendants(matching: .any)["video-freeform-crop-guide"]
        XCTAssertTrue(guide.waitForExistence(timeout: 5))
        let handle = app.descendants(matching: .any)["video-freeform-corner-bottomRight"]
        XCTAssertTrue(handle.exists && handle.isHittable)
        let before = guide.value as? String
        let grab = handle.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5))
        grab.press(forDuration: 0.05, thenDragTo: grab.withOffset(CGVector(dx: -35, dy: -20)))
        XCTAssertNotEqual(guide.value as? String, before, "Freeform handle changes the actual normalized crop")
        retainScreenshot(app, as: "Video Freeform in the same canvas and independent dock")
        rotate.tap()
        XCTAssertEqual(canvas.value as? String, "90 degrees clockwise")
        XCTAssertTrue(guide.exists)
        mode.tap()
        XCTAssertEqual(mode.value as? String, "Original")
        XCTAssertFalse(guide.exists)
        XCTAssertTrue(save.isEnabled, "Original framing retains intentional rotation")
        reset.tap()
        XCTAssertEqual(mode.value as? String, "Original")
        XCTAssertFalse(save.isEnabled)
        XCTAssertEqual(canvas.value as? String, "Original orientation")
        app.buttons["cancel-media-copy"].tap()
        XCTAssertFalse(mode.exists)
        XCTAssertEqual(canvas.frame, originalFrame)
        XCTAssertEqual(try currentSyntheticMedia(in: app), identity)
        XCTAssertEqual(app.buttons["queue"].value as? String, queueCount)
    }

    @MainActor
    func testTransformCopyReceiptSurvivesRelaunch() throws {
        try requireDisposablePhotosFixture()
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS"] = "1"
        app.launchEnvironment["SWIPE_GALLERY_TEST_TRANSFORM_RECEIPT"] = "interrupt-before-dispatch"
        app.launch()
        openSyntheticVideo(in: app)
        let identity = try currentSyntheticMedia(in: app)
        let queueCount = app.buttons["queue"].value as? String
        let rotate = app.buttons["transform-media-copy"]
        waitUntilEnabled(rotate)
        rotate.tap()
        let receipt = app.descendants(matching: .any)["media-transform-receipt"]
        XCTAssertTrue(receipt.waitForExistence(timeout: 20), "Durable fixture reserved before dispatch but did not call Photos")
        XCTAssertFalse(rotate.isEnabled)
        XCTAssertFalse(app.buttons["crop"].isEnabled)
        XCTAssertFalse(app.descendants(matching: .any)["media-copy-saved"].exists)
        retainScreenshot(app, as: "Transform receipt held: copy cannot repeat")
        app.terminate()

        // Real app relaunch without injection. Receipt must still block the source.
        let relaunched = XCUIApplication()
        relaunched.launch()
        openSyntheticVideo(in: relaunched)
        XCTAssertEqual(try currentSyntheticMedia(in: relaunched), identity)
        XCTAssertTrue(relaunched.descendants(matching: .any)["media-transform-receipt"].waitForExistence(timeout: 5))
        XCTAssertFalse(relaunched.buttons["transform-media-copy"].isEnabled)
        XCTAssertFalse(relaunched.buttons["crop"].isEnabled)
        XCTAssertEqual(relaunched.buttons["queue"].value as? String, queueCount)
        relaunched.buttons["media-transform-no-copy-found"].tap()
        XCTAssertFalse(relaunched.descendants(matching: .any)["media-transform-receipt"].exists)
        XCTAssertEqual(relaunched.descendants(matching: .any)["review-canvas"].value as? String, "Original orientation")
        waitUntilEnabled(relaunched.buttons["transform-media-copy"])
        XCTAssertFalse(relaunched.descendants(matching: .any)["media-copy-saved"].exists)
        relaunched.terminate()

        let again = XCUIApplication()
        again.launch()
        openSyntheticVideo(in: again)
        XCTAssertEqual(try currentSyntheticMedia(in: again), identity)
        XCTAssertFalse(again.descendants(matching: .any)["media-transform-receipt"].exists)
        waitUntilEnabled(again.buttons["transform-media-copy"])
        XCTAssertEqual(again.buttons["queue"].value as? String, queueCount)
        retainScreenshot(again, as: "Resolved receipt persists without re-submission")
    }

    @MainActor
    func testVideoRotationFailureSurvivesAnotherAssetCopy() throws {
        try requireDisposablePhotosFixture()
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS"] = "1"
        app.launchEnvironment["SWIPE_GALLERY_TEST_FAIL_FIRST_COPY"] = "1"
        app.launchEnvironment["SWIPE_GALLERY_TEST_HOLD_COPY"] = "1"
        app.launch()
        openSyntheticVideo(in: app)
        let identity = try currentSyntheticMedia(in: app)
        let queueCount = app.buttons["queue"].value as? String
        let rotate = app.buttons["transform-media-copy"]
        rotate.tap()
        let retry = app.buttons["media-rotation-retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 10), "Injected pre-import failure must offer exact rotation retry")
        retainScreenshot(app, as: "Failed first video rotation: source-owned retry")

        app.buttons["Back to gallery"].tap()
        let grid = app.scrollViews["photo-grid"]
        let tiles = grid.descendants(matching: .any).matching(identifier: "grid-item")
        let photo = tiles.matching(NSPredicate(format: "label BEGINSWITH %@", "Photo,")).firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 5))
        photo.tap()
        XCTAssertFalse(retry.exists, "Another asset must never offer the failed video's retry")
        rotate.tap()
        let stop = app.buttons["media-copy-stop"]
        XCTAssertTrue(stop.waitForExistence(timeout: 10), "Second asset is held, never imported")
        stop.tap()
        XCTAssertTrue(app.descendants(matching: .any)["media-copy-stopped"].waitForExistence(timeout: 5))

        app.buttons["Back to gallery"].tap()
        let video = tiles.matching(NSPredicate(format: "label BEGINSWITH %@", "Video,")).firstMatch
        XCTAssertTrue(video.waitForExistence(timeout: 5))
        video.tap()
        XCTAssertEqual(try currentSyntheticMedia(in: app), identity)
        XCTAssertTrue(retry.waitForExistence(timeout: 5), "Other copy status must not erase the failed video's receipt")
        retry.tap()
        XCTAssertTrue(stop.waitForExistence(timeout: 10), "Explicit retry is held, never imported")
        stop.tap()
        XCTAssertTrue(app.descendants(matching: .any)["media-copy-stopped"].waitForExistence(timeout: 5))
        XCTAssertFalse(retry.exists, "Stopping clears only this source's retry")
        let canvas = app.descendants(matching: .any)["review-canvas"]
        XCTAssertEqual(canvas.value as? String, "Original orientation")
        XCTAssertEqual(app.buttons["queue"].value as? String, queueCount)
        XCTAssertFalse(app.descendants(matching: .any)["media-copy-saved"].exists)
        retainScreenshot(app, as: "Previously failed rotation: exact retry safely stopped")
    }

    @MainActor
    func testStoppingVideoCopyDoesNotChangeOriginal() throws {
        try requireDisposablePhotosFixture()
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["SWIPE_GALLERY_TEST_HOLD_COPY"] = "1"
        app.launchEnvironment["SWIPE_GALLERY_TEST_FAIL_VIDEO_PREVIEW"] = "1"
        app.launch()
        openSyntheticVideo(in: app)
        XCTAssertTrue(app.sliders["video-scrubber"].waitForExistence(timeout: 15))
        let canvas = app.descendants(matching: .any)["review-canvas"]
        XCTAssertEqual(canvas.value as? String, "Original orientation")
        let rotate = app.buttons["transform-media-copy"]
        XCTAssertTrue(rotate.waitForExistence(timeout: 5))
        rotate.tap()
        let stop = app.buttons["media-copy-stop"]
        XCTAssertTrue(stop.waitForExistence(timeout: 10), "A held preparation must allow Stop instead of handing off to Photos")
        XCTAssertGreaterThanOrEqual(stop.frame.height, 44)
        stop.tap()
        let receipt = app.descendants(matching: .any)["media-copy-stopped"]
        XCTAssertTrue(receipt.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["media-rotation-retry"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["media-copy-saved"].exists)
        XCTAssertEqual(canvas.value as? String, "Original orientation")
        retainScreenshot(app, as: "Synthetic video copy: safely stopped")
        // The same held-export fixture now exercises the crop editor, not just
        // standalone Rotate. It must keep the ratio and orientation on Stop.
        let crop = app.buttons["crop"]
        XCTAssertTrue(crop.exists)
        crop.tap()
        let previewRetry = app.buttons["retry-video-crop-preview"]
        XCTAssertTrue(previewRetry.waitForExistence(timeout: 10), "The deterministic first preview failure must be recoverable in the same canvas")
        app.buttons["cancel-media-copy"].tap()
        XCTAssertFalse(previewRetry.exists, "Cancel cannot leave an error attached to the review card")
        crop.tap()
        XCTAssertTrue(previewRetry.waitForExistence(timeout: 10), "Reopening the same asset must have its own preview epoch")
        previewRetry.tap()
        let ratio = app.buttons["video-copy-ratio"]
        waitUntilEnabled(ratio)
        XCTAssertFalse(previewRetry.exists)
        ratio.tap()
        XCTAssertEqual(ratio.value as? String, "1:1")
        XCUIDevice.shared.press(.home)
        app.activate()
        waitUntilEnabled(ratio)
        XCTAssertEqual(ratio.value as? String, "1:1", "Returning to the same current item preserves the recovered draft")
        let rotateInCrop = app.buttons["rotate-media-copy"]
        rotateInCrop.tap()
        let orientation = canvas.value as? String
        XCTAssertEqual(orientation, "90 degrees clockwise")
        let save = app.buttons["save-media-copy"]
        waitUntilEnabled(save)
        save.tap()
        XCTAssertTrue(stop.waitForExistence(timeout: 10))
        XCTAssertTrue(ratio.exists, "Save must not close the editor before Photos confirms")
        stop.tap()
        XCTAssertTrue(receipt.waitForExistence(timeout: 5))
        waitUntilEnabled(save)
        XCTAssertEqual(ratio.value as? String, "1:1", "Stop retains the selected crop ratio")
        XCTAssertEqual(canvas.value as? String, orientation)
        XCTAssertFalse(app.descendants(matching: .any)["media-copy-saved"].exists)
        retainScreenshot(app, as: "Synthetic video Crop: stopped but original draft remains")
        app.buttons["cancel-media-copy"].tap()
        XCTAssertFalse(ratio.exists)
        XCTAssertEqual(canvas.value as? String, "Original orientation")

    }

    @MainActor
    func testReturnAvailabilityMatchesReviewHistory() throws {
        try requireDisposablePhotosFixture()
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let skip = app.buttons["skip-swipe-coach"]
        if skip.waitForExistence(timeout: 3) { skip.tap() }
        let undo = app.buttons["undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 10))
        XCTAssertFalse(undo.isEnabled, "An empty reversible history has a disabled dock action")
        XCTAssertFalse(app.buttons["return-last-review"].exists)
        app.buttons["keep"].tap()
        waitUntilEnabled(undo)
        XCTAssertEqual(undo.label, "Return last item")
        undo.tap()
        let returned = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !undo.isEnabled }, object: undo)
        XCTAssertEqual(XCTWaiter.wait(for: [returned], timeout: 10), .completed,
                       "Returning the only candidate must disable the dock again")
        XCTAssertFalse(app.alerts.firstMatch.exists)
        app.buttons["Review history"].tap()
        XCTAssertTrue(app.staticTexts["Returned to review"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Moved to Recently Deleted"].exists,
                       "This synthetic local decision test must not ask Photos to delete anything")
        retainScreenshot(app, as: "Kept then returned: synthetic local history")
    }

    @MainActor
    func testQueueCleanupKeepsEntriesWhenPhotosAreDenied() throws {
        try requireDisposablePhotosFixture()
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let queue = app.buttons["queue"]
        XCTAssertTrue(queue.waitForExistence(timeout: 10))
        XCTAssertEqual(queue.value as? String, "1")
        queue.tap()
        let warning = app.staticTexts["hidden-queue-items"]
        XCTAssertTrue(warning.waitForExistence(timeout: 5))
        XCTAssertTrue(warning.label.contains("queue entries are kept"))
        XCTAssertFalse(app.buttons["prepare-unavailable-cleanup"].exists)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Review deletion")).firstMatch.exists)
        retainScreenshot(app, as: "No Photos access: queued metadata is preserved")
        app.buttons["Done"].tap()
        XCTAssertEqual(queue.value as? String, "1")
    }

    @MainActor
    func testQueueCleanupFullAccessRequiresConfirmationAndOnlyClearsMetadata() throws {
        try requireDisposablePhotosFixture()
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let skip = app.buttons["skip-swipe-coach"]
        if skip.exists { skip.tap() }
        let queue = app.buttons["queue"]
        XCTAssertTrue(queue.waitForExistence(timeout: 10))
        if skip.exists { skip.tap() }
        XCTAssertEqual(queue.value as? String, "1")
        queue.tap()
        let prepare = app.buttons["prepare-unavailable-cleanup"]
        XCTAssertTrue(prepare.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["hidden-queue-items"].exists)
        prepare.tap()
        let confirm = app.buttons["Clear 1 entry"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["This changes only Swipe Gallery’s queue. It does not delete media from Photos."].exists)
        retainScreenshot(app, as: "Full Photos access: exact local-only cleanup confirmation")
        confirm.tap()
        XCTAssertTrue(app.staticTexts["Nothing queued"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        XCTAssertEqual(queue.value as? String, "0")
        app.buttons["Review history"].tap()
        XCTAssertTrue(app.staticTexts["No longer in the accessible library"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Moved to Recently Deleted"].exists)
    }

    @MainActor
    func testReviewTimelineSurvivesForegroundResume() throws {
        try requireDisposablePhotosFixture()
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let skip = app.buttons["skip-swipe-coach"]
        if skip.waitForExistence(timeout: 3) { skip.tap() }
        let stage = app.descendants(matching: .any)["review-canvas"]
        XCTAssertTrue(stage.waitForExistence(timeout: 10))
        let previous = stage.coordinate(withNormalizedOffset: CGVector(dx: 0.10, dy: 0.5))
        let next = stage.coordinate(withNormalizedOffset: CGVector(dx: 0.90, dy: 0.5))
        for _ in 0..<7 { next.tap() }
        let expectedPrevious = try currentSyntheticMedia(in: app)
        next.tap()
        let focus = try currentSyntheticMedia(in: app)
        XCTAssertNotEqual(focus, expectedPrevious)
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(stage.waitForExistence(timeout: 10))
        XCTAssertEqual(try currentSyntheticMedia(in: app), focus)
        previous.tap()
        XCTAssertEqual(try currentSyntheticMedia(in: app), expectedPrevious,
                       "Going left after refresh must not stall or jump to the beginning")
        next.tap()
        XCTAssertEqual(try currentSyntheticMedia(in: app), focus)
        retainScreenshot(app, as: "Synthetic review: exact media restored")
    }

    private func requireDisposablePhotosFixture() throws {
        #if targetEnvironment(simulator)
        guard ProcessInfo.processInfo.environment["SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS"] == "1" else {
            throw XCTSkip("Use scripts/run-disposable-simulator-qa.sh for real PhotoKit fixture tests")
        }
        #else
        throw XCTSkip("This fixture must never run on a real device")
        #endif
    }

    @MainActor
    private func waitUntilEnabled(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 10))
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in element.isEnabled }, object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed)
    }

    @MainActor
    private func openSyntheticVideo(in app: XCUIApplication) {
        let open = app.buttons["open-grid"]
        XCTAssertTrue(open.waitForExistence(timeout: 10) && open.isEnabled)
        open.tap()
        let video = app.descendants(matching: .any).matching(identifier: "grid-item")
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Video,")).firstMatch
        XCTAssertTrue(video.waitForExistence(timeout: 10), "Fixture generator must seed one accessible video near the newest items")
        video.tap()
    }

    @MainActor
    private func currentSyntheticMedia(in app: XCUIApplication) throws -> [String] {
        let panel = app.descendants(matching: .any)["media-details-panel"].firstMatch
        let info = app.buttons["metadata"]
        XCTAssertTrue(info.exists)
        if !panel.exists { info.tap() }
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
        let less = app.buttons["media-details-less"]
        if less.exists { less.tap() }
        let filename = app.staticTexts["media-details-filename"]
        let created = app.staticTexts["media-details-created"]
        XCTAssertTrue(filename.waitForExistence(timeout: 5))
        XCTAssertTrue(created.waitForExistence(timeout: 5))
        let identity = [filename.label, created.label]
        XCTAssertTrue(identity.allSatisfy { !$0.isEmpty }, "Fixture requires stable file and date identity, not only pixel dimensions")
        info.tap()
        XCTAssertFalse(panel.exists)
        return identity
    }

    @MainActor
    private func retainScreenshot(_ app: XCUIApplication, as name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testReviewAndReturn() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()

        let access = app.buttons["Allow Photos access"]
        if access.waitForExistence(timeout: 5) {
            access.tap()
            let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            let fullAccess = springboard.buttons["Allow Full Access"]
            XCTAssertTrue(fullAccess.waitForExistence(timeout: 12))
            fullAccess.tap()
        }

        let media = app.descendants(matching: .any)["media"]
        XCTAssertTrue(media.waitForExistence(timeout: 12))
        let queue = app.buttons["queue"]
        XCTAssertEqual(queue.value as? String, "0")
        XCTAssertFalse(app.buttons["skip-swipe-coach"].exists, "Live review never intercepts actions with practice")
        XCTAssertFalse(app.descendants(matching: .any)["review-coach"].exists)
        XCTAssertFalse(app.buttons["previous-photo"].exists, "Previous uses the left screen edge")
        media.pinch(withScale: 2, velocity: 1)
        let resetZoom = app.buttons["reset-review-zoom"]
        XCTAssertTrue(resetZoom.waitForExistence(timeout: 5))
        XCTAssertEqual(queue.value as? String, "0", "A pinch is never a review decision")
        media.swipeLeft()
        XCTAssertTrue(resetZoom.exists, "A zoomed drag pans rather than browsing away")
        XCTAssertEqual(queue.value as? String, "0", "A zoomed gesture cannot queue a photo")
        resetZoom.tap()
        XCTAssertFalse(resetZoom.exists)
        XCTAssertEqual(media.value as? String, "100%")
        XCTAssertGreaterThan(media.frame.width / app.frame.width, 0.94, "Review stage must be almost edge-to-edge")
        for identifier in ["delete", "undo", "rate", "keep"] {
            let control = app.buttons[identifier]
            XCTAssertGreaterThanOrEqual(control.frame.width, 44, identifier)
            XCTAssertGreaterThanOrEqual(control.frame.height, 44, identifier)
        }
        let reviewConsole = XCTAttachment(screenshot: app.screenshot())
        reviewConsole.name = "Darkroom review console"
        reviewConsole.lifetime = .keepAlways
        add(reviewConsole)

        XCTAssertFalse(app.buttons["open-full-screen"].exists)
        media.tap()
        XCTAssertTrue(media.exists, "The center tap must not navigate")
        let rating = app.sliders["rating"]
        XCTAssertFalse(rating.exists)
        media.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        media.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap()
        XCTAssertEqual(queue.value as? String, "0", "Browse taps never queue")
        app.buttons["rate"].tap()
        XCTAssertTrue(rating.waitForExistence(timeout: 5))
        rating.adjust(toNormalizedSliderPosition: 0.8)
        XCTAssertEqual(rating.value as? String, "4 out of 5")

        let info = app.buttons["metadata"]
        info.tap()
        let resolution = app.staticTexts["media-details-dimensions"]
        XCTAssertTrue(resolution.waitForExistence(timeout: 5))
        XCTAssertFalse(rating.exists)
        info.tap()
        XCTAssertFalse(rating.exists)
        app.buttons["rate"].tap()
        XCTAssertTrue(rating.waitForExistence(timeout: 5))

        let ratingCapture = XCTAttachment(screenshot: app.screenshot())
        ratingCapture.name = "Clean review with favourite rating"
        ratingCapture.lifetime = .keepAlways
        add(ratingCapture)

        media.swipeLeft()
        let undo = app.buttons["undo"]
        let enabled = NSPredicate(format: "enabled == true")
        expectation(for: enabled, evaluatedWith: undo)
        waitForExpectations(timeout: 5)
        undo.tap()
        XCTAssertFalse(rating.exists)
        app.buttons["rate"].tap()
        XCTAssertTrue(rating.waitForExistence(timeout: 5))
        XCTAssertEqual(rating.value as? String, "4 out of 5")

        XCTAssertTrue(queue.waitForExistence(timeout: 5))
        XCTAssertEqual(queue.value as? String, "0")

        media.swipeLeft()
        expectation(for: NSPredicate(format: "value == %@", "1"), evaluatedWith: queue)
        waitForExpectations(timeout: 5)
        queue.tap()
        XCTAssertTrue(app.buttons["Review deletion of 1"].waitForExistence(timeout: 5))
        let queueReturn = app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != %@", "Return", "undo"))
        XCTAssertEqual(queueReturn.count, 1)
        queueReturn.firstMatch.tap()
        app.buttons["Done"].tap()
        XCTAssertEqual(queue.value as? String, "0")

        media.swipeRight()
        expectation(for: enabled, evaluatedWith: undo)
        waitForExpectations(timeout: 5)
        app.buttons["Review history"].tap()
        XCTAssertTrue(app.staticTexts["Kept"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Returned to review"].exists)

        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["transform-media-copy"].exists)
        let canvas = app.descendants(matching: .any)["review-canvas"]
        XCTAssertTrue(canvas.exists)
        let normalCanvas = canvas.frame
        let headerNormal = app.buttons["queue"].frame

        let crop = app.buttons["crop"]
        let editCircle = app.buttons["transform-media-copy"]
        XCTAssertTrue(crop.exists)
        XCTAssertTrue(editCircle.exists)
        XCTAssertEqual(crop.frame.width, crop.frame.height, accuracy: 1)
        XCTAssertEqual(editCircle.frame.width, editCircle.frame.height, accuracy: 1)
        XCTAssertEqual(crop.frame.height, editCircle.frame.height, accuracy: 1)
        XCTAssertGreaterThanOrEqual(crop.frame.height, 44)
        XCTAssertLessThan(crop.frame.midY, app.buttons["undo"].frame.midY)
        XCTAssertTrue(crop.waitForExistence(timeout: 5))
        crop.tap()
        let ratio = app.buttons["crop-ratio"]
        XCTAssertTrue(ratio.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.sliders["rating"].exists)
        XCTAssertFalse(media.exists)
        XCTAssertEqual(ratio.value as? String, "Lock ratio")
        XCTAssertFalse(app.buttons["rate-crop"].exists)
        XCTAssertEqual(canvas.frame, normalCanvas, "Crop guide must not move the canvas")
        XCTAssertEqual(app.buttons["queue"].frame, headerNormal, "Crop must not replace the header")
        let cropped = XCTAttachment(screenshot: app.screenshot())
        cropped.name = "Same review shell in Crop"
        cropped.lifetime = .keepAlways
        add(cropped)
        let cropRotate = app.buttons["rotate-crop"]
        let template = app.buttons["crop-template"]
        XCTAssertTrue(cropRotate.exists)
        XCTAssertTrue(template.exists)
        XCTAssertEqual(template.value as? String, "3:2")
        XCTAssertLessThan(template.frame.midY, ratio.frame.midY)
        XCTAssertLessThan(template.frame.midX, cropRotate.frame.midX)
        XCTAssertEqual(cropRotate.frame.width, cropRotate.frame.height, accuracy: 1)
        XCTAssertEqual(cropRotate.frame.height, template.frame.height, accuracy: 1)
        cropRotate.tap()
        XCTAssertEqual(ratio.value as? String, "Lock ratio")
        XCTAssertEqual(template.value as? String, "2:3")
        XCTAssertEqual(canvas.value as? String, "90 degrees clockwise")
        app.buttons["undo-crop"].tap()
        XCTAssertEqual(canvas.value as? String, "Original orientation")
        XCTAssertEqual(ratio.value as? String, "Lock ratio")
        app.buttons["cancel-crop"].tap()
        XCTAssertTrue(media.waitForExistence(timeout: 5))
        XCTAssertFalse(ratio.exists)
        crop.tap()
        XCTAssertTrue(ratio.waitForExistence(timeout: 5))
        XCTAssertEqual(ratio.value as? String, "Lock ratio")
        ratio.tap()
        XCTAssertEqual(ratio.value as? String, "Freeform")
        XCTAssertEqual(template.value as? String, "3:2")
        let resize = app.descendants(matching: .any)["crop-freeform-handle"].firstMatch
        XCTAssertTrue(resize.exists)
        ratio.tap()
        XCTAssertEqual(ratio.value as? String, "Original")
        XCTAssertEqual(template.value as? String, "3:2")
        XCTAssertFalse(resize.exists)
        ratio.tap()
        XCTAssertEqual(ratio.value as? String, "Lock ratio")
        XCTAssertFalse(app.buttons["Next ratio"].exists, "Template is a direct tool, not a menu")
        template.tap()
        XCTAssertEqual(ratio.value as? String, "Lock ratio")
        XCTAssertEqual(template.value as? String, "5:4")
        let undoCrop = app.buttons["undo-crop"]
        undoCrop.tap()
        XCTAssertEqual(ratio.value as? String, "Lock ratio")
        template.tap()

        let frame = app.descendants(matching: .any)["crop-frame"]
        XCTAssertTrue(frame.waitForExistence(timeout: 5))
        frame.pinch(withScale: 1.5, velocity: 1)
        XCTAssertNotEqual(frame.value as? String, "100 percent zoom")
        undoCrop.tap()
        XCTAssertEqual(frame.value as? String, "100 percent zoom")
        XCTAssertEqual(ratio.value as? String, "Lock ratio")
        XCTAssertEqual(template.value as? String, "5:4")

        let cropPreview = XCTAttachment(screenshot: app.screenshot())
        cropPreview.name = "Crop frame at 5 by 4"
        cropPreview.lifetime = .keepAlways
        add(cropPreview)

        let saveCrop = app.buttons["save-crop"]
        expectation(for: enabled, evaluatedWith: saveCrop)
        waitForExpectations(timeout: 20)
        saveCrop.tap()
        let modify = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Modify"]
        if modify.waitForExistence(timeout: 4) { modify.tap() }
        XCTAssertTrue(media.waitForExistence(timeout: 20), app.debugDescription)
        app.buttons["metadata"].tap()
        XCTAssertTrue(resolution.waitForExistence(timeout: 5))
        let sides = resolution.label.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        XCTAssertEqual(sides.count, 2)
        XCTAssertEqual(sides[0] * 4, sides[1] * 5)

        app.buttons["Review history"].tap()
        XCTAssertTrue(app.staticTexts["Cropped"].waitForExistence(timeout: 5))
        let copyLog = app.buttons["copy-diagnostic-log"]
        XCTAssertTrue(copyLog.waitForExistence(timeout: 5))
        copyLog.tap()
        XCTAssertEqual(copyLog.label, "Copied")

        app.buttons["Done"].tap()
        media.press(forDuration: 0.58)
        let grid = app.scrollViews["photo-grid"]
        XCTAssertTrue(grid.waitForExistence(timeout: 5))
        let tiles = grid.descendants(matching: .any).matching(identifier: "grid-item")
        XCTAssertGreaterThanOrEqual(tiles.count, 2)
        XCTAssertGreaterThan(tiles.firstMatch.frame.width, app.frame.width * 0.27,
                             "Contact sheet must use the wider three-column mounts")
        let contactSheet = XCTAttachment(screenshot: app.screenshot())
        contactSheet.name = "Darkroom contact sheet"
        contactSheet.lifetime = .keepAlways
        add(contactSheet)
        XCTAssertFalse(app.buttons["keep"].exists)
        tiles.firstMatch.tap()
        XCTAssertTrue(media.waitForExistence(timeout: 5))
        app.buttons["rate"].tap()
        XCTAssertTrue(rating.waitForExistence(timeout: 5))
        crop.tap()
        XCTAssertTrue(ratio.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(rating.exists)
        app.buttons["cancel-crop"].tap()
        XCTAssertTrue(media.waitForExistence(timeout: 5))
        app.buttons["Back to gallery"].tap()

        tiles.firstMatch.press(forDuration: 0.6)
        let batchCrop = app.buttons["bulk-crop"]
        XCTAssertTrue(batchCrop.waitForExistence(timeout: 5))
        tiles.element(boundBy: 1).tap()
        batchCrop.tap()
        let progress = app.staticTexts["batch-crop-progress"]
        XCTAssertTrue(progress.waitForExistence(timeout: 5))
        XCTAssertEqual(progress.label, "Crop 1 of 2")
        XCTAssertTrue(ratio.waitForExistence(timeout: 5))
        XCTAssertFalse(rating.exists)
        let batchSave = app.buttons["save-crop"]
        expectation(for: enabled, evaluatedWith: batchSave)
        waitForExpectations(timeout: 20)
        batchSave.tap()
        if modify.waitForExistence(timeout: 4) { modify.tap() }
        expectation(for: NSPredicate(format: "label == %@", "Crop 2 of 2"), evaluatedWith: progress)
        waitForExpectations(timeout: 20)
        app.buttons["cancel-crop"].tap()
        XCTAssertTrue(grid.waitForExistence(timeout: 5))
        XCTAssertFalse(batchCrop.exists)

        app.buttons["Back to review"].tap()
        XCTAssertTrue(media.waitForExistence(timeout: 5))
        media.swipeLeft()
        let deleteConfirmation = app.buttons["Move 1 to Recently Deleted"]
        let reviewDeletion = app.buttons["Delete queued items…"]
        XCTAssertTrue(reviewDeletion.waitForExistence(timeout: 10))
        XCTAssertFalse(deleteConfirmation.exists, "Completion does not show confirmation automatically")
        reviewDeletion.tap()
        XCTAssertTrue(deleteConfirmation.waitForExistence(timeout: 5))
        app.buttons["Cancel"].tap()
        XCTAssertFalse(app.descendants(matching: .any)["queue-cleared-feedback"].exists)
        XCTAssertTrue(queue.waitForExistence(timeout: 5))
        XCTAssertEqual(queue.value as? String, "1")
        queue.tap()
        let reviewFromQueue = app.buttons["Review deletion of 1"]
        XCTAssertTrue(reviewFromQueue.waitForExistence(timeout: 5))
        reviewFromQueue.tap()
        XCTAssertTrue(deleteConfirmation.waitForExistence(timeout: 5))
        app.buttons["Cancel"].tap()
        app.buttons["Done"].tap()

        let reviewKept = app.buttons["review-kept"]
        XCTAssertTrue(reviewKept.waitForExistence(timeout: 5))
        let completionFrame = reviewKept.frame
        for button in [reviewDeletion, app.buttons["Return last item"]] where button.exists {
            XCTAssertEqual(button.frame.height, completionFrame.height, accuracy: 1)
            XCTAssertEqual(button.frame.width, completionFrame.width, accuracy: 1)
        }
        XCTAssertGreaterThanOrEqual(completionFrame.height, 44)
        let nav = app.descendants(matching: .any)["gallery-navigation-dock"].firstMatch
        XCTAssertTrue(nav.exists)
        XCTAssertTrue(app.buttons["Back to review"].isSelected)
        let completionCapture = XCTAttachment(screenshot: app.screenshot())
        completionCapture.name = "Caught up — shared completion buttons and floating capsule"
        completionCapture.lifetime = .keepAlways
        add(completionCapture)
        reviewKept.tap()
        XCTAssertTrue(app.staticTexts["kept-review-progress"].waitForExistence(timeout: 5))
        for id in ["delete", "undo", "rate", "keep"] { XCTAssertTrue(app.buttons[id].exists) }
        XCTAssertTrue(media.exists)
        XCTAssertEqual(app.buttons["queue"].value as? String, "1")
        app.buttons["end-kept-review"].tap()
        XCTAssertTrue(reviewKept.waitForExistence(timeout: 5))
        XCTAssertEqual(queue.value as? String, "1")
    }

    // These follow-up checks use only the CI's explicit disposable photo fixture.
    @MainActor
    private func openReviewForComparisonFollowup(_ app: XCUIApplication) -> String? {
        let access = app.buttons["Allow Photos access"]
        if access.waitForExistence(timeout: 5) {
            access.tap()
            let fullAccess = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow Full Access"]
            XCTAssertTrue(fullAccess.waitForExistence(timeout: 12))
            fullAccess.tap()
        }
        let media = app.descendants(matching: .any)["media"].firstMatch
        XCTAssertTrue(media.waitForExistence(timeout: 20))
        let coach = app.buttons["skip-swipe-coach"]
        if coach.exists { coach.tap() }
        let queue = app.buttons["queue"]
        XCTAssertTrue(queue.waitForExistence(timeout: 5))
        return queue.value as? String
    }

    @MainActor
    func testMetadataFieldPreferencesPersistReorderVisibilityAndReset() throws {
        try requireDisposablePhotosFixture(); continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS"] = "1"
        app.launch()
        func openFields() {
            let settings = app.buttons["gallery-settings"]
            XCTAssertTrue(settings.waitForExistence(timeout: 8) && settings.isHittable)
            settings.tap()
            let fields = app.buttons["gallery-settings-metadata"]
            for _ in 0..<4 where !fields.isHittable { app.swipeUp() }
            XCTAssertTrue(fields.waitForExistence(timeout: 5) && fields.isHittable)
            fields.tap()
            XCTAssertTrue(app.navigationBars["Information fields"].waitForExistence(timeout: 5))
        }
        let description = app.switches["metadata-field-Description"]
        let comment = app.switches["metadata-field-User comment"]
        let aiPrompt = app.switches["metadata-field-AI prompt"]
        let negativePrompt = app.switches["metadata-field-Negative prompt"]
        let reset = app.buttons["metadata-fields-reset"]
        func setNativeSwitch(_ toggle: XCUIElement, to expected: String) {
            XCTAssertTrue(toggle.exists && toggle.isHittable)
            // Native List's switch accessibility frame may include the whole
            // labeled row. Target the actual trailing switch, not row center.
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.90, dy: 0.50)).tap()
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "value == %@", expected), object: toggle)],
                timeout: 5), .completed, "Switch must reach the requested value")
            XCTAssertEqual(toggle.value as? String, expected)
        }
        let edit = app.buttons["metadata-fields-edit"]
        openFields()
        XCTAssertTrue(reset.waitForExistence(timeout: 5) && reset.isHittable)
        reset.tap()
        XCTAssertTrue(description.waitForExistence(timeout: 5) && description.isHittable && comment.isHittable)
        XCTAssertLessThan(description.frame.minY, comment.frame.minY)
        XCTAssertEqual(description.value as? String, "1")
        setNativeSwitch(description, to: "0")
        XCTAssertEqual(aiPrompt.value as? String, "1")
        XCTAssertEqual(negativePrompt.value as? String, "1")
        setNativeSwitch(aiPrompt, to: "0")
        XCTAssertEqual(negativePrompt.value as? String, "1")
        setNativeSwitch(aiPrompt, to: "1")
        setNativeSwitch(negativePrompt, to: "0")
        XCTAssertEqual(description.value as? String, "0")
        XCTAssertEqual(aiPrompt.value as? String, "1")
        XCTAssertTrue(edit.exists && edit.isHittable)
        edit.tap()
        // The native trailing reorder control is part of the edit-mode List row.
        // Verify a real drag changes visual order, not merely a model value.
        let source = app.cells.containing(.switch, identifier: "metadata-field-User comment").firstMatch
        let target = app.cells.containing(.switch, identifier: "metadata-field-Description").firstMatch
        XCTAssertTrue(source.waitForExistence(timeout: 5) && source.isHittable && target.isHittable)
        source.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.50))
            .press(forDuration: 0.35, thenDragTo: target.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.15)))
        XCTAssertTrue(NSPredicate { _, _ in
            comment.exists && description.exists && comment.frame.minY < description.frame.minY
        }.evaluate(with: nil) || XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            comment.exists && description.exists && comment.frame.minY < description.frame.minY
        }, object: nil)], timeout: 5) == .completed, "Native reorder must put User comment above Description")
        edit.tap()
        app.terminate()
        app.launch()
        openFields()
        XCTAssertTrue(comment.waitForExistence(timeout: 5) && comment.isHittable && description.isHittable)
        XCTAssertLessThan(comment.frame.minY, description.frame.minY)
        XCTAssertEqual(description.value as? String, "0")
        XCTAssertEqual(aiPrompt.value as? String, "1")
        XCTAssertEqual(negativePrompt.value as? String, "0")
        XCTAssertTrue(reset.exists && reset.isHittable)
        reset.tap()
        XCTAssertLessThan(description.frame.minY, comment.frame.minY)
        XCTAssertEqual(description.value as? String, "1")
        XCTAssertEqual(aiPrompt.value as? String, "1")
        XCTAssertEqual(negativePrompt.value as? String, "1")
        retainScreenshot(app, as: "Information fields reset to default order")
    }

    @MainActor
    func testReviewHoldMetadataAndToolOverlaysPreserveStage() throws {
        try requireDisposablePhotosFixture(); continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS"] = "1"
        app.launch()
        let queue = openReviewForComparisonFollowup(app)
        let media = app.descendants(matching: .any)["media"].firstMatch
        let stage = app.descendants(matching: .any)["review-canvas"]
        XCTAssertTrue(stage.waitForExistence(timeout: 5))
        // A genuine stationary native hold, with a DEBUG simulator-only receipt
        // emitted from recognizer .began (not release) for the pre-release gate.
        media.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.65)
        let grid = app.scrollViews["photo-grid"]
        XCTAssertTrue(app.buttons["media-details-more"].waitForExistence(timeout: 8), "Holding review media opens compact information")
        XCTAssertFalse(grid.exists)
        XCTAssertFalse(app.scrollViews["media-details"].exists)
        app.buttons["media-details-close"].tap()
        XCTAssertTrue(media.waitForExistence(timeout: 5))
        media.pinch(withScale: 0.55, velocity: -1)
        XCTAssertFalse(grid.exists, "A fresh inward pinch at fit stays in Review")
        XCTAssertEqual(app.buttons["queue"].value as? String, queue)
        try openGalleryFromReviewTools(app)
        XCTAssertTrue(grid.waitForExistence(timeout: 8))
        let photos = app.descendants(matching: .any).matching(identifier: "grid-item")
            .matching(NSPredicate(format: "label BEGINSWITH 'Photo,'"))
        let positive = photos.element(boundBy: 0), negative = photos.element(boundBy: 1)
        XCTAssertTrue(negative.waitForExistence(timeout: 10) && negative.isHittable)
        positive.tap()
        XCTAssertTrue(stage.waitForExistence(timeout: 8))
        let originalFrame = stage.frame
        app.buttons["rate"].tap()
        XCTAssertTrue(app.sliders["rating"].waitForExistence(timeout: 5))
        XCTAssertEqual(stage.frame, originalFrame, "Rating must overlay, not resize, the stage")
        app.buttons["metadata"].tap()
        let panel = app.descendants(matching: .any)["media-details-panel"].firstMatch
        let details = app.scrollViews["media-details"]
        let filename = app.staticTexts["media-details-filename"]
        let created = app.staticTexts["media-details-created"]
        let dimensions = app.staticTexts["media-details-dimensions"]
        let more = app.buttons["media-details-more"]
        let less = app.buttons["media-details-less"]
        XCTAssertTrue(panel.waitForExistence(timeout: 8))
        XCTAssertTrue(filename.waitForExistence(timeout: 5))
        XCTAssertTrue(created.exists && dimensions.exists)
        XCTAssertTrue(more.exists && more.isHittable)
        XCTAssertFalse(details.exists, "Metadata opens in compact mode, not the full scroll view")
        XCTAssertFalse(less.exists)
        let firstIdentity = [filename.label, created.label]
        XCTAssertTrue(firstIdentity.allSatisfy { !$0.isEmpty })
        XCTAssertFalse(app.sliders["rating"].exists)
        XCTAssertEqual(stage.frame, originalFrame, "Compact metadata must overlay, not resize, the stage")
        retainScreenshot(app, as: "Compact bottom metadata identity")
        panel.swipeUp()
        XCTAssertTrue(details.waitForExistence(timeout: 8), "Swipe up on the compact metadata panel must expand it")
        XCTAssertTrue(less.waitForExistence(timeout: 5) && less.isHittable)
        XCTAssertFalse(more.exists)
        XCTAssertEqual(stage.frame, originalFrame, "Expanded metadata must retain the same stage")
        XCTAssertFalse(details.staticTexts.matching(NSPredicate(format: "label ==[c] %@", "Regions")).firstMatch.exists)
        let fixtureText = "Swipe QA synthetic description: blue square, no personal data."
        let embedded = details.staticTexts.matching(NSPredicate(format: "label == %@ AND identifier BEGINSWITH %@",
                                                               fixtureText, "media-metadata-value-")).firstMatch
        for _ in 0..<8 where !embedded.exists || !embedded.isHittable { details.swipeUp() }
        XCTAssertTrue(embedded.waitForExistence(timeout: 10) && embedded.isHittable,
                      "The actual original's synthetic TIFF description must be exposed in full")
        XCTAssertEqual(embedded.label, fixtureText)
        let index = embedded.identifier.replacingOccurrences(of: "media-metadata-value-", with: "")
        XCTAssertNotNil(Int(index))
        let all = app.buttons["media-details-copy-all"]
        XCTAssertTrue(all.waitForExistence(timeout: 5) && all.isHittable)
        all.tap()
        let copyReceipts = app.descendants(matching: .any).matching(identifier: "media-details-copy-status")
        let copied = copyReceipts.matching(NSPredicate(format: "label == %@", "Copied")).firstMatch
        XCTAssertTrue(copied.waitForExistence(timeout: 5))
        XCTAssertEqual(copyReceipts.count, 1, "The receipt must be one semantic accessibility element, not a decorative checkmark")
        XCTAssertEqual(copied.label, "Copied")
        let copy = app.buttons["media-metadata-copy-\(index)"]
        XCTAssertTrue(copy.waitForExistence(timeout: 5) && copy.isHittable)
        copy.tap()
        XCTAssertTrue(copied.waitForExistence(timeout: 5))
        XCTAssertEqual(copyReceipts.count, 1)
        XCTAssertEqual(copied.label, "Copied")
        // CI verifies the last real row-copy via simctl pbpaste only on this
        // disposable simulator, comparing the exact fixture string without logging it.
        retainScreenshot(app, as: "Metadata original embedded description and copy receipt")
        less.tap()
        XCTAssertTrue(more.waitForExistence(timeout: 5))
        XCTAssertFalse(details.exists)
        XCTAssertEqual(stage.frame, originalFrame)
        app.buttons["media-details-close"].tap()
        XCTAssertFalse(panel.exists)
        XCTAssertEqual(stage.frame, originalFrame)
        app.buttons["crop"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["crop-frame"].waitForExistence(timeout: 5))
        XCTAssertEqual(stage.frame, originalFrame, "Crop tool chrome must preserve stage geometry")
        app.buttons["cancel-crop"].tap()
        XCTAssertTrue(stage.exists)
        XCTAssertEqual(stage.frame, originalFrame)
        // Exercise the same native hold owner on a known still as well as the
        // newest seeded review media (the fixture's video).
        let stillMedia = app.descendants(matching: .any)["media"].firstMatch
        stillMedia.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.65)
        XCTAssertTrue(more.waitForExistence(timeout: 5))
        XCTAssertFalse(grid.exists)
        app.buttons["media-details-close"].tap()
        XCTAssertTrue(stillMedia.waitForExistence(timeout: 5))
        stillMedia.pinch(withScale: 0.55, velocity: -1)
        XCTAssertFalse(grid.exists, "Repeated inward pinch must never leave Review")
        XCTAssertEqual(app.buttons["queue"].value as? String, queue)
        try openGalleryFromReviewTools(app)
        XCTAssertTrue(grid.waitForExistence(timeout: 8))
        XCTAssertTrue(negative.waitForExistence(timeout: 5) && negative.isHittable)
        negative.tap()
        XCTAssertTrue(stage.waitForExistence(timeout: 5))
        let secondFrame = stage.frame
        app.buttons["metadata"].tap()
        XCTAssertTrue(panel.waitForExistence(timeout: 8))
        XCTAssertTrue(more.waitForExistence(timeout: 5) && more.isHittable)
        XCTAssertTrue(filename.exists && created.exists && dimensions.exists)
        XCTAssertFalse(details.exists, "Opening another asset must reset to compact mode")
        XCTAssertNotEqual([filename.label, created.label], firstIdentity, "Compact identity must follow the selected asset")
        XCTAssertEqual(stage.frame, secondFrame)
        more.tap()
        XCTAssertTrue(details.waitForExistence(timeout: 8))
        XCTAssertTrue(less.exists)
        let source = app.descendants(matching: .any)["media-details-source-status"].firstMatch
        for _ in 0..<8 where !source.exists || !source.isHittable { details.swipeUp() }
        XCTAssertTrue(source.waitForExistence(timeout: 10) && source.isHittable)
        XCTAssertEqual(source.label, "Local metadata loaded.", "Absence is only asserted after the local original has actually loaded")
        // The metadata-negative neighboring fixture must not inherit another
        // asset's embedded text or fabricate a prompt.
        XCTAssertFalse(details.staticTexts.matching(NSPredicate(format: "label == %@", fixtureText)).firstMatch.exists)
        XCTAssertEqual(stage.frame, secondFrame)
        less.tap()
        XCTAssertTrue(more.waitForExistence(timeout: 5))
        XCTAssertFalse(details.exists)
        app.buttons["media-details-close"].tap()
        XCTAssertFalse(panel.exists)
        XCTAssertEqual(stage.frame, secondFrame)
        XCTAssertEqual(app.buttons["queue"].value as? String, queue)
    }

    @MainActor
    private func openGalleryFromReviewTools(_ app: XCUIApplication) throws {
        let rail = app.descendants(matching: .any)["review-tool-rail"]
        let gallery = rail.buttons["open-grid"]
        XCTAssertTrue(rail.waitForExistence(timeout: 5))
        XCTAssertTrue(gallery.waitForExistence(timeout: 5) && gallery.isEnabled && gallery.isHittable)
        XCTAssertEqual(app.buttons.matching(identifier: "open-grid").count, 1)
        XCTAssertGreaterThanOrEqual(gallery.frame.width, 44)
        XCTAssertGreaterThanOrEqual(gallery.frame.height, 44)
        for id in ["crop", "transform-media-copy"] {
            let item = rail.buttons[id]
            if item.exists { XCTAssertGreaterThan(gallery.frame.midX, item.frame.midX) }
        }
        gallery.tap()
    }

    @MainActor
    func testGalleryNavigationDragCommitCancelAndOrdinaryTap() throws {
        try requireDisposablePhotosFixture(); continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS"] = "1"
        app.launch()
        let queue = openReviewForComparisonFollowup(app)
        try openGalleryFromReviewTools(app)
        let grid = app.scrollViews["photo-grid"]
        XCTAssertTrue(grid.waitForExistence(timeout: 8))
        let dock = app.descendants(matching: .any)["gallery-navigation-dock"]
        XCTAssertTrue(dock.waitForExistence(timeout: 5))
        let gallery = app.buttons["open-grid"]
        let review = app.buttons["Back to review"]
        XCTAssertEqual(app.buttons.matching(identifier: "open-grid").count, 1)
        XCTAssertEqual(app.buttons.matching(identifier: "Back to review").count, 1)
        XCTAssertEqual(gallery.label, "Gallery")
        XCTAssertEqual(review.label, "Review")
        XCTAssertTrue(gallery.isSelected && !review.isSelected)
        for button in [gallery, review] {
            XCTAssertTrue(button.isEnabled && button.isHittable)
            XCTAssertGreaterThanOrEqual(button.frame.width, 44)
            XCTAssertGreaterThanOrEqual(button.frame.height, 44)
        }
        XCTAssertFalse(gallery.frame.intersects(review.frame))
        let start = gallery.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let destination = review.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let outside = grid.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62))
        // Move well beyond the dock then release; no destination tap is synthesized.
        start.press(forDuration: 0.25, thenDragTo: outside)
        XCTAssertTrue(grid.exists && gallery.exists && gallery.isSelected)
        XCTAssertFalse(review.isSelected)
        start.press(forDuration: 0.25, thenDragTo: destination)
        XCTAssertTrue(app.descendants(matching: .any)["review-canvas"].waitForExistence(timeout: 8))
        let gone = NSPredicate(format: "exists == false")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: gone, object: grid)], timeout: 5), .completed,
                       "Released drag must commit the selected destination route")
        XCTAssertEqual(app.buttons["queue"].value as? String, queue)
        // Accessible ordinary tap works independently of the continuous gesture.
        try openGalleryFromReviewTools(app)
        XCTAssertTrue(grid.waitForExistence(timeout: 5) && gallery.isSelected)
        // The lazy grid only exposes a moving accessibility window, and the
        // disposable simulator also has stock Photos. A global ordinal 71
        // cannot identify the oldest synthetic fixture. Match its exact date
        // from the fixture generator, then prove the original filename.
        var fixtureCalendar = Calendar(identifier: .gregorian)
        fixtureCalendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let oldestDate = try XCTUnwrap(fixtureCalendar.date(from: DateComponents(year: 2020, month: 1, day: 1, hour: 12)))
        let oldestLabel = "Photo, \(oldestDate.formatted(date: .abbreviated, time: .omitted))"
        let oldestMatches = grid.descendants(matching: .any).matching(identifier: "grid-item")
            .matching(NSPredicate(format: "label == %@", oldestLabel))
        let oldestStill = oldestMatches.firstMatch
        // Partial visibility is already hittable in XCTest. Continue scrolling
        // until the complete cell clears the floating dock, not just its hit point.
        func oldestFullyVisible() -> Bool {
            guard oldestStill.exists, oldestStill.isHittable else { return false }
            let frame = oldestStill.frame
            return frame.minY >= grid.frame.minY - 1 && frame.maxY <= dock.frame.minY + 1
        }
        for _ in 0..<12 {
            if oldestFullyVisible() { break }
            if oldestStill.exists && oldestStill.frame.minY < grid.frame.minY - 1 {
                grid.swipeDown()
            } else {
                grid.swipeUp()
            }
        }
        XCTAssertTrue(oldestStill.waitForExistence(timeout: 5) && oldestStill.isHittable,
                      "Floating navigation must leave the last fixture row reachable")
        XCTAssertEqual(oldestMatches.count, 1, "Oldest dated fixture must be unique")
        XCTAssertLessThanOrEqual(oldestStill.frame.maxY, dock.frame.minY + 1,
                                 "The last still must not sit underneath the glass dock")
        XCTAssertGreaterThanOrEqual(oldestStill.frame.minY, grid.frame.minY - 1)
        oldestStill.tap()
        XCTAssertTrue(app.descendants(matching: .any)["review-canvas"].waitForExistence(timeout: 5))
        XCTAssertEqual(try currentSyntheticMedia(in: app).first, "SwipeQA-000.jpg", "Reach and open the exact last synthetic still")
        XCTAssertEqual(app.buttons["queue"].value as? String, queue)
        let back = app.buttons["Back to gallery"]
        XCTAssertTrue(back.waitForExistence(timeout: 5) && back.isHittable)
        back.tap()
        XCTAssertTrue(grid.waitForExistence(timeout: 5) && gallery.isSelected)
        XCTAssertTrue(oldestStill.waitForExistence(timeout: 5) && oldestStill.isHittable, "Same fixture remains anchored in Gallery")
        review.tap()
        XCTAssertTrue(app.descendants(matching: .any)["review-canvas"].waitForExistence(timeout: 5))
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: gone, object: grid)], timeout: 5), .completed)
        XCTAssertEqual(app.buttons["queue"].value as? String, queue)
    }

    @MainActor
    func testEditBackCancelsSameAssetAndPreservesCopySafety() throws {
        try requireDisposablePhotosFixture()
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS"] = "1"
        app.launchEnvironment["SWIPE_GALLERY_TEST_HOLD_COPY"] = "1"
        app.launch()
        let queueCount = try XCTUnwrap(openReviewForComparisonFollowup(app))

        let identity = try openSyntheticStillAndCrop(in: app)
        let back = app.buttons["edit-back"]
        let cropRatio = app.buttons["crop-ratio"]
        let grid = app.scrollViews["photo-grid"]
        let queue = app.buttons["queue"]
        XCTAssertTrue(back.waitForExistence(timeout: 5) && back.isEnabled && back.isHittable)
        XCTAssertGreaterThanOrEqual(back.frame.width, 44)
        XCTAssertGreaterThanOrEqual(back.frame.height, 44)
        XCTAssertFalse(queue.isEnabled, "Other header actions stay disabled during an edit")
        XCTAssertFalse(app.buttons["open-grid"].exists, "Gallery is unavailable while a crop draft owns Review")
        cropRatio.tap()
        back.tap()
        XCTAssertTrue(app.buttons["Back to gallery"].waitForExistence(timeout: 5))
        XCTAssertFalse(cropRatio.exists)
        XCTAssertFalse(grid.exists, "The first Back cancels the draft without navigating")
        XCTAssertEqual(try currentSyntheticMedia(in: app), identity)
        XCTAssertEqual(queue.value as? String, queueCount)
        XCTAssertFalse(app.descendants(matching: .any)["media-copy-saved"].exists)
        retainScreenshot(app, as: "Photo crop Back returns to same media")

        app.buttons["Back to gallery"].tap()
        XCTAssertTrue(grid.waitForExistence(timeout: 5), "The second ordinary Back goes to Gallery")
        let video = grid.descendants(matching: .any).matching(identifier: "grid-item")
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Video,")).firstMatch
        XCTAssertTrue(video.waitForExistence(timeout: 5))
        video.tap()
        let videoIdentity = try currentSyntheticMedia(in: app)
        let crop = app.buttons["crop"]
        crop.tap()
        let mode = app.buttons["video-crop-ratio-mode"]
        let ratio = app.buttons["video-copy-ratio"]
        waitUntilEnabled(mode)
        waitUntilEnabled(ratio)
        mode.tap()
        ratio.tap()
        back.tap()
        XCTAssertTrue(app.buttons["Back to gallery"].waitForExistence(timeout: 5))
        XCTAssertFalse(mode.exists)
        XCTAssertFalse(grid.exists)
        XCTAssertEqual(try currentSyntheticMedia(in: app), videoIdentity)

        crop.tap()
        waitUntilEnabled(mode)
        waitUntilEnabled(ratio)
        mode.tap()
        ratio.tap()
        let save = app.buttons["save-media-copy"]
        waitUntilEnabled(save)
        save.tap()
        let stop = app.buttons["media-copy-stop"]
        XCTAssertTrue(stop.waitForExistence(timeout: 10), "Fixture holds the copy before Photos import")
        XCTAssertFalse(back.isEnabled, "Back cannot bypass explicit Stop while this editor owns a copy")
        XCTAssertFalse(app.buttons["open-grid"].exists, "Gallery cannot bypass the active copy owner")
        XCTAssertFalse(app.buttons["cancel-media-copy"].isEnabled)
        stop.tap()
        XCTAssertTrue(app.descendants(matching: .any)["media-copy-stopped"].waitForExistence(timeout: 5))
        waitUntilEnabled(back)
        XCTAssertTrue(mode.exists, "Stop preserves the draft until explicit Cancel or Back")
        back.tap()
        XCTAssertTrue(app.buttons["Back to gallery"].waitForExistence(timeout: 5))
        XCTAssertFalse(mode.exists)
        XCTAssertEqual(try currentSyntheticMedia(in: app), videoIdentity)
        XCTAssertEqual(queue.value as? String, queueCount)
        XCTAssertFalse(app.descendants(matching: .any)["media-copy-saved"].exists)
        retainScreenshot(app, as: "Video crop Back after explicit Stop preserves source")
    }

    @MainActor
    func testSlidingActionBarsCommitOnlyValidRelease() throws {
        try requireDisposablePhotosFixture(); continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS"] = "1"
        app.launchEnvironment["SWIPE_GALLERY_TEST_ACTION_BARS"] = "1"
        app.launch()
        let initialValue = openReviewForComparisonFollowup(app)
        let initialCount = try XCTUnwrap(initialValue.flatMap(Int.init))
        let queue = app.buttons["queue"]
        // The workflow validates all 13 action gestures in this exact order:
        // tap tap / cancel / tap tap / drag / drag / tap tap / drag / tap / drag / cancel.
        // Identity checks must open AND close the information panel, so neither
        // debug receipt counts nor duplicate direct callbacks can be hidden.
        @MainActor
        func identityForActionReceipt() throws -> [String] {
            let panel = app.descendants(matching: .any)["media-details-panel"].firstMatch
            XCTAssertFalse(panel.exists, "Identity probe begins from the ordinary closed panel")
            return try currentSyntheticMedia(in: app)
        }
        let original = try identityForActionReceipt()
        let stage = app.descendants(matching: .any)["review-canvas"]
        XCTAssertTrue(stage.waitForExistence(timeout: 5))

        let delete = app.buttons["delete"], undo = app.buttons["undo"]
        let rate = app.buttons["rate"], keep = app.buttons["keep"]
        for button in [delete, undo, rate, keep] {
            XCTAssertTrue(button.exists)
            XCTAssertGreaterThanOrEqual(button.frame.width, 44, button.identifier)
            XCTAssertGreaterThanOrEqual(button.frame.height, 44, button.identifier)
        }
        let center = CGVector(dx: 0.5, dy: 0.5)
        let initialFrame = stage.frame
        let outside = stage.coordinate(withNormalizedOffset: center)
        // The touch starts on a real enabled action. Releasing in the canvas
        // must not invoke that action or the nearest dock edge.
        delete.coordinate(withNormalizedOffset: center).press(forDuration: 0.25, thenDragTo: outside)
        XCTAssertEqual(queue.value as? String, initialValue)
        XCTAssertFalse(app.sliders["rating"].exists)
        XCTAssertEqual(stage.frame, initialFrame)
        XCTAssertEqual(try identityForActionReceipt(), original)

        // Drag through an adjacent action and commit only the release target.
        // This queues a disposable fixture locally; no Photos deletion request.
        rate.coordinate(withNormalizedOffset: center).press(forDuration: 0.25,
            thenDragTo: delete.coordinate(withNormalizedOffset: center))
        let queued = NSPredicate { _, _ in (queue.value as? String).flatMap(Int.init) == initialCount + 1 }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: queued, object: queue)], timeout: 10), .completed)
        XCTAssertFalse(app.sliders["rating"].exists, "Holding Favourite must not open it before releasing on Delete")
        waitUntilEnabled(undo)
        keep.coordinate(withNormalizedOffset: center).press(forDuration: 0.25,
            thenDragTo: undo.coordinate(withNormalizedOffset: center))
        let restored = NSPredicate { _, _ in queue.value as? String == initialValue }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: restored, object: queue)], timeout: 10), .completed)
        XCTAssertEqual(try currentSyntheticMedia(in: app), original, "Return must restore the exact queued item, not Keep the current one")

        // Existing header actions also use the shared release policy. Start on
        // one harmless modal action and release on a different one.
        let settings = app.buttons["gallery-settings"], history = app.buttons["gallery-history"]
        for button in [settings, history] {
            XCTAssertTrue(button.exists && button.isEnabled && button.isHittable)
            XCTAssertGreaterThanOrEqual(button.frame.width, 44)
            XCTAssertGreaterThanOrEqual(button.frame.height, 44)
        }
        settings.coordinate(withNormalizedOffset: center).press(forDuration: 0.25,
            thenDragTo: history.coordinate(withNormalizedOffset: center))
        let historyBar = app.navigationBars["Review history"]
        XCTAssertTrue(historyBar.waitForExistence(timeout: 8))
        XCTAssertFalse(app.navigationBars["Settings"].exists)
        historyBar.buttons["Done"].tap()
        XCTAssertTrue(stage.waitForExistence(timeout: 5))

        app.buttons["open-grid"].tap()
        let grid = app.scrollViews["photo-grid"]
        XCTAssertTrue(grid.waitForExistence(timeout: 8))
        history.coordinate(withNormalizedOffset: center).press(forDuration: 0.25,
            thenDragTo: settings.coordinate(withNormalizedOffset: center))
        let settingsBar = app.navigationBars["Settings"]
        XCTAssertTrue(settingsBar.waitForExistence(timeout: 8))
        XCTAssertFalse(historyBar.exists)
        settingsBar.buttons["Done"].tap()
        XCTAssertTrue(grid.waitForExistence(timeout: 5))
        let select = app.buttons["Select"]
        XCTAssertTrue(select.waitForExistence(timeout: 5) && select.isHittable)
        select.tap()
        let selected = app.descendants(matching: .any)["gallery-selection-count"].firstMatch
        XCTAssertTrue(selected.waitForExistence(timeout: 5))
        XCTAssertEqual(selected.label, "0 selected")
        let bulkDelete = app.buttons["bulk-delete"], bulkKeep = app.buttons["bulk-keep"]
        XCTAssertTrue(bulkDelete.exists && !bulkDelete.isEnabled)
        XCTAssertTrue(bulkKeep.exists && !bulkKeep.isEnabled)
        // The group itself still receives a touch but both slots are disabled;
        // it must not submit an empty selection or dismiss selection mode.
        bulkKeep.coordinate(withNormalizedOffset: center).press(forDuration: 0.25,
            thenDragTo: bulkDelete.coordinate(withNormalizedOffset: center))
        XCTAssertEqual(selected.label, "0 selected")
        XCTAssertTrue(grid.exists)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(select.waitForExistence(timeout: 5))
        XCTAssertEqual(queue.value as? String, initialValue)
        retainScreenshot(app, as: "Shared action release: review and gallery restored")
    }
}
