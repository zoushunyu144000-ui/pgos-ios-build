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
        // Build 35：点自建清单直接进完整清单
        XCTAssertTrue(app.buttons["lists.multi"].waitForExistence(timeout: 4), app.debugDescription)
        attach(app, "精进 · 自定义清单")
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

    /// Build 36：在计划 › 目标下面加一个习惯，回今天页点一下打勾
    func testHabitCheckInFromToday() {
        let app = XCUIApplication()
        app.launchArguments = ["-pg.sample", "-pg.now", "2026-12-09T07:12", "-pg.tab", "plan", "-pg.plan", "goals"]
        app.launch()
        let add = app.buttons["habits.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 8))
        for _ in 0..<6 where !add.isHittable { app.swipeUp() }
        add.tap()
        let title = app.textFields["habit.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 4))
        title.tap()
        title.typeText("早起")
        app.buttons["保存"].tap()
        app.tabBars.firstMatch.buttons["今天"].tap()
        let dot = app.buttons["habit.dot.早起"]
        XCTAssertTrue(dot.waitForExistence(timeout: 5), app.debugDescription)
        dot.tap()
        XCTAssertTrue(dot.label.contains("今天做到了"), dot.label)
        attach(app, "精进 · 习惯打卡")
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

    /// 老板 12-12 真机反馈：在「今天要做」上按住往上下滑，页面不动。
    /// 现在：手指一按就滑（没按够 0.34 秒），页面要跟着滚；只有长按才是排序。
    func testTodayListRowSwipeScrollsPage() {
        let app = launch()
        let name = "T1212 scroll"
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
        let buttons = app.buttons.matching(identifier: "today.putToday").allElementsBoundByIndex
        buttons.min { abs($0.frame.midY - card.frame.midY) < abs($1.frame.midY - card.frame.midY) }?.tap()

        let listed = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@ AND identifier BEGINSWITH %@", name, "today.list")).firstMatch
        var tries = 0
        while !(listed.exists && listed.isHittable) && tries < 4 { app.swipeUp(); tries += 1 }
        XCTAssertTrue(listed.waitForExistence(timeout: 5), app.debugDescription)

        // 从这一行上开始，快速往上拖（不长按）：页面要滚动
        func drag(_ dy: CGFloat) -> CGFloat {
            let before = listed.frame.minY
            let start = listed.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: dy)))
            sleep(1)
            return listed.exists ? abs(listed.frame.minY - before) : 999
        }
        var moved = drag(-200)
        if moved < 20 { moved = drag(200) }
        XCTAssertGreaterThan(moved, 20, "在「今天要做」的一行上往上下滑，页面没有滚动：\(app.debugDescription)")
    }

    /// 老板 12-12：加闹钟要方便。点开一件事，一下就能设闹钟。
    func testOneTapAlarmOnItem() {
        let app = launch()
        let active = app.descendants(matching: .any).matching(identifier: "today.activeTask").firstMatch
        XCTAssertTrue(active.waitForExistence(timeout: 10), app.debugDescription)
        active.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5)).tap()
        let alarm = app.buttons["reminder.chip.alarm"]
        XCTAssertTrue(alarm.waitForExistence(timeout: 5), "点开这件事后没有「闹钟」按钮：\(app.debugDescription)")
        alarm.tap()
        let toast = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "已设闹钟")).firstMatch
        XCTAssertTrue(toast.waitForExistence(timeout: 5), "点了闹钟没有提示已设：\(app.debugDescription)")
    }

    /// 老板 12-12：计时超时只能加 5 分钟。现在可以加 15 / 30 / 60 分钟，结束时间跟着变；收起后按钮显示「回到计时」不会重新开始。
    func testFocusExtendAndKeepsRunning() {
        let app = launch()
        let start = app.buttons["now.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 10), app.debugDescription)
        start.tap()
        let extend = app.buttons["focus.extend"]
        XCTAssertTrue(extend.waitForExistence(timeout: 5), app.debugDescription)
        let plan = app.staticTexts["focus.plan"]
        XCTAssertTrue(plan.waitForExistence(timeout: 3))
        XCTAssertTrue(plan.label.contains("7:40"), plan.label)
        extend.tap()
        let half = app.buttons["加 30 分钟"]
        XCTAssertTrue(half.waitForExistence(timeout: 3), app.debugDescription)
        // 菜单刚弹出时第一下偶尔点不上（菜单还在动）；还开着就再点一下
        Thread.sleep(forTimeInterval: 0.6)
        half.tap()
        Thread.sleep(forTimeInterval: 1.2)
        if half.exists && half.isHittable { half.tap() }
        // 「要往后推吗」可能晚一点才弹出；弹出来就点「不用推」，然后看结束时间变成 8:10
        let skip = app.buttons["不用推"]
        var moved = false
        for _ in 0..<20 {
            if skip.exists && skip.isHittable { skip.tap() }
            if !skip.exists, plan.exists, plan.label.contains("8:10") { moved = true; break }
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTAssertTrue(moved, app.debugDescription)
        app.buttons["收起"].tap()
        let back = app.buttons["now.start"]
        XCTAssertTrue(back.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(back.label, "回到计时")
    }

    /// 老板 12-09 真机反馈：周视图不能直接点空闲时间新增。
    /// 流程：计划页 → 点周视图空白 → 弹出轻量新增（日期时间已带好）→ 填名字、选 60 分钟 → 保存 → 周视图里出现这一条
    func testWeekBlankTapQuickAddAppears() {
        let app = launch(tab: "plan", weekGrid: true)
        let blank = app.descendants(matching: .any).matching(identifier: "plan.weekBlank").firstMatch
        XCTAssertTrue(blank.waitForExistence(timeout: 10), app.debugDescription)
        // Build 33：周日历是整天一条可以滑的时间轴。按周六那一列的位置点空白；点到色块会打开详情，关掉往下挪一点再点。
        let saturday = app.descendants(matching: .any).matching(identifier: "plan.day.5").firstMatch
        XCTAssertTrue(saturday.waitForExistence(timeout: 5), app.debugDescription)
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let save = app.buttons["保存"]
        Self.dump(app, "1-before-tap")
        for i in 0..<5 {
            let point = origin.withOffset(CGVector(dx: saturday.frame.midX, dy: saturday.frame.maxY + 90 + CGFloat(i) * 70))
            point.tap()
            if save.waitForExistence(timeout: 3) { break }
            let close = app.buttons["关闭"]
            if close.exists { close.tap(); Thread.sleep(forTimeInterval: 0.8) }
        }
        Self.dump(app, "2-after-tap")

        let title = app.textFields["quickadd.title"]
        XCTAssertTrue(save.waitForExistence(timeout: 5), "点周六空白后没有弹出新增面板：\(app.debugDescription)")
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
        // Build 35：没有 < > 按钮了，左滑翻到下一周
        let header = app.descendants(matching: .any).matching(identifier: "plan.day.3").firstMatch
        XCTAssertTrue(header.waitForExistence(timeout: 10))
        header.swipeLeft()
        XCTAssertFalse(app.buttons["下一周"].exists)
        let monday = app.descendants(matching: .any).matching(identifier: "plan.day.0").firstMatch
        XCTAssertTrue(monday.waitForExistence(timeout: 5), app.debugDescription)
        monday.tap()
        XCTAssertTrue(app.buttons["day.add"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.staticTexts["上班"].exists, app.debugDescription)
        app.buttons["关闭"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "plan.weekBlank").firstMatch.waitForExistence(timeout: 5))
    }

    // MARK: Build 29 时间记录和类别

    private func launchAt(_ now: String, tab: String = "today", extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-pg.sample", "-pg.now", now, "-pg.tab", tab, "-pg.week", "list"] + extra
        app.launch()
        return app
    }

    /// Build 32：步骤默认折叠，卡片上显示 1/3；点开逐条打勾
    func testStepsFoldOpenAndTick() {
        let app = launchAt("2026-12-09T20:40")
        let pill = app.buttons["steps.pill"].firstMatch
        var tries = 0
        while !(pill.exists && pill.isHittable) && tries < 8 { app.swipeUp(); tries += 1 }
        XCTAssertTrue(pill.waitForExistence(timeout: 4), app.debugDescription)
        XCTAssertTrue(pill.label.hasPrefix("步骤 1/3"), pill.label)
        XCTAssertFalse(app.buttons["做完：看场地照片"].exists)
        pill.tap()
        let step = app.buttons["做完：看场地照片"]
        XCTAssertTrue(step.waitForExistence(timeout: 4), app.debugDescription)
        attach(app, "精进 · 步骤展开")
        step.tap()
        let after = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label BEGINSWITH %@", "steps.pill", "步骤 2/3")).firstMatch
        XCTAssertTrue(after.waitForExistence(timeout: 4), app.debugDescription)
    }

    /// 「现在在做…」：点一个类别就开始记，今天页上出现正在做的条，点「停下」结束
    func testDoingStartsWithOneTapAndStops() {
        let app = launch()
        let doing = app.buttons["today.doing"]
        XCTAssertTrue(doing.waitForExistence(timeout: 8), app.debugDescription)
        doing.tap()
        let grow = app.buttons["cat.1"]
        XCTAssertTrue(grow.waitForExistence(timeout: 4), app.debugDescription)
        grow.tap()
        let bar = app.descendants(matching: .any).matching(identifier: "doing.bar").firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 4), app.debugDescription)
        attach(app, "精进 · 现在在做")
        app.buttons["doing.stop"].tap()
        XCTAssertTrue(doing.waitForExistence(timeout: 4), app.debugDescription)
    }

    /// 点开一件事就能改时间类别
    func testCategoryChipsOnItem() {
        let app = launch()
        let active = app.descendants(matching: .any).matching(identifier: "today.activeTask")
            .matching(NSPredicate(format: "label == %@", "晨间表达练习")).firstMatch
        XCTAssertTrue(active.waitForExistence(timeout: 8), app.debugDescription)
        active.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5)).tap()
        // Build 31：类别和颜色收起来了，先点开
        let style = app.buttons["occ.style"]
        XCTAssertTrue(style.waitForExistence(timeout: 4), app.debugDescription)
        style.tap()
        let chip = app.buttons["cat.3"]
        XCTAssertTrue(chip.waitForExistence(timeout: 4), app.debugDescription)
        chip.tap()
        let picked = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label == %@", "cat.3", "休息娱乐，已选")).firstMatch
        XCTAssertTrue(picked.waitForExistence(timeout: 4), app.debugDescription)
        attach(app, "精进 · 改时间类别")
    }

    /// 晚上补记：今天页有提醒；没确认的一下按计划算，没记录的点一个类别就记下，全部补完显示记好了
    func testNightFillInUnderAMinute() {
        let app = launchAt("2026-12-09T22:00")
        let prompt = app.buttons["today.fillPrompt"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 8), app.debugDescription)
        attach(app, "精进 · 晚上补记提醒")
        prompt.tap()
        let all = app.buttons["fill.allDone"]
        XCTAssertTrue(all.waitForExistence(timeout: 5), app.debugDescription)
        attach(app, "精进 · 补记今天")
        all.tap()
        // Build 30：打了勾、没记实际时间的，一下按计划记下
        let planned = app.buttons["fill.allPlanned"]
        if planned.waitForExistence(timeout: 1) { planned.tap() }
        for _ in 0..<4 {
            let one = app.buttons["fill.asPlanned"].firstMatch
            guard one.waitForExistence(timeout: 1) else { break }
            one.tap()
        }
        for _ in 0..<8 {
            let gap = app.descendants(matching: .any).matching(identifier: "fill.gap").firstMatch
            guard gap.waitForExistence(timeout: 2) else { break }
            let chip = gap.buttons["cat.4"]
            guard chip.exists else { break }
            chip.tap()
        }
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "fill.done").firstMatch.waitForExistence(timeout: 5),
                      app.debugDescription)
        app.buttons["完成"].firstMatch.tap()
        app.tabBars.firstMatch.buttons["回顾"].tap()
        let spent = app.descendants(matching: .any).matching(identifier: "review.timeSpent").firstMatch
        XCTAssertTrue(spent.waitForExistence(timeout: 5), app.debugDescription)
        spent.swipeUp()
        attach(app, "精进 · 时间花在哪")
    }

    /// 老板 12-12：买食材拖到 13:30 才完，吃火锅也跟着往后。打了勾的事可以改实际时间，后面的问一次顺延
    func testEditActualTimeShiftsNext() {
        let app = launchAt("2026-12-09T22:00")
        let dentist = app.descendants(matching: .any).matching(identifier: "today.timedTask")
            .matching(NSPredicate(format: "label == %@", "牙医复查")).firstMatch
        XCTAssertTrue(dentist.waitForExistence(timeout: 8), app.debugDescription)
        dentist.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5)).tap()
        let edit = app.buttons["task.quick.clock.arrow.circlepath"]
        XCTAssertTrue(edit.waitForExistence(timeout: 4), app.debugDescription)
        edit.tap()
        let end = app.pickerWheels.matching(identifier: "actual.end").firstMatch
        let endWheel = end.exists ? end : app.pickerWheels.element(boundBy: 1)
        XCTAssertTrue(endWheel.waitForExistence(timeout: 4), app.debugDescription)
        endWheel.adjust(toPickerWheelValue: "20:00")
        attach(app, "精进 · 改实际时间")
        app.buttons["actual.save"].tap()
        let shift = app.buttons["顺延"]
        XCTAssertTrue(shift.waitForExistence(timeout: 4), app.debugDescription)
        attach(app, "精进 · 问要不要顺延")
        shift.tap()
        let moved = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "20:00–21:00")).firstMatch
        XCTAssertTrue(moved.waitForExistence(timeout: 5), app.debugDescription)
    }

    /// 补记时可以只记一部分：先选到几点，再点类别，剩下的还在
    func testFillPartOfGap() {
        let app = launchAt("2026-12-09T22:00")
        let prompt = app.buttons["today.fillPrompt"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 8), app.debugDescription)
        prompt.tap()
        let gap = app.descendants(matching: .any).matching(identifier: "fill.gap").firstMatch
        XCTAssertTrue(gap.waitForExistence(timeout: 5), app.debugDescription)
        let until = gap.buttons["fill.until"]
        XCTAssertTrue(until.waitForExistence(timeout: 3), app.debugDescription)
        let before = gap.staticTexts.firstMatch.label
        until.tap()
        let options = app.buttons.matching(NSPredicate(format: "label MATCHES %@", "^[0-9]{1,2}:[0-9]{2}$"))
        XCTAssertTrue(options.firstMatch.waitForExistence(timeout: 3), app.debugDescription)
        options.element(boundBy: options.count - 1).tap()
        attach(app, "精进 · 补记选到几点")
        gap.buttons["cat.2"].tap()
        let next = app.descendants(matching: .any).matching(identifier: "fill.gap").firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertNotEqual(next.staticTexts.firstMatch.label, before, app.debugDescription)
    }
}

