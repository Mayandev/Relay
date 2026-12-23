import Foundation
import Combine

extension Properties {
    @MainActor static func externalFollowUp() async throws {
        let github = "https://github.com/demo/player/pull/43"
        let gitlab = "https://gitlab.com/team/sub/player/-/merge_requests/43"
        let preview = "https://player-a13.vercel.app"
        let dashboard = "https://vercel.com/team/player/abcdefghijklmnopqr"
        for address in ["https://github.com.bad.site/a/b/pull/4", "https://gitlab.com/group/a/-/merge_requests/x",
                        "https://vercel.com/team/player/settings", "https://foo.vercel.app.bad.site", "https://user@foo.vercel.app"] {
            precondition(FollowTarget(URL(string:address)!) == nil)
        }
        let gh = FollowTarget(URL(string:github + "/files?tab=foo#bar")!)!
        let gl = FollowTarget(URL(string:gitlab)!)!
        let vc = FollowTarget(URL(string:preview + "/test?key=removed")!)!
        let project = FollowTarget(URL(string:dashboard)!)!
        precondition(gh.command.prefix(3) == ["pr", "view", github])
        precondition(gl.command.last == "projects/team%2Fsub%2Fplayer/merge_requests/43")
        precondition(vc.command == ["api", "/v13/deployments/player-a13.vercel.app", "-X", "GET"])
        precondition(project.command == ["api", "/v13/deployments/dpl_abcdefghijklmnopqr", "-X", "GET", "--scope", "team"])
        func decode(_ target: FollowTarget, _ object: [String:Any]) -> FollowState {
            target.decode(try! JSONSerialization.data(withJSONObject: object))
        }
        precondition(decode(gh,["url":github,"state":"OPEN","statusCheckRollup":[["state":"SUCCESS"],["conclusion":"FAILURE"]]]) == .failed)
        precondition(decode(gh,["url":github,"state":"OPEN","reviewDecision":"CHANGES_REQUESTED"]) == .changes)
        precondition(decode(gh,["url":github+"0","state":"MERGED"]) == .unavailable)
        precondition(decode(gl,["web_url":gitlab,"state":"opened","head_pipeline":["status":"manual"]]) == .ciManual)
        precondition(decode(gl,["web_url":gitlab,"state":"merged"]) == .merged)
        precondition(decode(project,["name":"player","id":"dpl_abcdefghijklmnopqr","readyState":"READY"]) == .previewReady)
        precondition(decode(vc,["url":"other.vercel.app","readyState":"READY"]) == .unavailable)
        precondition(decode(vc,["url":"player-a13.vercel.app","readyState":"ERROR"]) == .stopped)
        let thread = chat("请确认 PR #43 是否合入 " + github)
        var book = Checklist()
        book.started.insert(thread.source)
        let rules = extract(thread)
        _ = book.accept(Snapshot(chats:[thread], tasks:rules),pendingReview:true)
        _ = book.fillLinks(from:[thread])
        precondition(TaskIndex(book,at:now).rows.isEmpty && book.trackingTargets(at:now).isEmpty)
        book.showOfflineCandidates()
        let original = TaskIndex(book,at:now).rows.first!
        let step = original.nextStep("验收发布页",after:original.trackableLinks.first!,at:now)!
        book.items[step.id] = step
        book = try JSONDecoder().decode(Checklist.self, from:JSONEncoder().encode(book))
        let ids = book.trackingTargets(at:now)[gh]!
        precondition(ids.count == 2)
        _ = book.observe(.failed,target:gh,ids:ids,at:now)
        precondition(book.status(step.id,at:now) == "等待中")
        let alert = book.observe(.merged,target:gh,ids:ids,at:now)
        precondition(alert?.id == step.id && book.status(step.id,at:now) == "待处理")
        precondition(book.completed == [original.id])
        precondition(book.observe(.merged,target:gh,ids:ids,at:now) == nil)
        let uncertain = chat("界面已改好")
        let model = Model()
        model.blocked = true
        model.book = Checklist()
        _ = model.book.accept(Snapshot(tasks:extract(uncertain)))
        let suggestion = model.book.items.values.first!
        precondition(model.book.status(suggestion.id,at:now) == "建议" && PinGroups(model).active.isEmpty)
        model.change(suggestion,"待处理")
        precondition(PinGroups(model).active.count == 1)
        model.dismissNoise(suggestion)
        let duplicate = Entry(uncertain,uncertain.replies[0],suggestion.kind,suggestion.excerpt,unique:"second")
        model.book.items[duplicate.id] = duplicate
        model.book.filterMuted([duplicate.id])
        precondition(model.book.ignored.contains(duplicate.id))
        model.book.mark(suggestion.id,"待处理")
        precondition(model.book.items[suggestion.id]?.mutedKey == nil)
        let linked = chat("PR #43 合入后请检查页面布局 " + github)
        precondition(extract(linked).contains { $0.kind == "检查界面" && $0.prerequisite == gh })
        var chain = Checklist()
        _ = chain.accept(Snapshot(tasks:extract(linked)))
        _ = chain.fillLinks(from:[linked])
        let keys = chain.trackingTargets(at:now)[gh]!
        let follow = chain.observe(.merged,target:gh,ids:keys,at:now)
        precondition(keys.count == 2 && chain.completed.count == 1 && follow?.kind == "检查界面")
        for (text, quote, confidence, accepted) in [
            ("请检查页面布局", "请检查页面布局", "high", true),
            ("请检查页面布局", "请检查页面布局", "low", false),
            ("请检查页面布局", "请检查其他界面", "high", false),
            ("示例：请检查页面布局", "请检查页面布局", "high", false)
        ] {
            let source = chat(text)
            var draft = Checklist()
            _ = draft.accept(Snapshot(tasks:extract(source)),pendingReview:true)
            let review = draft.nextReview([source])!
            let task = Review.Result.TaskItem(reply:0, kind:"ui", title:"检查布局", description:"", waiting:false,
                minutes:1, category:nil, existingIndex:nil, checkAt:nil, linkIndices:nil, evidence:quote, confidence:confidence)
            let added = draft.apply(.init(tasks:[task],resolved:[]),for:review)
            let entry = TaskIndex(draft,at:now).rows.first!
            precondition(added == (accepted ? 1 : 0))
            precondition((entry.suggestion == true) != accepted && (entry.suggestedDate != nil) == accepted)
            precondition(draft.collectDue(at:now.addingTimeInterval(90)) == added)
        }
        let fake = home.appendingPathComponent(".local/bin")
        try fm.createDirectory(at: fake,withIntermediateDirectories:true)
        for (target,output,expected) in [(gh, "{\"url\":\"\(github)\",\"state\":\"MERGED\"}", FollowState.merged),
                                         (gl, "{\"web_url\":\"\(gitlab)\",\"state\":\"closed\"}", .closed),
                                         (vc, "{\"url\":\"player-a13.vercel.app\",\"readyState\":\"BUILDING\"}", .deploying)] {
            guard let platform = target.platform else { preconditionFailure() }
            let cli = fake.appendingPathComponent(platform.rawValue)
            defer { try? fm.removeItem(at:cli) }
            let script = "#!/bin/sh\ntest \"$*\" = '\(target.command.joined(separator:" "))' || exit 1\necho '\(output)'\n"
            try script.write(to:cli,atomically:true,encoding:.utf8)
            try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:cli.path)
            if platform.executable == cli {
                let observed = await target.check()
                precondition(observed == expected)
            }
        }
        print("PASS external CLI adapters, URL binding, suggestions, reversible mute, deferred handoff and one-shot alerts")
    }
    @MainActor static func relays() throws {
        let mr = "https://gitlab.com/demo/sample/-/merge_requests/73"
        var book = Checklist()
        func add(_ id: String, _ source: String, _ title: String, _ link: String) {
            let thread = chat(title + " " + link, source)
            var entry = Entry(thread,thread.replies[0],"确认 MR 合入",title,unique:id)
            entry.action = title
            entry.waiting = id == "a"
            entry.links = thread.replies[0].links
            book.items[id] = entry
        }
        add("a","Cursor","确认 MR !73 是否已合入",mr)
        add("b","Codex","跟进 MR !73 合入状态",mr+"?ref=1")
        add("c","Codex","请求评审 MR !73",mr)
        add("d","Claude Code","确认 MR !73 是否已合入",mr.replacingOccurrences(of:"demo",with:"other"))
        add("e","Gemini CLI","确认 MR !73 是否已合入","")
        let index = TaskIndex(book,at:now)
        precondition(index.rows.count == 4 && index.members["a"]?.count == 2)
        precondition(index.rows.contains { $0.id == "b" })
        precondition(index.otherSteps(book.items["a"]!).map(\.id) == ["c"])
        precondition(TaskIndex(book,at:now,source:"Cursor").rows.first?.id == "a")
        let model = Model()
        model.now = now
        model.book = book
        precondition(PinGroups(model).active.count == 4 && PinGroups(model).waiting.isEmpty)
        book.markGroup("b","已完成",at:now)
        precondition(book.completed == ["a","b"])
        book = try JSONDecoder().decode(Checklist.self,from:JSONEncoder().encode(book))
        book.markGroup("a","待处理",at:now)
        precondition(book.completed.isEmpty && TaskIndex(book,at:now).rows.count == 4)
        let item = book.items["a"]!
        precondition(item.reviewInvitation?.contains(mr) == true && item.followUpPrompt.contains(mr))
        let thread = chat("test")
        let cli = chat("test", "Gemini CLI")
        let command = cli.continuationCommand("it’s 'quoted'\n第二行")!
        precondition(command.contains("--resume " + uuid) && command.contains("'\\''") && !command.contains("\n"))
        model.chats = [thread]
        model.receiveStatus(.codex,StatusSignal(session:UUID(uuidString:uuid)!,phase:.permission))
        precondition(model.activity(for:thread,at:Date())?.phase == .permission)
        precondition(model.activity(for:thread,at:Date().addingTimeInterval(2000)) == nil)
        model.receiveStatus(.codex,StatusSignal(session:UUID(uuidString:uuid)!,phase:.running))
        precondition(model.activity(for:thread,at:Date())?.phase == .running)
        precondition(model.activity(for:chat("test","Cursor"),at:Date()) == nil)
        let feed = ActivityFeed()
        let recent = ActivityFeed.Row(id:"1",source:"Codex",title:"done",phase:.completed,updated:now)
        let waiting = ActivityFeed.Row(id:"2",source:"Cursor",title:"ask",phase:.permission,updated:now.addingTimeInterval(-120))
        var refreshes = 0
        let token = feed.$rows.sink { _ in refreshes += 1 }
        feed.update([recent, waiting])
        for _ in 0..<100 { feed.update([recent, waiting]) }
        feed.update([waiting, recent])
        precondition(feed.rows == [waiting, recent] && refreshes == 2)
        precondition(waiting.elapsed(at: now) == tr("%@ 分钟前", "2") && recent.elapsed(at: now) == tr("刚刚"))
        feed.update([])
        precondition(feed.rows.isEmpty && refreshes == 3)
        token.cancel()
        print("PASS cross-chat grouping, separate steps and repos, Pin counts, grouped undo, handoff and status expiry")
    }

    static func resolutions() throws {
        let url = "https://github.com/demo/app/pull/118"
        var thread = chat("请确认 PR #118 是否合入 \(url)", "Cursor")
        let origin = thread.replies[0]
        var merge = Entry(thread, origin, "确认 MR 合入", origin.text)
        merge.links = origin.links
        var validation = Entry(thread, origin, "检查界面", "请验收窄屏播放栏")
        validation.action = "验收窄屏播放栏"
        let confirmation = "PR #118 已合入主分支。"
        let earlier = Reply(text: confirmation, date: now, id: "before")
        let later = Reply(text: confirmation, date: now, id: "after")
        thread.replies = [earlier, origin, later]
        var initial = Checklist()
        initial.items = [merge.id: merge, validation.id: validation]
        initial.reviewed = [thread.reviewKey(earlier), thread.reviewKey(origin)]
        let review = initial.nextReview([thread])!
        let proofs = review.existing.indices.map { Review.Resolution(existingIndex: $0, reply: 0, evidence: confirmation, confidence: "high") }
        var book = initial
        _ = book.apply(.init(tasks: [], resolved: proofs), for: review)
        precondition(book.completed == [merge.id] && book.wasReviewed(thread, later))
        let copy = try JSONDecoder().decode(Checklist.self, from: JSONEncoder().encode(book))
        precondition(copy.items[merge.id]?.resolutionEvidence == confirmation)
        book.mark(merge.id, "待处理")
        precondition(book.items[merge.id]?.resolutionEvidence == nil)
        book.resolve(proofs, for: review)
        precondition(book.completed.isEmpty)

        func check(_ text: String, item: Entry, quote: String? = nil, confidence: String = "high", replyID: String = "after") -> Bool {
            var draft = initial
            draft.items[item.id] = item
            let evidence = Review.Resolution(existingIndex: 0, reply: 0, evidence: quote ?? text, confidence: confidence)
            let reply = Reply(text: text, date: now, id: replyID)
            let attempt = Review(chat: thread, replies: [reply], existing: [item], candidates: [])
            draft.resolve([evidence], for: attempt)
            return draft.completed.contains(item.id)
        }
        precondition(!check(confirmation, item: merge, replyID: "before"))
        precondition(!check(confirmation, item: merge, replyID: origin.id))
        precondition(!check(confirmation, item: merge, confidence: "low"))
        precondition(!check("CI 已通过", item: merge, quote: confirmation))
        precondition(!check("如果" + confirmation, item: merge, quote: confirmation))
        precondition(!check("```\n" + confirmation + "\n```", item: merge, quote: confirmation))
        precondition(!check("PR #119 已合入主分支。", item: merge))
        precondition(!check(confirmation + " https://github.com/other/app/pull/118", item: merge, quote: confirmation))
        precondition(check("PR #118 was merged.", item: merge))
        precondition(check("PR #118 已合併。", item: merge))
        precondition(check("PR #118 がマージされました。", item: merge))
        for text in ["代码已修复，部署已就绪。", "CI 测试通过。", "部署已完成，等待你验收。", "页面尚未验收通过。"] {
            precondition(!check(text, item: validation))
        }
        precondition(check("窄屏播放栏已手动验收通过。", item: validation))
        let target = FollowTarget(origin.links[0].url)!
        var gated = validation
        gated.prerequisite = target
        precondition(!check("窄屏播放栏已手动验收通过。", item: gated))
        var unmerged = merge
        unmerged.follow = FollowRecord(target: target, checked: now, state: .open, lastKnown: nil)
        precondition(!check(confirmation, item: unmerged))
        var local = initial
        precondition(local.resolveLocalMerges(in: [thread]) && local.completed == [merge.id])
        precondition(!local.resolveLocalMerges(in: [thread]))
        var combined = initial
        var mixed = thread
        let update = "PR #118 已合入，仍需你验收窄屏播放栏。"
        mixed.replies.append(Reply(text: update, date: now, id: "mixed"))
        precondition(combined.resolveLocalMerges(in: [mixed]) && combined.completed == [merge.id])
        precondition(check(update, item: merge, quote: "PR #118 已合入"))
        precondition(!check(update, item: validation))
        var conflict = initial
        var other = Entry(thread, origin, merge.kind, origin.text, unique: "elsewhere")
        other.links = TaskLink.extract("https://github.com/other/app/pull/118")
        conflict.items[other.id] = other
        precondition(!conflict.resolveLocalMerges(in: [thread]))
        thread.replies.append(Reply(text: confirmation + " " + url, date: now, id: "explicit"))
        precondition(conflict.resolveLocalMerges(in: [thread]) && conflict.completed == [merge.id])
        var changed = initial
        changed.items[merge.id]?.action = "转发 PR #118"
        changed.resolve(proofs, for: review)
        precondition(changed.completed.isEmpty)
        print("PASS evidence, reply order, legacy tasks, manual overrides, per-step completion, local merges and repository identity")
    }

    @MainActor static func continuation() async throws {
        precondition(home.path == ProcessInfo.processInfo.environment["FOLLOWUP_TEST_HOME"])
        let cli = home.appendingPathComponent(".local/bin/claude")
        try fm.createDirectory(at:cli.deletingLastPathComponent(),withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:cli) }
        let body = """
        #!/bin/sh
        test "$1" = '--resume' || exit 1
        test "$2" = '\(uuid)' || exit 2
        test "$4" = 'plan' || exit 3
        cat
        """
        try body.write(to:cli,atomically:true,encoding:.utf8)
        try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:cli.path)
        var thread = chat("请确认 MR !12 是否合入","Claude Code")
        thread.directory = home.path
        guard thread.runCommand?.executable.path == cli.path else { return }
        let item = extract(thread).first!
        let model = Model()
        model.blocked = true
        model.notifications = false
        model.chats = [thread]
        model.investigate(item)
        model.investigate(item)
        precondition(model.continuations.count == 1)
        await model.continuations[thread.activityKey]?.value
        precondition(model.answers[item.id] == item.followUpPrompt)
        for _ in 0..<100 where model.scanning { try await Task.sleep(for: .milliseconds(20)) }
        let findings = body + "\necho '\nMR !12 已合入主分支。'\n"
        try findings.write(to: cli, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cli.path)
        model.book = Checklist()
        model.book.items[item.id] = item
        model.chats = [thread]
        model.blocked = false
        model.configure(SummaryEngine())
        model.investigate(item)
        await model.continuations[thread.activityKey]?.value
        precondition(model.book.completed == [item.id])
        precondition(model.book.items[item.id]?.resolutionEvidence == "MR !12 已合入主分支")
        print("PASS isolated CLI resume ID, plan mode, concurrent click suppression and completion without a transcript")
    }
    static func tracking() throws {
        let url = "https://gitlab.com/demo/sample/-/merge_requests/73"
        let target = FollowTarget(URL(string: url)!)!
        for address in [url + "?token=hidden", url + "#note", url + "/changes"] {
            precondition(FollowTarget(URL(string: address)!) == target)
        }
        for address in ["https://user@gitlab.com/demo/sample/-/merge_requests/73",
                        "https://gitlab.com.example.org/demo/sample/-/merge_requests/73",
                        url + "x", url.replacingOccurrences(of: "https:", with: "http:")] {
            precondition(FollowTarget(URL(string: address)!) == nil)
        }
        func state(_ status: String, _ ci: String, _ address: String) throws -> FollowState {
            let bytes = try JSONSerialization.data(withJSONObject: ["web_url": address, "state": status,
                                                                      "head_pipeline": ["status": ci]])
            return target.decode(bytes)
        }
        let wrong = try state("merged", "success", url + "0")
        precondition(wrong == .unavailable)
        let thread = chat("请确认 MR !73 是否合入 " + url)
        let reply = thread.replies[0]
        var book = Checklist()
        let actions = ["确认 MR !73 是否合入", "请求评审 MR !73", "确认 MR !73 合入后验收页面"]
        for (index, action) in actions.enumerated() {
            var item = Entry(thread, reply, "确认 MR 合入", action, unique: String(index))
            item.action = action
            item.waiting = true
            item.links = reply.links
            book.items[item.id] = item
        }
        let groups = book.trackingTargets(at: now)
        precondition(groups.count == 1 && groups[target]?.count == 3)
        let ids = groups[target]!
        let failure = try state("opened","failed",url)
        precondition(failure == .failed)
        precondition(book.observe(failure,target:target,ids:ids,at:now) != nil)
        precondition(book.status("0",at:now) == "待处理")
        precondition(book.trackingTargets(at:now).isEmpty)
        precondition(book.trackingTargets(at:now.addingTimeInterval(300)).count == 1)
        precondition(book.observe(.unavailable,target:target,ids:ids,at:now) == nil)
        precondition(book.status("0",at:now) == "待处理")
        book = try JSONDecoder().decode(Checklist.self, from: JSONEncoder().encode(book))
        precondition(book.observe(failure,target:target,ids:ids,at:now) == nil)
        _ = book.observe(.running,target:target,ids:ids,at:now)
        precondition(book.status("0",at:now) == "等待中")
        precondition(book.observe(.passed,target:target,ids:ids,at:now) != nil)
        precondition(book.completed.isEmpty)
        _ = book.observe(.closed,target:target,ids:ids,at:now)
        precondition(book.completed.isEmpty)
        for operation in ["已忽略","等待中","稍后","待处理"] {
            var locked = book
            locked.mark("0",operation,until:operation == "稍后" ? now.addingTimeInterval(300) : nil)
            _ = locked.observe(.merged,target:target,ids:ids,at:now)
            precondition(locked.status("0",at:now) == operation && locked.completed.isEmpty)
        }
        let merged = try state("merged","success",url)
        _ = book.observe(merged,target:target,ids:ids,at:now)
        precondition(book.completed == ["0"])
        let unknown = try JSONDecoder().decode(FollowState.self, from: Data(#""legacy status""#.utf8))
        precondition(unknown == .unavailable)
        let legacy = FollowTarget.merge("https://example.org/team/project/pull/73")
        precondition(!legacy.supported && legacy.platform == nil && legacy.command.isEmpty)
        print("PASS public URLs, CI transitions, retries, locks, merge scope and legacy records")
    }

    static func sessions() throws {
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let bin = root.appendingPathComponent("bin")
        try fm.createDirectory(at:bin, withIntermediateDirectories:true)
        func detected() -> [Client] {
            Client.detected(in:[bin.path]) { $0 == "com.openai.codex" }
        }
        let command = bin.appendingPathComponent("claude")
        try fm.createDirectory(at:bin.appendingPathComponent("gemini"),withIntermediateDirectories:true)
        try Data().write(to:command)
        precondition(detected() == [.codex])
        try fm.setAttributes([.posixPermissions:0o755],ofItemAtPath:command.path)
        precondition(detected() == [.codex,.claude])
        try fm.removeItem(at:command)
        precondition(detected() == [.codex])
        let claude = root.appendingPathComponent("claude")
        let gemini = root.appendingPathComponent("gemini")
        let file = claude.appendingPathComponent("project/\(uuid).jsonl")
        let second = gemini.appendingPathComponent("project/chats/session-example.jsonl")
        for url in [file,second] {
            try fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        }
        let reader = Watcher(codex:root.appendingPathComponent("none"), projects:root.appendingPathComponent("none"),
                             extra:[.claude:claude,.gemini:gemini])
        let claudeText = """
        {"type":"user","message":{"content":"登录页更新"}}
        {"type":"assistant","uuid":"tool","message":{"content":[{"type":"text","text":"请确认 MR !1 是否合入"}],"stop_reason":"tool_use"}}
        {"type":"assistant","uuid":"child","isSidechain":true,"message":{"content":[{"type":"text","text":"请验收页面"}],"stop_reason":"end_turn"}}
        {"type":"assistant","uuid":"r","message":{"content":[{"type":"thinking","thinking":"private"},{"type":"text","text":"请检查页面布局"}],"stop_reason":"end_turn"}}
        {"type":"assistant","uuid":"pending","message":{"content":[{"type":"text","text":"请确认 MR !12 是否合入"}],"stop_reason":null}}
        """
        try claudeText.write(to:file,atomically:true,encoding:.utf8)
        let geminiText = """
        {"sessionId":"\(uuid)"}
        {"type":"user","id":"u","content":[{"text":"检查上线"}]}
        {"type":"gemini","id":"tool","content":"请检查页面","toolCalls":[{"name":"test"}]}
        {"type":"gemini","id":"r","content":[{"text":"请手动点击发布"}]}
        """
        try geminiText.write(to:second,atomically:true,encoding:.utf8)
        let first = reader.scan()
        precondition(first.failures.isEmpty && first.chats.count == 2 && first.tasks.count == 2)
        let model = Model()
        model.chats = first.chats
        model.installedClients = [.gemini]
        model.sourceFilter = Client.gemini.name
        precondition(model.visibleChats.map(\.source) == [Client.gemini.name])
        model.installedClients = []
        precondition(model.visibleChats.isEmpty && model.sourceFilter == Model.allSources)
        model.installedClients = [.claude, .gemini]
        precondition(model.visibleChats.count == 2)
        precondition(Set(first.chats.map(\.sourceKey)).count == 2)
        precondition(first.chats.allSatisfy { $0.resumeCommand != nil && $0.replies.count == 1 })
        var book = Checklist()
        _ = book.accept(first)
        precondition(book.accept(reader.scan(force:true)) == 0)
        try (claudeText + "\n" + #"{"type":"system","subtype":"turn_duration"}"#).write(to:file,atomically:true,encoding:.utf8)
        precondition(book.accept(reader.scan(changes:[.files(.claude)])) == 1)
        try fm.removeItem(at: second)
        let legacy = #"{"sessionId":"old","messages":[{"type":"gemini","id":"1","content":"请验收页面"}]}"#
        try legacy.write(to:second.deletingPathExtension().appendingPathExtension("json"),atomically:true,encoding:.utf8)
        let update = reader.scan(changes:[.files(.gemini)])
        precondition(update.chats.count == 2 && update.chats.contains { $0.id == "old" })
        print("PASS Claude Code and Gemini CLI transcript filtering, incremental reread, legacy JSON and same-session IDs")
    }
}
