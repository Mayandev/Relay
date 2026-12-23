import Foundation

extension FollowTarget {
    var condition: String {
        switch self {
        case .merge: tr("合入后")
        case .deployment: tr("部署就绪后")
        case .experiment: tr("实验结束后")
        }
    }

    func releases(_ state: FollowState) -> Bool {
        switch self {
        case .merge: state == .merged || state == .closed
        case .deployment: state == .deployed || state == .previewReady || state == .stopped
        case .experiment: state == .ended || state == .paused
        }
    }

    func mentioned(in text: String) -> Bool {
        switch self {
        case .merge: matches(text, #"(?:合[入并併]|マージ)(?:完成|成功|した|された)?[之以]?[后後]|マージされたら|after (?:the )?(?:(?:pr|mr)\s*[!#]?\d*\s*)?(?:is )?merg(?:e|ing|ed)|(?:once|when).{0,30}merged"#)
        case .deployment: matches(text, #"(?:发布|發布|上線|上线|部署|デプロイ)(?:完成|成功|就绪|就緒)?[后後]|after (?:the )?deploy|(?:once|when).{0,28}(?:deployed|ready)"#)
        case .experiment: matches(text, #"(?:实验|實驗|実験).{0,6}(?:结束|結束|終了)[后後]|after (?:the )?experiment ends"#)
        }
    }
}

extension Entry {
    var trackableLinks: [TaskLink] {
        var seen = Set<FollowTarget>()
        return (links ?? []).filter { link in
            guard let target = FollowTarget(link.url) else { return false }
            return seen.insert(target).inserted
        }
    }

    func nextStep(_ text: String, after link: TaskLink, at date: Date) -> Entry? {
        let title = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, trackableLinks.contains(link), let target = FollowTarget(link.url) else { return nil }
        let chat = Chat(id: chatID, source: source, title: self.title, date: date)
        let reply = Reply(text: "", date: date, id: replyID)
        var step = Entry(chat, reply, "手动添加", title, unique: UUID().uuidString)
        step.links = [link]
        step.waiting = true
        step.prerequisite = target
        return step
    }

    mutating func associatePrerequisite(in reply: Reply, evidence: String) {
        guard prerequisite == nil, !mergeConfirmation else { return }
        let numbers = TaskLink.mrNumbers(evidence)
        let options = reply.links.filter { link in
            guard let target = FollowTarget(link.url), target.mentioned(in: evidence) else { return false }
            if case .merge(let url) = target, !numbers.isEmpty {
                return numbers.count == 1 && TaskLink.mrNumber(url) == numbers.first
            }
            return true
        }
        guard options.count == 1, let link = options.first, let target = FollowTarget(link.url) else { return }
        if case .merge = target, kind == "确认 MR 合入", action == nil { return }
        prerequisite = target
        waiting = true
        if links?.contains(link) != true { links = (links ?? []) + [link] }
        if kind == "检查界面", case .merge = target {
            let previews = reply.links.filter { FollowTarget($0.url)?.platform == .vercel }
            if previews.count == 1, let preview = previews.first, links?.contains(preview) != true {
                links?.append(preview)
            }
        }
    }

    var noiseKey: String {
        let subject = resourceKey ?? source + ":" + chatID
        let text = (action ?? excerpt).lowercased().filter { !$0.isWhitespace }
        return digest([subject, kind, text].joined(separator: "\n"))
    }

    static func exampleOrOptional(_ line: String) -> Bool {
        matches(line, #"^(?:例如|比如|示例|假设|舉例|範例|可选|可選|任意[:：]|例[:：]|e\.g\.|example\b|for example\b|optional\b|if you (?:want|wish|like)|如果你(?:想|希望|愿意|需要))|无需(?:再|你|手动|操作)|無需(?:再|你|手動|操作)|no (?:further )?action (?:is )?(?:needed|required)|(?:已完成|已經完成|已经完成|already (?:done|completed))\s*[。.!！]?$"#)
    }

    static func assistantCommitment(_ line: String) -> Bool {
        matches(line, #"^(?:我会|我将|我會|我將|I'll |I will |I’m going to )"#) && !matches(line, #"请你|需要你|請你|you (?:need to|must)"#)
    }

    static func clearRequest(_ line: String) -> Bool {
        if exampleOrOptional(line) || assistantCommitment(line) { return false }
        return matches(line, #"^[-*]\s*\[ \]|请|請|麻烦你|需要你|你需要|等你|由你|手动|手動|待验收|待驗收|待审批|待核准|待合[入并併]|等待.{0,10}(?:合入|审批|确认)|合[入并併]后|合併後|してください|お願いします|\b(?:please|you (?:must|need to)|manual approval|awaiting review|needs your|action required)\b|^(?:(?:check|confirm|verify|review|approve|test)\b|验收|確認|检查|确认)"#)
    }
}

extension Checklist {
    func canTrack(_ id: String) -> Bool {
        guard let item = items[id], item.suggestion != true, item.pendingReview != true else { return false }
        return canUpdate(id) || (item.prerequisite != nil && isOpen(id) && later[id] == nil && item.manualState != true)
    }

    mutating func showOfflineCandidates() {
        for id in items.keys where items[id]?.pendingReview == true { items[id]?.pendingReview = nil }
    }

    mutating func dismissNoise(_ entry: Entry) {
        let members = TaskIndex(self, at: Date()).members[entry.id] ?? [entry]
        for item in members {
            mark(item.id, "已忽略")
            items[item.id]?.mutedKey = item.noiseKey
        }
    }

    mutating func filterMuted(_ ids: Set<String>) {
        let muted = Set(ignored.compactMap { items[$0]?.mutedKey })
        guard !muted.isEmpty else { return }
        for id in ids where canUpdate(id) {
            if let item = items[id], muted.contains(item.noiseKey) {
                ignored.insert(id)
                items[id]?.pendingReview = nil
                items[id]?.suggestion = nil
            }
        }
    }
}
