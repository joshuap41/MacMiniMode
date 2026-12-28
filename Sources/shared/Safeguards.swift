// 电量过低或机器过热时停止防睡眠的判断逻辑。后台服务用它做决定，菜单栏应用用同样的数值写说明。

import Foundation

/// 后台服务发布在 <prefix>.safeguard 的状态，菜单栏应用据此显示提醒。只用于显示，不参与任何决定。
enum Safeguard: UInt64 {
    case none = 0, hot = 1, batteryCutoff = 2, heatCutoff = 3
}

/// 用电池硬撑时，电量降到 limit 就放行睡眠；回到 resume 以上或不再适用（接上电源、换了模式）时解除。
/// 两个数值隔开一段，免得在边界上来回切换。
struct BatteryCutoff {
    static let limit = 20
    static let resume = 25
    private(set) var active = false

    mutating func update(applies: Bool, percent: Int?) {
        guard applies else {
            active = false
            return
        }
        // 偶尔读不到电量时保持原来的判断。
        guard let percent else { return }
        if percent <= Self.limit {
            active = true
        } else if percent >= Self.resume {
            active = false
        }
    }
}

/// macOS 不向应用提供温度读数，只给四档热状态。「偏高」（serious）先提醒，持续 grace 秒就放行睡眠；
/// 「危险」（critical）立即放行。
struct HeatCutoff {
    enum Level { case normal, hot, cutoff }
    static let standardGrace: TimeInterval = 120
    let grace: TimeInterval
    private(set) var level = Level.normal
    private var hotSince: TimeInterval?

    init(grace: TimeInterval = standardGrace) { self.grace = grace }

    /// now 要用不含睡眠时间的时钟，否则睡一觉醒来会误以为一直在发热。
    /// lidHoldsSleep：盖子合着，并且系统会因此睡眠。这时即使凉下来也不恢复：
    /// 机器很可能在包里，后台短暂唤醒时恢复的话，会再次醒着发热。等开盖再说。
    mutating func update(applies: Bool, thermal: ProcessInfo.ThermalState, lidHoldsSleep: Bool, now: TimeInterval) {
        guard applies else {
            level = .normal
            hotSince = nil
            return
        }
        let hot = thermal == .serious || thermal == .critical
        if level == .cutoff {
            if !hot, !lidHoldsSleep {
                level = .normal
                hotSince = nil
            }
            return
        }
        guard hot else {
            level = .normal
            hotSince = nil
            return
        }
        let since = hotSince ?? now
        hotSince = since
        level = thermal == .critical || now - since >= grace ? .cutoff : .hot
    }
}
