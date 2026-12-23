import CoreServices
import Foundation

enum Change: Hashable {
    case files(Client), stop(Client), gateway, rescan
    static let allFiles = Set(Client.allCases.map(Change.files))
    static let cursor = Change.files(.cursor)
    static let codex = Change.files(.codex)
}

private func eventPath(_ url: URL) -> String {
    guard let path = realpath(url.path, nil) else { return url.path }
    defer { free(path) }
    return String(cString: path)
}

// All callbacks run on the main queue. FSEvents follows new and replaced paths.
// SQLite can keep the same WAL open across many commits, so watch writes directly too.
final class EventMonitor {
    private var stream: FSEventStreamRef?
    private var writers = [String: DispatchSourceFileSystemObject]()
    private let databasePaths: Set<String>
    private let projects: String
    private let extraRoots: [Client:String]
    private let gateway: String
    private let receive: (Set<Change>) -> Void
    private var pending = Set<Change>()
    private var delivery: DispatchWorkItem?
    private var fallback = [Change:DispatchWorkItem]()

    init(databases: [URL], projects: URL, gateway: URL, extra: [Client:URL] = transcriptRoots, receive: @escaping (Set<Change>) -> Void) {
        databasePaths = Set(databases.flatMap { url in
            let path = eventPath(url)
            return [path, path + "-wal"]
        })
        self.projects = eventPath(projects)
        extraRoots = extra.mapValues(eventPath)
        self.gateway = eventPath(gateway.deletingLastPathComponent()) + "/" + gateway.lastPathComponent
        self.receive = receive
    }

    func start() -> Bool {
        stop()
        var roots = Set(databasePaths.map { ($0 as NSString).deletingLastPathComponent })
        roots.insert(projects)
        roots.formUnion(extraRoots.values)
        roots.insert((gateway as NSString).deletingLastPathComponent)
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let flags = kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagWatchRoot
        guard let handle = FSEventStreamCreate(nil, { _, info, count, paths, flags, _ in
            guard let info else { return }
            let monitor = Unmanaged<EventMonitor>.fromOpaque(info).takeUnretainedValue()
            let names = paths.assumingMemoryBound(to: UnsafePointer<CChar>.self)
            for i in 0..<count {
                monitor.handle(String(cString: names[i]), flags[i])
            }
        }, &context, Array(roots) as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
           0.15, FSEventStreamCreateFlags(flags)) else { return false }
        FSEventStreamSetDispatchQueue(handle, .main)
        guard FSEventStreamStart(handle) else {
            FSEventStreamInvalidate(handle)
            FSEventStreamRelease(handle)
            return false
        }
        stream = handle
        for path in databasePaths { watchWrites(path) }
        return true
    }

    private func watchWrites(_ path: String) {
        guard writers[path] == nil else { return }
        let fd = open(path, O_EVTONLY | O_CLOEXEC)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd,
            eventMask: [.write, .extend, .rename, .delete, .revoke], queue: .main)
        source.setCancelHandler { close(fd) }
        source.setEventHandler { [weak self] in
            guard let self, let writer = self.writers[path] else { return }
            if !writer.data.isDisjoint(with: [.rename, .delete, .revoke]) {
                self.writers.removeValue(forKey: path)?.cancel()
                self.watchWrites(path)
            }
            self.enqueue(.codex)
        }
        writers[path] = source
        source.resume()
    }

    private func handle(_ path: String, _ flags: FSEventStreamEventFlags) {
        let lost = kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagRootChanged
        if flags & UInt32(lost) != 0 {
            enqueue(.rescan)
        } else if databasePaths.contains(path) {
            watchWrites(path)
            enqueue(.codex)
        } else if path == gateway {
            enqueue(.gateway)
        } else if let client = Client.allCases.first(where: { path == gateway + "." + $0.rawValue }) {
            enqueue(.stop(client))
        } else if let (client, root) = extraRoots.first(where: { path == $0.value || path.hasPrefix($0.value + "/") }) {
            let parts = path.dropFirst(root.count).split(separator: "/")
            let directory = flags & UInt32(kFSEventStreamEventFlagItemIsDir) != 0
            if directory && (parts.count <= 1 || (client == .gemini && parts.count == 2 && parts.last == "chats")) {
                enqueue(.files(client))
            } else if client == .claude && parts.count == 2 && path.hasSuffix(".jsonl") && !parts[1].hasPrefix("agent-") {
                enqueue(.files(client))
            } else if client == .gemini && parts.count == 3 && parts[1] == "chats" &&
                        parts[2].hasPrefix("session-") && (path.hasSuffix(".jsonl") || path.hasSuffix(".json")) {
                enqueue(.files(client))
            }
        } else if path.hasPrefix(projects + "/") &&
                    (path.contains("/agent-transcripts/") || path.hasSuffix("/agent-transcripts")) {
            enqueue(.cursor)
        }
    }

    // Bound the delay even when the assistant is streaming continuously.
    func receivedStop(from client: String) {
        if let client = Client(rawValue: client) { enqueue(.stop(client)) }
    }

    private func enqueue(_ change: Change) {
        if case .files = change {
            guard fallback[change] == nil else { return }
            let work = DispatchWorkItem { [weak self] in
                self?.fallback[change] = nil
                self?.batch(change)
            }
            fallback[change] = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
            return
        }
        if case .stop(let client) = change {
            let source = Change.files(client)
            fallback.removeValue(forKey: source)?.cancel()
            pending.insert(source)
        }
        batch(change)
    }

    private func batch(_ change: Change) {
        pending.insert(change)
        guard delivery == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let changes = self.pending
            self.pending.removeAll()
            self.delivery = nil
            self.receive(changes)
        }
        delivery = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.025, execute: work)
    }

    func stop() {
        for work in fallback.values { work.cancel() }
        fallback.removeAll()
        delivery?.cancel()
        delivery = nil
        pending.removeAll()
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            self.stream = nil
        }
        for writer in writers.values { writer.cancel() }
        writers.removeAll()
    }
    deinit { stop() }
}
