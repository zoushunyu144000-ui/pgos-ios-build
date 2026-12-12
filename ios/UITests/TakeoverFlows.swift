import XCTest

final class TakeoverFlows: XCTestCase {
    static func dump(_ app: XCUIApplication, _ name: String) {
        let dir = "/Users/runner/work/pgos-ios-build/pgos-ios-build/build/uitest"
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
    }

    private func launch(tab: String = "today", weekGrid: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-pg.sample", "-pg.now", "2026-12-09T07:12", "-pg.tab", tab,
                               "-pg.week", weekGrid ? "grid" : "list"]
        app.launch()
        return app
    }

    func testTabsAndQuickCompletionFeedback() {
        let app = launch()
        let bar = app.tabBars.firstMatch
        let tabs = ["今天", "计划", "清单", "回顾"].map { bar.buttons[$0] }
        XCTAssertTrue(tabs[3].waitForExistence(timeout: 8))
        XCTAssertEqual(tabs.map(\.frame.minX), tabs.map(\.frame.minX).sorted())
        let ai = app.buttons["AI助手"].firstMatch
        XCTAssertTrue(ai.waitForExistence(timeout: 4))
        XCTAssertGreaterThan(ai.frame.minX, tabs[3].frame.maxX)
        ai.tap()
        XCTAssertTrue(app.buttons["ai.connect"].waitForExistence(timeout: 4))
        tabs[0].tap()

        let active = app.descendants(matching: .any).matching(identifier: "today.activeTask")
            .matching(NSPredicate(format: "label == %@", "晨间表达练习")).firstMatch
        XCTAssertTrue(active.waitForExistence(timeout: 5), app.debugDescription)
        active.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5)).tap()
        let complete = app.buttons["task.quick.checkmark"]
        XCTAssertTrue(complete.waitForExistence(timeout: 4))
        XCTAssertGreaterThan(complete.frame.minY, app.frame.height * 0.5)
        attach(app, "精进 · 快速详情")

        complete.tap()
        let happy = app.buttons["feedback.feeling.3"]
        XCTAssertTrue(happy.waitForExistence(timeout: 4))
        happy.tap()
        attach(app, "精进 · 完成反馈条")
        let undo = app.buttons["feedback.undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 4))
        undo.tap()
        XCTAssertTrue(active.waitForExistence(timeout: 4))

        tabs[3].tap()
        let total = app.descendants(matching: .any).matching(identifier: "review.completed").firstMatch
        XCTAssertTrue(total.waitForExistence(timeout: 4))
        XCTAssertTrue(total.label.hasPrefix("完成 0 件"), total.label)
        attach(app, "精进 · 撤销后的回顾")
    }

    func testListSelectAllAndMove() {
        let app = launch(tab: "lists")
        let inbox = app.buttons["list.fixed.inbox"]
        XCTAssertTrue(inbox.waitForExistence(timeout: 8))
        attach(app, "精进 · 清单首页")
        inbox.tap()
        let multiselect = app.buttons["lists.multi"]
        XCTAssertTrue(multiselect.waitForExistence(timeout: 4))
        multiselect.tap()
        let all = app.buttons["lists.selectAll"]
        XCTAssertTrue(all.waitForExistence(timeout: 4))
        all.tap()
        XCTAssertEqual(all.label, "取消全选")
        attach(app, "精进 · 清单多选")
        app.buttons["移动"].firstMatch.tap()
        let automation = app.buttons["自动化"].firstMatch
        XCTAssertTrue(automation.waitForExistence(timeout: 4))
        automation.tap()
        XCTAssertTrue(app.staticTexts["这里还没有待处理事项"].waitForExistence(timeout: 4))
    }

    func testNativeIconPickerMakesExpandedPersonalList() {
        let app = launch(tab: "lists")
        let newList = app.buttons["lists.new"]
        XCTAssertTrue(newList.waitForExistence(timeout: 8))
        newList.tap()
        app.buttons["editor.icon"].tap()
        let category = app.buttons["创作"]
        XCTAssertTrue(category.waitForExistence(timeout: 4))
        category.tap()
        app.buttons["摄影 照片 电影"].tap()
        let icon = app.buttons["editor.icon"]
        XCTAssertTrue(icon.waitForExistence(timeout: 4))
        XCTAssertEqual(icon.value as? String, "📷")
        let name = app.textFields["lists.name"]
        name.tap()
        name.typeText("Photos UI")
        app.buttons["保存"].tap()
        let list = app.staticTexts["Photos UI"].firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 4))
        list.tap()
        XCTAssertTrue(app.buttons["查看全部"].waitForExistence(timeout: 4))
        attach(app, "精进 · 展开的自定义清单")
    }

    func testFixedListSwipesRevealDifferentShortcuts() {
        let app = launch(tab: "lists")
        let fixed = app.buttons["list.fixed.next"]
        XCTAssertTrue(fixed.waitForExistence(timeout: 8))
        fixed.tap()
        let row = app.descendants(matching: .any).matching(identifier: "list.task.交电费")
            .matching(NSPredicate(format: "label == %@", "交电费")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
        let rowY = (row.frame.midY - app.frame.minY) / app.frame.height
        let left = app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: rowY))
        let right = app.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: rowY))
        right.press(forDuration: 0.06, thenDragTo: left)
        let move = app.buttons["swipe.folder"]
        XCTAssertTrue(move.waitForExistence(timeout: 4) && move.isHittable)
        XCTAssertFalse(app.buttons["编辑事项"].exists, "左滑不能同时打开更多操作")
        attach(app, "精进 · 清单左滑")
        left.press(forDuration: 0.06, thenDragTo: right)
        let schedule = app.buttons["swipe.calendar"]
        XCTAssertTrue(schedule.waitForExistence(timeout: 4) && schedule.isHittable)
        attach(app, "精进 · 清单右滑")
    }

    func testGoalLongPressReordersCards() {
        let app = XCUIApplication()
        app.launchArguments = ["-pg.sample", "-pg.now", "2026-12-09T07:12", "-pg.tab", "plan", "-pg.plan", "goals"]
        app.launch()
        let goals = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "goal.card."))
        XCTAssertTrue(goals.element(boundBy: 1).waitForExistence(timeout: 8))
        let first = goals.element(boundBy: 0)
        let second = goals.element(boundBy: 1)
        let movedID = first.identifier
        let remainingID = second.identifier
        let insertion = second.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.83))
        first.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).press(
            forDuration: 0.65, thenDragTo: insertion, withVelocity: .slow, thenHoldForDuration: 0.2
        )
        let moved = app.buttons[movedID]
        let remaining = app.buttons[remainingID]
        XCTAssertGreaterThan(moved.frame.midY, remaining.frame.midY)
        XCTAssertFalse(app.buttons["关闭"].exists, "拖放后不能打开目标详情")
        attach(app, "精进 · 目标拖动排序")
    }

    private func attach(_ app: XCUIApplication, _ title: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = title
        attachment.lifetime = .keepAlways
        add(attachment)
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
        let listed = app.descendants(matching: .any).matching(identifier: "list.task.\(name)")
            .matching(NSPredicate(format: "label == %@", name)).firstMatch
        XCTAssertTrue(listed.waitForExistence(timeout: 5), app.debugDescription)
    }

    /// 老板 12-12 真机反馈：「今天要做」在今天页看不到。
    /// 流程：快速收集一件带截止的事 → 今天页「快到截止」里点「放到今天」→ 今天页出现「今天要做」和这件事
    func testPutTodayShowsInTodayList() {
        let app = launch()
        let name = "T1212 today"
        let capture = app.buttons["快速收集"]
        XCTAssertTrue(capture.waitForExistence(timeout: 10))
        capture.tap()
        let title = app.textFields["要做什么"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText(name)
        let deadline = app.switches["有截止日期"]
        if !deadline.isHittable { app.swipeUp() }
        deadline.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        app.buttons["保存"].tap()

        let card = app.descendants(matching: .any)
            .matching(identifier: "today.unscheduledTask")
            .matching(NSPredicate(format: "label == %@", name)).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8), app.debugDescription)
        // 卡片旁边的「放到今天」：按位置找和这张卡同一行的那个
        let buttons = app.buttons.matching(identifier: "today.putToday").allElementsBoundByIndex
        let put = buttons.min { abs($0.frame.midY - card.frame.midY) < abs($1.frame.midY - card.frame.midY) }
        XCTAssertNotNil(put, app.debugDescription)
        put?.tap()

        // 「今天要做」这一块的标识会盖到里面每一行上，所以按名字找、标识以 today.list 开头
        let listed = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@ AND identifier BEGINSWITH %@", name, "today.list")).firstMatch
        var tries = 0
        while !listed.exists && tries < 4 { app.swipeUp(); tries += 1 }
        XCTAssertTrue(listed.waitForExistence(timeout: 5), "放到今天后，今天页没有出现这件事：\(app.debugDescription)")
        attach(app, "精进 · 今天要做")
    }

    /// 老板 12-09 真机反馈：周视图不能直接点空闲时间新增。
    /// 流程：计划页 → 点周视图空白 → 弹出轻量新增（日期时间已带好）→ 填名字、选 60 分钟 → 保存 → 周视图里出现这一条
    func testWeekBlankTapQuickAddAppears() {
        let app = launch(tab: "plan", weekGrid: true)
        let blank = app.descendants(matching: .any).matching(identifier: "plan.weekBlank").firstMatch
        XCTAssertTrue(blank.waitForExistence(timeout: 10), app.debugDescription)
        // 第三版周视图：7:00–9:00 每小时 44pt，上班的 9:00–18:00 压成 96pt，18:00–23:00 每小时 44pt，共 404pt。
        // 周六 14:00 在压缩段里：88 + 96 × 5/9 ≈ 141pt（周六 13:00–16:00 为空）。
        let saturday1400 = blank.coordinate(withNormalizedOffset: CGVector(dx: 5.5 / 7.0, dy: 141.5 / 404.0))
        Self.dump(app, "1-before-tap")
        saturday1400.tap()
        Self.dump(app, "2-after-tap")

        let title = app.textFields["quickadd.title"]
        let save = app.buttons["保存"]
        XCTAssertTrue(save.waitForExistence(timeout: 5), "点周六 14:00 空白后没有弹出新增面板：\(app.debugDescription)")
        // Build 26：时间放在面板最上面，一打开就先点「1小时」，不用来回滑
        let hour = app.buttons["quickadd.dur.60"]
        XCTAssertTrue(hour.waitForExistence(timeout: 3), "面板最上面没有时长按钮：\(app.debugDescription)")
        hour.tap()
        // 第四版：先排目标、再挑清单，「自己写一件」在下面，点开才出现输入框（打开面板不再弹键盘）
        let write = app.buttons["quickadd.write"]
        // 在面板里面滑（在面板外面滑会点到暗的背景，把面板关掉）
        let form = app.collectionViews.firstMatch
        var tries = 0
        while !write.isHittable && tries < 4 { form.swipeUp(); tries += 1 }
        XCTAssertTrue(write.waitForExistence(timeout: 3), "新增面板已打开，但没有找到「自己写一件」：\(app.debugDescription)")
        write.tap()
        XCTAssertTrue(title.waitForExistence(timeout: 3), "点了「自己写一件」没有出现输入框：\(app.debugDescription)")
        title.tap()
        title.typeText("T1209 空白新增")
        app.buttons["保存"].tap()

        let block = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "T1209 空白新增")).firstMatch
        XCTAssertTrue(block.waitForExistence(timeout: 8), "保存后周视图里没有这一条")
    }

    /// 只输出周看板点按链路的可观测数据，不把诊断结果作为测试成败条件。
    func testWeekBlankTapDiagnostics() {
        let app = launch(tab: "plan", weekGrid: true)

        func logProbe(_ step: String) {
            Thread.sleep(forTimeInterval: 2)
            let tapProbe = app.descendants(matching: .any).matching(identifier: "plan.weekTapProbe").firstMatch
            let sheetProbe = app.descendants(matching: .any).matching(identifier: "root.sheetProbe").firstMatch
            print("PROBE: \(step) plan.weekTapProbe=\(tapProbe.exists ? tapProbe.label : "<missing>")")
            print("PROBE: \(step) root.sheetProbe=\(sheetProbe.exists ? sheetProbe.label : "<missing>")")
            print("PROBE: \(step) debugDescription=\(String(app.debugDescription.prefix(3000)))")
        }

        func closeSheetIfNeeded() {
            let close = app.buttons["关闭"]
            if close.exists && close.isHittable {
                close.tap()
                _ = app.descendants(matching: .any)
                    .matching(identifier: "plan.weekBlank").firstMatch
                    .waitForExistence(timeout: 2)
            }
        }

        let blank = app.descendants(matching: .any).matching(identifier: "plan.weekBlank").firstMatch
        if blank.waitForExistence(timeout: 10) {
            blank.coordinate(withNormalizedOffset: CGVector(dx: 0.79, dy: 0.44)).tap()
            logProbe("offset-0.79-0.44")
            closeSheetIfNeeded()

            blank.tap()
            logProbe("center")
            closeSheetIfNeeded()

            blank.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.7)).tap()
            logProbe("offset-0.3-0.7")
        } else {
            logProbe("blank-missing")
        }

        XCTAssertTrue(true)
    }

    /// 第三版：周视图是竖着 7 列，点顶上的日期打开「这一天」半屏（和今天页同一条时间线）。
    func testWeekDayHeaderOpensDaySheet() {
        let app = launch(tab: "plan", weekGrid: true)
        let next = app.buttons["下一周"]
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        next.tap()
        let monday = app.descendants(matching: .any).matching(identifier: "plan.day.0").firstMatch
        XCTAssertTrue(monday.waitForExistence(timeout: 5), app.debugDescription)
        monday.tap()
        XCTAssertTrue(app.buttons["day.add"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.staticTexts["上班"].exists, app.debugDescription)
        app.buttons["关闭"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "plan.weekBlank").firstMatch.waitForExistence(timeout: 5))
    }
}
