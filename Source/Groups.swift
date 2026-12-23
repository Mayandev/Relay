import Foundation

extension Entry {
    // Never use a bare MR number: unrelated repositories routinely reuse it.
    var resourceKey: String? {
        let links = links ?? []
        if let address = followTarget?.address { return address }
        let resources = Set(links.compactMap { link -> String? in
            let url = link.url
            guard let host = url.host?.lowercased(), url.path.count > 1,
                  url.user == nil, url.password == nil else { return nil }
            if let range = url.path.range(of: #"^/.+/(?:merge_requests|pull|pulls)/\d+(?=/|$)"#, options: .regularExpression) {
                return (url.scheme ?? "https") + "://" + host + (url.port.map { ":\($0)" } ?? "") + String(url.path[range])
            }
            return url.absoluteString
        })
        return resources.count == 1 ? resources.first : nil
    }

    var duplicateKey: String? {
        guard let resourceKey, kind != "手动添加", manualState != true else { return nil }
        let numbers = Set((links ?? []).compactMap { TaskLink.mrNumber($0.url.path) })
        if let number = TaskLink.mrNumber(displayAction), !numbers.isEmpty, !numbers.contains(number) { return nil }
        if mergeConfirmation && numbers.count == 1 {
            return resourceKey + "\nmerge-confirm"
        }
        let text = action ?? excerpt
        let normalized = text.lowercased()
            .replacingOccurrences(of: #"^(请你|请|需要你|麻烦你)"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+|[。？?！!]$"#, with: "", options: .regularExpression)
        guard normalized.count >= 5 else { return nil }
        return [resourceKey, kind, normalized].joined(separator: "\n")
    }
}

// A projection over the original entries. Grouping never replaces chat IDs or source text.
struct TaskIndex {
    var rows = [Entry]()
    var members = [String:[Entry]]()
    private var related = [String:[Entry]]()

    init(_ book: Checklist, at now: Date, source: String? = nil) {
        var groups = [String:[Entry]]()
        for item in book.items.values where item.pendingReview != true {
            if book.isOpen(item.id), item.suggestion != true, let key = item.resourceKey { related[key, default: []].append(item) }
            let key: String
            if let batch = item.batchID {
                key = "marked:" + batch + book.status(item.id, at: now)
            } else if book.canUpdate(item.id), item.suggestion != true, let duplicate = item.duplicateKey {
                key = "open:" + duplicate
            } else {
                key = "single:" + item.id
            }
            groups[key, default: []].append(item)
        }
        func preferred(_ a: Entry, _ b: Entry) -> Bool {
            let active = book.status(a.id, at: now) == "待处理"
            if active != (book.status(b.id, at: now) == "待处理") { return active }
            let lhs = book.checkTime(a.id) ?? .distantFuture
            let rhs = book.checkTime(b.id) ?? .distantFuture
            if lhs != rhs { return lhs < rhs }
            if a.date != b.date { return a.date > b.date }
            return a.id < b.id
        }
        for entries in groups.values {
            let distinct = Set(entries.map { $0.source + ":" + $0.chatID })
            if distinct.count != entries.count && entries.first?.batchID == nil {
                rows += entries.filter { source == nil || $0.source == source }
                continue
            }
            let sorted = entries.sorted(by: preferred)
            guard var row = sorted.first(where: { source == nil || source == $0.source }) else { continue }
            if sorted.count > 1 {
                var seen = Set<String>()
                row.links = ([row] + sorted).flatMap { $0.links ?? [] }.filter { link in
                    let key = FollowTarget(link.url)?.address ?? link.url.absoluteString
                    return seen.insert(key).inserted
                }
                for item in sorted { members[item.id] = sorted }
            }
            rows.append(row)
        }
    }

    func otherSteps(_ item: Entry) -> [Entry] {
        guard let key = item.resourceKey else { return [] }
        let ids = Set((members[item.id] ?? [item]).map(\.id))
        return (related[key] ?? []).filter { !ids.contains($0.id) }.sorted { $0.date > $1.date }
    }

    func newlyVisible(_ ids: Set<String>) -> Int {
        rows.filter { row in
            ids.contains(row.id) && row.suggestion != true && (members[row.id] ?? []).allSatisfy { ids.contains($0.id) }
        }.count
    }
}

extension Checklist {
    mutating func markGroup(_ id: String, _ action: String, until: Date? = nil, at now: Date) {
        guard let item = items[id] else { return }
        let group = TaskIndex(self, at: now).members[id] ?? [item]
        let batch = group.count > 1 ? UUID().uuidString : nil
        for member in group {
            mark(member.id, action, until: until)
            items[member.id]?.batchID = batch
        }
    }
}
