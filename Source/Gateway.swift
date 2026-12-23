import Foundation

enum Client: String, CaseIterable {
    case cursor, codex, claude, gemini

    var name: String {
        switch self {
        case .cursor: "Cursor"
        case .codex: "Codex"
        case .claude: "Claude Code"
        case .gemini: "Gemini CLI"
        }
    }

    var hook: String {
        switch self {
        case .cursor: "stop"
        case .gemini: "AfterAgent"
        case .claude, .codex: "Stop"
        }
    }

    var config: String {
        let file = self == .claude || self == .gemini ? "settings.json" : "hooks.json"
        return "." + rawValue + "/" + file
    }
    var statusHooks: [String] {
        switch self {
        case .cursor: []
        case .codex: ["PermissionRequest", "PostToolUse", "Interrupt"]
        case .claude: ["PermissionRequest", "PostToolUse", "PostToolUseFailure", "StopFailure"]
        case .gemini: ["Notification", "AfterTool"]
        }
    }
}

enum AgentPhase: String, Codable {
    case running, permission, completed, failed, interrupted
}

struct StatusSignal: Codable {
    let session: UUID
    let phase: AgentPhase
}

// Status messages contain only a session UUID and phase. Never forward a tool input.
final class EventGateway {
    private let name: CFString
    private var port: CFMessagePort?
    private var source: CFRunLoopSource?
    private var receive: ((String) -> Void)?
    var onStatus: ((Client, StatusSignal) -> Void)?

    init(directory: URL) {
        let path = directory.standardizedFileURL.resolvingSymlinksInPath().path
        name = "local.followup.stop.\(getuid()).\(path)" as CFString
    }

    func send(_ client: String, status: StatusSignal? = nil) -> Bool {
        guard let remote = CFMessagePortCreateRemote(nil, name) else { return false }
        guard let source = Client(rawValue: client), let index = Client.allCases.firstIndex(of: source) else { return false }
        let code = Int32(index + 1)
        let payload = status.flatMap { try? JSONEncoder().encode($0) }
        return CFMessagePortSendRequest(remote, code, payload as CFData?, 0.15, 0, nil, nil) == kCFMessagePortSuccess
    }

    func start(_ receive: @escaping (String) -> Void) -> Bool {
        if let port, CFMessagePortIsValid(port) { return true }
        stop()
        var context = CFMessagePortContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        var unused = DarwinBoolean(false)
        guard let local = CFMessagePortCreateLocal(nil, name, { _, code, payload, info in
            guard let info, Client.allCases.indices.contains(Int(code) - 1) else { return nil }
            let gateway = Unmanaged<EventGateway>.fromOpaque(info).takeUnretainedValue()
            let client = Client.allCases[Int(code) - 1]
            if let payload, CFDataGetLength(payload) > 0 {
                if CFDataGetLength(payload) < 256, let status = try? JSONDecoder().decode(StatusSignal.self, from: payload as Data) {
                    gateway.onStatus?(client, status)
                }
            } else { gateway.receive?(client.rawValue) }
            return nil
        }, &context, &unused), !unused.boolValue else { return false }
        guard let source = CFMessagePortCreateRunLoopSource(nil, local, 0) else {
            CFMessagePortInvalidate(local)
            return false
        }
        self.receive = receive
        self.port = local
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        return true
    }

    func stop() {
        if let source { CFRunLoopSourceInvalidate(source) }
        if let port { CFMessagePortInvalidate(port) }
        source = nil
        port = nil
        receive = nil
    }

    deinit { stop() }
}
