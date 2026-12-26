import XCTest

// Native Menu rows may omit custom identifiers in UIKit's presentation. Resolve the
// exact semantic label only in that case; never dispatch an underlying invisible control.
@MainActor
extension XCTestCase {
    func toolsItem(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        let trigger = app.buttons["gallery-tools"]
        XCTAssertTrue(trigger.waitForExistence(timeout: 8))
        XCTAssertEqual(app.buttons.matching(identifier: "gallery-tools").count, 1, "Only the foreground Actions menu is mounted; the Library backdrop is passive")
        XCTAssertTrue(trigger.isEnabled && trigger.isHittable)
        XCTAssertGreaterThanOrEqual(trigger.frame.width, 44)
        XCTAssertGreaterThanOrEqual(trigger.frame.height, 44)
        XCTAssertFalse(app.buttons[id].exists, "Secondary action must not appear in closed Tools")
        trigger.tap()
        return openToolRow(app, id)
    }
    func openToolRow(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        let labels: [String: [String]] = [
            "queue": ["Deletion queue"], "gallery-history": ["Review history"],
            "gallery-settings": ["Settings", "Exit Demo"], "metadata": ["Show information", "Hide information"],
            "crop": ["Crop"], "transform-media-copy": ["Rotate"], "rate": ["Rating"],
            "open-best-shot": ["Best Shot"], "demo-guide": ["Toggle gesture guide"],
            "reset-review-zoom": ["Reset zoom"], "open-fade-comparison": ["Blend photos"],
            "bulk-crop": ["Crop", "Crop Selected"], "bulk-rate": ["Rate Selected"], "bulk-keep": ["Keep", "Keep Selected"],
            "bulk-rotate": ["Rotate Selected", "Rotate"], "bulk-exit": ["Exit selection"], "library-bulk-crop": ["Bulk Crop"],
            "library-bulk-rotate": ["Bulk Rotate"], "library-bulk-rate": ["Bulk Rating"],
            "delete": ["Delete", "Queue for deletion"], "keep": ["Keep", "Next"]
        ]
        let exact = app.buttons[id]
        if exact.waitForExistence(timeout: 2) {
            XCTAssertEqual(app.buttons.matching(identifier: id).count, 1, "One native identifier for \(id)")
            return exact
        }
        let titles = labels[id] ?? []
        let predicate = NSCompoundPredicate(orPredicateWithSubpredicates: titles.map {
            NSPredicate(format: "label == %@ OR label BEGINSWITH %@", $0, $0 + " · ")
        })
        let matched = app.buttons.matching(predicate)
        XCTAssertTrue(matched.firstMatch.waitForExistence(timeout: 5), "Native Tools item unavailable: \(id)")
        XCTAssertEqual(matched.count, 1, "One semantic menu action: \(id)")
        return matched.firstMatch
    }
    func dismissTools(_ app: XCUIApplication, row: XCUIElement) {
        app.coordinate(withNormalizedOffset: .init(dx: 0.12, dy: 0.045)).tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: row)], timeout: 5), .completed, "Outside tap dismisses the actual native menu")
    }
    func inspectTool(_ app: XCUIApplication, _ id: String, enabled: Bool = true) {
        let item = toolsItem(app, id)
        XCTAssertEqual(item.isEnabled, enabled, "Native menu capability must match source state: \(id)")
        dismissTools(app, row: item)
    }
    func openInformation(_ app: XCUIApplication) {
        let media = app.descendants(matching: .any)["media"].firstMatch
        XCTAssertTrue(media.waitForExistence(timeout: 8) && media.isHittable)
        media.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5)).press(forDuration: 0.65)
        XCTAssertTrue(app.buttons["media-details-more"].waitForExistence(timeout: 5), "Actual held media opens compact information")
    }
    func swipeDecision(_ app: XCUIApplication, keep: Bool) {
        let media = app.descendants(matching: .any)["media"].firstMatch
        XCTAssertTrue(media.waitForExistence(timeout: 8) && media.isHittable)
        if keep { media.swipeRight() } else { media.swipeLeft() }
    }
    func assertNoReviewMenuDuplicates(_ app: XCUIApplication) {
        let queue = toolsItem(app, "queue")
        let absent = ["metadata", "delete", "keep", "open-fade-comparison"]
        for id in absent { XCTAssertFalse(app.buttons[id].exists, "Removed Review-only duplicate action: \(id)") }
        // Fallback semantics where UIKit omits custom identifiers. Do not query
        // global media custom actions beyond visible native menu Buttons.
        for label in ["Show information", "Hide information", "Queue for deletion", "Keep", "Blend photos", "Delete"] {
            XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch.exists, "No duplicate visible Review menu row: \(label)")
        }
        dismissTools(app, row: queue)
    }
    func assertReviewHeader(_ app: XCUIApplication) -> (String, CGRect) {
        let title = app.staticTexts["review-title"], date = app.staticTexts["review-date"], position = app.staticTexts["review-position"]
        XCTAssertTrue(title.waitForExistence(timeout: 5) && date.waitForExistence(timeout: 5) && position.waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts.matching(identifier: "review-title").count, 1, "Only the foreground review owns the accessible title")
        XCTAssertEqual(title.label, "Review")
        XCTAssertFalse(date.label.isEmpty)
        let parts = position.label.split(separator: " ")
        let current = parts.first.flatMap { Int($0.filter(\.isNumber)) }, total = parts.last.flatMap { Int($0.filter(\.isNumber)) }
        XCTAssertEqual(parts.count, 3); XCTAssertEqual(parts.dropFirst().first.map(String.init), "of")
        XCTAssertGreaterThan(current ?? 0, 0); XCTAssertGreaterThanOrEqual(total ?? 0, current ?? Int.max)
        XCTAssertEqual(title.frame.minX, date.frame.minX, accuracy: 3, "Review adopts Library's left title/date alignment")
        XCTAssertEqual(title.frame.midY, position.frame.midY, accuracy: 3)
        XCTAssertEqual(title.frame.height, position.frame.height, accuracy: 4, "Counter and title share actual large type geometry")
        XCTAssertFalse(title.frame.intersects(position.frame), "Large count must not collide with title")
        XCTAssertTrue(app.frame.contains(title.frame) && app.frame.contains(position.frame))
        return (position.label, title.frame)
    }
    func assertFloatingReview(_ app: XCUIApplication, expectsRemaining: Bool) {
        let stage = app.descendants(matching: .any)["review-canvas"].firstMatch
        let title = app.staticTexts["review-title"], remaining = app.staticTexts["review-remaining"]
        let routes = app.descendants(matching: .any)["gallery-navigation-dock"]
        let tools = app.buttons["gallery-tools"]
        XCTAssertTrue(stage.waitForExistence(timeout: 5) && title.exists && routes.exists && tools.exists)
        XCTAssertEqual(stage.frame.minX, app.frame.minX, accuracy: 3)
        XCTAssertGreaterThanOrEqual(stage.frame.width, app.frame.width - 3)
        XCTAssertGreaterThanOrEqual(stage.frame.height, app.frame.height * 0.88)
        XCTAssertTrue(stage.frame.intersects(title.frame), "Actual stage extends under floating header")
        XCTAssertTrue(stage.frame.intersects(routes.frame) && stage.frame.intersects(tools.frame), "Actual photo/video stage extends under both floating controls")
        XCTAssertEqual(routes.frame.minX - app.frame.minX, 20, accuracy: 4)
        XCTAssertEqual(app.frame.maxX - tools.frame.maxX, 20, accuracy: 4)
        XCTAssertEqual(tools.frame.width, 61, accuracy: 2)
        XCTAssertEqual(tools.frame.height, 61, accuracy: 2)
        XCTAssertEqual(routes.frame.height, tools.frame.height, accuracy: 2)
        for id in ["Back to review", "open-grid"] {
            let item = app.buttons[id]
            XCTAssertEqual(app.buttons.matching(identifier: id).count, 1)
            XCTAssertTrue(item.isHittable)
            XCTAssertEqual(item.frame.height, 61, accuracy: 2)
            XCTAssertGreaterThanOrEqual(item.frame.width, 44)
        }
        XCTAssertFalse(routes.frame.intersects(tools.frame))
        XCTAssertTrue(app.frame.contains(routes.frame) && app.frame.contains(tools.frame))
        if expectsRemaining {
            XCTAssertTrue(remaining.waitForExistence(timeout: 5))
            XCTAssertTrue(remaining.label.hasSuffix(" remaining"))
            let digits = remaining.label.filter(\.isNumber)
            let remainingCount = Int(digits)
            XCTAssertNotNil(remainingCount, "Remaining comes from a real count, not a placeholder")
            let counter = app.staticTexts["review-position"]
            let total = counter.label.split(separator: " ").last.flatMap { Int($0.filter(\.isNumber)) }
            XCTAssertLessThanOrEqual(remainingCount ?? Int.max, total ?? -1, "Remaining cannot exceed actual canonical total")
            XCTAssertLessThan(counter.frame.minY, remaining.frame.minY)
            XCTAssertFalse(counter.frame.intersects(remaining.frame))
        } else {
            XCTAssertFalse(remaining.exists, "Inspected library media has no fabricated outstanding review count")
        }
    }
    func dismissReviewByDownwardGesture(_ app: XCUIApplication) {
        let media = app.descendants(matching: .any)["media"].firstMatch
        XCTAssertTrue(media.waitForExistence(timeout: 5) && media.isHittable)
        media.coordinate(withNormalizedOffset: .init(dx: 0.50, dy: 0.32)).press(forDuration: 0.08,
            thenDragTo: media.coordinate(withNormalizedOffset: .init(dx: 0.50, dy: 0.72)))
    }
    func libraryContextRow(_ app: XCUIApplication, _ identifier: String, _ labels: [String]) -> XCUIElement {
        let exact = app.buttons[identifier]
        if exact.waitForExistence(timeout: 2) { return exact }
        let predicate = NSCompoundPredicate(orPredicateWithSubpredicates: labels.map { NSPredicate(format: "label == %@", $0) })
        let match = app.buttons.matching(predicate)
        XCTAssertTrue(match.firstMatch.waitForExistence(timeout: 5), "Native Library context item unavailable: \(identifier)")
        XCTAssertEqual(match.count, 1)
        return match.firstMatch
    }
    func tapBulkTool(_ app: XCUIApplication, _ id: String) {
        let dock = app.descendants(matching: .any)["library-selection-dock"].firstMatch
        XCTAssertTrue(dock.waitForExistence(timeout: 5))
        let direct = dock.buttons[id]
        if direct.exists {
            XCTAssertTrue(direct.isEnabled && direct.isHittable)
            XCTAssertGreaterThanOrEqual(direct.frame.width, 44)
            XCTAssertGreaterThanOrEqual(direct.frame.height, 44)
            direct.tap()
        } else {
            tapTool(app, id)
        }
    }
    func assertBulkDock(_ app: XCUIApplication, primaryID: String, count: String) {
        let dock = app.descendants(matching: .any)["library-selection-dock"].firstMatch
        XCTAssertTrue(dock.waitForExistence(timeout: 5))
        let primary = dock.buttons[primaryID], countButton = dock.buttons["show-selected"], menu = dock.buttons["gallery-tools"]
        let cancel = app.buttons["cancel-library-selection"]
        XCTAssertTrue(primary.exists && countButton.exists && menu.exists && cancel.exists)
        XCTAssertEqual(countButton.value as? String, count)
        XCTAssertEqual(app.staticTexts["gallery-selection-count"].label, "Library")
        XCTAssertEqual(primary.frame.width, 61, accuracy: 3)
        XCTAssertEqual(primary.frame.height, menu.frame.height, accuracy: 2)
        XCTAssertEqual(primary.frame.height, countButton.frame.height, accuracy: 2)
        XCTAssertEqual(primary.frame.minX - app.frame.minX, 20, accuracy: 4)
        XCTAssertEqual(app.frame.maxX - menu.frame.maxX, 20, accuracy: 4)
        XCTAssertLessThan(primary.frame.maxX, countButton.frame.minX)
        XCTAssertLessThan(countButton.frame.maxX, menu.frame.minX)
        XCTAssertGreaterThan(cancel.frame.minX, app.frame.midX)
        XCTAssertLessThan(cancel.frame.maxY, primary.frame.minY)
        XCTAssertTrue(menu.isEnabled && menu.isHittable, "Exit remains available even when selection is empty")
    }
    func tapTool(_ app: XCUIApplication, _ id: String) {
        let item = toolsItem(app, id)
        XCTAssertTrue(item.isEnabled && item.isHittable, "Native Tools action must be enabled: \(id)")
        XCTAssertGreaterThanOrEqual(item.frame.width, 44)
        // iOS 26 renders system-owned SwiftUI Menu rows at 42pt; the
        // app-owned trigger (above) still has the full 61pt touch target.
        XCTAssertGreaterThanOrEqual(item.frame.height, 42)
        item.tap()
    }
}

final class GalleryFlowTests: XCTestCase {
    @MainActor
    func testSampleBurstWorksWithoutGrantingPhotosAndLeavesQueueUnchanged() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let queue = app.buttons["gallery-tools"]
        XCTAssertTrue(queue.waitForExistence(timeout: 5))
        let count = queue.value as? String
        let demo = app.buttons["gallery-settings-demo"]
        XCTAssertFalse(demo.exists, "The review screen must not advertise practice tools")
        tapTool(app, "gallery-history")
        XCTAssertTrue(app.navigationBars["Review history"].waitForExistence(timeout: 5))
        XCTAssertFalse(demo.exists, "History must not advertise practice tools")
        app.buttons["Done"].tap()
        tapTool(app, "gallery-settings")
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        let maintainer = app.descendants(matching: .any)["gallery-settings-maintainer"]
        let source = app.descendants(matching: .any)["gallery-settings-source"]
        if !maintainer.waitForExistence(timeout: 5) || !source.waitForExistence(timeout: 5) { app.swipeUp() }
        XCTAssertTrue(maintainer.waitForExistence(timeout: 5))
        XCTAssertEqual(maintainer.label, "Maintainer")
        XCTAssertEqual(maintainer.value as? String, "@Diddian")
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        XCTAssertEqual(source.label, "Source on GitHub")
        if !demo.isHittable { app.swipeDown() }
        XCTAssertTrue(demo.waitForExistence(timeout: 5) && demo.isHittable, "Demo is on the main Settings page")
        XCTAssertFalse(app.buttons["gallery-settings-advanced"].exists)
        XCTAssertFalse(app.buttons["try-best-shot-sample"].exists)
        XCTAssertFalse(app.buttons["try-photo-sample"].exists)
        demo.tap()
        let stage = app.descendants(matching: .any)["review-canvas"]
        XCTAssertTrue(stage.waitForExistence(timeout: 12), "Demo opens the actual review stage without Photos permission")
        XCTAssertTrue(app.buttons["gallery-tools"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["delete"].exists || app.buttons["keep"].exists || app.buttons["rate"].exists || app.buttons["undo"].exists, "Fresh demo has no visible decisions or phantom Return")
        assertNoReviewMenuDuplicates(app)
        let hint = app.staticTexts["demo-gesture-hint"]
        XCTAssertTrue(hint.waitForExistence(timeout: 5), "Guide waits for actual media readiness")
        XCTAssertEqual(hint.label, "Swipe left to queue deletion")
        let queueCue = app.descendants(matching: .any)["demo-queue-cue"].firstMatch
        let keepCue = app.descendants(matching: .any)["demo-keep-cue"].firstMatch
        XCTAssertTrue(queueCue.exists && keepCue.exists)
        XCTAssertEqual(hint.frame.midY, stage.frame.midY, accuracy: 80, "Tutorial is centered on actual media")
        let media = app.descendants(matching: .any)["media"].firstMatch
        XCTAssertTrue(media.waitForExistence(timeout: 5))
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "100%"), object: media)], timeout: 5), .completed)
        media.swipeLeft()
        XCTAssertTrue(hint.waitForExistence(timeout: 5))
        XCTAssertEqual(hint.label, "Swipe right to keep", "Actual committed swipe advances the guide")
        XCTAssertFalse(queueCue.exists, "Completed queue cue retires immediately")
        XCTAssertTrue(keepCue.exists, "Unattempted keep cue remains")
        XCTAssertEqual(queue.value as? String, "1")
        tapTool(app, "demo-guide")
        XCTAssertFalse(hint.exists)
        tapTool(app, "demo-guide")
        XCTAssertEqual(hint.label, "Swipe left to queue deletion", "Guide can replay without touching real decisions")
        XCTAssertTrue(queueCue.exists && keepCue.exists, "Replay restores guidance, not decisions")
        tapTool(app, "queue")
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
        let wide = grid.descendants(matching: .any).matching(identifier: "grid-item")
            .matching(NSPredicate(format: "label == %@", "Photo, Wide landscape")).firstMatch
        XCTAssertTrue(wide.waitForExistence(timeout: 5) && wide.isHittable)
        // A normal photo tap and the native hold are distinct. A tap opens the
        // actual asset, and reselecting Library restores its anchored viewport.
        wide.tap()
        XCTAssertTrue(stage.waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["demo-current-name"].label, "Demo · Wide landscape")
        app.buttons["open-grid"].tap()
        XCTAssertTrue(grid.waitForExistence(timeout: 5) && wide.isHittable)
        wide.press(forDuration: 0.65)
        let blendContext = libraryContextRow(app, "library-context-blend", ["Blend", "Blend photos"])
        let queueContext = libraryContextRow(app, "library-context-queue", ["Queue for deletion"])
        XCTAssertTrue(blendContext.isHittable && queueContext.exists)
        XCTAssertFalse(app.buttons["library-context-open"].exists || app.buttons["library-context-keep"].exists)
        XCTAssertFalse(app.buttons["Open photo"].exists || app.buttons["Keep"].exists)
        retainScreenshot(app, as: "Native Library long-press context preview and actions")
        app.coordinate(withNormalizedOffset: .init(dx: 0.03, dy: 0.035)).tap()
        XCTAssertFalse(blendContext.exists)
        XCTAssertTrue(grid.exists && wide.isHittable)
        XCTAssertEqual(queue.value as? String, "0", "Dismiss native context menu is nonmutating")
        wide.press(forDuration: 0.65)
        libraryContextRow(app, "library-context-information", ["Information"]).tap()
        let metadataName = app.staticTexts["media-details-filename"]
        XCTAssertTrue(app.buttons["media-details-more"].waitForExistence(timeout: 5))
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Wide landscape.jpg"), object: metadataName)], timeout: 5), .completed)
        XCTAssertEqual(queue.value as? String, "0", "Context information opens exactly that asset without decision")
        XCTAssertEqual(app.staticTexts["media-details-dimensions"].label, "960 × 540 px")
        app.buttons["media-details-close"].tap()
        app.buttons["open-grid"].tap()
        XCTAssertTrue(grid.waitForExistence(timeout: 5) && wide.isHittable)
        wide.press(forDuration: 0.65)
        libraryContextRow(app, "library-context-rating", ["Rating"]).tap()
        libraryContextRow(app, "library-context-rating-4", ["4 stars"]).tap()
        XCTAssertTrue(grid.waitForExistence(timeout: 5))
        let filter = app.buttons["gallery-filter"]
        filter.tap()
        let ratedFilter = app.buttons["gallery-filter-rated"]
        (ratedFilter.waitForExistence(timeout: 2) ? ratedFilter : app.buttons["Rated"]).tap()
        XCTAssertEqual(filter.value as? String, "Rated")
        XCTAssertTrue(wide.waitForExistence(timeout: 5) && wide.isHittable, "Native context rating adds that exact sample to the rated projection")
        XCTAssertEqual(queue.value as? String, "0")
        filter.tap()
        let allFilter = app.buttons["gallery-filter-all"]
        (allFilter.waitForExistence(timeout: 2) ? allFilter : app.buttons["All Items"]).tap()
        XCTAssertTrue(wide.waitForExistence(timeout: 5) && wide.isHittable)
        wide.press(forDuration: 0.65)
        libraryContextRow(app, "library-context-queue", ["Queue for deletion", "Queue", "Delete"]).tap()
        XCTAssertEqual(queue.value as? String, "1")
        tapTool(app, "queue")
        XCTAssertTrue(app.staticTexts["Wide landscape"].waitForExistence(timeout: 5))
        let contextReturns = app.buttons.matching(NSPredicate(format: "label == %@", "Return"))
        XCTAssertEqual(contextReturns.count, 1)
        contextReturns.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Nothing queued"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        XCTAssertEqual(queue.value as? String, "0")
        // Real selected-only rotation: cancellation retains the sample and selection;
        // explicit confirmation changes precisely the selected synthetic pixels.
        tapTool(app, "library-bulk-rotate")
        XCTAssertTrue(app.buttons["cancel-library-selection"].waitForExistence(timeout: 5))
        XCTAssertTrue(wide.isHittable)
        wide.tap()
        XCTAssertTrue(wide.isSelected)
        assertBulkDock(app, primaryID: "bulk-rotate", count: "1 selected")
        tapBulkTool(app, "bulk-rotate")
        let rotateConfirm = app.buttons["Rotate 1 demo samples"]
        XCTAssertTrue(rotateConfirm.waitForExistence(timeout: 5))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(wide.isSelected && app.buttons["cancel-library-selection"].exists)
        tapBulkTool(app, "bulk-rotate")
        XCTAssertTrue(rotateConfirm.waitForExistence(timeout: 5))
        rotateConfirm.tap()
        let rotateReceipt = app.alerts["Demo"]
        XCTAssertTrue(rotateReceipt.waitForExistence(timeout: 12))
        XCTAssertTrue(rotateReceipt.staticTexts["1 of 1 demo samples rotated. Your Photos library is unchanged."].exists)
        rotateReceipt.buttons["OK"].tap()
        XCTAssertTrue(app.buttons["Select"].waitForExistence(timeout: 5))
        XCTAssertEqual(queue.value as? String, "0")
        wide.tap()
        openInformation(app)
        XCTAssertEqual(app.staticTexts["media-details-filename"].label, "Wide landscape.jpg")
        XCTAssertEqual(app.staticTexts["media-details-dimensions"].label, "540 × 960 px", "Exactly the selected sample really rotated")
        app.buttons["media-details-close"].tap()
        app.buttons["open-grid"].tap()
        let untouched = grid.descendants(matching: .any).matching(identifier: "grid-item")
            .matching(NSPredicate(format: "label == %@", "Photo, Tall portrait")).firstMatch
        XCTAssertTrue(untouched.waitForExistence(timeout: 5) && untouched.isHittable)
        untouched.tap()
        openInformation(app)
        XCTAssertEqual(app.staticTexts["media-details-filename"].label, "Tall portrait.jpg")
        XCTAssertEqual(app.staticTexts["media-details-dimensions"].label, "680 × 900 px", "Unselected sample pixels remain unchanged")
        app.buttons["media-details-close"].tap()
        app.buttons["open-grid"].tap()
        XCTAssertTrue(grid.waitForExistence(timeout: 5))
        XCTAssertFalse(XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow Full Access"].exists)
        XCTAssertEqual(queue.value as? String, "0")
        app.buttons["Select"].tap()
        let portrait = grid.descendants(matching: .any).matching(identifier: "grid-item")
            .matching(NSPredicate(format: "label == %@", "Photo, Tall portrait")).firstMatch
        XCTAssertTrue(portrait.waitForExistence(timeout: 5) && portrait.isHittable)
        portrait.tap()
        let showSelected = app.buttons["show-selected"]
        XCTAssertTrue(showSelected.waitForExistence(timeout: 5) && showSelected.isEnabled)
        XCTAssertEqual(showSelected.value as? String, "1 selected")
        showSelected.tap()
        XCTAssertEqual(grid.descendants(matching: .any).matching(identifier: "grid-item").count, 1)
        XCTAssertTrue(portrait.exists && portrait.isSelected)
        XCTAssertEqual(grid.value as? String, "1 columns")
        XCTAssertEqual(portrait.frame.width, grid.frame.width, accuracy: 3)
        assertBulkDock(app, primaryID: "bulk-delete", count: "1 selected")
        let bulkDelete = app.buttons["bulk-delete"]
        XCTAssertTrue(bulkDelete.exists && bulkDelete.isEnabled && bulkDelete.isHittable)
        bulkDelete.tap()
        XCTAssertTrue(app.buttons["Select"].waitForExistence(timeout: 5))
        XCTAssertEqual(queue.value as? String, "1", "Real red batch action queues the exact selected demo asset")
        tapTool(app, "queue")
        XCTAssertTrue(app.staticTexts["Tall portrait"].waitForExistence(timeout: 5))
        let returns = app.buttons.matching(NSPredicate(format: "label == %@", "Return"))
        XCTAssertEqual(returns.count, 1)
        returns.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Nothing queued"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        XCTAssertEqual(queue.value as? String, "0", "Return restores the one actual selected demo asset without Photos")
        let shot = grid.descendants(matching: .any).matching(identifier: "grid-item").matching(NSPredicate(format: "label == %@", "Photo, Burst 1")).firstMatch
        for _ in 0..<4 where !shot.isHittable { grid.swipeUp() }
        XCTAssertTrue(shot.waitForExistence(timeout: 5) && shot.isHittable)
        shot.tap()
        XCTAssertTrue(stage.waitForExistence(timeout: 5))
        tapTool(app, "open-best-shot")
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
        tapTool(app, "gallery-settings")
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
        let queue = app.buttons["gallery-tools"]
        let liveStage = app.descendants(matching: .any)["review-canvas"]
        XCTAssertTrue(liveStage.waitForExistence(timeout: 5))
        openInformation(app)
        let filename = app.staticTexts["media-details-filename"]
        let date = app.staticTexts["media-details-created"]
        XCTAssertTrue(filename.waitForExistence(timeout: 5) && date.exists)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@ AND label != %@", "Photo", "Video"), object: filename)], timeout: 5), .completed)
        let identity = [filename.label, date.label]
        app.buttons["media-details-close"].tap()
        tapTool(app, "gallery-settings")
        XCTAssertFalse(app.buttons["gallery-settings-advanced"].exists)
        app.buttons["gallery-settings-demo"].tap()
        let demoView = app.descendants(matching: .any)["demo-gallery"].firstMatch
        XCTAssertTrue(demoView.waitForExistence(timeout: 12))
        let card = app.descendants(matching: .any)["media"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 12))
        assertFloatingReview(app, expectsRemaining: true)

        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "100%"), object: card)], timeout: 5), .completed)
        XCTAssertEqual(queue.value as? String, "0")
        let activeCarousel = app.descendants(matching: .any)["review-carousel"].firstMatch
        let discarded = activeCarousel.buttons.matching(identifier: "review-carousel-item")
            .matching(NSPredicate(format: "label == %@", "Photo, Evening landscape")).firstMatch
        XCTAssertTrue(discarded.waitForExistence(timeout: 5) && discarded.isSelected)
        card.swipeLeft()
        XCTAssertEqual(queue.value as? String, "1")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: discarded)], timeout: 5), .completed, "Active Review removes the queued thumbnail from its actual route window")
        card.swipeRight()
        XCTAssertEqual(queue.value as? String, "1")
        XCTAssertFalse(app.descendants(matching: .any)["demo-queue-cue"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["demo-keep-cue"].exists, "Both one-time swipe hints retire")
        let zoomHint = app.staticTexts["demo-gesture-hint"]
        XCTAssertTrue(zoomHint.waitForExistence(timeout: 5))
        XCTAssertEqual(zoomHint.label, "Pinch to zoom the media")
        app.buttons["undo"].tap()
        XCTAssertEqual(queue.value as? String, "1")
        // Normal review cannot browse backwards into the already queued first photo.
        card.coordinate(withNormalizedOffset: .init(dx: 0.1, dy: 0.5)).tap()
        XCTAssertEqual(app.staticTexts["demo-current-name"].label, "Demo · Landscape before edit")
        openInformation(app)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Landscape before edit.jpg"), object: filename)], timeout: 5), .completed)
        app.buttons["media-details-close"].tap()
        card.coordinate(withNormalizedOffset: .init(dx: 0.9, dy: 0.5)).tap()
        openInformation(app)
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
        openInformation(app)
        XCTAssertTrue(dimensions.waitForExistence(timeout: 5))
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Landscape before edit.jpg"), object: filename)], timeout: 5), .completed)
        XCTAssertEqual(dimensions.label, "900 × 680 px")
        app.buttons["media-details-close"].tap()
        tapTool(app, "transform-media-copy")
        openInformation(app)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "680 × 900 px"), object: dimensions)], timeout: 8), .completed, "Demo Rotate changes its own actual poster")
        app.buttons["media-details-close"].tap()

        // Actual crop Cancel preserves dimensions; Save produces a changed local image.
        let cropFrame = app.descendants(matching: .any)["crop-frame"]
        tapTool(app, "crop")
        XCTAssertTrue(cropFrame.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["open-grid"].exists)
        app.buttons["crop-template"].tap()
        app.buttons["cancel-crop"].tap()
        XCTAssertTrue(app.buttons["gallery-tools"].waitForExistence(timeout: 5))
        openInformation(app)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "680 × 900 px"), object: dimensions)], timeout: 5), .completed)
        app.buttons["media-details-close"].tap()
        tapTool(app, "crop")
        XCTAssertTrue(cropFrame.waitForExistence(timeout: 5))
        app.buttons["crop-template"].tap()
        app.buttons["save-crop"].tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: cropFrame)], timeout: 8), .completed)
        openInformation(app)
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
        let visible = tiles.allElementsBoundByIndex.filter { $0.isHittable && grid.frame.contains($0.frame) }
        let sorted = visible.sorted { abs($0.frame.midY - $1.frame.midY) < 3 ? $0.frame.midX < $1.frame.midX : $0.frame.midY < $1.frame.midY }
        let first = try XCTUnwrap(sorted.first)
        let row1 = sorted.filter { abs($0.frame.midY - first.frame.midY) < 3 }
        let secondY = try XCTUnwrap(sorted.first { $0.frame.midY > first.frame.midY + 3 }?.frame.midY)
        let row2 = sorted.filter { abs($0.frame.midY - secondY) < 3 }
        XCTAssertGreaterThanOrEqual(row1.count, 3); XCTAssertGreaterThanOrEqual(row2.count, 3)
        let corner = row2[2]
        first.coordinate(withNormalizedOffset: .init(dx: 0.15, dy: 0.72)).press(forDuration: 0.05,
            thenDragTo: corner.coordinate(withNormalizedOffset: .init(dx: 0.85, dy: 0.35)))
        for tile in Array(row1.prefix(3)) + Array(row2.prefix(3)) { XCTAssertTrue(tile.isSelected, "Demo rectangle includes off-trail corners") }
        XCTAssertEqual(app.buttons["show-selected"].value as? String, "6 selected")
        app.buttons["cancel-library-selection"].tap()
        XCTAssertTrue(app.buttons["Select"].waitForExistence(timeout: 5))
        XCTAssertEqual(queue.value as? String, "1", "Cancelling selection does not commit a decision")

        app.buttons["Back to review"].tap()
        XCTAssertFalse(app.staticTexts["demo-optional-slide-hint"].exists,
                       "The ordinary Review no longer advertises a nonexistent traffic slide")
        let demoName = app.staticTexts["demo-current-name"]
        let beforeSlideName = demoName.label
        tapTool(app, "rate")
        XCTAssertTrue(app.sliders["rating"].waitForExistence(timeout: 5))
        openInformation(app)
        let panel = app.descendants(matching: .any)["media-details-panel"].firstMatch
        let closeInfo = app.buttons["media-details-close"], moreInfo = app.buttons["media-details-more"]
        XCTAssertTrue(panel.waitForExistence(timeout: 5) && moreInfo.isHittable && closeInfo.isHittable)
        closeInfo.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5)).press(forDuration: 0.12,
            thenDragTo: moreInfo.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5)))
        XCTAssertTrue(app.scrollViews["media-details"].waitForExistence(timeout: 5), "Actual contextual action slide commits More only")
        app.buttons["media-details-close"].tap()
        XCTAssertFalse(panel.exists)
        swipeDecision(app, keep: true)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", beforeSlideName), object: demoName)], timeout: 8), .completed, "Actual Keep swipe advances the sample")
        XCTAssertEqual(queue.value as? String, "1")
        XCTAssertTrue(app.buttons["undo"].waitForExistence(timeout: 5))
        app.buttons["undo"].tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", beforeSlideName), object: demoName)], timeout: 5), .completed)
        app.buttons["open-grid"].tap()
        XCTAssertTrue(grid.waitForExistence(timeout: 5))

        // Gallery inspection can open already queued media; a decision returns to Gallery.
        let queuedPhoto = tiles.matching(NSPredicate(format: "label == %@", "Photo, Evening landscape")).firstMatch
        for _ in 0..<4 where !queuedPhoto.isHittable { grid.swipeDown() }
        XCTAssertTrue(queuedPhoto.waitForExistence(timeout: 5) && queuedPhoto.isHittable)
        queuedPhoto.tap()
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(discarded.waitForExistence(timeout: 5) && discarded.isSelected, "Library's carousel still exposes the same queued actual asset")
        openInformation(app)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Evening landscape.jpg"), object: filename)], timeout: 5), .completed)
        app.buttons["media-details-close"].tap()
        swipeDecision(app, keep: false)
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
        tapTool(app, "crop")
        let videoMode = app.buttons["video-crop-ratio-mode"]
        XCTAssertTrue(videoMode.waitForExistence(timeout: 10))
        waitUntilEnabled(videoMode)
        videoMode.tap()
        app.buttons["cancel-media-copy"].tap()
        XCTAssertTrue(playback.waitForExistence(timeout: 8))
        XCTAssertEqual(queue.value as? String, "1")
        app.buttons["open-grid"].tap()
        XCTAssertTrue(grid.waitForExistence(timeout: 5))
        tapTool(app, "open-fade-comparison")
        let pickerHint = app.staticTexts["demo-gesture-hint"]
        XCTAssertTrue(pickerHint.waitForExistence(timeout: 5))
        XCTAssertEqual(pickerHint.label, "Choose photo A")
        let photos = grid.descendants(matching: .any).matching(identifier: "grid-item")
        let a = photos.matching(NSPredicate(format: "label == %@", "Photo, Landscape before edit")).firstMatch
        let b = photos.matching(NSPredicate(format: "label == %@", "Photo, Landscape after edit")).firstMatch
        for _ in 0..<4 where !a.isHittable || !b.isHittable { grid.swipeDown() }
        XCTAssertTrue(a.waitForExistence(timeout: 5) && a.isHittable && b.waitForExistence(timeout: 5) && b.isHittable)
        a.tap(); XCTAssertEqual(a.value as? String, "Photo A")
        XCTAssertEqual(pickerHint.label, "Choose photo B")
        b.tap(); XCTAssertEqual(b.value as? String, "Photo B")
        XCTAssertEqual(pickerHint.label, "Tap Compare A and B")
        let compare = app.buttons["start-fade-comparison"]
        XCTAssertTrue(compare.waitForExistence(timeout: 5) && compare.isEnabled)
        b.tap()
        XCTAssertEqual(pickerHint.label, "Choose photo B")
        XCTAssertFalse(compare.isEnabled, "Removing second pick disables explicit Compare")
        b.tap(); XCTAssertEqual(b.value as? String, "Photo B")
        XCTAssertEqual(pickerHint.label, "Tap Compare A and B")
        XCTAssertTrue(compare.isEnabled)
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
        // Finish the actual demo queue, then re-review kept media without
        // undoing its historical journal decisions or wrapping endlessly.
        app.buttons["Back to review"].tap()
        let reviewKept = app.buttons["review-kept"]
                let currentName = app.staticTexts["demo-current-name"]
        for _ in 0..<9 where !reviewKept.exists {
            XCTAssertTrue(currentName.exists)
            let oldName = currentName.label
            swipeDecision(app, keep: true)
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", oldName), object: currentName)], timeout: 5), .completed)
        }
        XCTAssertTrue(reviewKept.waitForExistence(timeout: 5))
        XCTAssertEqual(queue.value as? String, "1")
        reviewKept.tap()
        let progress = app.staticTexts["kept-review-progress"]
        XCTAssertTrue(progress.waitForExistence(timeout: 5))
        XCTAssertEqual(progress.label, "1 of 8")
        let undo = app.buttons["undo"]
        XCTAssertFalse(undo.exists, "First kept item has no previous position and no phantom Return")
        let firstKeptName = currentName.label
        let keptCarousel = app.descendants(matching: .any)["review-carousel"].firstMatch
        let firstKeptThumbnail = keptCarousel.buttons.matching(identifier: "review-carousel-item").matching(NSPredicate(format: "selected == true")).firstMatch
        XCTAssertTrue(firstKeptThumbnail.waitForExistence(timeout: 5))
        let firstKeptLabel = firstKeptThumbnail.label
        swipeDecision(app, keep: true)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "2 of 8"), object: progress)], timeout: 5), .completed)
        XCTAssertTrue(keptCarousel.buttons.matching(identifier: "review-carousel-item")
            .matching(NSPredicate(format: "label == %@ AND selected == false", firstKeptLabel)).firstMatch.exists,
            "Keeping again advances but does not remove a retained thumbnail from the finite re-review")
        XCTAssertTrue(undo.isEnabled)
        let secondKeptName = currentName.label
        XCTAssertNotEqual(secondKeptName, firstKeptName)
        undo.tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", firstKeptName), object: currentName)], timeout: 5), .completed)
        XCTAssertEqual(progress.label, "1 of 8", "Return moves to exact previous kept photo without changing history")
        swipeDecision(app, keep: true)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", secondKeptName), object: currentName)], timeout: 5), .completed)
        app.buttons["open-grid"].tap()
        XCTAssertTrue(grid.waitForExistence(timeout: 5))
        app.buttons["Back to review"].tap()
        XCTAssertTrue(reviewKept.waitForExistence(timeout: 5))
        XCTAssertEqual(reviewKept.label, "Continue kept review")
        reviewKept.tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", secondKeptName), object: currentName)], timeout: 5), .completed)
        XCTAssertEqual(progress.label, "2 of 8")
        for _ in 0..<8 where progress.exists {
            let oldName = currentName.label
            swipeDecision(app, keep: true)
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", oldName), object: currentName)], timeout: 5), .completed)
        }
        XCTAssertTrue(reviewKept.waitForExistence(timeout: 5), "Kept pass ends instead of wrapping")
        XCTAssertEqual(queue.value as? String, "1", "Reviewing kept photos does not queue or undo a historical decision")
        tapTool(app, "gallery-settings")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: demoView)], timeout: 8), .completed)
        XCTAssertTrue(queue.waitForExistence(timeout: 5))
        XCTAssertEqual(queue.value as? String, count)
        openInformation(app)
        XCTAssertTrue(filename.waitForExistence(timeout: 5) && date.exists)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", identity[0]), object: filename)], timeout: 5), .completed)
        XCTAssertEqual([filename.label, date.label], identity, "Exit restores the exact original live review item")
        app.buttons["media-details-close"].tap()
        // Separately exercise genuine Review Return on this disposable Photos
        // fixture *after* Demo's no-write proof has been captured on dismissal.
        let liveUndo = app.buttons["undo"]
        swipeDecision(app, keep: true); waitUntilEnabled(liveUndo)
        let advancedIdentity = try currentSyntheticMedia(in: app)
        XCTAssertNotEqual(advancedIdentity, identity, "Real Keep moves forward")
        liveUndo.tap()
        openInformation(app)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", identity[0]), object: filename)], timeout: 10), .completed)
        XCTAssertEqual([filename.label, date.label], identity, "Real Review Return restores the exact previous decided source")
        app.buttons["media-details-close"].tap()
        XCTAssertEqual(queue.value as? String, count)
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
        XCTAssertTrue(app.buttons["gallery-tools"].waitForExistence(timeout: 5))
        let canvas = app.descendants(matching: .any)["review-canvas"]
        let queue = app.buttons["gallery-tools"]
        let dockIDs = ["open-grid", "gallery-tools"]
        let dockBefore = dockIDs.map { app.buttons[$0].frame }
        let canvasBefore = canvas.frame
        let queueBefore = queue.value as? String
        tapTool(app, "transform-media-copy")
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
        let queueCount = app.buttons["gallery-tools"].value as? String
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
        XCTAssertTrue((app.buttons["show-selected"].value as? String) == (hasThird ? "3 selected" : "2 selected"))
        if ProcessInfo.processInfo.environment["SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS"] == "1" {
            let complete = tiles.allElementsBoundByIndex.filter { $0.isHittable && $0.frame.midY >= first.frame.midY - 3 }
            let firstRow = complete.filter { abs($0.frame.midY-first.frame.midY) < 3 }.sorted { $0.frame.minX < $1.frame.minX }
            let nextY = try XCTUnwrap(complete.map { $0.frame.midY }.filter { $0 > first.frame.midY + 3 }.min())
            let nextRow = complete.filter { abs($0.frame.midY-nextY) < 3 }.sorted { $0.frame.minX < $1.frame.minX }
            XCTAssertGreaterThanOrEqual(firstRow.count, 3); XCTAssertGreaterThanOrEqual(nextRow.count, 3)
            let lastCell = nextRow[2]
            XCTAssertTrue(lastCell.isHittable)
            let sweepStart = first.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.72))
            let sweepEnd = lastCell.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.35))
            sweepStart.press(forDuration: 0.05, thenDragTo: sweepEnd)
            for tile in Array(firstRow.prefix(3)) + Array(nextRow.prefix(3)) {
                XCTAssertTrue(tile.isSelected, "Rectangle must include off-trail corners as well as touched cells")
            }
            XCTAssertTrue((app.buttons["show-selected"].value as? String) == "6 selected")
        }
        app.buttons["cancel-library-selection"].tap()
        XCTAssertTrue(app.buttons["Select"].exists)
        if ProcessInfo.processInfo.environment["SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS"] == "1" {
            // A new selection session must not inherit cancelled ticks, and a
            // subsequent committed tap must never be removed by stale teardown.
            app.buttons["Select"].tap()
            XCTAssertEqual(app.buttons["show-selected"].value as? String, "0 selected")
            last.tap()
            XCTAssertTrue(last.isSelected)
            XCTAssertFalse(first.isSelected)
            XCTAssertEqual(app.buttons["show-selected"].value as? String, "1 selected")
            inspectTool(app, "bulk-keep")
            app.buttons["cancel-library-selection"].tap()
            app.buttons["Back to review"].tap()
            XCTAssertTrue(open.waitForExistence(timeout: 5))
            XCTAssertEqual(app.buttons["gallery-tools"].value as? String, queueCount)
            open.tap()
            XCTAssertTrue(app.buttons["Select"].exists)
            app.buttons["Select"].tap()
            XCTAssertEqual(app.buttons["show-selected"].value as? String, "0 selected")
            app.buttons["cancel-library-selection"].tap()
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
        XCTAssertTrue((app.buttons["show-selected"].value as? String) == "1 selected")
        let first = selected.frame
        let diagonal = CGVector(dx: min(45, first.width * 0.3), dy: -first.height * 1.65)
        origin.withOffset(CGVector(dx: first.midX, dy: first.midY)).press(
            forDuration: 0.03,
            thenDragTo: origin.withOffset(CGVector(dx: first.midX + diagonal.dx, dy: first.midY + diagonal.dy))
        )
        XCTAssertTrue((app.buttons["show-selected"].value as? String) == "1 selected", "Starting on a selected tile must not grow the rectangle")
        let current = tiles.allElementsBoundByIndex.filter { $0.isHittable && grid.frame.contains($0.frame) }
        let currentLabels = Set(current.map(\.label))
        XCTAssertFalse(currentLabels.isSubset(of: initialLabels), "The selected-tile drag must reveal new rows")
        let unselected = try XCTUnwrap(current.last(where: { !$0.isSelected }))
        let start = unselected.frame
        origin.withOffset(CGVector(dx: start.midX, dy: start.midY)).press(
            forDuration: 0.03,
            thenDragTo: origin.withOffset(CGVector(dx: start.midX, dy: start.midY - start.height * 1.5))
        )
        XCTAssertTrue((app.buttons["show-selected"].value as? String) == "1 selected", "A second flick from an unselected tile must also scroll")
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
        XCTAssertTrue((app.buttons["show-selected"].value as? String) == "1 selected", "A thumb-angle scroll must not add selection")
        let final = tiles.allElementsBoundByIndex.filter { $0.isHittable && grid.frame.contains($0.frame) }
        XCTAssertFalse(Set(final.map(\.label)).isSubset(of: afterLabels), "The thumb-angle drag must keep scrolling")
        app.buttons["cancel-library-selection"].tap()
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
        tapTool(app, "crop")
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
        inspectTool(app, "crop")
        XCTAssertFalse(app.alerts.firstMatch.exists)
        retainScreenshot(app, as: "Photo Crop: returned inline after confirmed Save")
        let identity = try currentSyntheticMedia(in: app)
        let grid = app.scrollViews["photo-grid"]
        let queueCount = app.buttons["gallery-tools"].value as? String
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
        XCTAssertEqual(app.buttons["gallery-tools"].value as? String, queueCount)
        try openGalleryFromReviewTools(app)
        XCTAssertTrue(grid.waitForExistence(timeout: 5))
        retainScreenshot(app, as: "Gallery reached by explicit right-side tool")
        let sameStill = grid.descendants(matching: .any).matching(identifier: "grid-item")
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Photo,")).firstMatch
        XCTAssertTrue(sameStill.waitForExistence(timeout: 5))
        sameStill.tap()
        XCTAssertEqual(try currentSyntheticMedia(in: app), identity, "Gallery preserves the photo anchor")
        XCTAssertEqual(app.buttons["gallery-tools"].value as? String, queueCount)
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
        tapTool(app, "crop")
        XCTAssertTrue(app.descendants(matching: .any)["crop-frame"].waitForExistence(timeout: 10))
        return identity
    }

    @MainActor
    private func countCropHistory(in app: XCUIApplication) -> Int {
        tapTool(app, "gallery-history")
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
        let blankQueueCount = app.buttons["gallery-tools"].value as? String
        XCTAssertFalse(app.buttons["delete"].exists || app.buttons["keep"].exists)
        inspectTool(app, "rate", enabled: false)
        let blankMedia = app.descendants(matching: .any)["media"]
        blankMedia.swipeLeft()
        blankMedia.swipeRight()
        XCTAssertTrue(blankRelease.exists)
        XCTAssertEqual(app.buttons["gallery-tools"].value as? String, blankQueueCount)
        retainScreenshot(app, as: "Blank video: review decisions unavailable")
        blankRelease.tap()
        let release = app.buttons["qa-release-synthetic-video"]
        XCTAssertTrue(release.waitForExistence(timeout: 10), "A fixture video thumbnail must actually be visible before measurement")
        inspectTool(app, "rate")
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
        let queueCount = app.buttons["gallery-tools"].value as? String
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
        XCTAssertEqual(app.buttons["gallery-tools"].value as? String, queueCount)
        try openGalleryFromReviewTools(app)
        XCTAssertTrue(gallery.waitForExistence(timeout: 5))
        retainScreenshot(app, as: "Video Gallery reached by explicit right-side tool")
        let sameVideo = gallery.descendants(matching: .any).matching(identifier: "grid-item")
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Video,")).firstMatch
        XCTAssertTrue(sameVideo.waitForExistence(timeout: 5))
        sameVideo.tap()
        XCTAssertEqual(try currentSyntheticMedia(in: app), identity)
        XCTAssertEqual(app.buttons["gallery-tools"].value as? String, queueCount)
    }

    @MainActor
    func testVideoCropModeAndTemplateStayIndependent() throws {
        try requireDisposablePhotosFixture()
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        openSyntheticVideo(in: app)
        let identity = try currentSyntheticMedia(in: app)
        let queueCount = app.buttons["gallery-tools"].value as? String
        let canvas = app.descendants(matching: .any)["review-canvas"]
        let originalFrame = canvas.frame
        tapTool(app, "crop")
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
        XCTAssertEqual(app.buttons["gallery-tools"].value as? String, queueCount)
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
        let queueCount = app.buttons["gallery-tools"].value as? String
        tapTool(app, "transform-media-copy")
        let receipt = app.descendants(matching: .any)["media-transform-receipt"]
        XCTAssertTrue(receipt.waitForExistence(timeout: 20), "Durable fixture reserved before dispatch but did not call Photos")
        inspectTool(app, "transform-media-copy", enabled: false)
        inspectTool(app, "crop", enabled: false)
        XCTAssertFalse(app.descendants(matching: .any)["media-copy-saved"].exists)
        retainScreenshot(app, as: "Transform receipt held: copy cannot repeat")
        app.terminate()

        // Real app relaunch without injection. Receipt must still block the source.
        let relaunched = XCUIApplication()
        relaunched.launch()
        openSyntheticVideo(in: relaunched)
        XCTAssertEqual(try currentSyntheticMedia(in: relaunched), identity)
        XCTAssertTrue(relaunched.descendants(matching: .any)["media-transform-receipt"].waitForExistence(timeout: 5))
        inspectTool(relaunched, "transform-media-copy", enabled: false)
        inspectTool(relaunched, "crop", enabled: false)
        XCTAssertEqual(relaunched.buttons["gallery-tools"].value as? String, queueCount)
        relaunched.buttons["media-transform-no-copy-found"].tap()
        XCTAssertFalse(relaunched.descendants(matching: .any)["media-transform-receipt"].exists)
        XCTAssertEqual(relaunched.descendants(matching: .any)["review-canvas"].value as? String, "Original orientation")
        inspectTool(relaunched, "transform-media-copy")
        XCTAssertFalse(relaunched.descendants(matching: .any)["media-copy-saved"].exists)
        relaunched.terminate()

        let again = XCUIApplication()
        again.launch()
        openSyntheticVideo(in: again)
        XCTAssertEqual(try currentSyntheticMedia(in: again), identity)
        XCTAssertFalse(again.descendants(matching: .any)["media-transform-receipt"].exists)
        inspectTool(again, "transform-media-copy")
        XCTAssertEqual(again.buttons["gallery-tools"].value as? String, queueCount)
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
        let queueCount = app.buttons["gallery-tools"].value as? String
        tapTool(app, "transform-media-copy")
        let retry = app.buttons["media-rotation-retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 10), "Injected pre-import failure must offer exact rotation retry")
        retainScreenshot(app, as: "Failed first video rotation: source-owned retry")

        app.buttons["open-grid"].tap()
        let grid = app.scrollViews["photo-grid"]
        let tiles = grid.descendants(matching: .any).matching(identifier: "grid-item")
        let photo = tiles.matching(NSPredicate(format: "label BEGINSWITH %@", "Photo,")).firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 5))
        photo.tap()
        XCTAssertFalse(retry.exists, "Another asset must never offer the failed video's retry")
        tapTool(app, "transform-media-copy")
        let stop = app.buttons["media-copy-stop"]
        XCTAssertTrue(stop.waitForExistence(timeout: 10), "Second asset is held, never imported")
        stop.tap()
        XCTAssertTrue(app.descendants(matching: .any)["media-copy-stopped"].waitForExistence(timeout: 5))

        app.buttons["open-grid"].tap()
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
        XCTAssertEqual(app.buttons["gallery-tools"].value as? String, queueCount)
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
        tapTool(app, "transform-media-copy")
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
        tapTool(app, "crop")
        let previewRetry = app.buttons["retry-video-crop-preview"]
        XCTAssertTrue(previewRetry.waitForExistence(timeout: 10), "The deterministic first preview failure must be recoverable in the same canvas")
        app.buttons["cancel-media-copy"].tap()
        XCTAssertFalse(previewRetry.exists, "Cancel cannot leave an error attached to the review card")
        tapTool(app, "crop")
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
        XCTAssertTrue(app.buttons["gallery-tools"].waitForExistence(timeout: 10))
        XCTAssertFalse(undo.exists, "An empty reversible history has no phantom Return")
        XCTAssertFalse(app.buttons["return-last-review"].exists)
        let original = try currentSyntheticMedia(in: app)
        swipeDecision(app, keep: true)
        waitUntilEnabled(undo)
        XCTAssertNotEqual(try currentSyntheticMedia(in: app), original, "Keep advances to another exact synthetic source")
        XCTAssertEqual(undo.label, "Return last item")
        undo.tap()
        let returned = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !undo.exists }, object: undo)
        XCTAssertEqual(XCTWaiter.wait(for: [returned], timeout: 10), .completed,
                       "Returning the only candidate must remove Return again")
        XCTAssertFalse(app.alerts.firstMatch.exists)
        XCTAssertEqual(try currentSyntheticMedia(in: app), original, "Return after Keep selects exact original source, not first undecided item")
        tapTool(app, "gallery-history")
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
        let queue = app.buttons["gallery-tools"]
        XCTAssertTrue(queue.waitForExistence(timeout: 10))
        XCTAssertEqual(queue.value as? String, "1")
        tapTool(app, "queue")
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
        let queue = app.buttons["gallery-tools"]
        XCTAssertTrue(queue.waitForExistence(timeout: 10))
        if skip.exists { skip.tap() }
        XCTAssertEqual(queue.value as? String, "1")
        tapTool(app, "queue")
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
        tapTool(app, "gallery-history")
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
        if !panel.exists { openInformation(app) }
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
        let less = app.buttons["media-details-less"]
        if less.exists { less.tap() }
        let filename = app.staticTexts["media-details-filename"]
        let created = app.staticTexts["media-details-created"]
        XCTAssertTrue(filename.waitForExistence(timeout: 5))
        XCTAssertTrue(created.waitForExistence(timeout: 5))
        let identity = [filename.label, created.label]
        XCTAssertTrue(identity.allSatisfy { !$0.isEmpty }, "Fixture requires stable file and date identity, not only pixel dimensions")
        app.buttons["media-details-close"].tap()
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
        let queue = app.buttons["gallery-tools"]
        XCTAssertEqual(queue.value as? String, "0")
        XCTAssertFalse(app.buttons["skip-swipe-coach"].exists, "Live review never intercepts actions with practice")
        XCTAssertFalse(app.descendants(matching: .any)["review-coach"].exists)
        XCTAssertFalse(app.buttons["previous-photo"].exists, "Previous uses the left screen edge")
        media.pinch(withScale: 2, velocity: 1)
        inspectTool(app, "reset-review-zoom")
        XCTAssertEqual(queue.value as? String, "0", "A pinch is never a review decision")
        media.swipeLeft()
        inspectTool(app, "reset-review-zoom")
        XCTAssertEqual(queue.value as? String, "0", "A zoomed gesture cannot queue a photo")
        tapTool(app, "reset-review-zoom")
        XCTAssertEqual(media.value as? String, "100%")
        XCTAssertGreaterThan(media.frame.width / app.frame.width, 0.94, "Review stage must be almost edge-to-edge")
        for identifier in ["open-grid", "gallery-tools"] {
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
        tapTool(app, "rate")
        XCTAssertTrue(rating.waitForExistence(timeout: 5))
        rating.adjust(toNormalizedSliderPosition: 0.8)
        XCTAssertEqual(rating.value as? String, "4 out of 5")

        openInformation(app)
        let resolution = app.staticTexts["media-details-dimensions"]
        XCTAssertTrue(resolution.waitForExistence(timeout: 5))
        XCTAssertFalse(rating.exists)
        app.buttons["media-details-close"].tap()
        XCTAssertFalse(rating.exists)
        tapTool(app, "rate")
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
        tapTool(app, "rate")
        XCTAssertTrue(rating.waitForExistence(timeout: 5))
        XCTAssertEqual(rating.value as? String, "4 out of 5")

        XCTAssertTrue(queue.waitForExistence(timeout: 5))
        XCTAssertEqual(queue.value as? String, "0")

        media.swipeLeft()
        expectation(for: NSPredicate(format: "value == %@", "1"), evaluatedWith: queue)
        waitForExpectations(timeout: 5)
        tapTool(app, "queue")
        XCTAssertTrue(app.buttons["Review deletion of 1"].waitForExistence(timeout: 5))
        let queueReturn = app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != %@", "Return", "undo"))
        XCTAssertEqual(queueReturn.count, 1)
        queueReturn.firstMatch.tap()
        app.buttons["Done"].tap()
        XCTAssertEqual(queue.value as? String, "0")

        media.swipeRight()
        expectation(for: enabled, evaluatedWith: undo)
        waitForExpectations(timeout: 5)
        tapTool(app, "gallery-history")
        XCTAssertTrue(app.staticTexts["Kept"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Returned to review"].exists)

        app.buttons["Done"].tap()
        inspectTool(app, "transform-media-copy")
        let canvas = app.descendants(matching: .any)["review-canvas"]
        XCTAssertTrue(canvas.exists)
        let normalCanvas = canvas.frame

        let trigger = app.buttons["gallery-tools"]
        let cropAction = toolsItem(app, "crop")
        XCTAssertTrue(cropAction.isEnabled && cropAction.isHittable)
        let rotateAction = openToolRow(app, "transform-media-copy")
        XCTAssertTrue(rotateAction.isEnabled && rotateAction.isHittable)
        XCTAssertGreaterThanOrEqual(cropAction.frame.height, 44)
        XCTAssertGreaterThanOrEqual(rotateAction.frame.height, 44)
        XCTAssertGreaterThanOrEqual(trigger.frame.height, 44)
        XCTAssertFalse(cropAction.frame.intersects(rotateAction.frame))
        dismissTools(app, row: cropAction)
        tapTool(app, "crop")
        let ratio = app.buttons["crop-ratio"]
        XCTAssertTrue(ratio.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.sliders["rating"].exists)
        XCTAssertFalse(media.exists)
        XCTAssertEqual(ratio.value as? String, "Lock ratio")
        XCTAssertFalse(app.buttons["rate-crop"].exists)
        let editCanvas = canvas.frame
        let cropGuide = app.descendants(matching: .any)["crop-frame"].firstMatch
        XCTAssertTrue(cropGuide.waitForExistence(timeout: 5))
        XCTAssertTrue(app.frame.contains(editCanvas) && editCanvas.insetBy(dx: -1, dy: -1).contains(cropGuide.frame), "Dedicated crop editor remains inside its own safe canvas")
        XCTAssertGreaterThanOrEqual(ratio.frame.minY, editCanvas.maxY - 2, "External mode actions never overlap media editing surface")
        XCTAssertFalse(app.buttons["gallery-tools"].isEnabled, "Other ordinary routes cannot interrupt an active crop")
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
        XCTAssertEqual(canvas.frame, editCanvas, "Orientation change stays in the same editor canvas")
        XCTAssertEqual(ratio.value as? String, "Lock ratio")
        XCTAssertEqual(template.value as? String, "2:3")
        XCTAssertEqual(canvas.value as? String, "90 degrees clockwise")
        app.buttons["undo-crop"].tap()
        XCTAssertEqual(canvas.value as? String, "Original orientation")
        XCTAssertEqual(ratio.value as? String, "Lock ratio")
        app.buttons["cancel-crop"].tap()
        XCTAssertTrue(media.waitForExistence(timeout: 5))
        XCTAssertEqual(canvas.frame, normalCanvas, "Exit restores original full-edge Review stage")
        XCTAssertFalse(ratio.exists)
        tapTool(app, "crop")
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
        openInformation(app)
        XCTAssertTrue(resolution.waitForExistence(timeout: 5))
        let sides = resolution.label.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        XCTAssertEqual(sides.count, 2)
        XCTAssertEqual(sides[0] * 4, sides[1] * 5)

        app.buttons["media-details-close"].tap()
        tapTool(app, "gallery-history")
        XCTAssertTrue(app.staticTexts["Cropped"].waitForExistence(timeout: 5))
        let copyLog = app.buttons["copy-diagnostic-log"]
        XCTAssertTrue(copyLog.waitForExistence(timeout: 5))
        copyLog.tap()
        XCTAssertEqual(copyLog.label, "Copied")

        app.buttons["Done"].tap()
        media.press(forDuration: 0.58)
        XCTAssertTrue(app.buttons["media-details-more"].waitForExistence(timeout: 5))
        app.buttons["media-details-close"].tap()
        app.buttons["open-grid"].tap()
        let grid = app.scrollViews["photo-grid"]
        XCTAssertTrue(grid.waitForExistence(timeout: 5))
        let tiles = grid.descendants(matching: .any).matching(identifier: "grid-item")
        XCTAssertGreaterThanOrEqual(tiles.count, 2)
        XCTAssertEqual(grid.value as? String, "5 columns")
        XCTAssertEqual(tiles.firstMatch.frame.width, grid.frame.width / 5, accuracy: 3,
                       "Default Photos-style five-column compact grid")
        let contactSheet = XCTAttachment(screenshot: app.screenshot())
        contactSheet.name = "Darkroom contact sheet"
        contactSheet.lifetime = .keepAlways
        add(contactSheet)
        XCTAssertFalse(app.buttons["keep"].exists)
        tiles.firstMatch.tap()
        XCTAssertTrue(media.waitForExistence(timeout: 5))
        tapTool(app, "rate")
        XCTAssertTrue(rating.waitForExistence(timeout: 5))
        tapTool(app, "crop")
        XCTAssertTrue(ratio.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(rating.exists)
        app.buttons["cancel-crop"].tap()
        XCTAssertTrue(media.waitForExistence(timeout: 5))
        app.buttons["open-grid"].tap()

        app.buttons["Select"].tap()
        tiles.firstMatch.tap()
        tiles.element(boundBy: 1).tap()
        tapBulkTool(app, "bulk-crop")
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
        XCTAssertFalse(app.buttons["bulk-crop"].exists)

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
        tapTool(app, "queue")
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
        XCTAssertTrue(app.buttons["gallery-tools"].exists)
        XCTAssertFalse(app.buttons["delete"].exists || app.buttons["keep"].exists)
        assertNoReviewMenuDuplicates(app)
        XCTAssertTrue(media.exists)
        XCTAssertFalse(app.buttons["undo"].exists, "At the first kept item, Return must not undo the unrelated queued decision")
        XCTAssertEqual(app.buttons["gallery-tools"].value as? String, "1")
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
        let queue = app.buttons["gallery-tools"]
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
            tapTool(app, "gallery-settings")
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
        assertFloatingReview(app, expectsRemaining: true)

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
        XCTAssertEqual(app.buttons["gallery-tools"].value as? String, queue)
        try openGalleryFromReviewTools(app)
        XCTAssertTrue(grid.waitForExistence(timeout: 8))
        let photos = app.descendants(matching: .any).matching(identifier: "grid-item")
            .matching(NSPredicate(format: "label BEGINSWITH 'Photo,'"))
        var fixtureCalendar = Calendar(identifier: .gregorian)
        fixtureCalendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let positiveDate = try XCTUnwrap(fixtureCalendar.date(from: DateComponents(year: 2020, month: 3, day: 12, hour: 12)))
        let negativeDate = try XCTUnwrap(fixtureCalendar.date(from: DateComponents(year: 2020, month: 3, day: 11, hour: 12)))
        let positive = photos.matching(NSPredicate(format: "label == %@", "Photo, \(positiveDate.formatted(date: .abbreviated, time: .omitted))")).firstMatch
        let negative = photos.matching(NSPredicate(format: "label == %@", "Photo, \(negativeDate.formatted(date: .abbreviated, time: .omitted))")).firstMatch
        XCTAssertTrue(positive.waitForExistence(timeout: 10) && positive.isHittable)
        XCTAssertTrue(negative.waitForExistence(timeout: 10) && negative.isHittable)
        positive.tap()
        XCTAssertTrue(stage.waitForExistence(timeout: 8))
        let originalFrame = stage.frame
        tapTool(app, "rate")
        XCTAssertTrue(app.sliders["rating"].waitForExistence(timeout: 5))
        XCTAssertEqual(stage.frame, originalFrame, "Rating must overlay, not resize, the stage")
        openInformation(app)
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
        tapTool(app, "crop")
        let cropGuide = app.descendants(matching: .any)["crop-frame"].firstMatch
        XCTAssertTrue(cropGuide.waitForExistence(timeout: 5))
        let editFrame = stage.frame
        XCTAssertTrue(app.frame.contains(editFrame) && editFrame.insetBy(dx: -1, dy: -1).contains(cropGuide.frame), "Dedicated crop editor is wholly inside its own safe stage")
        let cropMode = app.buttons["crop-ratio"]
        XCTAssertTrue(cropMode.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(cropMode.frame.minY, editFrame.maxY - 2, "External mode actions cannot cover the editing surface")
        cropMode.tap()
        XCTAssertEqual(stage.frame, editFrame, "Crop mode change preserves dedicated edit geometry")
        XCTAssertTrue(!grid.exists || !grid.isHittable, "Underlying Library cannot intercept editing gestures")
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
        XCTAssertEqual(app.buttons["gallery-tools"].value as? String, queue)
        try openGalleryFromReviewTools(app)
        XCTAssertTrue(grid.waitForExistence(timeout: 8))
        XCTAssertTrue(negative.waitForExistence(timeout: 5) && negative.isHittable)
        negative.tap()
        XCTAssertTrue(stage.waitForExistence(timeout: 5))
        let secondFrame = stage.frame
        openInformation(app)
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
        XCTAssertEqual(app.buttons["gallery-tools"].value as? String, queue)
    }

    @MainActor
    private func openGalleryFromReviewTools(_ app: XCUIApplication) throws {
        let dock = app.descendants(matching: .any)["gallery-navigation-dock"]
        let gallery = app.buttons["open-grid"]
        XCTAssertTrue(dock.waitForExistence(timeout: 5))
        XCTAssertTrue(gallery.waitForExistence(timeout: 5) && gallery.isEnabled && gallery.isHittable)
        XCTAssertEqual(app.buttons.matching(identifier: "open-grid").count, 1)
        XCTAssertGreaterThanOrEqual(gallery.frame.width, 44)
        XCTAssertGreaterThanOrEqual(gallery.frame.height, 44)
        let tools = app.buttons["gallery-tools"]
        XCTAssertTrue(tools.isHittable)
        XCTAssertFalse(dock.frame.intersects(tools.frame))
        XCTAssertEqual(dock.frame.midY, tools.frame.midY, accuracy: 3)
        gallery.tap()
    }

    @MainActor
    func testGalleryNavigationDragCommitCancelAndOrdinaryTap() throws {
        try requireDisposablePhotosFixture(); continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS"] = "1"
        app.launch()
        let queue = openReviewForComparisonFollowup(app)
        let originalHeader = assertReviewHeader(app)
        assertFloatingReview(app, expectsRemaining: true)

        retainScreenshot(app, as: "Review large title actual date and live counter")
        try openGalleryFromReviewTools(app)
        let grid = app.scrollViews["photo-grid"]
        XCTAssertTrue(grid.waitForExistence(timeout: 8))
        let libraryTitle = app.staticTexts["gallery-selection-count"]
        XCTAssertTrue(libraryTitle.waitForExistence(timeout: 5))
        XCTAssertEqual(libraryTitle.label, "Library")
        XCTAssertEqual(libraryTitle.frame.minX, originalHeader.1.minX, accuracy: 3)
        XCTAssertEqual(libraryTitle.frame.height, originalHeader.1.height, accuracy: 4)
        let dock = app.descendants(matching: .any)["gallery-navigation-dock"]
        XCTAssertTrue(dock.waitForExistence(timeout: 5))
        let gallery = app.buttons["open-grid"]
        let review = app.buttons["Back to review"]
        XCTAssertEqual(app.buttons.matching(identifier: "open-grid").count, 1)
        XCTAssertEqual(app.buttons.matching(identifier: "Back to review").count, 1)
        XCTAssertEqual(gallery.label, "Library")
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
        XCTAssertEqual(app.buttons["gallery-tools"].value as? String, queue)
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
                grid.swipeDown()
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
        let inspectedHeader = assertReviewHeader(app)
        XCTAssertTrue(app.staticTexts["review-date"].label.contains("2020"), "Exact oldest still's date is from actual fixture metadata")
        XCTAssertFalse(inspectedHeader.0.isEmpty)
        assertFloatingReview(app, expectsRemaining: false)
        let media = app.descendants(matching: .any)["media"].firstMatch
        XCTAssertTrue(!grid.exists || !grid.isHittable, "Retained Library underlay cannot receive touches while asset reviewed")
        let reviewStage = app.descendants(matching: .any)["review-canvas"].firstMatch
        let stageBefore = reviewStage.frame
        let center = media.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.42))
        center.press(forDuration: 0.05, thenDragTo: center.withOffset(.init(dx: 0, dy: 20)))
        XCTAssertTrue(!grid.exists || !grid.isHittable, "Short downward brush cancels rather than navigating")
        center.press(forDuration: 0.06, thenDragTo: center.withOffset(.init(dx: 0, dy: -140)))
        XCTAssertTrue(!grid.exists || !grid.isHittable, "Upward drag must not dismiss Review")
        XCTAssertEqual(app.buttons["gallery-tools"].value as? String, queue)
        XCTAssertEqual(reviewStage.frame, stageBefore)
        media.pinch(withScale: 2, velocity: 1)
        XCTAssertNotEqual(media.value as? String, "100%")
        dismissReviewByDownwardGesture(app)
        XCTAssertTrue(!grid.exists || !grid.isHittable, "Zoomed downward pan never opens Library")
        XCTAssertEqual(app.buttons["gallery-tools"].value as? String, queue)
        media.pinch(withScale: 0.35, velocity: -1)
        XCTAssertEqual(media.value as? String, "100%")
        XCTAssertEqual(try currentSyntheticMedia(in: app).first, "SwipeQA-000.jpg")

        let carousel = app.descendants(matching: .any)["review-carousel"].firstMatch
        let nearby = carousel.buttons.matching(identifier: "review-carousel-item")
        XCTAssertTrue(carousel.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(nearby.count, 2)
        XCTAssertLessThanOrEqual(nearby.count, 15, "Only bounded adjacent actual thumbnails are mounted")
        XCTAssertLessThanOrEqual(carousel.frame.maxY, app.buttons["gallery-tools"].frame.minY + 2)
        let carouselSelected = nearby.matching(NSPredicate(format: "selected == true")).firstMatch
        XCTAssertTrue(carouselSelected.waitForExistence(timeout: 5) && carouselSelected.isSelected)
        XCTAssertEqual(carouselSelected.label, oldestLabel)
        XCTAssertEqual(carouselSelected.value as? String, "Current")
        XCTAssertEqual(nearby.matching(NSPredicate(format: "selected == true")).count, 1)
        let nextDate = try XCTUnwrap(fixtureCalendar.date(byAdding: .day, value: 1, to: oldestDate))
        let nextLabel = "Photo, \(nextDate.formatted(date: .abbreviated, time: .omitted))"
        let nextCell = nearby.matching(NSPredicate(format: "label == %@", nextLabel)).firstMatch
        XCTAssertTrue(nextCell.waitForExistence(timeout: 5) && nextCell.isHittable)
        XCTAssertEqual(nextCell.frame.width, 20, accuracy: 3)
        XCTAssertEqual(carouselSelected.frame.width, 30, accuracy: 3)
        XCTAssertGreaterThanOrEqual(nextCell.frame.height, 44)
        XCTAssertLessThanOrEqual(abs(nextCell.frame.midX - carouselSelected.frame.midX), 30, "Dense carousel uses adjacent compact thumbnails")
        nextCell.tap()
        XCTAssertEqual(try currentSyntheticMedia(in: app).first, "SwipeQA-001.jpg", "Actual adjacent thumbnail opens only its exact asset")
        XCTAssertEqual(app.buttons["gallery-tools"].value as? String, queue)
        XCTAssertTrue(nextCell.isSelected)
        XCTAssertNotEqual(assertReviewHeader(app).0, inspectedHeader.0)
        let previousCell = nearby.matching(NSPredicate(format: "label == %@", oldestLabel)).firstMatch
        XCTAssertTrue(previousCell.waitForExistence(timeout: 5) && previousCell.isHittable)
        previousCell.tap()
        XCTAssertEqual(try currentSyntheticMedia(in: app).first, "SwipeQA-000.jpg")
        XCTAssertEqual(assertReviewHeader(app).0, inspectedHeader.0)
        XCTAssertEqual(app.buttons["gallery-tools"].value as? String, queue)
        // A real horizontal strip drag, not a row tap, should browse the same
        // chronological window. The final asset must match its actual selected thumb.
        let dragStart = carousel.coordinate(withNormalizedOffset: .init(dx: 0.50, dy: 0.50))
        let direction: CGFloat = nextCell.frame.midX < carouselSelected.frame.midX ? 1 : -1
        dragStart.press(forDuration: 0.05, thenDragTo: dragStart.withOffset(.init(dx: direction * 68, dy: 0)))
        let scrubbed = nearby.matching(NSPredicate(format: "selected == true AND label != %@", oldestLabel)).firstMatch
        XCTAssertTrue(scrubbed.waitForExistence(timeout: 8), "Native horizontal scrub changes visible selected asset")
        let scrubbedLabel = scrubbed.label
        let expectedIndex = try XCTUnwrap((1..<72).first { index in
            guard let date = fixtureCalendar.date(byAdding: .day, value: index, to: oldestDate) else { return false }
            return scrubbedLabel == "Photo, \(date.formatted(date: .abbreviated, time: .omitted))"
        })
        XCTAssertEqual(try currentSyntheticMedia(in: app).first, String(format: "SwipeQA-%03d.jpg", expectedIndex))
        XCTAssertEqual(app.buttons["gallery-tools"].value as? String, queue)
        let restoreOldest = nearby.matching(NSPredicate(format: "label == %@", oldestLabel)).firstMatch
        XCTAssertTrue(restoreOldest.waitForExistence(timeout: 5) && restoreOldest.isHittable)
        restoreOldest.tap()
        XCTAssertEqual(try currentSyntheticMedia(in: app).first, "SwipeQA-000.jpg")
        retainScreenshot(app, as: "Edge-to-edge Review with actual adjacent media carousel and progress")


        XCTAssertEqual(app.buttons["gallery-tools"].value as? String, queue)
        dismissReviewByDownwardGesture(app)
        XCTAssertTrue(grid.waitForExistence(timeout: 5) && gallery.isSelected)
        XCTAssertTrue(oldestStill.waitForExistence(timeout: 5) && oldestStill.isHittable, "Same fixture remains anchored in Gallery")
        // Library reselect returns to latest without creating a review decision.
        retainScreenshot(app, as: "Oldest Library viewport after ordinary return")
        let anchoredToolFrame = app.buttons["gallery-tools"].frame
        // Move down the chronological content toward newer media using native scrolling.
        // Header opacity is actual UI, not a fabricated pixel metric; screenshots
        // provide the gradient/material observation and the stable bottom geometry.
        grid.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.78)).press(forDuration: 0.06,
            thenDragTo: grid.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.28)))
        XCTAssertEqual(app.buttons["gallery-tools"].frame, anchoredToolFrame)
        XCTAssertEqual(queue, app.buttons["gallery-tools"].value as? String)
        retainScreenshot(app, as: "Library title gradual fade into moving media")
        gallery.tap()
        let latestVideo = grid.descendants(matching: .any).matching(identifier: "grid-item")
            .matching(NSPredicate(format: "label BEGINSWITH 'Video,'")).firstMatch
        XCTAssertTrue(latestVideo.waitForExistence(timeout: 8) && latestVideo.isHittable,
                      "Reselect Library jumps from oldest to newest; the seeded video is latest")
        XCTAssertEqual(app.buttons["gallery-tools"].value as? String, queue)
        let select = app.buttons["Select"]
        select.tap()
        let candidates = grid.descendants(matching: .any).matching(identifier: "grid-item").allElementsBoundByIndex
            .filter { $0.isHittable && grid.frame.contains($0.frame) }
        let focused = try XCTUnwrap(candidates.min { abs($0.frame.midY-grid.frame.midY) < abs($1.frame.midY-grid.frame.midY) })
        let label = focused.label, originalWidth = focused.frame.width
        focused.tap()
        XCTAssertTrue(focused.isSelected)
        XCTAssertEqual(app.buttons["show-selected"].value as? String, "1 selected")
        let initialDensity = try XCTUnwrap(grid.value as? String)
        grid.pinch(withScale: 2, velocity: 1)
        XCTAssertNotEqual(grid.value as? String, initialDensity)
        let selected = grid.descendants(matching: .any).matching(identifier: "grid-item")
            .matching(NSPredicate(format: "label == %@", label)).firstMatch
        XCTAssertTrue(selected.waitForExistence(timeout: 8) && selected.isSelected,
                      "Changing grid density must retain the selected native asset")
        XCTAssertGreaterThan(selected.frame.width, originalWidth, "Pinch must genuinely change the grid cell geometry")
        XCTAssertEqual(app.buttons["show-selected"].value as? String, "1 selected")
        let savedDensity = try XCTUnwrap(grid.value as? String)
        retainScreenshot(app, as: "Library pinch retains selected item and real bottom controls")
        let filterWhileSelecting = app.buttons["gallery-filter"]
        XCTAssertTrue(filterWhileSelecting.exists && !filterWhileSelecting.isEnabled)
        let showSelected = app.buttons["show-selected"]
        XCTAssertTrue(showSelected.waitForExistence(timeout: 5) && showSelected.isEnabled)
        XCTAssertEqual(showSelected.value as? String, "1 selected")
        showSelected.tap()
        XCTAssertEqual(grid.descendants(matching: .any).matching(identifier: "grid-item").count, 1)
        XCTAssertTrue(selected.exists && selected.isSelected)
        XCTAssertEqual(grid.value as? String, "1 columns")
        XCTAssertEqual(selected.frame.width, grid.frame.width, accuracy: 3)
        let dateHeader = app.staticTexts["library-visible-dates"]
        XCTAssertTrue(dateHeader.waitForExistence(timeout: 5))
        XCTAssertLessThanOrEqual(selected.frame.minY, max(grid.frame.minY, dateHeader.frame.maxY) + 22,
                                 "A single selected tile must begin immediately below the floating header")
        assertBulkDock(app, primaryID: "bulk-delete", count: "1 selected")
        XCTAssertTrue(showSelected.label.contains("Show All"))
        XCTAssertEqual(showSelected.value as? String, "1 selected")
        showSelected.tap()
        XCTAssertTrue(selected.exists && selected.isSelected)
        XCTAssertTrue(showSelected.label.contains("Show Selected"))
        XCTAssertGreaterThan(grid.descendants(matching: .any).matching(identifier: "grid-item").count, 1)
        XCTAssertEqual(grid.value as? String, savedDensity, "Show All restores exact user pinch density")
        // Cancel directly from selected-only also restores density and clears only transient selection.
        showSelected.tap()
        XCTAssertEqual(grid.value as? String, "1 columns")
        app.buttons["cancel-library-selection"].tap()
        XCTAssertEqual(grid.value as? String, savedDensity)
        XCTAssertFalse(selected.isSelected)
        XCTAssertEqual(app.buttons["gallery-tools"].value as? String, queue)
        let filter = app.buttons["gallery-filter"]
        XCTAssertTrue(filter.waitForExistence(timeout: 5) && filter.isHittable)
        filter.tap()
        let photosOnly = app.buttons["gallery-filter-photos"]
        let photoLabel = app.buttons["Photos"]
        (photosOnly.waitForExistence(timeout: 2) ? photosOnly : photoLabel).tap()
        XCTAssertEqual(filter.value as? String, "Photos")
        XCTAssertFalse(grid.descendants(matching: .any).matching(identifier: "grid-item")
            .matching(NSPredicate(format: "label BEGINSWITH 'Video,'")).firstMatch.exists)
        filter.tap()
        let allItems = app.buttons["gallery-filter-all"]
        (allItems.waitForExistence(timeout: 2) ? allItems : app.buttons["All Items"]).tap()
        XCTAssertEqual(filter.value as? String, "All Items")
        gallery.tap()
        XCTAssertTrue(latestVideo.waitForExistence(timeout: 8) && latestVideo.isHittable)
        XCTAssertEqual(app.buttons["gallery-tools"].value as? String, queue)
        for (entry, primary) in [("library-bulk-crop", "bulk-crop"), ("library-bulk-rotate", "bulk-rotate"), ("library-bulk-rate", "bulk-rate")] {
            tapTool(app, entry)
            assertBulkDock(app, primaryID: primary, count: "0 selected")
            XCTAssertFalse(app.buttons[primary].isEnabled)
            XCTAssertFalse(app.descendants(matching: .any)["crop-frame"].exists || app.sliders["rating"].exists || app.buttons["media-copy-stop"].exists)
            let exit = toolsItem(app, "bulk-exit")
            XCTAssertTrue(exit.isEnabled && exit.isHittable)
            exit.tap()
            XCTAssertTrue(app.buttons["Select"].waitForExistence(timeout: 5))
            XCTAssertEqual(app.buttons["gallery-tools"].value as? String, queue)
        }
        review.tap()
        XCTAssertTrue(app.descendants(matching: .any)["review-canvas"].waitForExistence(timeout: 5))
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: gone, object: grid)], timeout: 5), .completed)
        XCTAssertEqual(app.buttons["gallery-tools"].value as? String, queue)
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
        let queue = app.buttons["gallery-tools"]
        XCTAssertTrue(back.waitForExistence(timeout: 5) && back.isEnabled && back.isHittable)
        XCTAssertGreaterThanOrEqual(back.frame.width, 44)
        XCTAssertGreaterThanOrEqual(back.frame.height, 44)
        XCTAssertFalse(queue.isEnabled, "Other header actions stay disabled during an edit")
        XCTAssertFalse(app.buttons["open-grid"].exists, "Gallery is unavailable while a crop draft owns Review")
        cropRatio.tap()
        back.tap()
        XCTAssertTrue(app.buttons["open-grid"].waitForExistence(timeout: 5))
        XCTAssertFalse(cropRatio.exists)
        XCTAssertFalse(grid.exists, "The first Back cancels the draft without navigating")
        XCTAssertEqual(try currentSyntheticMedia(in: app), identity)
        XCTAssertEqual(queue.value as? String, queueCount)
        XCTAssertFalse(app.descendants(matching: .any)["media-copy-saved"].exists)
        retainScreenshot(app, as: "Photo crop Back returns to same media")

        app.buttons["open-grid"].tap()
        XCTAssertTrue(grid.waitForExistence(timeout: 5), "The second ordinary Library reselect goes to the same grid")
        let video = grid.descendants(matching: .any).matching(identifier: "grid-item")
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Video,")).firstMatch
        XCTAssertTrue(video.waitForExistence(timeout: 5))
        video.tap()
        let videoIdentity = try currentSyntheticMedia(in: app)
        tapTool(app, "crop")
        let mode = app.buttons["video-crop-ratio-mode"]
        let ratio = app.buttons["video-copy-ratio"]
        waitUntilEnabled(mode)
        waitUntilEnabled(ratio)
        mode.tap()
        ratio.tap()
        back.tap()
        XCTAssertTrue(app.buttons["open-grid"].waitForExistence(timeout: 5))
        XCTAssertFalse(mode.exists)
        XCTAssertFalse(grid.exists)
        XCTAssertEqual(try currentSyntheticMedia(in: app), videoIdentity)

        tapTool(app, "crop")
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
        XCTAssertTrue(app.buttons["open-grid"].waitForExistence(timeout: 5))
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
        let queue = app.buttons["gallery-tools"]
        // Only actual sliding traffic and bulk controls emit action-slide receipts.
        // Native Menu actions use real Buttons and never synthesize gesture receipts.
        @MainActor
        func identityForActionReceipt() throws -> [String] {
            let panel = app.descendants(matching: .any)["media-details-panel"].firstMatch
            XCTAssertFalse(panel.exists, "Identity probe begins from the ordinary closed panel")
            return try currentSyntheticMedia(in: app)
        }
        let original = try identityForActionReceipt()
        let originalPosition = assertReviewHeader(app).0

        let stage = app.descendants(matching: .any)["review-canvas"]
        XCTAssertTrue(stage.waitForExistence(timeout: 5))

        let undo = app.buttons["undo"]
        let navigation = app.descendants(matching: .any)["gallery-navigation-dock"]
        let tools = app.buttons["gallery-tools"]
        XCTAssertTrue(navigation.exists && tools.exists)
        XCTAssertFalse(app.buttons["delete"].exists || app.buttons["keep"].exists)
        XCTAssertEqual(navigation.frame.height, tools.frame.height, accuracy: 2)
        XCTAssertEqual(navigation.frame.midY, tools.frame.midY, accuracy: 2)
        XCTAssertFalse(navigation.frame.intersects(tools.frame))
        let center = CGVector(dx: 0.5, dy: 0.5)
        let initialFrame = stage.frame
        let outside = stage.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.12))
        let panel = app.descendants(matching: .any)["media-details-panel"].firstMatch
        let close = app.buttons["media-details-close"], more = app.buttons["media-details-more"]
        openInformation(app)
        XCTAssertTrue(panel.waitForExistence(timeout: 5) && close.isHittable && more.isHittable)
        close.coordinate(withNormalizedOffset: center).press(forDuration: 0.25, thenDragTo: outside)
        XCTAssertTrue(panel.exists && more.exists, "Outside release cancels contextual action without closing or expanding")
        XCTAssertEqual(queue.value as? String, initialValue)
        XCTAssertEqual(stage.frame, initialFrame)
        close.coordinate(withNormalizedOffset: center).press(forDuration: 0.25,
            thenDragTo: more.coordinate(withNormalizedOffset: center))
        XCTAssertTrue(app.scrollViews["media-details"].waitForExistence(timeout: 5), "Close-origin to More commits only expansion")
        let less = app.buttons["media-details-less"]
        XCTAssertTrue(less.waitForExistence(timeout: 5) && close.isHittable)
        less.coordinate(withNormalizedOffset: center).press(forDuration: 0.25,
            thenDragTo: close.coordinate(withNormalizedOffset: center))
        XCTAssertFalse(panel.exists, "Less-origin to Close dispatches exactly the release target")
        XCTAssertEqual(queue.value as? String, initialValue)
        swipeDecision(app, keep: false)
        let queued = NSPredicate { _, _ in (queue.value as? String).flatMap(Int.init) == initialCount + 1 }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: queued, object: queue)], timeout: 10), .completed)
        XCTAssertTrue(undo.waitForExistence(timeout: 5) && undo.isEnabled && undo.isHittable)
        XCTAssertEqual(undo.frame.height, tools.frame.height, accuracy: 2)
        XCTAssertEqual(undo.frame.width, undo.frame.height, accuracy: 2)
        XCTAssertEqual(undo.frame.midY, tools.frame.midY, accuracy: 2)
        XCTAssertFalse(undo.frame.intersects(tools.frame))
        undo.tap()
        let restored = NSPredicate { _, _ in queue.value as? String == initialValue }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: restored, object: queue)], timeout: 10), .completed)
        XCTAssertEqual(try currentSyntheticMedia(in: app), original, "Return restores the exact queued item")
        XCTAssertEqual(assertReviewHeader(app).0, originalPosition, "Return restores canonical header position with the exact asset")


        // Harmless native menu actions: actual selected row opens its own destination.
        tapTool(app, "gallery-history")
        let historyBar = app.navigationBars["Review history"]
        XCTAssertTrue(historyBar.waitForExistence(timeout: 8))
        XCTAssertFalse(app.navigationBars["Settings"].exists)
        historyBar.buttons["Done"].tap()
        XCTAssertTrue(stage.waitForExistence(timeout: 5))
        app.buttons["open-grid"].tap()
        let grid = app.scrollViews["photo-grid"]
        XCTAssertTrue(grid.waitForExistence(timeout: 8))
        tapTool(app, "gallery-settings")
        let settingsBar = app.navigationBars["Settings"]
        XCTAssertTrue(settingsBar.waitForExistence(timeout: 8))
        XCTAssertFalse(historyBar.exists)
        settingsBar.buttons["Done"].tap()
        XCTAssertTrue(grid.waitForExistence(timeout: 5))
        let select = app.buttons["Select"]
        XCTAssertTrue(select.waitForExistence(timeout: 5) && select.isHittable)
        select.tap()
        let selected = app.buttons["show-selected"]
        XCTAssertTrue(selected.waitForExistence(timeout: 5))
        assertBulkDock(app, primaryID: "bulk-delete", count: "0 selected")
        let bulkDelete = app.buttons["bulk-delete"], showSelected = app.buttons["show-selected"]
        XCTAssertTrue(bulkDelete.exists && !bulkDelete.isEnabled)
        XCTAssertTrue(showSelected.exists && !showSelected.isEnabled)
        let selectionTools = app.buttons["gallery-tools"]
        XCTAssertTrue(selectionTools.exists && selectionTools.isEnabled,
                      "Empty selection must still expose the Exit action")
        XCTAssertEqual(selected.value as? String, "0 selected")
        XCTAssertTrue(grid.exists)
        let crop = toolsItem(app, "bulk-crop")
        XCTAssertFalse(crop.isEnabled, "Empty selection cannot dispatch bulk crop")
        let exit = openToolRow(app, "bulk-exit")
        XCTAssertTrue(exit.isEnabled && exit.isHittable)
        exit.tap()
        XCTAssertTrue(select.waitForExistence(timeout: 5))
        XCTAssertEqual(queue.value as? String, initialValue)
        app.buttons["Back to review"].tap()
        XCTAssertTrue(stage.waitForExistence(timeout: 5))
        openInformation(app)
        XCTAssertTrue(panel.waitForExistence(timeout: 5) && close.isHittable)
        close.coordinate(withNormalizedOffset: center).press(forDuration: 0.25,
            thenDragTo: stage.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.12)))
        XCTAssertTrue(panel.exists, "Second real contextual cancel must not dispatch Close")
        close.tap()
        XCTAssertFalse(panel.exists)
        XCTAssertEqual(queue.value as? String, initialValue)
        XCTAssertEqual(stage.frame, initialFrame)
        retainScreenshot(app, as: "Shared action release: review and gallery restored")
    }
}
