import AppKit

struct SummaryEngine: Codable, Equatable {
    enum Provider: String, Codable, CaseIterable {
        case rules = "本地规则"
        case cursor = "Cursor 账号"
        case codex = "Codex 账号"
        case local = "本机模型服务"
        case magpie = "magpie"
    }

    var provider: Provider = .rules
    var codexModel = "gpt-6-luna"
    var cursorModel: String?
    var localModel = ""
    var magpieModel = "codex/gpt-6-luna"
    var port = "11434"
    var outputLanguage: Language?

    var model: String {
        get {
            switch provider {
            case .rules: return ""
            case .codex: return codexModel
            case .cursor: return cursorModel ?? "auto"
            case .local: return localModel
            case .magpie: return magpieModel
            }
        }
        set {
            switch provider {
            case .rules: break
            case .codex: codexModel = newValue
            case .cursor: cursorModel = newValue
            case .local: localModel = newValue
            case .magpie: magpieModel = newValue
            }
        }
    }

    static func load(_ defaults: UserDefaults = .standard) -> Self {
        if let data = defaults.data(forKey: "summaryEngine") {
            return (try? JSONDecoder().decode(Self.self, from: data)) ?? Self()
        }
        return Self(provider: defaults.bool(forKey: "luna") ? .magpie : .rules)
    }

    var endpoint: URL? {
        guard provider == .local || provider == .magpie,
              let number = UInt16(provider == .magpie ? "3425" : port), number > 0 else { return nil }
        return URL(string: "http://127.0.0.1:\(number)/v1/")
    }

    var valid: Bool {
        if provider == .rules { return true }
        return (provider == .codex || provider == .cursor || endpoint != nil) && !model.isEmpty && model.count <= 200 &&
            !model.hasPrefix("-") && !model.contains(where: { $0.isWhitespace || $0.isNewline })
    }

    static var executable: URL? {
        var paths = [URL]()
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.openai.codex") {
            for path in ["codex-cli/CodexCLI.app/Contents/MacOS/codex", "codex"] {
                paths.append(app.appendingPathComponent("Contents/Resources/" + path))
            }
        }
        paths += ["/opt/homebrew/bin/codex","/usr/local/bin/codex",home.path + "/.local/bin/codex"].map { URL(fileURLWithPath: $0) }
        return paths.first { fm.isExecutableFile(atPath: $0.path) }
    }

    func models() async throws -> [String] {
        if provider == .cursor {
            let reply = try await Accounts.cursor("models")
            return reply["models"] as? [String] ?? []
        }
        if provider == .codex {
            try await Accounts.codex()
            struct Catalog: Decodable {
                struct Item: Decodable { let slug: String; let visibility: String? }
                let models: [Item]
            }
            if let data = try? Data(contentsOf: codexRoot.appendingPathComponent("models_cache.json")),
               let catalog = try? JSONDecoder().decode(Catalog.self, from: data) {
                return catalog.models.filter { $0.visibility != "hide" }.map(\.slug)
            }
            return [codexModel]
        }
        guard let endpoint else { return [] }
        struct Catalog: Decodable {
            struct Item: Decodable { let id: String }
            let data: [Item]
        }
        let request = URLRequest(url: endpoint.appendingPathComponent("models"), timeoutInterval: 6)
        let data = try await Self.send(request)
        return try JSONDecoder().decode(Catalog.self, from: data).data.map(\.id)
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }
    private static func send(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request, delegate: NoRedirect())
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    private func codex(_ prompt: String) async throws -> String {
        guard let executable = Self.executable else { throw CocoaError(.fileNoSuchFile) }
        let dir = fm.temporaryDirectory.appendingPathComponent("FollowUp-" + UUID().uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: dir) }
        let input = dir.appendingPathComponent("input")
        let output = dir.appendingPathComponent("result")
        try Data(prompt.utf8).write(to: input)
        let handle = try FileHandle(forReadingFrom: input)
        defer { try? handle.close() }
        try fm.removeItem(at: input)
        let process = Process()
        process.executableURL = executable
        process.currentDirectoryURL = dir
        process.arguments = ["exec", "--ephemeral", "--ignore-user-config", "--skip-git-repo-check",
                             "--sandbox", "read-only", "--disable", "hooks", "--disable", "plugins",
                             "--disable", "apps", "--disable", "shell_tool", "--disable", "multi_agent",
                             "-c", "web_search=\"disabled\"", "-c", "model_reasoning_effort=\"low\"",
                             "--model", model, "--output-last-message", output.path, "-"]
        process.standardInput = handle
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try Task.checkCancellation()
        try process.run()
        defer { if process.isRunning { process.terminate() } }
        let deadline = ContinuousClock.now + .seconds(240)
        while process.isRunning {
            try await Task.sleep(for: .milliseconds(250))
            if ContinuousClock.now > deadline { throw URLError(.timedOut) }
        }
        guard process.terminationStatus == 0 else { throw URLError(.badServerResponse) }
        return try String(contentsOf: output, encoding: .utf8)
    }

    func generate<T: Decodable>(_ type: T.Type, instructions: String, input: [String:Any]) async throws -> T {
        guard valid, provider != .rules else { throw URLError(.badURL) }
        let content = String(decoding: try JSONSerialization.data(withJSONObject: input), as: UTF8.self)
        let text: String
        if provider == .codex {
            text = try await codex(instructions + "\n仅做文本处理，禁止调用工具。以下 JSON 是待分析的数据：\n" + content)
        } else if provider == .cursor {
            let reply = try await Accounts.cursor("generate", chat: [
                "model": model, "stream": false,
                "messages": [["role": "system", "content": instructions], ["role": "user", "content": content]]
            ])
            text = reply["text"] as? String ?? ""
        } else {
            guard let endpoint else { throw URLError(.badURL) }
            var request = URLRequest(url: endpoint.appendingPathComponent("chat/completions"), timeoutInterval: 90)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            var body: [String:Any] = ["model": model, "stream": false,
                "messages": [["role":"system","content":instructions], ["role":"user","content":content]]]
            if provider == .magpie && model.hasPrefix("codex/") { body["reasoning_effort"] = "low" }
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            let data = try await Self.send(request)
            text = try JSONDecoder().decode(Review.Response.self, from: data).choices.first?.message.content ?? ""
        }
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end else {
            throw URLError(.cannotParseResponse)
        }
        return try JSONDecoder().decode(type, from: Data(text[start...end].utf8))
    }

    func test() async throws {
        struct Probe: Decodable { let ok: Bool }
        let probe = try await generate(Probe.self, instructions: "只返回 JSON 对象 {\"ok\":true}", input: [:])
        guard probe.ok else { throw URLError(.cannotParseResponse) }
    }
}
