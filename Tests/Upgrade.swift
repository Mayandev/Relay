import AppKit
struct Upgrade {
    @MainActor static func main() throws {
        let id = "local.followup.fixture." + UUID().uuidString
        let defaults = UserDefaults(suiteName:id)!
        defer { defaults.removePersistentDomain(forName:id) }
        precondition(SummaryEngine.load(defaults).provider == .rules)
        defaults.set(true, forKey:"luna")
        precondition(SummaryEngine.load(defaults).provider == .magpie)
        var selection = SummaryEngine(provider:.codex)
        selection.model = "gpt-6.2-sol"
        defaults.set(try JSONEncoder().encode(selection), forKey:"summaryEngine")
        precondition(SummaryEngine.load(defaults) == selection)
        let root = fm.temporaryDirectory.appendingPathComponent(id)
        defer {try? fm.removeItem(at:root)}
        let dir = root.appendingPathComponent("Library/Application Support/FollowUp")
        let app = URL(fileURLWithPath:CommandLine.arguments[1])
        let gateway = EventGateway(directory:dir)
        var received = [String]()
        for client in Client.allCases {
            let name = client.rawValue
            let setup = HookSetup(client:client,base:root,support:dir,bundle:app)
            let config = root.appendingPathComponent(client.config)
            try fm.createDirectory(at:config.deletingLastPathComponent(),withIntermediateDirectories:true)
            try Data(#"{"hooks":{"other":[{"command":"keep"}]}}"#.utf8).write(to:config)
            for _ in 0..<5 { try setup.set(true) }
            precondition(setup.installed)
            let data = try Data(contentsOf:config)
            precondition(String(decoding:data,as:UTF8.self).components(separatedBy:"followup-stop").count==2)
            precondition(gateway.start { received.append($0) })
            let process = Process()
            process.executableURL = dir.appendingPathComponent("followup-stop")
            process.arguments = [name.lowercased()]
            let pipe = Pipe()
            process.standardInput = pipe
            try process.run()
            pipe.fileHandleForWriting.write(try JSONSerialization.data(withJSONObject:["hook_event_name":client.hook,"status":"completed"]))
            pipe.fileHandleForWriting.closeFile()
            process.waitUntilExit()
            RunLoop.main.run(until:Date().addingTimeInterval(0.25))
            precondition(received.last==name.lowercased())
            if !client.statusHooks.isEmpty {
                try setup.set(true,statusOnly:true)
                try setup.set(true,statusOnly:true)
                precondition(setup.statusInstalled && setup.installed)
                let uuid = UUID()
                var phase: AgentPhase?
                gateway.onStatus = { source, signal in
                    precondition(source == client && signal.session == uuid)
                    phase = signal.phase
                }
                let hook = Process()
                hook.executableURL = process.executableURL
                hook.arguments = process.arguments
                let input = Pipe()
                hook.standardInput = input
                try hook.run()
                let payload = ["hook_event_name":client.statusHooks[0],"session_id":uuid.uuidString,
                               "notification_type":"ToolPermission","tool_input":"secret"]
                input.fileHandleForWriting.write(try JSONEncoder().encode(payload))
                input.fileHandleForWriting.closeFile()
                hook.waitUntilExit()
                RunLoop.main.run(until:Date().addingTimeInterval(0.25))
                precondition(phase == .permission)
                try setup.set(false,statusOnly:true)
                precondition(!setup.statusInstalled && setup.installed)
                try setup.set(true,statusOnly:true)
            }
            for _ in 0..<5 { try setup.set(false) }
            precondition(!setup.installed)
            let remaining = try String(contentsOf:config,encoding:.utf8)
            precondition(remaining.contains("keep") && !remaining.contains("followup-stop"))
        }
        print("PASS fresh, migrated and custom model preferences, packaged hooks, real IPC, idempotence and removal")
    }
}
