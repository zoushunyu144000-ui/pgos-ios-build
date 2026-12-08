import XCTest

final class TakeoverFlows: XCTestCase {
    private func launch(tab: String = "today") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-pg.sample", "-pg.now", "2026-12-09T07:12", "-pg.tab", tab]
        app.launch()
        return app
    }

    func testCaptureDeadlineShowsInTodayAndLists() {
        let app = launch()
        let name = "T1208 due"
        let capture = app.buttons["快速收集"]
        XCTAssertTrue(capture.waitForExistence(timeout: 10))
        capture.tap()

        let title = app.textFields["要做什么"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText(name)
        let deadline = app.switches["有截止日期"]
        if !deadline.isHittable { app.swipeUp() }
        XCTAssertTrue(deadline.exists)
        deadline.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertEqual(deadline.value as? String, "1", "截止开关没打开")
        app.buttons["保存"].tap()

        let card = app.descendants(matching: .any)
            .matching(identifier: "today.unscheduledTask")
            .matching(NSPredicate(format: "label == %@", name)).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8), app.debugDescription)
        app.buttons["清单"].tap()
        XCTAssertTrue(app.staticTexts["有截止的"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts[name].firstMatch.exists)
    }

    func testViewedWeekOpensSelectedDayList() {
        let app = launch(tab: "plan")
        let next = app.buttons["下一周"]
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        next.tap()
        app.buttons["放大周一"].tap()
        let list = app.buttons["列表"]
        XCTAssertTrue(list.waitForExistence(timeout: 5))
        list.tap()
        XCTAssertTrue(app.buttons["时间轴"].exists)
        XCTAssertTrue(app.staticTexts["上班"].exists)
    }
}
