import AppKit
import SwiftUI
import UserNotifications

let folder = home.appendingPathComponent("Library/Application Support/FollowUp")
let saveFile = folder.appendingPathComponent("checklist.json")
let signal = folder.appendingPathComponent("refresh")

extension Client {
    static func installed() -> [Client] {
        var directories = Set(Accounts.executableDirectories)
        let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
        directories.formUnion(path.split(separator: ":").filter { $0.hasPrefix("/") }.map(String.init))
        for bin in [".npm-global/bin", ".volta/bin", ".bun/bin", "Library/pnpm", ".asdf/shims", ".local/share/mise/shims", ".claude/local"] {
            directories.insert(home.appendingPathComponent(bin).path)
        }
        return detected(in: directories) { identifier in
            guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier),
                  let executable = Bundle(url: app)?.executableURL else { return false }
            return fm.isExecutableFile(atPath: executable.path)
        }
    }

    static func detected(in directories: Set<String>, hasApp: (String) -> Bool) -> [Client] {
        allCases.filter { client in
            if client == .cursor && hasApp("com.todesktop.230313mzl4w4u92") { return true }
            if client == .codex && hasApp("com.openai.codex") { return true }
            let commands = client == .cursor ? ["cursor", "cursor-agent"] : [client.rawValue]
            return directories.contains { directory in
                commands.contains { name in
                    let path = directory + "/" + name
                    var isDirectory: ObjCBool = false
                    return fm.fileExists(atPath: path, isDirectory: &isDirectory) &&
                        !isDirectory.boolValue && fm.isExecutableFile(atPath: path)
                }
            }
        }
    }
}

final class Model: ObservableObject {
    @Published var detail: Detail?
    static let allSources = "全部来源"
    @Published var sourceFilter = Model.allSources
    @Published var installedClients = Client.installed() {
        didSet {
            if !sources.contains(sourceFilter) { sourceFilter = Self.allSources }
        }
    }
    var sources: [String] { [Self.allSources] + installedClients.map(\.name) }
    var visibleChats: [Chat] {
        let names = Set(installedClients.map(\.name))
        return chats.filter { names.contains($0.source) }
    }
    private var checkingClients = false
    func refreshClients() {
        guard !checkingClients else { return }
        checkingClients = true
        queue.async { [weak self] in
            let clients = Client.installed()
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.checkingClients = false
                if self.installedClients != clients {
                    self.installedClients = clients
                    self.updateBadge()
                }
            }
        }
    }
    @Published var pinWaitingCollapsed = UserDefaults.standard.bool(forKey: "pinWaitingCollapsed") {
        didSet { UserDefaults.standard.set(pinWaitingCollapsed, forKey: "pinWaitingCollapsed") }
    }
    func showOriginal(_ item: Entry) {
        let chat = chats.first { $0.id == item.chatID && $0.source == item.source }
            ?? Chat(id: item.chatID, source: item.source, title: item.title, date: item.date)
        detail = Detail(chat: chat, focus: item.replyID, task: item)
    }
    @Published var pinned = UserDefaults.standard.bool(forKey: "pinEnabled")
    var togglePin: (() -> Void)?
    @Published var book = Checklist() { didSet { cachedIndex = nil } }
    private var cachedIndex: TaskIndex?
    var taskIndex: TaskIndex {
        if let cachedIndex { return cachedIndex }
        let index = TaskIndex(book, at: now)
        cachedIndex = index
        return index
    }
    @Published var chats = [Chat]()
    @Published var signals = [String:AgentActivity]()
    @Published var continuations = [String:Task<Void,Never>]()
    @Published var answers = [String:String]()
    @Published var now = Date() { didSet { cachedIndex = nil } }
    @Published private var warningKey = ""
    private var warningDetail = ""
    var warning: String { tr(warningKey, warningDetail) }
    @Published var scanning = false
    @Published var organizing = false
    @Published var modelOffline = false
    @Published private(set) var engine = SummaryEngine.load()
    var aiEnabled: Bool { engine.provider != .rules }
    private var reviewJob: Task<Void, Never>?
    private var modelRetry: DispatchWorkItem?
    private var retryDelay: TimeInterval = 60
    private var initialReviews = Set<String>()
    private var findings = [String: Review]()
    @Published var last = Date.distantPast
    @Published var pulse = Date.distantPast
    @Published var lastStop = [Client:Date]()
    @Published var notifications = UserDefaults.standard.bool(forKey:"notify")
    let reader = Watcher()
    let queue = DispatchQueue(label:"Relay.reader",qos:.utility)
    var status: NSStatusItem?
    let activityFeed = ActivityFeed()
    @Published private(set) var listening = false
    @Published private(set) var gatewayReady = false
    @Published private(set) var helperError = false
    private let gateway = EventGateway(directory: folder)
    private var monitor: EventMonitor?
    private var queued = Set<Change>()
    private var queuedForce = false
    private var reminder: Timer?
    private var retry: Timer?
    private var gatewayRetry: Timer?
    private var wake: NSObjectProtocol?
    @Published var tracking = UserDefaults.standard.object(forKey: "smartTracking") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(tracking, forKey: "smartTracking")
            if tracking { checkProgress(force: true) }
            else {
                progressJob?.cancel()
                progressJob = nil
                checkingProgress = false
                for id in book.items.keys where book.isOpen(id) { book.items[id]?.follow = nil }
                save()
                updateBadge()
            }
        }
    }
    @Published private(set) var checkingProgress = false
    private var progressJob: Task<Void, Never>?
    private var progressTimer: Timer?
    var blocked = false
    init() {
        if fm.fileExists(atPath:saveFile.path) {
            do { book = try JSONDecoder().decode(Checklist.self,from:Data(contentsOf:saveFile)) }
            catch { blocked = true; warningKey = "无法读取清单，已暂停写入。请检查 checklist.json" }
        }
    }
    func save() {
        guard !blocked else { return }
        do {
            try fm.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            try JSONEncoder().encode(book).write(to:saveFile,options:.atomic)
            try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:saveFile.path)
        } catch { warningKey = "清单保存失败，请检查目录权限" }
    }
    func updateBadge() {
        let count = taskIndex.rows.filter { book.status($0.id,at:now) == "待处理" }.count
        let date = Date()
        let live = visibleChats.compactMap { chat -> ActivityFeed.Row? in
            guard let state = activity(for: chat, at: date) else { return nil }
            return ActivityFeed.Row(id: chat.sourceKey, source: chat.source, title: chat.title,
                                    phase: state.phase, updated: state.updated)
        }
        activityFeed.update(live)
        let waiting = live.filter { $0.phase == .permission }.count
        let running = live.filter { $0.phase == .running }.count
        let active = waiting > 0 ? tr("%@ 待授权", String(waiting)) : running > 0 ? tr("%@ 执行中", String(running)) : ""
        status?.button?.title = " \(count)" + (active.isEmpty ? "" : "  ·  " + active)
        status?.button?.toolTip = tr("Relay · %@ 件待处理 · %@ 执行中 · %@ 等待授权", String(count), String(running), String(waiting))
    }
    func start() {
        pulse = modified(signal)
        for client in Client.allCases {
            let stamp = modified(signal.appendingPathExtension(client.rawValue))
            lastStop[client] = max(stamp, UserDefaults.standard.object(forKey: client.rawValue + "Stop") as? Date ?? .distantPast)
        }
        try? fm.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        if let installed = Client.allCases.map({ HookSetup(client: $0) }).first(where: { $0.installed }) {
            do { try installed.updateHelper() } catch { helperError = true }
        }
        monitor = EventMonitor(databases:[state,history],projects:projectRoot,gateway:signal) { [weak self] changes in
            guard let self else { return }
            if changes.contains(.gateway) { self.pulse = modified(signal) }
            for case .stop(let client) in changes {
                self.lastStop[client] = Date()
                UserDefaults.standard.set(self.lastStop[client], forKey: client.rawValue + "Stop")
            }
            if changes.contains(.rescan) { self.listen() }
            self.scan(force:changes.contains(.rescan),changes:changes)
        }
        wake = NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.didWakeNotification,
                object:nil,queue:.main) { [weak self] _ in
            self?.listen()
            self?.scheduleReminder()
            self?.scan(force:true)
        }
        gateway.onStatus = { [weak self] client, signal in
            self?.receiveStatus(client, signal)
        }
        listen()
        progressTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.updateBadge()
            self?.checkProgress()
        }
        if let progressTimer { RunLoop.main.add(progressTimer, forMode: .common) }
        scheduleReminder()
        scan(force:true)
    }
    private func listen() {
        listening = monitor?.start() == true
        startGateway()
    }
    private func startGateway() {
        gatewayRetry?.invalidate()
        gatewayReady = gateway.start { [weak self] client in
            self?.monitor?.receivedStop(from: client)
        }
        if !gatewayReady {
            gatewayRetry = Timer.scheduledTimer(withTimeInterval: 15, repeats: false) { [weak self] _ in
                self?.startGateway()
            }
        }
    }
    private func scheduleReminder() {
        reminder?.invalidate()
        now = Date()
        let due = taskIndex.rows.filter { book.isDue($0.id, at: now) && $0.dueAlertSent != true }
        let count = book.collectDue(at:now)
        if count > 0 {
            updateBadge()
            save()
            for item in due {
                notify(tr("到时间了") + " · " + item.localizedAction, itemID: item.id)
            }
        }
        let next = book.items.keys.filter { book.isOpen($0) && book.items[$0]?.dueAlertSent != true }
            .compactMap { book.checkTime($0) }.min()
        if let next {
            reminder = Timer.scheduledTimer(withTimeInterval:max(0.1,next.timeIntervalSinceNow),repeats:false) { [weak self] _ in
                self?.scheduleReminder()
            }
        }
    }
    func scan(force:Bool = false, changes:Set<Change> = Change.allFiles) {
        if scanning {
            queued.formUnion(changes)
            queuedForce = queuedForce || force
            return
        }
        if force || changes.contains(where: {
            if case .files(let client) = $0 { return !installedClients.contains(client) }
            return false
        }) { refreshClients() }
        scanning = true
        queue.async {
            let result = self.reader.scan(force:force,changes:changes)
            DispatchQueue.main.async {
                self.scanning = false
                self.now = Date()
                self.last = self.now
                self.chats = result.chats.sorted{ $0.date > $1.date }
                self.reconcileSignals()
                if !self.blocked {
                    self.warningDetail = result.failures.joined(separator: ", ")
                    self.warningKey = result.failures.isEmpty ? "" : "%@ 读取失败，稍后自动重试"
                }
                let previous = self.book.started
                let oldIDs = Set(self.book.items.keys)
                let count = self.book.accept(result, pendingReview: self.aiEnabled && !self.modelOffline)
                let linked = self.book.fillLinks(from: self.chats)
                let resolved = !self.aiEnabled && !self.blocked && self.book.resolveLocalMerges(in: self.chats)
                if resolved { self.scheduleReminder() }
                let inserted = Set(self.book.items.keys).subtracting(oldIDs)
                self.book.filterMuted(inserted)
                let migrated = self.book.prepare(self.chats, failures: result.failures)
                if migrated {
                    for chat in self.chats {
                        for reply in chat.replies {
                            if !self.book.wasReviewed(chat, reply) { self.initialReviews.insert(chat.reviewKey(reply)) }
                        }
                    }
                }
                if migrated || linked || resolved || count > 0 || self.book.started != previous || force { self.save() }
                if force { self.modelRetry?.cancel(); self.modelRetry = nil }
                if count > 0 && !self.aiEnabled {
                    let added = self.taskIndex.newlyVisible(inserted.filter { self.book.isOpen($0) })
                    if added > 0 { self.notify(quantity("新增 %@ 件待办", added)) }
                }
                self.reviewNext()
                self.checkProgress()
                self.updateBadge()
                if self.listening && result.failures.isEmpty {
                    self.retry?.invalidate()
                    self.retry = nil
                } else if self.retry == nil {
                    self.retry = Timer.scheduledTimer(withTimeInterval:15,repeats:false) { [weak self] _ in
                        guard let self else { return }
                        self.retry = nil
                        if !self.listening { self.listen() }
                        self.scan(force:true)
                    }
                }
                if !self.queued.isEmpty {
                    let pending = self.queued
                    let full = self.queuedForce
                    self.queued.removeAll()
                    self.queuedForce = false
                    self.scan(force:full,changes:pending)
                }
            }
        }
    }
    func selectLanguage(_ choice: Language?) {
        let previous = Language.current
        LanguageSettings.shared.selection = choice
        guard Language.current != previous else { return }
        updateBadge()
        if engine.outputLanguage == nil && organizing { restartReviews() }
    }
    func configure(_ selection: SummaryEngine) {
        guard selection.valid, selection != engine, let data = try? JSONEncoder().encode(selection) else { return }
        findings.removeAll()
        engine = selection
        UserDefaults.standard.set(data, forKey: "summaryEngine")
        UserDefaults.standard.set(aiEnabled, forKey: "luna")
        restartReviews()
    }
    private func restartReviews() {
        reviewJob?.cancel()
        reviewJob = nil
        organizing = false
        modelRetry?.cancel()
        modelRetry = nil
        modelOffline = false
        retryDelay = 60
        if !aiEnabled { useLocalCandidates() }
        reviewNext()
    }
    private func useLocalCandidates() {
        let pending = Set(book.items.values.filter { $0.pendingReview == true }.map(\.id))
        guard !pending.isEmpty else { return }
        book.showOfflineCandidates()
        book.filterMuted(pending)
        save()
        updateBadge()
        checkProgress()
    }
    func queueFinding(_ text: String, for item: Entry, in chat: Chat) {
        guard !blocked, book.canResolve(item) else { return }
        let reply = Reply(text: text, date: Date(), id: UUID().uuidString)
        let source = Chat(id: chat.id, source: chat.source, title: chat.title, date: reply.date)
        let review = Review(chat: source, replies: [reply], existing: [item], candidates: [], investigationOnly: true)
        if aiEnabled {
            findings[item.id] = review
        } else if book.resolveLocalMerge(for: review) {
            scheduleReminder()
            save()
        }
    }

    private func nextFinding() -> Review? {
        guard !scanning, queued.isEmpty else { return nil }
        for (id, review) in findings {
            let item = review.existing[0]
            let text = review.replies[0].text
            let recorded = chat(for: item).map { thread in
                thread.replies.reversed().contains { reply in
                    reply.text.trimmingCharacters(in: .whitespacesAndNewlines) == text && thread.isLater(reply, than: item)
                }
            } ?? false
            if book.canResolve(item), !recorded { return review }
            findings[id] = nil
        }
        return nil
    }

    func reviewNext() {
        guard aiEnabled, !blocked, !organizing, modelRetry == nil else { return }
        let review = book.nextReview(chats) ?? nextFinding()
        let entries = review == nil ? book.pendingBriefs : []
        guard review != nil || !entries.isEmpty else {
            if !scanning { useLocalCandidates() }
            return
        }
        organizing = true
        reviewJob = Task { @MainActor [engine] in
            do {
                if let review {
                    let result = try await review.run(using: engine)
                    guard !Task.isCancelled else { return }
                    if review.investigationOnly {
                        let id = review.existing[0].id
                        guard findings[id]?.keys == review.keys else {
                            organizing = false
                            reviewNext()
                            return
                        }
                        findings[id] = nil
                    }
                    let oldIDs = Set(book.items.keys).subtracting(review.candidates.map(\.id))
                    let count = book.apply(result, for:review)
                    let historical = review.keys.isSubset(of:initialReviews)
                    initialReviews.subtract(review.keys)
                    if count > 0 && !historical {
                        let newIDs = Set(book.items.keys).subtracting(oldIDs).filter { book.isOpen($0) && book.items[$0]?.suggestion != true }
                        let visible = taskIndex.newlyVisible(newIDs) + max(0, count - newIDs.count)
                        if visible > 0 { notify(quantity("有 %@ 件新增或可继续的待办", visible)) }
                    }
                } else {
                    let briefs = try await Brief.rewrite(entries, using: engine)
                    guard !Task.isCancelled else { return }
                    book.applyBriefs(briefs, entries:entries)
                    _ = book.fillLinks(from: chats)
                }
                modelOffline = false
                retryDelay = 60
                scheduleReminder()
                save()
                updateBadge()
                organizing = false
                reviewNext()
                checkProgress()
            } catch {
                guard !Task.isCancelled else { return }
                organizing = false
                guard aiEnabled else { return }
                modelOffline = true
                useLocalCandidates()
                let retry = DispatchWorkItem { [weak self] in
                    self?.modelRetry = nil
                    self?.reviewNext()
                }
                modelRetry = retry
                DispatchQueue.main.asyncAfter(deadline: .now() + retryDelay, execute: retry)
                retryDelay = min(1800, retryDelay * 2)
            }
        }
    }
    func checkProgress(force: Bool = false) {
        guard tracking, !blocked, progressJob == nil else { return }
        let targets = book.trackingTargets(at: Date(), force: force)
        guard !targets.isEmpty else { return }
        checkingProgress = true
        progressJob = Task { @MainActor [weak self] in
            for (target, ids) in targets {
                guard !Task.isCancelled else { return }
                let state = await target.check()
                guard let self, !Task.isCancelled, self.tracking, !self.blocked else { return }
                self.now = Date()
                let alert = self.book.observe(state, target: target, ids: ids, at: self.now)
                self.save()
                self.updateBadge()
                if let alert, let record = alert.follow { self.notify(record.label + " · " + alert.localizedAction, itemID: alert.id) }
            }
            self?.checkingProgress = false
            self?.progressJob = nil
        }
    }

    func stopReview() {
        for task in continuations.values { task.cancel() }
        reviewJob?.cancel()
        progressJob?.cancel()
        progressTimer?.invalidate()
    }
    func notify(_ message:String, itemID: String? = nil) {
        guard notifications else { return }
        let content = UNMutableNotificationContent()
        content.title = "Relay"
        content.body = message
        if let itemID { content.userInfo = ["entry":itemID] }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier:UUID().uuidString,content:content,trigger:nil))
    }
    func toggleNotifications() {
        if notifications { notifications=false; UserDefaults.standard.set(false,forKey:"notify"); return }
        requestNotifications()
    }
    func requestNotifications(onGranted: (() -> Void)? = nil) {
        UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound]) { yes,error in
            DispatchQueue.main.async {
                if let error {
                    self.warningDetail = error.localizedDescription
                    self.warningKey = "无法获取通知权限：%@"
                    return
                }
                self.notifications = yes
                UserDefaults.standard.set(yes,forKey:"notify")
                if yes { onGranted?() }
                else { self.warningKey = "请在系统设置中允许 Relay 发送通知" }
            }
        }
    }
    func addStep(_ step: Entry) {
        book.items[step.id] = step
        save()
        updateBadge()
        checkProgress()
    }
    func dismissNoise(_ item: Entry) {
        book.dismissNoise(item)
        scheduleReminder()
        save()
        updateBadge()
    }
    func change(_ item:Entry,_ action:String,_ until:Date? = nil) {
        if book.items[item.id] == nil { book.items[item.id] = item }
        if item.suggestion == true && action == Bucket.inbox.rawValue {
            book.items[item.id]?.suggestion = nil
        } else {
            book.markGroup(item.id,action,until:until,at:now)
        }
        scheduleReminder()
        now = Date()
        save()
        updateBadge()
        if item.suggestion == true { checkProgress() }
    }
}
