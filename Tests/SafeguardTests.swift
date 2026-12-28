import Foundation

@main
struct SafeguardTests {
    static func main() {
        var battery = BatteryCutoff()
        func at(_ percent: Int?, applies: Bool = true) -> Bool {
            battery.update(applies: applies, percent: percent)
            return battery.active
        }
        precondition(!at(21))
        precondition(at(20), "Must cut off at 20%")
        precondition(at(24), "Must stay off below 25%")
        precondition(at(nil), "A failed reading must not lift the cutoff")
        precondition(!at(25))
        precondition(!at(24), "Must not cut off again above 20%")
        precondition(at(5))
        precondition(!at(5, applies: false), "Plugging in or changing mode lifts it")
        print("PASS: battery cutoff at 20%, resumes at 25% or on power")

        var heat = HeatCutoff()
        func tick(_ thermal: ProcessInfo.ThermalState, _ now: TimeInterval, lid: Bool = true, applies: Bool = true) -> HeatCutoff.Level {
            heat.update(applies: applies, thermal: thermal, lidHoldsSleep: lid, now: now)
            return heat.level
        }
        precondition(tick(.fair, 0) == .normal)
        precondition(tick(.serious, 10) == .hot, "Must warn first")
        precondition(tick(.serious, 129) == .hot)
        precondition(tick(.fair, 130) == .normal, "Cooling down cancels the countdown")
        precondition(tick(.serious, 140) == .hot)
        precondition(tick(.serious, 259) == .hot, "The countdown must restart")
        precondition(tick(.serious, 260) == .cutoff)
        print("PASS: warns when hot, cuts off after 2 minutes")

        precondition(tick(.nominal, 300) == .cutoff, "Must stay off while the lid is closed")
        precondition(tick(.serious, 310, lid: false) == .cutoff, "Must stay off while hot")
        precondition(tick(.nominal, 320, lid: false) == .normal)
        precondition(tick(.critical, 330) == .cutoff, "Critical must cut off at once")
        precondition(tick(.critical, 340, applies: false) == .normal)
        precondition(tick(.serious, 1000) == .hot, "A new countdown must start from zero")
        print("PASS: resumes only when cool with the lid open, critical cuts off at once")
    }
}
