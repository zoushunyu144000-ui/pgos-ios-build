import XCTest

/// 交互录屏脚本：CI 里每个 test 单独录一段模拟器视频（scripts/ci/record.sh）。
/// 这些测试只负责「把交互完整演示一遍」，断言只检查关键元素存在，避免录屏中途失败。
final class MotionRecordings: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
    }

    private func launch(_ args: [String]) {
        app.launchArguments = args
        app.launch()
        pause(1.5)
    }

    private func pause(_ seconds: Double) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    private func element(containing text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// 下拉收回 sheet：从中等高度 sheet 的抓手位置往下拖（不是点外面）
    private func dismissSheet() {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.58))  // 起点放在面板内部（0.47 落在面板外，第 3 轮录到的是点外面收回）
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
        pause(1.0)
    }

    func testRec01_NavigationAndAI() {
        launch(["-pg.tab", "today", "-pg.now", "580", "-pg.day", "2"])
        for name in ["周计划", "目标", "清单", "今天"] {
            app.buttons["tab.\(name)"].tap()
            pause(1.0)
        }
        XCTAssertTrue(app.buttons["ai.orb"].exists)
        app.buttons["ai.orb"].tap()
        pause(2.0)
        dismissSheet()
        pause(1.0)
    }

    func testRec02_CompleteTasks() {
        launch(["-pg.tab", "today", "-pg.now", "580", "-pg.day", "2"])
        // v3：琐事默认收起，先完成时间线里的任务和今天的精进练习
        for title in ["回复客户消息"] {
            let check = app.buttons["check.\(title)"]
            if check.waitForExistence(timeout: 3) {
                check.tap()
                pause(1.2)
            }
        }
        app.swipeUp()
        pause(0.8)
        let practice = app.buttons["check.公开表达练习"]
        if practice.waitForExistence(timeout: 3) {
            practice.tap()
            pause(1.5)
            practice.tap()
            pause(1.0)
            // 打断：动画进行中双击（两次点按间隔约 0.1 秒，短于 0.3 秒的填充动画）
            practice.doubleTap()
            pause(1.5)
        }
    }

    /// 分组展开（精进准则、已完成、琐事）+ 点空闲 → 推荐 → 排进这段 → 撤销
    func testRec07_FoldsAndFreeTime() {
        launch(["-pg.tab", "today", "-pg.now", "580", "-pg.day", "2"])
        for id in ["practice.rules", "fold.done"] {
            let b = app.buttons[id]
            if b.waitForExistence(timeout: 3) { b.tap(); pause(1.0); b.tap(); pause(0.8) }
        }
        let rules = app.buttons["practice.rules"]
        if rules.exists { rules.tap(); pause(0.8) }
        let mode = app.segmentedControls["practice.mode"].buttons["日常准则"]
        if mode.waitForExistence(timeout: 2) { mode.tap(); pause(1.0); app.segmentedControls["practice.mode"].buttons["专项训练"].tap(); pause(0.8) }
        if rules.exists { rules.tap(); pause(0.8) }
        app.swipeUp()
        pause(0.8)
        let chores = app.buttons["fold.chores"]
        if chores.waitForExistence(timeout: 3) { chores.tap(); pause(1.2) }
        app.swipeDown()
        pause(0.8)
        let gap = app.buttons["gap.630"]
        if gap.waitForExistence(timeout: 3) {
            gap.tap()
            pause(1.8)
            let schedule = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "gap.schedule.")).firstMatch
            if schedule.waitForExistence(timeout: 3) {
                schedule.tap()
                // 录满提示条 5 秒自动消失
                pause(6.5)
            }
        }
        // 第二段空闲：排进后点撤销
        app.swipeUp()
        pause(0.8)
        let later = app.buttons["gap.960"]
        if later.waitForExistence(timeout: 3) {
            later.tap()
            pause(1.5)
            let schedule = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "gap.schedule.")).firstMatch
            if schedule.waitForExistence(timeout: 3) {
                schedule.tap()
                pause(1.5)
                let undo = app.buttons["toast.undo"]
                if undo.waitForExistence(timeout: 2) { undo.tap(); pause(1.2) }
            }
        }
    }

    func testRec03_DateSlide() {
        launch(["-pg.tab", "today", "-pg.now", "580", "-pg.day", "2"])
        for i in [0, 1, 2, 3] {
            let day = app.buttons["day.\(i)"]
            if day.exists { day.tap(); pause(1.0) }
        }
        // 跟手慢拖：拖过 1/3 宽后松手 → 翻页
        let content = app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.62))
        content.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.62)), withVelocity: .slow, thenHoldForDuration: 0.3)
        pause(1.0)
        // 拖一小段松手 → 带速度弹回，不翻页
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.38, dy: 0.62)), withVelocity: .slow, thenHoldForDuration: 0.2)
        pause(1.0)
        // 快速轻扫 → 按速度翻页；紧接着反向轻扫（打断进行中的动画）
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.62)).press(forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.62)), withVelocity: .fast, thenHoldForDuration: 0)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.62)).press(forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.62)), withVelocity: .fast, thenHoldForDuration: 0)
        pause(1.5)
    }

    func testRec04_CardZoomAndFocus() {
        launch(["-pg.tab", "today", "-pg.now", "580", "-pg.day", "2"])
        app.swipeUp()
        pause(0.8)
        let open = app.buttons["open.深度工作：客户方案"]
        if open.waitForExistence(timeout: 3) {
            open.tap()
            pause(1.8)
            let focus = app.buttons["detail.focus"]
            if focus.waitForExistence(timeout: 3) {
                focus.tap()
                pause(3.0)
                app.buttons["focus.extend"].tap()
                if app.buttons["加 15 分钟"].waitForExistence(timeout: 2) { app.buttons["加 15 分钟"].tap() }
                pause(2.0)
            }
            dismissSheet()
        }
        pause(1.0)
    }

    func testRec05_DragSnap() {
        launch(["-pg.lab", "drag", "-pg.day", "2"])
        // 用块自己的标识定位（第 3 轮：按文字匹配命中了外层容器，按到空白处变成整页滚动）
        // 先按标识找，找不到再按「深度工作」开头的按钮找（第 4 轮：按标识没找到，整段没有拖动）
        var block = app.descendants(matching: .any)["block.深度工作"]
        if !block.waitForExistence(timeout: 3) {
            block = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "深度工作")).firstMatch
        }
        if !block.waitForExistence(timeout: 3) {
            // 第 5 轮：Motion Lab 里什么都点不到，把界面树写进失败信息方便定位
            XCTFail("找不到拖拽块。界面树：\(app.debugDescription.prefix(4000))")
        }
        if block.waitForExistence(timeout: 4) {
            let start = block.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
            start.press(forDuration: 0.6, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 110)), withVelocity: .slow, thenHoldForDuration: 0.4)
            pause(1.2)
            let again = block.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
            again.press(forDuration: 0.6, thenDragTo: again.withOffset(CGVector(dx: 0, dy: -60)), withVelocity: .slow, thenHoldForDuration: 0.4)
            pause(1.2)
        }
    }

    func testRec06_MotionLabTour() {
        launch(["-pg.sheet", "lab", "-pg.day", "2"])
        pause(1.0)
        for demo in ["complete", "ai"] {
            let row = app.buttons["lab.\(demo)"]
            if row.waitForExistence(timeout: 3) {
                row.tap()
                pause(1.2)
                if demo == "complete" {
                    for title in ["公开表达练习", "写客户方案第 2 部分"] {
                        let c = app.buttons["check.\(title)"]
                        if c.exists { c.tap(); pause(1.0) }
                    }
                    // 动画进行中被打断：程序在 0.12 秒间隔内连切三次
                    let interrupt = app.buttons["lab.interrupt"]
                    if interrupt.exists { interrupt.tap(); pause(1.5); interrupt.tap(); pause(1.5) }
                } else {
                    let orb = app.buttons["lab.ai.orb"]
                    if orb.exists { orb.tap(); pause(1.8); dismissSheet() }
                }
                // 返回按钮不一定存在（面板没收回时），存在才点，避免整段录屏判失败
                let back = app.navigationBars.buttons.element(boundBy: 0)
                if back.waitForExistence(timeout: 2) && back.isHittable { back.tap() }
                pause(1.0)
            }
        }
    }
}

/// 性能：模拟器上的数据只作参考，正式以 iPhone 13 真机 Instruments 为准。
final class TodayPerformance: XCTestCase {
    func testTodayScrollHitches() {
        let app = XCUIApplication()
        app.launchArguments = ["-pg.tab", "today", "-pg.now", "580", "-pg.day", "2"]
        app.launch()
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(metrics: [XCTOSSignpostMetric.scrollingAndDecelerationMetric], options: options) {
            app.swipeUp(velocity: .fast)
            app.swipeDown(velocity: .fast)
        }
    }

    func testLaunchTime() {
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(metrics: [XCTApplicationLaunchMetric()], options: options) {
            let app = XCUIApplication()
            app.launchArguments = ["-pg.tab", "today", "-pg.now", "580", "-pg.day", "2"]
            app.launch()
        }
    }
}
