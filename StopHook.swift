import Foundation

@main struct StopHook {
    static func main() {
        let input = FileHandle.standardInput.readDataToEndOfFile()
        defer { print("{}") }
        guard CommandLine.arguments.count == 2,
              let event = try? JSONSerialization.jsonObject(with: input) as? [String: Any] else { return }
        let source = CommandLine.arguments[1]
        let name = event["hook_event_name"] as? String
        guard let client = Client(rawValue: source), event["parent_agent_id"] as? String == nil else { return }
        let directory = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
        let gateway = EventGateway(directory: directory)
        if let name, client.statusHooks.contains(name) {
            guard event["agent_id"] as? String == nil,
                  let id = event["session_id"] as? String, let uuid = UUID(uuidString: id) else { return }
            let phase: AgentPhase
            switch name {
            case "PermissionRequest": phase = .permission
            case "Notification":
                guard event["notification_type"] as? String == "ToolPermission" else { return }
                phase = .permission
            case "Interrupt": phase = .interrupted
            case "StopFailure": phase = .failed
            default: phase = .running
            }
            _ = gateway.send(source, status: StatusSignal(session: uuid, phase: phase))
            return
        }
        if client == .cursor {
            guard (name == nil || name == client.hook), event["status"] as? String == "completed" else { return }
        } else {
            guard name == client.hook, event["agent_id"] as? String == nil else { return }
        }
        if gateway.send(source) { return }
        let destination = directory.appendingPathComponent("refresh." + source)
        let stamp = String(Date().timeIntervalSince1970)
        try? Data(stamp.utf8).write(to: destination, options: .atomic)
    }
}
