import Foundation

struct TaskLink: Codable, Hashable {
    let url: URL
    let label: String

    private static let pattern = try! NSRegularExpression(
        pattern: #"(?i)(?:\[([^\]\n]{1,160})\]\(\s*)?<?(https?://[^\s<>"`\[\]，。；、！？（）]+)"#)
    private static let mrPattern = try! NSRegularExpression(
        pattern: #"(?i)(?:/(?:merge_requests|pull|pulls|pull-requests)/|(?:MR|PR)\s*[!#]?\s*|[!#])(\d+)(?!\d)"#)

    static func mrNumber(_ text: String) -> String? {
        let range = NSRange(text.startIndex..., in: text)
        guard let match = mrPattern.firstMatch(in: text, range: range),
              let number = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[number])
    }

    static func mrNumbers(_ text: String) -> [String] {
        // A numeric URL fragment or query parameter is not a second request.
        let text = text.replacingOccurrences(of: #"(?i)(https?://[^\s?#)]+)[?#][^\s)，。；、！？（）]*"#,
                                             with: "$1", options: .regularExpression)
        var seen = Set<String>()
        return mrPattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
            guard let range = Range($0.range(at: 1), in: text) else { return nil }
            let number = String(text[range])
            return seen.insert(number).inserted ? number : nil
        }
    }

    static func extract(_ text: String) -> [TaskLink] {
        guard text.localizedCaseInsensitiveContains("http") else { return [] }
        var seen = Set<URL>()
        var links = [TaskLink]()
        for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range(at: 2), in: text) else { continue }
            var address = String(text[range])
            var depth = 0
            for index in address.indices {
                if address[index] == "(" { depth += 1 }
                if address[index] == ")" { depth -= 1 }
                if depth < 0 { address = String(address[..<index]); break }
            }
            if address.hasSuffix("**") { address.removeLast(2) }
            while let end = address.last, ".,;:'}".contains(end) { address.removeLast() }
            guard let url = URL(string: address), let host = url.host, !host.isEmpty,
                  url.user == nil, url.password == nil, seen.insert(url).inserted else { continue }
            let title = Range(match.range(at: 1), in: text).map { clean(String(text[$0])) } ?? ""
            let label: String
            if let number = mrNumber(url.path) {
                label = (url.path.contains("/pull") ? "PR #" : "MR !") + number
            } else if !title.isEmpty && !title.lowercased().hasPrefix("http") {
                label = String(title.prefix(48))
            } else {
                label = host + (url.lastPathComponent.count > 1 ? "/" + String(url.lastPathComponent.prefix(28)) : "")
            }
            links.append(TaskLink(url: url, label: label))
        }
        return links
    }

    var searchable: String {
        [label, url.host ?? "", url.path].joined(separator: " ").lowercased()
    }
}

extension Entry {
    func matchingLinks(in chat: Chat, siblings: Int) -> [TaskLink] {
        let history = chat.replies.prefix { $0.id != replyID }
        let direct = chat.replies[history.endIndex...].first?.links ?? []
        let task = (displayAction + " " + taskDescription).lowercased()
        let number = TaskLink.mrNumber(task)
        let words = task.components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 4 && $0.allSatisfy(\.isASCII) && !$0.allSatisfy(\.isNumber) }
        let topics = ["实验", "报告", "灰度", "发布", "部署", "预览", "日志", "审批", "监控", "看板", "设计稿",
                      "實驗", "報告", "發布", "預覽", "日誌", "核准", "監控", "設計稿", "実験", "レポート", "デプロイ", "プレビュー", "ログ", "承認", "監視"]
            .filter { task.contains($0) }
        func relevant(_ link: TaskLink) -> Bool {
            let key = link.searchable
            if let number { return TaskLink.mrNumber(key) == number }
            if TaskLink.mrNumber(link.url.path) != nil { return kind == "确认 MR 合入" }
            return words.contains(where: key.contains) || topics.contains(where: key.contains)
        }
        let matches = direct.filter(relevant)
        if !matches.isEmpty { return matches }
        if number == nil && siblings == 1 && direct.count == 1,
           let only = direct.first, TaskLink.mrNumber(only.url.path) == nil { return direct }
        // A later status update can omit the original link. Prefer the newest matching reply.
        for reply in history.reversed() {
            let links = reply.links.filter(relevant)
            if !links.isEmpty { return links }
        }
        var seen = Set<URL>()
        return chat.userLinks.filter { relevant($0) && seen.insert($0.url).inserted }
    }
}

extension Checklist {
    mutating func fillLinks(from chats: [Chat]) -> Bool {
        let grouped = Dictionary(grouping: items.values, by: \.chatID)
        var changed = false
        for chat in chats {
            guard let entries = grouped[chat.id] else { continue }
            let related = entries.filter { $0.source == chat.source }
            let byReply = Dictionary(grouping: related.filter { !ignored.contains($0.id) }, by: \.replyID)
            for entry in related where entry.links?.isEmpty != false {
                let links = entry.matchingLinks(in: chat, siblings: byReply[entry.replyID]?.count ?? 0)
                if !links.isEmpty {
                    items[entry.id]?.links = links
                    changed = true
                }
            }
        }
        return changed
    }
}
