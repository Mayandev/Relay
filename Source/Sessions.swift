import Foundation

let transcriptRoots: [Client:URL] = [
    .claude: home.appendingPathComponent(".claude/projects"),
    .gemini: home.appendingPathComponent(".gemini/tmp")
]

extension Chat {
    var sourceKey: String { source + ":" + id }
    var resumeCommand: String? {
        guard UUID(uuidString: id) != nil else { return nil }
        switch source {
        case Client.claude.name: return "claude --resume " + id
        case Client.gemini.name: return "gemini --resume " + id
        default: return nil
        }
    }
}

func sessionFiles(_ client: Client, root: URL) throws -> [URL] {
    guard fm.fileExists(atPath: root.path) else { return [] }
    func children(_ dir: URL) throws -> [URL] {
        try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isSymbolicLinkKey, .isDirectoryKey],
                                   options: .skipsHiddenFiles).filter {
            try $0.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false
        }
    }
    var files = [URL]()
    for project in try children(root) where project.hasDirectoryPath {
        let dir = client == .claude ? project : project.appendingPathComponent("chats")
        guard fm.fileExists(atPath: dir.path),
              try dir.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false else { continue }
        for file in try children(dir) where !file.hasDirectoryPath {
            if client == .claude {
                if file.pathExtension == "jsonl" && !file.lastPathComponent.hasPrefix("agent-") { files.append(file) }
            } else if file.lastPathComponent.hasPrefix("session-") && ["json","jsonl"].contains(file.pathExtension) {
                files.append(file)
            }
        }
    }
    return files
}

func readSession(_ client: Client, file: URL) throws -> Chat? {
    typealias Object = [String:Any]
    let data = try Data(contentsOf: file, options: .mappedIfSafe)
    let claude = client == .claude
    let legacy = file.pathExtension == "json"
    let fallback = modified(file)
    var session = file.deletingPathExtension().lastPathComponent
    var title = ""
    var replies = [Reply]()
    var links = [TaskLink]()
    var seen = Set<String>()
    var pending: Reply?
    var activity: AgentActivity?
    var directory: String?
    let iso = ISO8601DateFormatter()
    let precise = ISO8601DateFormatter()
    precise.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

    func consume(_ record: Object) {
        guard record["isSidechain"] as? Bool != true, record["isMeta"] as? Bool != true,
              record["agentId"] == nil else { return }
        if let id = record["sessionId"] as? String, !id.isEmpty { session = id }
        if let cwd = record["cwd"] as? String, cwd.hasPrefix("/") { directory = cwd }
        if let custom = record["customTitle"] as? String { title = custom }
        guard let type = record["type"] as? String else { return }
        let timestamp = record["timestamp"] as? String ?? ""
        let date = precise.date(from: timestamp) ?? iso.date(from: timestamp) ?? fallback
        if record["isApiErrorMessage"] as? Bool == true || type == "error" {
            pending = nil
            activity = AgentActivity(.failed, at: date)
            return
        }
        if type == "user" || type == "assistant" || type == "gemini" {
            activity = AgentActivity(.running, at: date)
        }
        // Some Claude versions write the text block before the final stop reason.
        if claude && type == "system" && record["subtype"] as? String == "turn_duration" {
            if let pending, seen.insert(pending.id).inserted {
                replies.append(pending)
                activity = AgentActivity(.completed, at: date)
            }
            pending = nil
            return
        }
        if type == "user" || type == "assistant" { pending = nil }
        let message = claude ? (record["message"] as? Object ?? [:]) : record
        let parts = message["content"] as? [Object] ?? []
        let text = (message["content"] as? String ?? parts.compactMap { part -> String? in
            if part["thought"] as? Bool == true || (claude && part["type"] as? String != "text") { return nil }
            return part["text"] as? String
        }.joined(separator: "\n")).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if type == "user" {
            if title.isEmpty { title = String(text.prefix(70)) }
            links += TaskLink.extract(text)
            return
        }
        if claude {
            guard type == "assistant",
                  !parts.contains(where: { $0["type"] as? String == "tool_use" }) else { return }
        } else {
            guard type == "gemini", (record["toolCalls"] as? [Any] ?? []).isEmpty,
                  !parts.contains(where: { $0["functionCall"] != nil }) else { return }
        }
        let key = (record["uuid"] ?? message["id"]) as? String ?? digest(timestamp + "\n" + text)
        let reply = Reply(text: text, date: date, id: key)
        if claude {
            guard let stop = message["stop_reason"] as? String else { pending = reply; return }
            guard ["end_turn", "stop_sequence"].contains(stop) else { return }
        }
        if seen.insert(key).inserted { replies.append(reply) }
        activity = AgentActivity(.completed, at: date)
    }

    if legacy {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? Object else { return nil }
        consume(object)
        for message in object["messages"] as? [Object] ?? [] { consume(message) }
    } else {
        for line in data.split(separator: 10) {
            guard let record = try? JSONSerialization.jsonObject(with: line) as? Object else { continue }
            let value = record["$set"] as? Object ?? record
            consume(value)
            for message in value["messages"] as? [Object] ?? [] { consume(message) }
        }
    }
    guard let activity else { return nil }
    if !claude && directory == nil {
        let marker = file.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent(".project_root")
        if let values = try? marker.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
           values.isRegularFile == true, values.isSymbolicLink == false, (values.fileSize ?? 0) < 4096,
           let path = try? String(contentsOf: marker, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
           path.hasPrefix("/") { directory = path }
    }
    return Chat(id: session, source: client.name, title: title.isEmpty ? client.name + " · " + session.prefix(8) : title,
                userLinks: links, replies: replies, date: activity.updated, activity: activity, directory: directory)
}
