import SQLite3
import Foundation

struct Snapshot {
    var chats = [Chat]()
    var tasks = [Entry]()
    var failures = [String]()
}

// data_version is meaningful only across reads on the same SQLite connection.
// Replacements get a new connection even when their versions happen to match.
private final class DatabaseVersion {
    private var handle: OpaquePointer?
    private var inode: ino_t?
    private var previous: Int64?
    deinit { sqlite3_close(handle) }

    func changed(_ url: URL) throws -> Bool {
        var info = stat()
        guard stat(url.path, &info) == 0 else { throw CocoaError(.fileReadUnknown) }
        if handle == nil || inode != info.st_ino {
            sqlite3_close(handle)
            handle = nil
            previous = nil
            guard sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
                sqlite3_close(handle)
                handle = nil
                throw CocoaError(.fileReadUnknown)
            }
            inode = info.st_ino
        }
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(handle, "PRAGMA data_version", -1, &statement, nil) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_ROW else { throw CocoaError(.fileReadUnknown) }
        let version = sqlite3_column_int64(statement, 0)
        defer { previous = version }
        return previous != version
    }
}

final class Watcher {
    let codex: URL
    let messages: URL
    let projects: URL
    let titles: URL
    private let topicsVersion = DatabaseVersion()
    private let historyVersion = DatabaseVersion()
    private var codexTasks = [Entry]()
    private var cursorTasks = [Entry]()
    private struct Stamp: Equatable {
        let modified: Date?
        let size: Int?
        let inode: UInt64?
        init(_ url: URL) throws {
            let values = try url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey, .fileIdentifierKey])
            modified = values.contentModificationDate
            size = values.fileSize
            inode = values.fileIdentifier
        }
    }
    private let extraRoots: [Client:URL]
    private var extraFiles = [Client:[URL:Stamp]]()
    private var extraChats = [Client:[URL:Chat]]()
    private var extraSessions = [Client:[Chat]]()
    private var extraTasks = [Client:[Entry]]()
    private var cursorFiles = [URL:Stamp]()
    private var cursorChats = [Chat]()
    private var codexChats = [Chat]()
    private var failures = Set<String>()
    init(codex: URL = state, messages: URL = history, projects: URL = projectRoot, titles: URL = cursorDB, extra: [Client:URL] = transcriptRoots) {
        self.extraRoots = extra
        self.codex = codex
        self.messages = messages
        self.projects = projects
        self.titles = titles
    }
    func scan(force:Bool = false, changes:Set<Change> = Change.allFiles) -> Snapshot {
        var result = Snapshot()
        let both = force || changes.contains(.gateway) || changes.contains(.rescan)
        if both || changes.contains(.codex) {
            do {
                if fm.fileExists(atPath:codex.path) {
                    let topicsChanged = try topicsVersion.changed(codex)
                    let messagesChanged = try historyVersion.changed(messages)
                    if force || topicsChanged || messagesChanged || failures.contains("Codex") || codexChats.isEmpty {
                        let chats = try readCodex(state:codex,history:messages)
                        let old = Dictionary(uniqueKeysWithValues: codexChats.map { ($0.id, $0) })
                        let previous = Dictionary(grouping: codexTasks, by: \.chatID)
                        codexTasks = chats.flatMap { chat -> [Entry] in
                            if let prior = old[chat.id], prior.title == chat.title, prior.replies == chat.replies {
                                return previous[chat.id] ?? []
                            }
                            return extract(chat)
                        }
                        codexChats = chats
                    }
                } else {
                    codexChats = []
                    codexTasks = []
                }
                failures.remove("Codex")
            } catch { failures.insert("Codex") }
        }
        if both || changes.contains(.cursor) {
            do {
                let files = fm.fileExists(atPath:projects.path) ? try transcripts(projectRoot:projects) : []
                let stamps = try Dictionary(uniqueKeysWithValues: files.map { ($0, try Stamp($0)) })
                let paths = Set(stamps.keys).union(cursorFiles.keys)
                let changed = Set(paths.filter { force || stamps[$0] != cursorFiles[$0] }
                    .map { $0.deletingPathExtension().lastPathComponent })
                if !changed.isEmpty {
                    // A Cursor chat can span several projects. Rebuild all copies of affected IDs.
                    let affected = files.filter { changed.contains($0.deletingPathExtension().lastPathComponent) }
                    let updated = try readCursor(affected,cursorDB:titles)
                    cursorChats.removeAll { changed.contains($0.id) }
                    cursorChats += updated
                    cursorTasks.removeAll { changed.contains($0.chatID) }
                    cursorTasks += updated.flatMap(extract)
                    cursorFiles = stamps
                }
                failures.remove("Cursor")
            } catch { failures.insert("Cursor") }
        }
        for (client, root) in extraRoots where both || changes.contains(.files(client)) {
            do {
                let files = try sessionFiles(client, root: root)
                let stamps = try Dictionary(uniqueKeysWithValues: files.map { ($0, try Stamp($0)) })
                let old = extraFiles[client] ?? [:]
                if force || stamps != old {
                    var cache = (extraChats[client] ?? [:]).filter { stamps[$0.key] != nil }
                    for file in files where force || old[file] != stamps[file] {
                        cache[file] = try readSession(client, file: file)
                    }
                    // Gemini may retain the old JSON after conversion to JSONL.
                    let chats = Dictionary(grouping: cache.values, by: \.id).values.compactMap { group in
                        group.max { $0.date < $1.date }
                    }
                    extraFiles[client] = stamps
                    extraChats[client] = cache
                    extraTasks[client] = chats.flatMap(extract)
                    extraSessions[client] = chats
                }
                failures.remove(client.name)
            } catch { failures.insert(client.name) }
        }
        result.chats = codexChats + cursorChats + extraSessions.values.flatMap { $0 }
        result.failures = failures.sorted()
        result.tasks = codexTasks + cursorTasks + extraTasks.values.flatMap { $0 }
        return result
    }
}

struct Checklist: Codable {
    var reviewed: Set<String>?
    var baseline: Set<String>?
    var categoryNames: [String:[String:String]]?
    var items = [String:Entry]()
    var completed = Set<String>()
    var ignored = Set<String>()
    var later = [String:Date]()
    var started = Set<String>()
    mutating func accept(_ snapshot:Snapshot, pendingReview: Bool = false) -> Int {
        var newCount = 0
        for entry in snapshot.tasks {
            let key = entry.chatID + ":" + entry.replyID
            if items[entry.id] != nil || reviewed?.contains(entry.source + ":" + key) == true ||
                reviewed?.contains(key) == true { continue }
            if entry.kind == "确认 MR 合入",
               let old = items[digest(entry.chatID + entry.replyID + entry.kind)],
               old.source == entry.source,
               TaskLink.mrNumber(old.displayAction) == TaskLink.mrNumber(entry.displayAction) { continue }
            if started.contains(entry.source) { newCount += 1 }
            items[entry.id] = entry
            if pendingReview { items[entry.id]?.pendingReview = true }
        }
        for source in Client.allCases.map(\.name) where !snapshot.failures.contains(source) {
            started.insert(source)
        }
        return newCount
    }
    func isOpen(_ id: String) -> Bool {
        !completed.contains(id) && !ignored.contains(id)
    }
    func canUpdate(_ id: String) -> Bool {
        guard let item = items[id] else { return false }
        return isOpen(id) && later[id] == nil && item.kind != "手动添加" && item.manualState != true
    }
    func checkTime(_ id: String) -> Date? {
        later[id] ?? items[id]?.suggestedDate
    }
    func isDue(_ id: String, at date: Date) -> Bool {
        isOpen(id) && (checkTime(id) ?? .distantFuture) <= date
    }
    func status(_ id:String, at date:Date) -> String {
        if completed.contains(id) { return "已完成" }
        if ignored.contains(id) { return "已忽略" }
        if items[id]?.suggestion == true { return "建议" }
        if let time = later[id], time > date { return "稍后" }
        if isDue(id, at:date) || items[id]?.followNeedsAction == true { return "待处理" }
        if items[id]?.waiting == true || items[id]?.suggestedDate != nil { return "等待中" }
        return "待处理"
    }
    mutating func collectDue(at date: Date) -> Int {
        let due = items.keys.filter { isDue($0, at:date) && items[$0]?.dueAlertSent != true }
        for id in due {
            if let time = later.removeValue(forKey:id) { items[id]?.suggestedDate = time }
            items[id]?.dueAlertSent = true
        }
        return due.count
    }
    mutating func mark(_ id:String,_ action:String,until:Date? = nil) {
        guard items[id] != nil else { return }
        completed.remove(id)
        ignored.remove(id)
        later[id] = until
        items[id]?.manualState = true
        items[id]?.resolutionEvidence = nil
        items[id]?.pendingReview = nil
        items[id]?.suggestion = nil
        items[id]?.mutedKey = nil
        items[id]?.prerequisite = nil
        items[id]?.follow = nil
        items[id]?.suggestedDate = nil
        items[id]?.dueAlertSent = nil
        items[id]?.waiting = action == "等待中"
        if action == "已完成" { completed.insert(id) }
        if action == "已忽略" { ignored.insert(id) }
    }
}
