// macmini-moded — 插电时禁止睡眠（合盖也继续跑），拔电时恢复正常睡眠。
// 以 root 身份作为 LaunchDaemon 运行；--dry-run 只打印不执行。
// 测试用参数（仅 --dry-run 下生效，正式运行时一律忽略）：
//   --simulate-power=ac|battery、--simulate-battery=<百分比>、--simulate-thermal=nominal|fair|serious|critical、
//   --simulate-lid=open|closed|docked（docked：合盖但接着外接显示器）、--simulate-locked=yes|no
//   --simulate-file=<路径>：每次对账时重读，每行一个「power=battery」这样的设置，优先于上面的参数，用来模拟状态变化
//   --tick=<秒>、--heat-grace=<秒>：缩短对账间隔和过热等待，让测试跑得快
// --log-file=<路径> 把日志写到指定文件。
// 切换模式走 XPC（ControlListener.swift），只接受 root 和我们自己的菜单栏应用；当前模式用 Darwin 通知发布在 <prefix>.state。
// --dry-run 不经过 launchd、没有 XPC 服务，改用通知切换：com.macminimode.dryrun.set-auto / set-on / set-off。
// --set-mode=auto|on|off：命令行切换用，向正在运行的服务发请求后退出，需要 root。

import Foundation
import IOKit
import IOKit.ps
import IOKit.pwr_mgt
import notify
import XPC

let dryRun = CommandLine.arguments.contains("--dry-run")
let notifyPrefix = dryRun ? "com.macminimode.dryrun" : "com.macminimode"
let modeFile = "/var/db/macmini-mode"
setvbuf(stdout, nil, _IOLBF, 0)

func argValue(_ name: String) -> String? {
    CommandLine.arguments.first { $0.hasPrefix(name + "=") }.map { String($0.dropFirst(name.count + 1)) }
}
let logFile = argValue("--log-file") ?? "/var/log/macmini-mode.log"
let logToFile = !dryRun || argValue("--log-file") != nil
/// 模拟的状态；不是 --dry-run 或没有设置时为 nil，用真实状态。
func simulated(_ key: String) -> String? {
    guard dryRun else { return nil }
    if let path = argValue("--simulate-file"), let text = try? String(contentsOfFile: path, encoding: .utf8),
       let line = text.split(separator: "\n").last(where: { $0.hasPrefix(key + "=") }) {
        return String(line.dropFirst(key.count + 1))
    }
    return argValue("--simulate-" + key)
}
func testInterval(_ name: String) -> TimeInterval? {
    dryRun ? argValue(name).flatMap { TimeInterval($0) }.flatMap { $0 > 0 ? $0 : nil } : nil
}
let tick = testInterval("--tick") ?? 5
let heatGrace = testInterval("--heat-grace") ?? HeatCutoff.standardGrace

// 界面和日志跟随系统首选语言：中文环境用中文，其余用英文。
let isChinese = Locale.preferredLanguages.first?.hasPrefix("zh") ?? false
func L(_ zh: String, _ en: String) -> String { isChinese ? zh : en }

enum Mode: UInt64, CaseIterable {
    case auto = 0, on = 1, off = 2

    var name: String {
        switch self {
        case .auto: return "auto"
        case .on: return "on"
        case .off: return "off"
        }
    }

    var label: String {
        switch self {
        case .auto: return L("自动", "Automatic")
        case .on: return L("始终开启", "Always On")
        case .off: return L("始终关闭", "Always Off")
        }
    }
}

if let requested = argValue("--set-mode") {
    guard geteuid() == 0 else {
        fputs(L("需要 root 权限", "This needs root") + "\n", stderr)
        exit(1)
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 5) { exit(1) }
    Control.setMode(requested) { exit($0 ? 0 : 1) }
    dispatchMain()
}

enum State {
    nonisolated(unsafe) static var mode = Mode.auto
    nonisolated(unsafe) static var applied: Bool?
    nonisolated(unsafe) static var stateToken: Int32 = 0
    nonisolated(unsafe) static var assertion: IOPMAssertionID = 0
    nonisolated(unsafe) static var overrides = 0
    nonisolated(unsafe) static var burstStart = Date.distantPast
    nonisolated(unsafe) static var burst = 0
    nonisolated(unsafe) static var overridesToken: Int32 = 0
    nonisolated(unsafe) static var battery = BatteryCutoff()
    nonisolated(unsafe) static var heat = HeatCutoff(grace: heatGrace)
    nonisolated(unsafe) static var safeguardToken: Int32 = 0
    nonisolated(unsafe) static var safeguard = Safeguard.none
    // 锁屏由菜单栏应用负责；等一轮还没锁上（比如它没在运行）才由这里兜底。
    nonisolated(unsafe) static var lidLock = LidLock(steps: [.none, .sleepDisplay])
}

func log(_ message: String) {
    let line = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
    guard logToFile else {
        print(line, terminator: "")
        return
    }
    // 每写一行都重新打开文件：清理类软件会删掉 /var/log 下的文件，这样删了也能自己重建。
    var info = stat()
    if stat(logFile, &info) == 0, info.st_size > 1_000_000 {
        rename(logFile, logFile + ".1")
    }
    let fd = open(logFile, O_WRONLY | O_APPEND | O_CREAT, 0o644)
    guard fd >= 0 else { return }
    _ = line.withCString { write(fd, $0, strlen($0)) }
    close(fd)
}

func onACPower() -> Bool {
    if let power = simulated("power") { return power == "ac" }
    let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
    let type = IOPSGetProvidingPowerSourceType(info).takeUnretainedValue() as String
    return type == kIOPSACPowerValue
}

func batteryPercent() -> Int? {
    if let percent = simulated("battery") { return Int(percent) }
    let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
    for source in IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef] {
        guard let desc = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
              desc[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
              let percent = desc[kIOPSCurrentCapacityKey] as? Int else { continue }
        return percent
    }
    return nil
}

func rootDomainFlag(_ key: String) -> Bool {
    let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
    guard root != 0 else { return false }
    defer { IOObjectRelease(root) }
    let value = IORegistryEntryCreateCFProperty(root, key as CFString, kCFAllocatorDefault, 0)?
        .takeRetainedValue()
    return (value as? Bool) ?? false
}

func lidClosed() -> Bool {
    simulated("lid").map { $0 != "open" } ?? rootDomainFlag("AppleClamshellState")
}

/// 内核自己的判断：插着电并接着外接显示器时，合盖不会睡眠。
func lidCausesSleep() -> Bool {
    simulated("lid").map { $0 != "docked" } ?? rootDomainFlag("AppleClamshellCausesSleep")
}

func thermalState() -> ProcessInfo.ThermalState {
    let levels: [String: ProcessInfo.ThermalState] = [
        "nominal": .nominal, "fair": .fair, "serious": .serious, "critical": .critical]
    return simulated("thermal").flatMap { levels[$0] } ?? ProcessInfo.processInfo.thermalState
}

@discardableResult
func pmset(_ args: [String]) -> Bool {
    if dryRun {
        log("[dry-run] pmset \(args.joined(separator: " "))")
        return true
    }
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
    task.arguments = args
    do {
        try task.run()
        task.waitUntilExit()
    } catch {
        log("pmset \(args.joined(separator: " ")) \(L("启动失败", "failed to launch")): \(error.localizedDescription)")
        return false
    }
    if task.terminationStatus != 0 {
        log("pmset \(args.joined(separator: " ")) \(L("退出码", "exited with status")) \(task.terminationStatus)")
        return false
    }
    return true
}

/// 只看模式和供电，不考虑电量和温度。
func modeWantsAwake() -> Bool {
    switch State.mode {
    case .auto: return onACPower()
    case .on: return true
    case .off: return false
    }
}

func wantsMacMiniMode() -> Bool {
    modeWantsAwake() && !State.battery.active && State.heat.level != .cutoff
}

// 「始终开启」时用电池硬撑，电量低了就放行睡眠，免得直接断电。
func updateBattery() {
    let was = State.battery.active
    State.battery.update(applies: State.mode == .on && !onACPower(), percent: batteryPercent())
    // 是切换模式导致的解除就不用记了，模式切换本身已经有一行日志。
    guard State.battery.active != was, State.mode == .on else { return }
    log(State.battery.active
        ? L("电量降到 \(BatteryCutoff.limit)% 或以下，停止防睡眠", "Battery at or below \(BatteryCutoff.limit)%: no longer keeping the Mac awake")
        : L("电量或供电已恢复，低电量保护解除", "Battery or power is back: low-battery protection lifted"))
}

// 过热时先提醒，一直不降就放行睡眠。只在本服务让机器醒着时才管，其余时候交给系统。
func updateHeat() {
    let was = State.heat.level
    State.heat.update(applies: modeWantsAwake() && !State.battery.active,
                      thermal: thermalState(),
                      lidHoldsSleep: lidClosed() && lidCausesSleep(),
                      now: ProcessInfo.processInfo.systemUptime)
    guard State.heat.level != was else { return }
    switch State.heat.level {
    case .hot:
        log(L("机器温度偏高，\(Int(heatGrace)) 秒内不降就停止防睡眠",
              "The Mac is running hot: sleep will be allowed if it stays hot for \(Int(heatGrace)) seconds"))
    case .cutoff:
        log(L("机器过热，停止防睡眠", "The Mac is too hot: no longer keeping it awake"))
    case .normal:
        log(L("过热保护解除", "Heat protection lifted"))
    }
}

func publishSafeguard() {
    let now: Safeguard
    if State.battery.active {
        now = .batteryCutoff
    } else {
        switch State.heat.level {
        case .normal: now = .none
        case .hot: now = .hot
        case .cutoff: now = .heatCutoff
        }
    }
    guard now != State.safeguard else { return }
    State.safeguard = now
    notify_set_state(State.safeguardToken, now.rawValue)
    notify_post("\(notifyPrefix).safeguard")
}

// 第二道保险。disablesleep 管的是合盖睡眠，但别的程序改电源设置时会把它清掉；
// 这个断言管空闲睡眠，在 disablesleep 被清掉到我们补回去之间，机器不会因为没人操作而睡着。
func holdAssertion(_ on: Bool) {
    guard !dryRun else { return }
    if on, State.assertion == 0 {
        var id: IOPMAssertionID = 0
        let result = IOPMAssertionCreateWithName(
            "PreventSystemSleep" as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "Mac mini Mode" as CFString, &id)
        if result == kIOReturnSuccess {
            State.assertion = id
        } else {
            log(L("创建防睡眠断言失败", "Could not create the sleep assertion") + " (\(result))")
        }
    } else if !on, State.assertion != 0 {
        let result = IOPMAssertionRelease(State.assertion)
        guard result == kIOReturnSuccess else {
            log(L("释放防睡眠断言失败", "Could not release the sleep assertion") + " (\(result))")
            return
        }
        State.assertion = 0
    }
}

func sync() {
    updateBattery()
    updateHeat()
    publishSafeguard()
    let want = wantsMacMiniMode()
    holdAssertion(want)
    // 以系统里的真实值为准，别的工具或手动 pmset 改掉了也要纠正回来。
    let current = dryRun ? State.applied : rootDomainFlag("SleepDisabled")
    guard want != current else {
        State.applied = want
        return
    }
    let overridden = State.applied == want
    if overridden {
        // 万一对方也是一被改就立刻改回去，两边会无休止地拉锯。每 10 秒最多纠正 5 次，其余的留给下一轮。
        let now = Date()
        if now.timeIntervalSince(State.burstStart) > 10 {
            State.burstStart = now
            State.burst = 0
        }
        State.burst += 1
        guard State.burst <= 5 else { return }
    }
    guard pmset(["-a", "disablesleep", want ? "1" : "0"]) else { return }
    State.applied = want
    if overridden {
        // 有的机器上每隔几分钟就会被改一次，只记前几次和之后每 50 次，免得日志刷屏。
        State.overrides += 1
        notify_set_state(State.overridesToken, UInt64(State.overrides))
        if State.overrides <= 3 || State.overrides % 50 == 0 {
            log(L("睡眠设置被其他程序改动，已恢复为 disablesleep \(want ? 1 : 0)（第 \(State.overrides) 次）",
                  "Sleep setting was changed by another program; restored disablesleep \(want ? 1 : 0) (#\(State.overrides))"))
        }
        return
    }
    let reason: String
    if State.battery.active {
        reason = L("电量不足", "Battery low")
    } else if State.heat.level == .cutoff {
        reason = L("机器过热", "Too hot")
    } else if State.mode == .auto {
        reason = want ? L("接入电源", "On AC power") : L("使用电池", "On battery")
    } else {
        reason = State.mode.label
    }
    let outcome = want
        ? L("Mac mini 模式开启 (disablesleep 1)", "Mac mini mode on (disablesleep 1)")
        : L("Mac mini 模式关闭 (disablesleep 0)", "Mac mini mode off (disablesleep 0)")
    log("\(reason) → \(outcome)")

    // 清掉 disablesleep 并不会让已经合盖的机器自己睡下去，这里补一脚，免得在包里发热。
    // AppleClamshellCausesSleep 是内核自己的判断：接着外接显示器时为 No，就不打扰。
    if !want {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            guard !wantsMacMiniMode(),
                  lidClosed(), lidCausesSleep() else { return }
            log(L("已合盖且允许睡眠 → 立即睡眠", "Lid closed and sleep allowed → sleeping now"))
            pmset(["sleepnow"])
        }
    }
}

/// 控制台上有人登录着、并且没有锁屏。没人登录时停在登录窗口，不需要锁。
func consoleUnlocked() -> Bool {
    if let locked = simulated("locked") { return locked == "no" }
    let root = IORegistryGetRootEntry(kIOMainPortDefault)
    guard root != 0 else { return false }
    defer { IOObjectRelease(root) }
    let users = IORegistryEntryCreateCFProperty(root, "IOConsoleUsers" as CFString, kCFAllocatorDefault, 0)?
        .takeRetainedValue() as? [[String: Any]] ?? []
    return users.contains {
        $0["kCGSSessionOnConsoleKey"] as? Bool == true
            && $0["kCGSessionLoginDoneKey"] as? Bool == true
            && $0["CGSSessionScreenIsLocked"] as? Bool != true
    }
}

func lockIfLidClosed() {
    let lidClosed = lidClosed()
    let action = State.lidLock.tick(lidClosed: lidClosed, modeOn: State.applied == true,
                                    locked: lidClosed && !consoleUnlocked())
    guard action == .sleepDisplay else { return }
    log(L("已合盖但屏幕没有锁定 → 让显示器睡眠以触发锁屏", "Lid closed but the screen is not locked → sleeping the display to lock it"))
    pmset(["displaysleepnow"])
}

func publishMode() {
    notify_set_state(State.stateToken, State.mode.rawValue)
    notify_post("\(notifyPrefix).state")
}

func setMode(_ mode: Mode) {
    // 退出时会再次请求关闭；即使模式已经是 off，也重试保存和应用，修复先前的失败。
    guard mode != State.mode || mode == .off else { return }
    if mode != State.mode {
        log(L("模式切换为：", "Mode set to: ") + mode.label)
    }
    State.mode = mode
    if !dryRun {
        do {
            try mode.name.write(toFile: modeFile, atomically: true, encoding: .utf8)
        } catch {
            log(L("保存模式失败", "Failed to save mode") + ": \(error.localizedDescription)")
        }
    }
    publishMode()
    sync()
}

func shutdown(_ name: String) {
    log(L("收到 \(name)，恢复 disablesleep 0 后退出", "Received \(name), restoring disablesleep 0 and exiting"))
    pmset(["-a", "disablesleep", "0"])
    exit(0)
}

var signalSources: [DispatchSourceSignal] = []
for (sig, name) in [(SIGTERM, "SIGTERM"), (SIGINT, "SIGINT")] {
    signal(sig, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
    source.setEventHandler { shutdown(name) }
    source.resume()
    signalSources.append(source)
}

guard let runLoopSource = IOPSNotificationCreateRunLoopSource({ _ in sync() }, nil)?.takeRetainedValue() else {
    log(L("无法注册电源变化通知", "Could not register for power source notifications"))
    exit(1)
}
CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .defaultMode)

if !dryRun,
   let saved = try? String(contentsOfFile: modeFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
   let mode = Mode.allCases.first(where: { $0.name == saved }) {
    State.mode = mode
}

notify_register_check("\(notifyPrefix).state", &State.stateToken)
// 菜单栏的体检窗口从这里读「被其他程序改动了多少次」。
notify_register_check("\(notifyPrefix).overrides", &State.overridesToken)
notify_set_state(State.overridesToken, 0)
notify_register_check("\(notifyPrefix).safeguard", &State.safeguardToken)
notify_set_state(State.safeguardToken, Safeguard.none.rawValue)
// 正式运行时绝不监听切换通知：Darwin 通知不带发送者身份，任何本机程序都能发。
var commandTokens: [Int32] = []
var controlListener: ControlListener?
if dryRun {
    for mode in Mode.allCases {
        var token: Int32 = 0
        notify_register_dispatch("\(notifyPrefix).set-\(mode.name)", &token, .main) { _ in setMode(mode) }
        commandTokens.append(token)
    }
} else {
    controlListener = ControlListener(
        listener: xpc_connection_create_mach_service(
            Control.service, .main, UInt64(XPC_CONNECTION_MACH_SERVICE_LISTENER)),
        requirement: clientRequirement
    ) { name in
        guard let mode = Mode.allCases.first(where: { $0.name == name }) else { return false }
        setMode(mode)
        return true
    }
    controlListener?.start()
}

// 别的程序改电源设置时会顺带清掉 disablesleep（实测有机器每 10 分钟被清一次）。
// 系统在设置变化时会发这个通知，但通知到达时新值还没写进内核，所以收到后隔一小会儿再对几次账。
var prefsToken: Int32 = 0
notify_register_dispatch("com.apple.system.powermanagement.prefschange", &prefsToken, .main) { _ in
    for delay in [0, 0.2, 1, 2.5] {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { sync() }
    }
}

// 兜底：万一漏掉通知（比如睡眠期间拔电），每 5 秒对一次账。只读一个系统属性，开销可以忽略。
let timer = DispatchSource.makeTimerSource(queue: .main)
timer.schedule(deadline: .now() + tick, repeating: tick)
timer.setEventHandler {
    sync()
    lockIfLidClosed()
}
timer.resume()

// 热状态变化时立即对一次账，持续时间靠上面的定时器来数。
// 必须先读一次 thermalState，系统才会发这个通知。
_ = ProcessInfo.processInfo.thermalState
NotificationCenter.default.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main) { _ in
    sync()
}

log(L("macmini-moded 启动", "macmini-moded started") + (dryRun ? " (dry-run)" : "")
    + L("，模式：", ", mode: ") + State.mode.label)
publishMode()
sync()
CFRunLoopRun()
