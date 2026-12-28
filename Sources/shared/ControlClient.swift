// 向后台服务请求切换模式。用 XPC 而不是 Darwin 通知：通知谁都能发，XPC 的服务端能校验对方是谁。

import Foundation
import XPC

enum Control {
    static let service = "com.macminimode.daemon.control"
    static let modeKey = "set-mode"
    static let okKey = "ok"

    /// PRIVILEGED 表示只在系统域里找这个服务，用户自己的进程没法冒充后台服务。
    static func setMode(_ mode: String, completion: @escaping (Bool) -> Void) {
        let connection = xpc_connection_create_mach_service(
            service, .main, UInt64(XPC_CONNECTION_MACH_SERVICE_PRIVILEGED))
        send(mode, over: connection, completion: completion)
    }

    static func send(_ mode: String, over connection: xpc_connection_t, completion: @escaping (Bool) -> Void) {
        xpc_connection_set_event_handler(connection) { _ in }
        xpc_connection_resume(connection)
        let message = xpc_dictionary_create(nil, nil, 0)
        xpc_dictionary_set_string(message, modeKey, mode)
        xpc_connection_send_message_with_reply(connection, message, .main) { reply in
            let ok = xpc_get_type(reply) == XPC_TYPE_DICTIONARY && xpc_dictionary_get_bool(reply, okKey)
            xpc_connection_cancel(connection)
            completion(ok)
        }
    }
}
