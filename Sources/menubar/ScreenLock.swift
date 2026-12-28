// 合盖时锁屏。Mac mini 模式下合盖不睡眠，系统也就不会自己锁屏，这里补上。
// 先直接锁屏；锁不上再让显示器睡眠，由系统的「立即要求输入密码」来锁。
// 后台服务里还有一道兜底，这个应用没在运行时也会让显示器睡眠。

import AppKit

final class ScreenLock {
    private typealias LockScreen = @convention(c) () -> Int32
    private let lockScreen: LockScreen?
    private var state = LidLock(steps: [.lock, .lock, .sleepDisplay])

    init() {
        // 和菜单里的「锁定屏幕」是同一个系统接口，没有公开头文件，运行时查找。
        let handle = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_LAZY)
        lockScreen = handle.flatMap { dlsym($0, "SACLockScreenImmediate") }.map { unsafeBitCast($0, to: LockScreen.self) }
    }

    /// 每秒看一次盖子。必须用 .common：默认模式的定时器在菜单打开或弹窗时会停，那时合盖就不会锁屏。
    static func everySecond(_ block: @escaping () -> Void) -> Timer {
        let timer = Timer(timeInterval: 1, repeats: true) { _ in block() }
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }

    static func isLocked() -> Bool {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        return session?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    func tick(modeOn: Bool, lidClosed: Bool) {
        // 盖子开着时不用查锁屏状态，只需要把计数清掉。
        switch state.tick(lidClosed: lidClosed, modeOn: modeOn, locked: lidClosed && Self.isLocked()) {
        case .none:
            break
        case .lock:
            if let lockScreen {
                let result = lockScreen()
                NSLog("[lock] lid closed, lock requested (%d)", result)
            } else {
                sleepDisplay()
            }
        case .sleepDisplay:
            sleepDisplay()
        }
    }

    private func sleepDisplay() {
        NSLog("[lock] lid closed, sleeping the display to lock")
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        task.arguments = ["displaysleepnow"]
        try? task.run()
    }
}
