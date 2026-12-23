import AppKit
import CryptoKit

@main struct Properties {
    static let now = Date(timeIntervalSince1970: 1700000000)
    static let uuid = "00000000-0000-0000-0000-000000000123"
    static func chat(_ text: String, _ source: String = "Codex") -> Chat {
        Chat(id: uuid, source: source, title: "测试", replies: [Reply(text: text, date: now, id: "r")], date: now)
    }

    static func mr(_ n: Int, target: Int? = nil) -> Review.Result.TaskItem {
        .init(reply: 0, kind: "mr", title: "确认 MR !\(n) 合入", description: "检查评审状态",
              waiting: true, minutes: 1, category: "合并", existingIndex: target, checkAt: nil,
              linkIndices: [-1, 0, 1, 500])
    }

    static func requests() {
        for n in 1...60 {
            let numbers = [n, n + 100]
            for separator in [" 和 ", " 是否合入\n请确认 "] {
                let text = numbers.map { "[MR !\($0)](https://example.org/merge_requests/\($0)?ref=1#888)" }
                    .joined(separator: separator)
                let chats = ["Cursor", "Codex"].map { chat("请确认 " + text + " 是否合入", $0) }
                var book = Checklist()
                for thread in chats {
                    let entries = extract(thread)
                    precondition(entries.count == 2, "MR count \(entries.count) for \(text)")
                    let snapshot = Snapshot(chats: [thread], tasks: entries)
                    _ = book.accept(snapshot)
                    precondition(book.accept(snapshot) == 0)
                    let review = book.nextReview([thread])!
                    let result = Review.Result(tasks: numbers.reversed().map { mr($0) }, resolved: [])
                    precondition(book.apply(result, for: review) == 2)
                    precondition(book.apply(result, for: review) == 0)
                    for entry in entries {
                        let item = book.items[entry.id]!
                        let number = TaskLink.mrNumber(entry.displayAction)!
                        precondition(item.links?.count == 1 && item.links?.first?.url.lastPathComponent == number)
                        precondition(TaskLink.mrNumber(item.displayAction) == number && item.taskType == "合并请求")
                        let expected = thread.source == "Cursor" ? "cursor://anysphere.cursor-deeplink/agent?id=" : "codex://threads/"
                        precondition(item.conversationURL?.absoluteString == expected + uuid)
                    }
                }
                precondition(book.items.count == 4 && book.nextReview(chats) == nil)
                let due = now.addingTimeInterval(60)
                precondition(book.collectDue(at: due) == 4)
                let thread = chats[0]
                let prior = book.items.values.first { $0.source == thread.source }!
                let reply = Reply(text: "仍在评审", date: now, id: "next")
                let update = Review(chat: thread, replies: [reply], existing: [prior], candidates: [])
                let same = mr(Int(TaskLink.mrNumber(prior.displayAction)!)!, target: 0)
                for index in [-1, 1, Int.max] {
                    let proof = Review.Resolution(existingIndex: index, reply: 0, evidence: reply.text, confidence: "high")
                    precondition(book.apply(.init(tasks: [], resolved: [proof]), for: update) == 0)
                    precondition(!book.wasReviewed(thread, reply))
                }
                _ = book.apply(.init(tasks: [same], resolved: []), for: update)
                precondition(book.collectDue(at: due) == 0)
                let oldID = digest(thread.id + "r确认 MR 合入")
                var legacy = Checklist()
                legacy.items[oldID] = Entry(thread, thread.replies[0], "确认 MR 合入", "确认 MR !\(n) 合入", unique: oldID)
                legacy.mark(oldID, "已完成")
                _ = legacy.accept(Snapshot(tasks: extract(thread)))
                precondition(legacy.items.count == 2 && legacy.completed == [oldID])
                legacy.reviewed = [thread.id + ":r"]
                precondition(legacy.nextReview([thread]) == nil)
            }
        }
        print("PASS MR splitting, reversed results, links, source isolation, legacy IDs and alerts")
    }

    @MainActor static func states() throws {
        let model = Model()
        model.blocked = true
        model.notifications = false
        let thread = chat("请确认 MR !123 是否合入")
        let entry = extract(thread).first!
        let id = entry.id
        let actions = ["已完成", "已忽略", "等待中", "稍后", "待处理"]
        for sequence in 0..<3125 {
            var book = Checklist()
            book.items[id] = entry
            var code = sequence
            for _ in 0..<5 {
                let action = actions[code % actions.count]
                code /= actions.count
                let time = now.addingTimeInterval(1)
                book.mark(id, action, until: action == "稍后" ? time : nil)
                precondition(book.status(id, at: now) == action && !book.canUpdate(id))
                precondition(book.completed.isDisjoint(with: book.ignored))
                precondition(book.collectDue(at: now) == 0)
                precondition(book.collectDue(at: time) == (action == "稍后" ? 1 : 0))
                precondition(book.collectDue(at: time) == 0)
                precondition(book.status(id, at: time) == (action == "稍后" ? "待处理" : action))
            }
            book.mark("missing", "已完成")
            precondition(!book.completed.contains("missing"))
            let restored = try JSONDecoder().decode(Checklist.self, from: JSONEncoder().encode(book))
            precondition(restored.status(id, at: now) == book.status(id, at: now))
            let update = Review(chat: thread, replies: thread.replies, existing: [entry], candidates: [])
            _ = book.apply(.init(tasks: [mr(456, target: 0)], resolved: []), for: update)
            precondition(book.items[id]?.displayAction == entry.displayAction)
        }
        model.now = now
        for active in 0...9 {
            for waiting in 0...9 {
                model.book = Checklist()
                for i in 0..<(active + waiting) {
                    var item = Entry(thread, thread.replies[0], "检查界面", String(i))
                    item.waiting = i >= active
                    if item.waiting == true { item.suggestedDate = now.addingTimeInterval(5) }
                    model.book.items[item.id] = item
                }
                for collapsed in [true, false] {
                    model.pinWaitingCollapsed = collapsed
                    let groups = PinGroups(model)
                    precondition(groups.active.count == active && groups.waiting.count == waiting)
                    precondition((55...315).contains(groups.height))
                    model.now = now.addingTimeInterval(5)
                    precondition(PinGroups(model).active.count == active + waiting)
                    model.now = now
                }
            }
        }
        var fresh = entry
        fresh.action = "保留最新文案"
        model.book.items[id] = fresh
        model.change(entry, "已完成")
        precondition(model.book.items[id]?.action == fresh.action)
        print("PASS 3125 five-step state sequences, persistence, stale UI actions and 200 Pin layouts")
    }

    @MainActor static func inputs() throws {
        for length in 0...128 {
            let token = String(repeating: "Z", count: length + 200)
            for prefix in ["Bearer ", "token=", "https://example.org/path?q=", "api_key: "] {
                let value = "验收👩‍💻" + prefix + token
                let clipped = Review.clip(value, to: length)
                precondition(clipped.count <= length && !clipped.contains("Z"))
                let original = SHA256.hash(data: Data(value.utf8)).map { String(format:"%02x", $0) }.joined()
                precondition(digest(value) == original)
            }
            var thread = chat("")
            thread.replies = (0..<length).map { Reply(text: "验收", date: now, id: String($0)) }
            var book = Checklist()
            var count = 0
            while let review = book.nextReview([thread]) {
                precondition((1...5).contains(review.replies.count))
                count += review.replies.count
                precondition(count <= length)
                _ = book.apply(.init(tasks: [], resolved: []), for: review)
            }
            precondition(count == length)
        }
        for prefix in ["- [x] ", "> ", "例如", "~~~swift\n"] {
            precondition(extract(chat(prefix + "请确认 MR !19 是否合入")).isEmpty)
        }
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        for number in 1...50 {
            let url = "https://example.org/a_(b)?id=\(number)&x=a%20b#anchor"
            let links = TaskLink.extract("[预览](\(url))，\(url)。 file:///tmp/a https://u:p@example.org javascript:foo")
            precondition(links.count == 1 && links[0].url.absoluteString == url)
            for compact in [true, false] {
                TaskLinkButton(links: links, compact: compact).copy(links[0], to: pasteboard)
                precondition(pasteboard.string(forType: .string) == url)
            }
        }
        for port in [-1, 0, 1, 11434, 65535, 65536] {
            var engine = SummaryEngine(provider: .local)
            engine.port = String(port)
            engine.model = "local"
            precondition(engine.valid == (1...65535).contains(port))
        }
        let old = Data(#"{"provider":"magpie","codexModel":"gpt-6-luna","localModel":"","magpieModel":"codex/gpt-6-luna","port":"11434"}"#.utf8)
        let migrated = try JSONDecoder().decode(SummaryEngine.self, from: old)
        precondition(migrated.provider == .magpie && migrated.model == "codex/gpt-6-luna")
        print("PASS masking, hash compatibility, batch bounds, negative examples, links, pasteboard and settings")
    }

    @MainActor static func languages() throws {
        precondition(Language.preferred(["fr-FR", "ja-JP"]) == .japanese)
        precondition(Language.preferred(["zh-HK"]) == .traditional)
        precondition(Language.preferred(["zh-Hant-TW"]) == .traditional)
        precondition(Language.preferred(["zh-CN"]) == .simplified)
        precondition(Language.preferred(["en-US"]) == .english)
        precondition(Language.preferred(["fr"]) == .english)
        let model = Model()
        let previous = LanguageSettings.shared.selection
        defer { model.selectLanguage(previous) }
        let entry = extract(chat("请确认 MR !118 是否合入")).first!
        model.book = Checklist()
        model.book.items[entry.id] = entry
        model.book.mark(entry.id, "等待中")
        let labels: [Language:String] = [.simplified:"等待中", .traditional:"等待中", .english:"Waiting", .japanese:"待機中"]
        for language in Language.allCases {
            model.selectLanguage(language)
            precondition(tr(Bucket.waiting.rawValue) == labels[language])
            precondition(model.book.status(entry.id, at: now) == "等待中")
            precondition(PinGroups(model).waiting.count == 1 && entry.localizedAction.contains("!118"))
            precondition(Review.instructions(language).contains(language.rawValue))
            let sample = Review.example(language)
            var item = entry
            item.action = sample.title
            item.reason = sample.description
            precondition(item.mergeConfirmation && item.taskType == "合并请求")
            item.action = "Check if MR !118 was merged and deploy"
            precondition(!item.mergeConfirmation)
        }
        model.selectLanguage(.english)
        precondition(quantity("%@ 条回复", 1) == "1 reply" && quantity("%@ 条回复", 2) == "2 replies")
        precondition(Brief.valid("Verify the playback controls in a narrow window", "", language: .english))
        precondition(extract(chat("請確認 MR !118 是否已合併")).first?.kind == "确认 MR 合入")
        precondition(extract(chat("MR !118 のマージ状況を確認してください")).first?.kind == "确认 MR 合入")
        precondition(extract(chat("Please check if MR !118 was merged")).first?.kind == "确认 MR 合入")
        print("PASS four languages, region fallback, plural forms, stable waiting state and merge checks")
    }

    @MainActor static func updates() {
        let installed = RelayRelease("0.9.12")!
        precondition(RelayRelease("0.10.0")!.isNewer(than: installed))
        precondition(RelayRelease("1.0.0")!.isNewer(than: installed))
        precondition(!installed.isNewer(than: installed))
        precondition(!RelayRelease("0.9.2")!.isNewer(than: installed))
        for invalid in ["", "1.0", "1..0", "0.1.3-beta", "1.0.0/other", "1.00.0", "1.0.-1"] {
            precondition(RelayRelease(invalid) == nil)
        }
        let suite = "relay.updates." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(now, forKey: "lastUpdateCheck")
        defaults.set("0.10.0", forKey: "latestRelease")
        let updates = AppUpdates(version: installed.version, defaults: defaults)
        precondition(updates.available?.page.absoluteString == "https://github.com/Mayandev/Relay/releases/tag/v0.10.0")
        precondition(!updates.isDue(at: now.addingTimeInterval(86399)))
        precondition(updates.isDue(at: now.addingTimeInterval(86400)))
        updates.automatic = false
        let upgraded = AppUpdates(version: "0.10.0", defaults: defaults)
        precondition(upgraded.available == nil && !upgraded.isDue(at: now.addingTimeInterval(86401)))
        print("PASS stable release ordering, daily update interval, saved opt-out and post-upgrade state")
    }

    @MainActor static func main() async throws {
        precondition(home.path == CommandLine.arguments[3])
        updates()
        try languages()
        requests()
        try states()
        try inputs()
        try tracking()
        try resolutions()
        try await externalFollowUp()
        try relays()
        try sessions()
        try Upgrade.main()
        try await SwitchCheck.main()
        try await continuation()
    }
}
