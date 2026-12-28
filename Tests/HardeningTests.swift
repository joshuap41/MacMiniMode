import Foundation
import XPC

@main
struct HardeningTests {
    static func ask(_ mode: String, requirement: String) -> (accepted: Bool, handled: [String]) {
        var handled: [String] = []
        let listener = xpc_connection_create(nil, .main)
        let control = ControlListener(listener: listener, requirement: requirement) {
            handled.append($0)
            return $0 == "on"
        }
        control.start()
        var result: Bool?
        Control.send(mode, over: xpc_connection_create_from_endpoint(xpc_endpoint_create(listener))) { result = $0 }
        let deadline = Date().addingTimeInterval(5)
        while result == nil, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        precondition(result != nil, "No answer from the listener")
        xpc_connection_cancel(listener)
        return (result!, handled)
    }

    static func main() {
        // 第一个参数是这个测试程序自己的签名要求，由 test-hardening.sh 传入。
        let own = CommandLine.arguments[1]
        precondition(geteuid() != 0, "Run without sudo: root is always accepted")

        var r = ask("on", requirement: own)
        precondition(r.accepted && r.handled == ["on"])
        r = ask("bogus", requirement: own)
        precondition(!r.accepted && r.handled == ["bogus"])
        print("PASS: the matching program can switch modes, unknown modes are refused")

        r = ask("on", requirement: #"cdhash H"0000000000000000000000000000000000000000""#)
        precondition(!r.accepted && r.handled.isEmpty, "A program with another signature must never reach the handler")
        r = ask("on", requirement: "not a requirement (")
        precondition(!r.accepted && r.handled.isEmpty, "An invalid requirement must fail closed")
        print("PASS: other programs are refused")

        var lid = LidLock(steps: [.lock, .lock, .sleepDisplay])
        precondition(lid.tick(lidClosed: false, modeOn: true, locked: false) == .none)
        precondition(lid.tick(lidClosed: true, modeOn: false, locked: false) == .none)
        precondition(lid.tick(lidClosed: true, modeOn: true, locked: false) == .lock)
        precondition(lid.tick(lidClosed: true, modeOn: true, locked: true) == .none)
        precondition(lid.tick(lidClosed: true, modeOn: true, locked: false) == .none, "Remote unlock must stay unlocked")
        precondition(lid.tick(lidClosed: true, modeOn: false, locked: false) == .none)
        precondition(lid.tick(lidClosed: true, modeOn: true, locked: false) == .none)
        precondition(lid.tick(lidClosed: false, modeOn: true, locked: false) == .none)
        precondition(lid.tick(lidClosed: true, modeOn: true, locked: false) == .lock, "Closing again must lock again")
        precondition(lid.tick(lidClosed: true, modeOn: true, locked: false) == .lock)
        precondition(lid.tick(lidClosed: true, modeOn: true, locked: false) == .sleepDisplay)
        precondition(lid.tick(lidClosed: true, modeOn: true, locked: false) == .none)
        print("PASS: locks once per lid closing, retries, then falls back")
    }
}
