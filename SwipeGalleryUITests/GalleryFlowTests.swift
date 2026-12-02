import XCTest

final class GalleryFlowTests: XCTestCase {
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

        let media = app.buttons["media"]
        XCTAssertTrue(media.waitForExistence(timeout: 12))
        let queue = app.buttons["queue"]
        XCTAssertEqual(queue.value as? String, "0")

        media.tap()
        let rating = app.sliders["rating"]
        XCTAssertTrue(rating.waitForExistence(timeout: 5))
        rating.adjust(toNormalizedSliderPosition: 0.8)
        XCTAssertEqual(rating.value as? String, "4 out of 5")

        let info = app.buttons["metadata"]
        info.tap()
        let resolution = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH %@", " px")).firstMatch
        XCTAssertTrue(resolution.waitForExistence(timeout: 5))
        XCTAssertFalse(rating.exists)
        info.tap()
        XCTAssertTrue(rating.waitForExistence(timeout: 5))

        let fullScreen = XCTAttachment(screenshot: app.screenshot())
        fullScreen.name = "Full screen with rating"
        fullScreen.lifetime = .keepAlways
        add(fullScreen)

        media.swipeLeft()
        let undo = app.buttons["undo"]
        let enabled = NSPredicate(format: "enabled == true")
        expectation(for: enabled, evaluatedWith: undo)
        waitForExpectations(timeout: 5)
        undo.tap()
        XCTAssertTrue(rating.waitForExistence(timeout: 5))
        XCTAssertEqual(rating.value as? String, "4 out of 5")

        app.buttons.matching(NSPredicate(format: "label == %@", "Close full screen")).firstMatch.tap()
        XCTAssertTrue(queue.waitForExistence(timeout: 5))
        XCTAssertEqual(queue.value as? String, "0")

        media.swipeLeft()
        expectation(for: NSPredicate(format: "value == %@", "1"), evaluatedWith: queue)
        waitForExpectations(timeout: 5)
        queue.tap()
        XCTAssertTrue(app.buttons["Move 1 to Recently Deleted"].waitForExistence(timeout: 5))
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
    }
}
