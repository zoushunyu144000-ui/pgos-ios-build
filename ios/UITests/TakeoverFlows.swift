import XCTest

final class TakeoverFlows: XCTestCase {
    static func dump(_ app: XCUIApplication, _ name: String) {
        let dir = "/Users/runner/work/pgos-ios-build/pgos-ios-build/build/uitest"
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
    }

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

    /// 老板 12-09 真机反馈：周视图不能直接点空闲时间新增。
    /// 流程：计划页 → 点周视图空白 → 弹出轻量新增（日期时间已带好）→ 填名字、选 60 分钟 → 保存 → 周视图里出现这一条
    func testWeekBlankTapQuickAddAppears() {
        let app = launch(tab: "plan")
        let blank = app.descendants(matching: .any).matching(identifier: "plan.weekBlank").firstMatch
        XCTAssertTrue(blank.waitForExistence(timeout: 10), app.debugDescription)
        // 周视图现在可横向滚动：先滑到最右，周六那一列才在屏幕内
        let win = app.windows.firstMatch
        win.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)).press(forDuration: 0.05, thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)))
        // 周六那一列、傍晚偏晚的位置（示例数据里周末晚上是空的）
        // 竖向翻到傍晚（周末晚上是空的），再点最右一列
        for _ in 0..<2 { win.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.7)).press(forDuration: 0.05, thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.15))) }
        Self.dump(app, "1-before-tap")
        win.coordinate(withNormalizedOffset: CGVector(dx: 0.84, dy: 0.125)).tap()
        Self.dump(app, "2-after-tap")

        let title = app.textFields["quickadd.title"]
        // 面板打开后，「做什么」在清单挑选区下面，列表懒加载，要往上翻才出现
        let sheetUp = app.buttons["保存"].waitForExistence(timeout: 5)
        var tries = 0
        while sheetUp && !title.exists && tries < 6 { app.swipeUp(); tries += 1 }
        let ids = app.descendants(matching: .any).allElementsBoundByIndex.prefix(40).map { $0.identifier + "/" + $0.label }.joined(separator: " | ")
        XCTAssertTrue(title.waitForExistence(timeout: 3), "点空白后没有弹出新增面板 保存按钮=\(sheetUp) " + ids)
        title.typeText("T1209 空白新增")
        let hour = app.buttons["quickadd.dur.60"]
        XCTAssertTrue(hour.exists)
        hour.tap()
        app.buttons["保存"].tap()

        let block = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "T1209 空白新增")).firstMatch
        XCTAssertTrue(block.waitForExistence(timeout: 8), "保存后周视图里没有这一条")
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
