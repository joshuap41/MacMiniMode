import AppKit

func L(_ zh: String, _ en: String) -> String { en }

@main
struct MenuBarTests {
    static func main() {
        // 只有创建过 NSApplication，菜单打开时用的 eventTracking 才算进 .common。
        _ = NSApplication.shared
        var fired = 0
        let timer = ScreenLock.everySecond { fired += 1 }
        let deadline = Date().addingTimeInterval(5)
        while fired == 0, Date() < deadline { RunLoop.main.run(mode: .eventTracking, before: Date().addingTimeInterval(0.1)) }
        timer.invalidate()
        precondition(fired > 0, "The lid must still be watched while a menu is open")
        print("PASS: the lid is watched while the menu is open")

        UserDefaults.standard.removeObject(forKey: Updater.autoCheckKey)
        precondition(!Updater().autoCheck, "Automatic update checks must be off by default")
        precondition(!Updater.isTrusted(URL(fileURLWithPath: "/nonexistent.pkg")), "Unverifiable updates must be refused")
        precondition(Updater.isNewer("1.10.0", than: "1.9.9") && !Updater.isNewer("1.6.0", than: "1.6.0"))
        print("PASS: update checks are off by default, unverifiable updates are refused")

        func dims(enabled: Bool = true, closed: Bool = true, on: Bool = true, external: Bool = false) -> Bool {
            LidScreen.shouldDim(enabled: enabled, lidClosed: closed, modeOn: on, hasBuiltin: true, hasExternal: external)
        }
        precondition(dims() && !dims(enabled: false) && !dims(closed: false) && !dims(on: false) && !dims(external: true))
        print("PASS: the screen goes dark only with the lid closed, the mode on and no external display")
    }
}
