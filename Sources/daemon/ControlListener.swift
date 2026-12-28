// 接收切换模式的请求，只听两种来源：
//   - root 进程（本来就能直接改 pmset，拦它没有意义）
//   - 代码签名符合 requirement 的程序，也就是和本服务一起构建出来的菜单栏应用
// 校验由系统按对方进程的真实签名来做，不看进程名或路径。

import Foundation
import XPC

final class ControlListener {
    private let listener: xpc_connection_t
    private let requirement: String
    private let handler: (String) -> Bool

    init(listener: xpc_connection_t, requirement: String, handler: @escaping (String) -> Bool) {
        self.listener = listener
        self.requirement = requirement
        self.handler = handler
    }

    func start() {
        xpc_connection_set_event_handler(listener) { [self] event in
            if xpc_get_type(event) == XPC_TYPE_CONNECTION { accept(event) }
        }
        xpc_connection_resume(listener)
    }

    private func accept(_ peer: xpc_connection_t) {
        var allowed = true
        if xpc_connection_get_euid(peer) != 0 {
            // 设置失败就当作不可信，直接断开。
            allowed = xpc_connection_set_peer_code_signing_requirement(peer, requirement) == 0
        }
        xpc_connection_set_event_handler(peer) { [self] message in
            guard allowed, xpc_get_type(message) == XPC_TYPE_DICTIONARY,
                  let reply = xpc_dictionary_create_reply(message) else { return }
            let mode = xpc_dictionary_get_string(message, Control.modeKey).map { String(cString: $0) }
            xpc_dictionary_set_bool(reply, Control.okKey, mode.map(handler) ?? false)
            xpc_connection_send_message(peer, reply)
        }
        xpc_connection_resume(peer)
        if !allowed { xpc_connection_cancel(peer) }
    }
}
