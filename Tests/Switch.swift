import AppKit
struct SwitchCheck {
    @MainActor static func main() async throws {
        precondition(folder.path.hasPrefix(CommandLine.arguments[3] + "/"))
        let model = Model()
        model.notifications = false
        var engine = SummaryEngine(provider:.local)
        engine.port = CommandLine.arguments[2]
        engine.model = "slow"
        let reply = Reply(text:"请确认 MR !99 是否合入",date:Date(),id:"r")
        let chat = Chat(id:"c",source:"Codex",title:"测试",replies:[reply],date:Date())
        model.chats = [chat]
        model.book.reviewed = []
        let candidate = Entry(chat,reply,"确认 MR 合入",reply.text)
        model.book.items[candidate.id] = candidate
        model.configure(engine)
        try await Task.sleep(for:.milliseconds(350))
        precondition(model.organizing)
        engine.model = "bad"
        model.configure(engine)
        try await Task.sleep(for:.milliseconds(500))
        precondition(!model.organizing && model.modelOffline && model.book.items.count == 1)
        engine.model = "fast"
        engine.outputLanguage = .english
        model.configure(engine)
        try await Task.sleep(for:.seconds(2))
        precondition(!model.organizing && !model.modelOffline && model.book.items.count == 1)
        precondition(model.book.items.values.first?.action == "Check whether the backend MR !99 was merged")
        precondition(model.book.categoryNames?["分支检查"]?["en"] == "Branch checks")
        precondition(SummaryEngine.load() == engine)
        engine.model = "investigation"
        model.configure(engine)
        let target = model.book.items[candidate.id]!
        let finding = "MR !99 已合入主分支。"
        model.queueFinding(finding, for: target, in: chat)
        model.reviewNext()
        for _ in 0..<100 where model.organizing { try await Task.sleep(for: .milliseconds(30)) }
        precondition(!model.organizing && !model.modelOffline)
        precondition(model.book.completed == [candidate.id] && model.book.items.count == 1)
        precondition(model.book.items[candidate.id]?.resolutionEvidence == finding)
        precondition(model.book.reviewed == [chat.reviewKey(reply)])
        model.book.completed.remove(candidate.id)
        model.chats[0].replies.append(Reply(text: finding, date: Date(), id: "recorded"))
        model.book.reviewed?.insert(chat.reviewKey(model.chats[0].replies.last!))
        model.queueFinding(finding, for: target, in: chat)
        model.reviewNext()
        precondition(!model.organizing)
        model.configure(SummaryEngine())
        precondition(!model.aiEnabled && SummaryEngine.load().provider == .rules)
        print("PASS cancelled slow review, failure retained candidate, switched model applied and preferences persisted")
    }
}
