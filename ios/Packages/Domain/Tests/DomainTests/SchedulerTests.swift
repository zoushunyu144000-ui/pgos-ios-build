import Foundation
import Testing
@testable import Domain

@Suite("自动排期与目标时间分配")
struct SchedulerTests {
    private func day(_ d: Int) -> LocalDate { LocalDate(year: 2026, month: 12, day: d) }
    private func at(_ d: Int, _ hour: Int) -> Date {
        Date(timeIntervalSince1970: 1_796_000_000 + TimeInterval((d * 24 + hour) * 3600))
    }
    private func slot(_ d: Int, _ from: Int, _ to: Int) -> FreeInterval {
        FreeInterval(startsAt: at(d, from), endsAt: at(d, to))
    }

    @Test("截止近的先排，放进第一段够长的空闲")
    func earliestDueFirst() {
        let a = TaskItem(title: "交报告", list: .next, estimateMinutes: 60, dueOn: day(10))
        let b = TaskItem(title: "买礼物", list: .next, estimateMinutes: 30, dueOn: day(12))
        let free = [day(9): [slot(9, 9, 11)], day(10): [slot(10, 9, 11)]]
        let r = DeadlineScheduler.schedule(tasks: [b, a], freeByDay: free, from: day(9))
        #expect(r.unscheduled.isEmpty)
        let pa = r.proposals.first { $0.taskID == a.id }
        let pb = r.proposals.first { $0.taskID == b.id }
        #expect(pa?.day == day(9))
        #expect(pa?.startsAt == at(9, 9))
        #expect(pb?.day == day(9))
        #expect(pb?.startsAt == at(9, 10))
    }

    @Test("没有足够空闲就列入未排，不会越过截止日")
    func noRoomBeforeDue() {
        let a = TaskItem(title: "长任务", list: .next, estimateMinutes: 180, dueOn: day(9))
        let free = [day(9): [slot(9, 9, 10)], day(10): [slot(10, 9, 15)]]
        let r = DeadlineScheduler.schedule(tasks: [a], freeByDay: free, from: day(9))
        #expect(r.proposals.isEmpty)
        #expect(r.unscheduled.first?.taskID == a.id)
    }

    @Test("已完成、已委派、没截止日的不排")
    func skipsIneligible() {
        let done = TaskItem(title: "a", list: .next, dueOn: day(9), completedAt: Date())
        let delegated = TaskItem(title: "b", list: .waiting, delegatedToID: UUID(), dueOn: day(9))
        let noDue = TaskItem(title: "c", list: .next)
        let r = DeadlineScheduler.schedule(
            tasks: [done, delegated, noDue], freeByDay: [day(9): [slot(9, 9, 12)]], from: day(9))
        #expect(r.proposals.isEmpty && r.unscheduled.isEmpty)
    }

    @Test("两个任务不会排到同一段时间")
    func noOverlap() {
        let a = TaskItem(title: "a", list: .next, estimateMinutes: 60, dueOn: day(9))
        let b = TaskItem(title: "b", list: .next, estimateMinutes: 60, dueOn: day(9))
        let r = DeadlineScheduler.schedule(tasks: [a, b], freeByDay: [day(9): [slot(9, 9, 11)]], from: day(9))
        #expect(r.proposals.count == 2)
        let sorted = r.proposals.sorted { $0.startsAt < $1.startsAt }
        #expect(sorted[0].endsAt <= sorted[1].startsAt)
    }

    @Test("目标时间按权重分配，余数给权重大的")
    func allocateByWeight() {
        let g1 = UUID(), g2 = UUID()
        let shares = GoalTimeAllocator.allocate(weights: [(g1, 3), (g2, 1)], totalMinutes: 600)
        #expect(shares.first { $0.goalID == g1 }?.minutes == 450)
        #expect(shares.first { $0.goalID == g2 }?.minutes == 150)
        #expect(shares.reduce(0) { $0 + $1.minutes } == 600)
    }

    @Test("总量不足一个粒度或没有有效权重时不分配")
    func allocateEmpty() {
        #expect(GoalTimeAllocator.allocate(weights: [(UUID(), 1)], totalMinutes: 10).isEmpty)
        #expect(GoalTimeAllocator.allocate(weights: [(UUID(), 0)], totalMinutes: 600).isEmpty)
    }
}
