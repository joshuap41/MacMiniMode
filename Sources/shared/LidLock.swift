// 合盖锁屏的判断逻辑，菜单栏应用和后台服务共用。
// 每次合盖只锁一次：确认锁上之后，远程解锁继续使用不会被反复锁回去；开盖后重新计。

struct LidLock {
    enum Action { case none, lock, sleepDisplay }

    /// 合盖后还没锁上时，每次 tick 依次执行的动作。全部试完仍未锁上就放弃，等下次合盖。
    let steps: [Action]
    private var step = 0
    private var done = false

    init(steps: [Action]) { self.steps = steps }

    mutating func tick(lidClosed: Bool, modeOn: Bool, locked: Bool) -> Action {
        guard lidClosed else {
            step = 0
            done = false
            return .none
        }
        // 模式关闭时合盖会正常睡眠，由系统自己锁屏。
        guard modeOn, !done else { return .none }
        if locked || step >= steps.count {
            done = true
            return .none
        }
        defer { step += 1 }
        return steps[step]
    }
}
