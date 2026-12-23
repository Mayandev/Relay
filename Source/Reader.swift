import Foundation
import SQLite3
import CryptoKit

let home = FileManager.default.homeDirectoryForCurrentUser
let fm = FileManager.default
let cursorDB = home.appendingPathComponent("Library/Application Support/Cursor/User/globalStorage/state.vscdb")
let projectRoot = home.appendingPathComponent(".cursor/projects")
let codexRoot = home.appendingPathComponent(".codex")
let history = codexRoot.appendingPathComponent("thread_history_1.sqlite")
let state = codexRoot.appendingPathComponent("state_5.sqlite")

func rows(_ file: URL, _ sql: String) throws -> [[String]] {
    var db: OpaquePointer?
    var query: OpaquePointer?
    defer { sqlite3_finalize(query); sqlite3_close(db) }
    guard sqlite3_open_v2(file.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { throw CocoaError(.fileReadUnknown) }
    sqlite3_busy_timeout(db, 1200)
    guard sqlite3_prepare_v2(db, sql, -1, &query, nil) == SQLITE_OK else { throw CocoaError(.fileReadCorruptFile) }
    var result = [[String]]()
    while true {
        switch sqlite3_step(query) {
        case SQLITE_ROW:
            result.append((0..<sqlite3_column_count(query)).map { i in
                sqlite3_column_text(query, i).map { String(cString:$0) } ?? ""
            })
        case SQLITE_DONE: return result
        default: throw CocoaError(.fileReadUnknown)
        }
    }
}

struct Reply: Identifiable, Equatable {
    let text: String
    let date: Date
    let id: String
    let links: [TaskLink]

    init(text: String, date: Date, id: String) {
        self.text = text
        self.date = date
        self.id = id
        links = TaskLink.extract(text)
    }
}
struct Chat: Identifiable {
    let id: String
    let source: String
    let title: String
    var userLinks = [TaskLink]()
    var replies = [Reply]()
    var date: Date
    var activity: AgentActivity?
    var directory: String?
}
func digest(_ input: String) -> String {
    let hex = Array("0123456789abcdef".utf8)
    var bytes = [UInt8]()
    bytes.reserveCapacity(64)
    for byte in SHA256.hash(data: Data(input.utf8)) {
        bytes.append(hex[Int(byte >> 4)])
        bytes.append(hex[Int(byte & 15)])
    }
    return String(decoding: bytes, as: UTF8.self)
}
func readCodex(state: URL = state, history: URL = history) throws -> [Chat] {
    let hasCwd = try rows(state, "SELECT name FROM pragma_table_info('threads') WHERE name='cwd'").isEmpty == false
    let topics = try rows(state, """
    SELECT id, rollout_path, coalesce(nullif(name,''),substr(title,1,70)),updated_at,\(hasCwd ? "cwd" : "NULL")
    FROM threads WHERE archived=0 AND source NOT LIKE '%subagent%'
    """)
    var mapping = [String:String]()
    var result = [String:Chat]()
    for row in topics {
        let id = row[0]
        mapping[id] = id
        let file = URL(fileURLWithPath:row[1]).deletingPathExtension().lastPathComponent
        mapping[String(file.suffix(36))] = id
        result[id] = Chat(id:id,source:"Codex",title:row[2].isEmpty ? "Codex · "+id.prefix(8) : row[2],
                          date:Date(timeIntervalSince1970:Double(row[3]) ?? 0), directory: row[4].hasPrefix("/") ? row[4] : nil)
    }
    let messages = try rows(history, """
    SELECT thread_id,created_at_ms,json_extract(item_json,'$.text'),item_id
    FROM thread_items WHERE item_type='agentMessage' AND json_valid(item_json)
    AND json_extract(item_json,'$.phase')='final_answer' ORDER BY created_at_ms,rollout_ordinal
    """)
    for row in messages {
        guard let id = mapping[row[0]], !row[2].isEmpty else { continue }
        result[id]?.replies.append(Reply(text:row[2],date:Date(timeIntervalSince1970:(Double(row[1]) ?? 0)/1000),id:row[3]))
    }
    let userMessages = try rows(history, """
    SELECT thread_id, json_extract(part.value, '$.text')
    FROM thread_items, json_each(CASE WHEN json_valid(item_json) THEN item_json END, '$.content') AS part
    WHERE item_type='userMessage' AND item_json LIKE '%http%'
      AND part.type='object' AND json_extract(part.value, '$.text') LIKE '%http%'
    ORDER BY created_at_ms,rollout_ordinal
    """)
    for row in userMessages {
        if let id = mapping[row[0]] { result[id]?.userLinks += TaskLink.extract(row[1]) }
    }
    for (thread, activity) in codexActivity(history) {
        if let id = mapping[thread] { result[id]?.activity = activity }
    }
    for (id, chat) in result where chat.activity == nil {
        if let reply = chat.replies.last { result[id]?.activity = AgentActivity(.completed, at: reply.date) }
    }
    return Array(result.values)
}

struct CursorEvent: Decodable {
    struct Message: Decodable {
        struct Part: Decodable { let type: String; let text: String? }
        let content: [Part]
    }
    let role: String?
    let message: Message?
    let type: String?
    let status: String?
}
func transcripts(projectRoot:URL = projectRoot) throws -> [URL] {
    var failure: Error?
    guard let files = fm.enumerator(at:projectRoot, includingPropertiesForKeys:[.contentModificationDateKey, .fileSizeKey, .fileIdentifierKey],
                                    options:[.skipsHiddenFiles], errorHandler:{ _,error in failure=error; return true })
    else { throw CocoaError(.fileReadUnknown) }
    var paths = [URL]()
    let rootPath = projectRoot.standardizedFileURL.path
    for case let path as URL in files {
        if path.hasDirectoryPath && path.deletingLastPathComponent().deletingLastPathComponent().standardizedFileURL.path == rootPath
            && path.lastPathComponent != "agent-transcripts" { files.skipDescendants() }
        if path.pathExtension == "jsonl" && path.pathComponents.contains("agent-transcripts")
            && !path.pathComponents.contains("subagents") { paths.append(path) }
    }
    if let failure { throw failure }
    return paths
}
func modified(_ url: URL) -> Date {
    (try? url.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? .distantPast
}
func readCursor(_ files: [URL], cursorDB:URL = cursorDB) throws -> [Chat] {
    let names = (try? rows(cursorDB, """
    SELECT json_extract(value,'$.composerId'), json_extract(value,'$.name')
    FROM cursorDiskKV WHERE key GLOB 'composerData:*' AND json_valid(value)
    """)) ?? []
    var titles = [String:String]()
    for row in names where !row[1].isEmpty { titles[row[0]]=row[1] }
    var chats = [String:Chat]()
    var seen = Set<String>()
    let decoder = JSONDecoder()
    for url in files.sorted(by:{ modified($0) < modified($1) }) {
        let id = url.deletingPathExtension().lastPathComponent
        let date = modified(url)
        var chat = chats[id] ?? Chat(id:id,source:"Cursor",title:titles[id] ?? "Cursor · "+id.prefix(8),date:date)
        chat.date = date
        var last = ""
        var occurrences = [String:Int]()
        let data = try Data(contentsOf:url)
        for line in data.split(separator:10) {
            guard let event = try? decoder.decode(CursorEvent.self,from:line) else { continue }
            if event.role == "user" || event.role == "assistant" {
                chat.activity = AgentActivity(.running, at: date)
            }
            if event.type == "permission_request" { chat.activity = AgentActivity(.permission, at: date) }
            if event.role == "user" {
                last = ""
                for part in event.message?.content ?? [] where part.type == "text" {
                    if let text = part.text { chat.userLinks += TaskLink.extract(text) }
                }
            }
            if event.role == "assistant" {
                let parts = event.message?.content ?? []
                last = parts.allSatisfy({$0.type == "text"}) ? parts.compactMap(\.text).joined(separator:"\n") : ""
            }
            if event.type == "turn_ended" {
                switch event.status {
                case "success", "completed": chat.activity = AgentActivity(.completed, at: date)
                case "error", "failed": chat.activity = AgentActivity(.failed, at: date)
                case "aborted", "interrupted", "cancelled": chat.activity = AgentActivity(.interrupted, at: date)
                default: chat.activity = nil
                }
                if event.status == "success", !last.isEmpty {
                    let hash = digest(last)
                    occurrences[hash,default:0] += 1
                    let key = hash + "-" + String(occurrences[hash]!)
                    if seen.insert(id + key).inserted {
                        chat.replies.append(Reply(text:last,date:date,id:key))
                    }
                }
                last = ""
            }
        }
        chats[id] = chat
    }
    return Array(chats.values)
}

struct Entry: Identifiable, Codable {
    let id: String
    let chatID: String
    let source: String
    let title: String
    let kind: String
    let excerpt: String
    let date: Date
    let replyID: String
    var links: [TaskLink]?
    var action: String?
    var reason: String?
    var briefVersion: Int?
    var taskDescription: String {
        let summary = (reason ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return summary == displayAction || summary == title ? "" : summary
    }
    var waiting: Bool?
    var suggestedDate: Date?
    var category: String?
    var manualState: Bool?
    var dueAlertSent: Bool?
    var follow: FollowRecord?
    var batchID: String?
    var suggestion: Bool?
    var pendingReview: Bool?
    var mutedKey: String?
    var prerequisite: FollowTarget?
    var evidence: String?
    var resolutionEvidence: String?
    var taskType: String {
        if let category { return category }
        switch kind {
        case "确认 MR 合入": return "合并请求"
        case "跟进发布": return "发布与上线"
        case "检查界面": return "界面验收"
        default:
            let text = action ?? excerpt
            if matches(text, "审批|批准|签批|審批|核准|承認|approval|approve") { return "审批" }
            if matches(text, "授权|权限|登录|认证|信任|授權|權限|登入|認證|権限|ログイン|認証|permission|sign in") { return "权限与授权" }
            if matches(text, "沟通|联系|同步给|通知团队|回复给|溝通|聯絡|連絡|返信|notify|contact") { return "沟通" }
            if matches(text, "调研|收集|研究|对比分析|調研|調査|research") { return "调研" }
            if matches(text, "验证|回归|测试|驗證|測試|検証|テスト|verify|\\btests?\\b") { return "测试验证" }
            return kind
        }
    }
    var localizedAction: String {
        guard action == nil else { return displayAction }
        switch kind {
        case "确认 MR 合入":
            let text = tr("确认 MR%@ 是否已合入", mergeTag)
            return excerpt.hasPrefix("PR #") ? text.replacingOccurrences(of: "MR", with: "PR") : text
        case "跟进发布", "检查界面": return tr(displayAction)
        default: return displayAction
        }
    }
    private var mergeTag: String {
        guard let range = excerpt.range(of: #"(?:!|#|MR\s*)\d+"#, options: .regularExpression) else { return "" }
        return " " + String(excerpt[range]).replacingOccurrences(of: "MR", with: "").trimmingCharacters(in: .whitespaces)
    }
    var displayAction: String {
        if let action { return action }
        if kind == "手动添加" { return excerpt }
        switch kind {
        case "确认 MR 合入": return "确认 MR" + mergeTag + " 是否已合入"
        case "跟进发布": return "检查发布进度"
        case "检查界面": return "验收界面效果"
        default: return String(excerpt.prefix(66))
        }
    }
    init(_ chat:Chat, _ reply:Reply, _ kind:String, _ excerpt:String, unique:String? = nil) {
        self.chatID=chat.id
        self.source=chat.source
        self.title=chat.title
        self.kind=kind
        self.excerpt=excerpt
        self.date=reply.date
        self.replyID=reply.id
        self.id=unique ?? digest([chat.source,chat.id,reply.id,kind,excerpt].joined(separator:"\n"))
    }
}
private let patterns = NSCache<NSString,NSRegularExpression>()
func matches(_ text:String, _ pattern:String) -> Bool {
    let key = pattern as NSString
    let regex: NSRegularExpression
    if let cached = patterns.object(forKey: key) {
        regex = cached
    } else {
        guard let compiled = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return false }
        patterns.setObject(compiled, forKey: key)
        regex = compiled
    }
    return regex.firstMatch(in:text,range:NSRange(text.startIndex...,in:text)) != nil
}
func clean(_ s:String) -> String {
    s.replacingOccurrences(of:#"\[([^\]]+)\]\([^)]+\)"#,with:"$1",options:.regularExpression)
        .replacingOccurrences(of:#"[*_\x60#>]|^\s*(?:[-•]|\d+[.、])\s*"#,with:"",options:.regularExpression)
        .trimmingCharacters(in:.whitespacesAndNewlines)
}
func extract(_ chat:Chat) -> [Entry] {
    var items = [String:Entry]()
    for reply in chat.replies {
        var fenced = false
        var heading = ""
        for raw in reply.text.components(separatedBy:.newlines) {
            let line = raw.trimmingCharacters(in:.whitespaces)
            if line.hasPrefix("```") || line.hasPrefix("~~~") { fenced.toggle(); continue }
            if fenced || line.isEmpty || line.hasPrefix(">") { continue }
            if line.hasPrefix("#") || (line.count < 28 && line.hasSuffix("：")) { heading = clean(line) }
            let explicit = matches(line,#"^[-*]\s*\[ \]"#)
            if matches(line,#"^[-*]\s*\[[xX]\]"#) { continue }
            let s = clean(line).replacingOccurrences(of:"[ ] ",with:"")
            if s.count < 4 || Entry.exampleOrOptional(s) { continue }
            let pending = matches(s,#"需要你|请你|请在|请到|请点击|请确认|请检查|请打开|麻烦你|等你|由你|你需要|你手动|你来|你再|你可以.{0,8}(打开|刷新|点击|查看|检查|确认|验证|预览)|手动.{0,6}(点|确认|触发|检查|操作|验证|执行|发布|上线)|please (check|confirm|review|click|verify|open|approve|test)|you (need to|must)|請[你在到]|請(確認|檢查|點選|開啟|驗證|核准)|手動.{0,6}(確認|點選|驗證)|(?:確認|検証|承認|クリック|テスト|チェック)(?:をお願いしま|してくださ)|開いてください"#)
            let context = heading+" "+s
            let merge = matches(s,#"(?<![a-z])(MR|PR)(?![a-z])|合并请求|合入请求|merge request|pull request|[!！]\d+"#) || matches(line,#"/(merge_requests|pull)/\d+"#)
            let release = matches(context,#"发布|上线|部署|灰度|放量|流水线|deploy|rollout|vercel\.com/|投产|發布|上線|デプロイ|リリース"#)
            let ui = matches(context,#"界面|页面|浏览器|前端|样式|视觉|截图|效果|渲染|交互|预览|真机|\bUI\b|localhost|browser|layout|preview|vercel\.app|介面|頁面|瀏覽器|預覽|画面|ブラウザ|プレビュー|レイアウト"#)
            if matches(s, #"無需|不需要你|不必手動|不用再|不要です|必要はありません|no (?:further )?action (?:is )?(?:needed|required)|you (?:do not|don't) need to"#) { continue }
            if matches(s,#"(?:无需|不需要|不用|不必|无需再).{0,6}(?:你|手动|确认|操作)|假设|举例|例如|如果你希望|如果你想|如果你需要|你需要回答|无需额外操作|你可以理解|我会.{0,10}(?:检查|确认|跟进)"#) { continue }
            var kinds = [String]()
            let askingAboutMerge = matches(s, #"(?:check|verify|confirm) (?:if|whether) .{0,40}merged|是否已合[併并入]"#)
            if merge && (askingAboutMerge || matches(s,#"未合[并入]|待合[并入]|等.{0,6}合[并入]|确认.{0,20}合[并入]|是否.{0,5}合[并入併]|已.{0,8}(创建|发起|新建).{0,5}(MR|PR)|(MR|PR).{0,12}已(创建|提交|发起)|已提交并推送|待审|opened|created|pending|check|跟进|合入状态|合并状态|是不是合|请.{0,5}合入|后续.{0,12}确认|还没合|合[并入]后|確認.{0,20}合併|待合併|マージ.{0,12}(確認|待ち)|(?:confirm|verify).{0,35}merge"#))
                && (askingAboutMerge || !matches(s, #"已(?:经)?(?:成功)?合[并入併]|(?:was|has been|is) merged"#))
                && !matches(s,#"已关闭|已撤销|已被合[并入]|未推送|无法.{0,12}创建|完整 review|已完成评审|已關閉|マージ済みです"#) { kinds.append("确认 MR 合入") }
            if release && (pending || matches(s,#"正在构建发布|部署.{0,60}仍为|待发布|待上线|待审批|等待.{0,8}(确认|审批|放量)|卡在.{0,10}(审批|节点)|需.{0,6}手动|点击.{0,8}(发布|继续|上线|放量)|manual approval"#))
                && !matches(s,#"(已发布成功|已全量上线|发布已完成|已完成部署)"#) { kinds.append("跟进发布") }
            if ui && (pending || matches(s,#"未.{0,9}(验证|验收|走查|预览|实测)|没.{0,9}(验证|验收|走查|预览|实测)|待验收|请刷新|建议你.{0,24}(打开|刷新|验收|看一下|实测)|请看|请验收|请验证|看[看下].{0,10}(正常|效果)|已修复.{0,10}(样式|界面)|界面已改好|合[入并併][后後].{0,12}(检查|验收|验证|檢查|驗收)|visual check"#))
                && !matches(s,#"授权|扫码|登录|审批|发布|上线"#) { kinds.append("检查界面") }
            if kinds.isEmpty && reply.id == chat.replies.last?.id && (explicit || pending || matches(s,#"还需.{0,5}(?:审批|授权)|需要.{0,10}账号授权"#)) { kinds.append("手动跟进") }
            var separateStep: FollowTarget?
            for kind in kinds.reversed() {
                let excerpt = String(s.prefix(500))
                if kind == "确认 MR 合入" {
                    let numbers = TaskLink.mrNumbers(line)
                    for number in numbers.isEmpty ? [""] : numbers {
                        let id = digest([chat.source, chat.id, reply.id, kind, number].joined(separator: "\n"))
                        let pr = matches(line, #"\bPR\b|github\.com/[^/\s]+/[^/\s]+/pull/"#)
                        let prefix = number.isEmpty ? "" : (pr ? "PR #" : "MR !") + number + " · "
                        var mergeText = excerpt
                        if case .merge(let url) = separateStep, TaskLink.mrNumber(url) == number,
                           let boundary = excerpt.range(of: #"合[入并併][后後]"#, options: .regularExpression) {
                            mergeText = String(excerpt[..<boundary.lowerBound]) + "合入"
                        }
                        var item = Entry(chat, reply, kind, prefix + mergeText, unique: id)
                        item.evidence = String(line.prefix(500))
                        if !explicit && !Entry.clearRequest(s) && (number.isEmpty || Entry.assistantCommitment(s)) { item.suggestion = true }
                        items[id] = item
                    }
                } else {
                    var item = Entry(chat, reply, kind, excerpt)
                    item.evidence = String(line.prefix(500))
                    if !explicit && !Entry.clearRequest(s) { item.suggestion = true }
                    item.associatePrerequisite(in: reply, evidence: s)
                    if item.suggestion != true { separateStep = item.prerequisite }
                    items[item.id] = item
                }
            }
        }
    }
    return Array(items.values)
}
