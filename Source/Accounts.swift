import AppKit
import Security
import CryptoKit

enum AccountError: Error {
    case missing, signIn, keychain, failed
}

enum Accounts {
    static var executableDirectories: [String] {
        var paths = ["/opt/homebrew/bin","/usr/local/bin",home.path + "/.local/bin"]
        let versions = home.appendingPathComponent(".nvm/versions/node")
        let names = (try? fm.contentsOfDirectory(atPath: versions.path)) ?? []
        paths += names.filter { matches($0, #"^v\d+\.\d+\.\d+$"#) }
            .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
            .map { versions.appendingPathComponent($0 + "/bin").path }
        return paths
    }

    private static let cursorService = Bundle.main.bundleIdentifier ?? "local.followup.tasks"
    private static let cursorLabel = "Relay · Cursor"
    private static let key: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: cursorService,
        kSecAttrAccount as String: "Cursor"
    ]

    private static func hasCursorAccount() throws -> Bool {
        var query = key
        query[kSecReturnAttributes as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return false }
        guard status == errSecSuccess, let attributes = result as? [String: Any] else { throw AccountError.keychain }
        let label = attributes[kSecAttrLabel as String] as? String ?? ""
        if label.isEmpty || label == cursorService {
            let change = [kSecAttrLabel as String: cursorLabel]
            let update = SecItemUpdate(key as CFDictionary, change as CFDictionary)
            if update == errSecItemNotFound { return false }
            guard update == errSecSuccess else { throw AccountError.keychain }
        }
        return true
    }

    private static func credential() throws -> Data? {
        guard try hasCursorAccount() else { return nil }
        var query = key
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw AccountError.keychain }
        return data
    }

    static func disconnectCursor() throws {
        let status = SecItemDelete(key as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw AccountError.keychain }
        UserDefaults.standard.set(true, forKey: "cursorDisconnected")
    }

    static func reuseCursorIfAvailable() async throws {
        guard !UserDefaults.standard.bool(forKey: "cursorDisconnected"), try !hasCursorAccount() else { return }
        let paths = [home.path + "/.local/bin/cursor-agent", "/opt/homebrew/bin/cursor-agent", "/usr/local/bin/cursor-agent"]
        guard let cli = paths.first(where: { fm.isExecutableFile(atPath: $0) }) else { return }
        guard let output = try? await run(URL(fileURLWithPath: cli), arguments: ["status"], seconds: 10),
              String(decoding: output, as: UTF8.self).localizedCaseInsensitiveContains("logged in as") else { return }
        _ = try await cursor("cli")
    }

    private static func save(_ data: Data) throws {
        let value: [String: Any] = [kSecValueData as String: data, kSecAttrLabel as String: cursorLabel]
        let status = SecItemUpdate(key as CFDictionary, value as CFDictionary)
        if status == errSecItemNotFound {
            var item = key.merging(value) { _, new in new }
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw AccountError.keychain }
        } else if status != errSecSuccess { throw AccountError.keychain }
    }

    // Unlink before writing. Credentials and prompts never appear on the command line.
    private static func anonymousFile(in directory: URL) throws -> FileHandle {
        let url = directory.appendingPathComponent(UUID().uuidString)
        guard fm.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
            throw AccountError.failed
        }
        let file = try FileHandle(forUpdating: url)
        try fm.removeItem(at: url)
        return file
    }

    static func run(_ executable: URL, arguments: [String], input: Data? = nil,
                    seconds: Int, executableDirectory: URL? = nil, project: URL? = nil) async throws -> Data {
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: dir) }
        let source = try anonymousFile(in: dir)
        let result = try anonymousFile(in: dir)
        defer { try? source.close(); try? result.close() }
        if let input {
            try source.write(contentsOf: input)
            try source.seek(toOffset: 0)
        }
        let process = Process()
        process.executableURL = executable
        process.currentDirectoryURL = project ?? dir
        process.arguments = arguments
        process.standardInput = source
        process.standardOutput = result
        process.standardError = FileHandle.nullDevice
        if input != nil {
            process.environment = ["HOME": home.path, "PATH": "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin:" + home.path + "/.local/bin",
                                   "XDG_DATA_HOME": dir.path, "TMPDIR": dir.path]
        }
        if let directory = executableDirectory {
            var environment = ProcessInfo.processInfo.environment
            environment["PATH"] = directory.path + ":/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
            environment["CI"] = "true"
            process.environment = environment
        }
        try Task.checkCancellation()
        try process.run()
        defer { if process.isRunning { process.terminate() } }
        let deadline = ContinuousClock.now + .seconds(seconds)
        while process.isRunning {
            try await Task.sleep(for: .milliseconds(150))
            if ContinuousClock.now >= deadline { throw URLError(.timedOut) }
        }
        try Task.checkCancellation()
        try result.seek(toOffset: 0)
        let bytes = try result.readToEnd() ?? Data()
        guard process.terminationStatus == 0 else { throw AccountError.failed }
        return bytes
    }

    static func codex(login: Bool = false) async throws {
        guard let cli = SummaryEngine.executable else { throw AccountError.missing }
        do {
            _ = try await run(cli, arguments: login ? ["login"] : ["login", "status"], seconds: login ? 300 : 12)
        } catch AccountError.failed { throw AccountError.signIn }
    }

    static func cursor(_ action: String, chat: [String: Any]? = nil) async throws -> [String: Any] {
        let bundle = Bundle.main
        guard let script = bundle.url(forResource: "bridge", withExtension: "mjs", subdirectory: "CursorBridge"),
              let node = await CursorRuntime.find() else { throw AccountError.missing }
        var request: [String: Any] = ["action": action]
        let signingIn = action == "browser" || action == "cli"
        if !signingIn {
            guard let data = try credential() else { throw AccountError.signIn }
            request["auth"] = try JSONSerialization.jsonObject(with: data)
        }
        request["chat"] = chat
        let data = try await run(node, arguments: [script.path], input: JSONSerialization.data(withJSONObject: request),
                                 seconds: action == "browser" ? 300 : action == "generate" ? 200 : 45)
        guard let reply = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw AccountError.failed }
        if let error = reply["error"] as? String { throw error == "auth" ? AccountError.signIn : AccountError.failed }
        if signingIn {
            guard let auth = reply["auth"] as? [String: Any] else { throw AccountError.signIn }
            try Task.checkCancellation()
            try save(JSONSerialization.data(withJSONObject: auth))
            UserDefaults.standard.removeObject(forKey: "cursorDisconnected")
            return [:]
        }
        return reply
    }
}

// Only the Cursor account adapter needs Node. Verify the exact executable
// before passing it a credential, including when reusing a local installation.
enum CursorRuntime {
    static let version = "v24.23.0"
    #if arch(arm64)
    static let cpu = "arm64"
    static let downloadSize = "53 MB"
    private static let archiveHash = "fceeebf57c1f4f18aa6aa92114e60e3a55fa8a31210fffac52a2886b24a957c6"
    private static let binaryHash = "894ae01870116658d6b7e55b0af48100b27f2929cd42a9da3b75be23efa7197e"
    #else
    static let cpu = "x64"
    static let downloadSize = "55 MB"
    private static let archiveHash = "fea7684ed898b204119a840a8283e7062eb61c5a185c1965996d2ebfc36ef666"
    private static let binaryHash = "7281c6e841c1528b6cb17b0af38f7dde3ebf28ea2f561c11237fb843ac6d7331"
    #endif
    private static let name = "node-\(version)-darwin-\(cpu)"
    static let directory = home.appendingPathComponent("Library/Application Support/FollowUp/Runtime")
    private static let binary = name + "/bin/node"

    private static func matches(_ file: URL, hash: String) -> Bool {
        guard let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { return false }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() == hash
    }

    static func find(in candidates: [URL]? = nil) async -> URL? {
        let paths = candidates ?? [
            directory.appendingPathComponent(binary),
            home.appendingPathComponent(".nvm/versions/node/\(version)/bin/node"),
            URL(fileURLWithPath: "/usr/local/bin/node"),
            URL(fileURLWithPath: "/opt/homebrew/bin/node")
        ]
        for path in paths where fm.isExecutableFile(atPath: path.path) {
            let resolved = path.resolvingSymlinksInPath()
            if matches(resolved, hash: binaryHash) { return resolved }
        }
        return nil
    }

    static func download() async throws {
        let url = URL(string: "https://nodejs.org/dist/\(version)/\(name).tar.gz")!
        let (archive, response) = try await URLSession.shared.download(from: url)
        defer { try? fm.removeItem(at: archive) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw AccountError.failed }
        try await install(archive, in: directory)
    }

    static func install(_ archive: URL, in root: URL) async throws {
        guard matches(archive, hash: archiveHash) else { throw AccountError.failed }
        let staging = root.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: staging) }
        _ = try await Accounts.run(URL(fileURLWithPath: "/usr/bin/tar"),
            arguments: ["-xzf", archive.path, "-C", staging.path, binary, name + "/LICENSE"], seconds: 60)
        guard await find(in: [staging.appendingPathComponent(binary)]) != nil else { throw AccountError.failed }
        try Task.checkCancellation()
        let destination = root.appendingPathComponent(name)
        let extracted = staging.appendingPathComponent(name)
        if fm.fileExists(atPath: destination.path) {
            _ = try fm.replaceItemAt(destination, withItemAt: extracted)
        } else {
            try fm.moveItem(at: extracted, to: destination)
        }
    }
}
