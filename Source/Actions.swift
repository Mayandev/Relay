import SwiftUI
import AppKit

extension Entry {
    var followUpPrompt: String {
        let request: String
        switch follow?.effective {
        case .failed: request = "请排查最新 CI 失败的原因，指出失败步骤、证据和最小修复建议。"
        case .changes: request = "请梳理最新评审意见，列出待修改项和建议。"
        case .ended, .testing: request = "请分析最新实验数据，说明结果、风险和下一步。"
        case .deployed, .stopped, .gate, .previewReady: request = "请检查发布状态和相关日志，指出异常和需要我确认的节点。"
        default: request = "请接着这段对话核实当前进度，说明还需要我做什么。"
        }
        var parts = [tr(request), tr("待办：%@", localizedAction)]
        if !currentDescription.isEmpty { parts.append(currentDescription) }
        if let state = follow?.effective { parts.append(tr("上次检查：%@", tr(state.rawValue))) }
        parts += (links ?? []).prefix(3).map { $0.url.absoluteString }
        parts.append(tr("仅做只读检查。请勿修改文件、合并、发布、审批或发送消息。"))
        return parts.joined(separator: "\n")
    }

    var reviewInvitation: String? {
        let mrs = (links ?? []).filter { TaskLink.mrNumber($0.url.path) != nil }
        guard mrs.count == 1, let mr = mrs.first else { return nil }
        return tr("麻烦帮忙 Review 一下「%@」的 %@，谢谢！", title, mr.label) + "\n" + mr.url.absoluteString
    }
}

extension Chat {
    var activityKey: String { source + ":" + id.lowercased() }

    func continuationCommand(_ prompt: String) -> String? {
        guard let resumeCommand else { return nil }
        let flag = source == Client.gemini.name ? " --approval-mode plan --prompt-interactive " : " --permission-mode plan "
        let line = prompt.components(separatedBy: .controlCharacters).joined(separator: " ")
        return resumeCommand + flag + "'" + line.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    var runCommand: (executable: URL, arguments: [String], project: URL)? {
        guard UUID(uuidString: id) != nil, let directory, directory.hasPrefix("/"),
              fm.fileExists(atPath: directory) else { return nil }
        let project = URL(fileURLWithPath: directory, isDirectory: true)
        if source == Client.codex.name, let executable = SummaryEngine.executable {
            return (executable, ["exec", "--sandbox", "read-only", "resume", id, "-"], project)
        }
        if source == Client.claude.name {
            let paths = Accounts.executableDirectories + [home.path + "/.claude/local"]
            if let path = paths.map({ $0 + "/claude" }).first(where: fm.isExecutableFile(atPath:)) {
                return (URL(fileURLWithPath: path), ["--resume", id, "--permission-mode", "plan", "--print"], project)
            }
        }
        if source == Client.gemini.name,
           let path = Accounts.executableDirectories.map({ $0 + "/gemini" }).first(where: fm.isExecutableFile(atPath:)) {
            return (URL(fileURLWithPath: path), ["--resume", id, "--approval-mode", "plan", "--prompt", tr("按标准输入中的跟进要求进行检查。")], project)
        }
        return nil
    }
}

extension Model {
    func activity(for chat: Chat, at now: Date) -> AgentActivity? {
        if continuations[chat.activityKey] != nil {
            if let signal = signals[chat.activityKey], signal.phase == .permission, signal.current(at: now) { return signal }
            return AgentActivity(.running, at: now)
        }
        return chat.liveStatus(signals[chat.activityKey], at: now)
    }

    func receiveStatus(_ client: Client, _ signal: StatusSignal) {
        let key = client.name + ":" + signal.session.uuidString.lowercased()
        if signal.phase == .running && signals[key]?.phase != .permission { return }
        signals[key] = AgentActivity(signal.phase, at: Date())
        updateBadge()
        if !chats.contains(where: { $0.activityKey == key }) { scan(changes: [.files(client)]) }
    }

    func reconcileSignals() {
        let time = Date()
        let latest = Dictionary(chats.map { ($0.activityKey, $0.activity?.updated ?? .distantPast) }, uniquingKeysWith: max)
        signals = signals.filter { key, value in
            time.timeIntervalSince(value.updated) < 1800 && (latest[key] ?? .distantPast) <= value.updated
        }
    }

    func chat(for item: Entry) -> Chat? {
        chats.first { $0.source == item.source && $0.id == item.chatID }
    }

    func continueTask(_ item: Entry, fallback: @escaping () -> Void) {
        let board = NSPasteboard.general
        board.clearContents()
        if let command = chat(for: item)?.continuationCommand(item.followUpPrompt) {
            board.setString(command, forType: .string)
            return
        }
        board.setString(item.followUpPrompt, forType: .string)
        item.openConversation(fallback: fallback)
    }

    func investigate(_ item: Entry) {
        guard let chat = chat(for: item), let command = chat.runCommand else { return }
        let key = chat.activityKey
        if let state = activity(for: chat, at: Date()), state.phase.priority < 2 { return }
        answers[item.id] = nil
        continuations[key] = Task { @MainActor [weak self, engine] in
            let text: String
            let phase: AgentPhase
            do {
                let output = try await Accounts.run(command.executable, arguments: command.arguments,
                    input: Data(item.followUpPrompt.utf8), seconds: 600,
                    executableDirectory: command.executable.deletingLastPathComponent(), project: command.project)
                let answer = String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !answer.isEmpty else { throw AccountError.failed }
                text = String(answer.prefix(20000))
                phase = .completed
            } catch {
                text = tr("续聊未完成，请回到原对话查看登录、权限或会话状态。")
                phase = .failed
            }
            guard let self, !Task.isCancelled else { return }
            self.continuations[key] = nil
            self.answers[item.id] = text
            self.signals[key] = AgentActivity(phase, at: Date())
            if phase == .completed, engine == self.engine {
                self.queueFinding(text, for: item, in: chat)
            }
            self.updateBadge()
            self.notify(tr(phase == .failed ? "续聊失败" : "排查完成") + " · " + item.localizedAction, itemID: item.id)
            self.scan()
        }
        updateBadge()
    }
}

struct FollowUpActions: View {
    @ObservedObject var model: Model
    let item: Entry
    let show: () -> Void

    var body: some View {
        if let chat = model.chat(for: item), chat.runCommand != nil {
            let busy = (model.activity(for: chat, at: Date())?.phase.priority ?? 3) < 2
            Button(tr("让 %@ 在原对话排查", item.source), systemImage: "play.circle") {
                model.investigate(item)
            }.disabled(busy)
        }
        Button(tr(model.chat(for: item)?.resumeCommand != nil ? "复制原项目续聊命令" : "复制跟进内容并打开原对话"),
               systemImage: "arrowshape.turn.up.right") { model.continueTask(item, fallback: show) }
        if let invitation = item.reviewInvitation {
            Button("复制评审邀请", systemImage: "person.2") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(invitation, forType: .string)
            }
        }
    }
}

extension AgentPhase {
    var indicatorColor: NSColor {
        switch self {
        case .running: .systemGreen
        case .permission: .systemOrange
        case .failed: .systemRed
        case .completed: .systemBlue
        case .interrupted: .secondaryLabelColor
        }
    }
}

struct ActivityLabel: View {
    let phase: AgentPhase
    var body: some View {
        let color = Color(nsColor: phase.indicatorColor)
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(phase.label)
        }.font(.callout).foregroundStyle(.secondary)
    }
}

// Keep the popover independent of task, search and scan updates.
final class ActivityFeed: ObservableObject {
    struct Row: Identifiable, Equatable {
        let id: String
        let source: String
        let title: String
        let phase: AgentPhase
        let updated: Date

        func elapsed(at date: Date) -> String {
            let minutes = max(0, Int(date.timeIntervalSince(updated) / 60))
            if minutes == 0 { return tr("刚刚") }
            if minutes < 60 { return tr("%@ 分钟前", String(minutes)) }
            if minutes < 1440 { return tr("%@ 小时前", String(minutes / 60)) }
            return quantity("%@ 天前", minutes / 1440)
        }
    }

    @Published private(set) var rows = [Row]()
    private var previous = [Row]()

    func update(_ snapshot: [Row]) {
        guard snapshot != previous else { return }
        previous = snapshot
        let sorted = snapshot.sorted { a, b in
            let left = min(2, a.phase.priority)
            let right = min(2, b.phase.priority)
            if left != right { return left < right }
            if a.updated != b.updated { return a.updated > b.updated }
            return a.id < b.id
        }
        if sorted != rows { rows = sorted }
    }
}

private final class ActivityCell: NSTableCellView {
    override var isFlipped: Bool { true }
    private let icon = NSImageView()
    private let heading = NSTextField(labelWithString: "")
    private let detail = NSTextField(labelWithString: "")
    private let dot = NSView()
    private let arrow = NSImageView()
    private let rule = NSBox()

    override init(frame: NSRect) {
        super.init(frame: frame)
        heading.font = .systemFont(ofSize: 13, weight: .medium)
        heading.lineBreakMode = .byTruncatingTail
        heading.maximumNumberOfLines = 1
        detail.font = .systemFont(ofSize: 11)
        detail.textColor = .secondaryLabelColor
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 3.5
        arrow.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)
        arrow.contentTintColor = .tertiaryLabelColor
        rule.boxType = .separator
        for view in [icon, heading, detail, dot, arrow, rule] { addSubview(view) }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let width = bounds.width
        let mid = bounds.midY
        let side: CGFloat = icon.image === SourceIcon.icons[Client.codex.name] ? 23 : 19
        icon.frame = NSRect(x: (19 - side) / 2, y: mid - side / 2, width: side, height: side)
        heading.frame = NSRect(x: 27, y: mid - 18, width: max(0, width - 45), height: 18)
        dot.frame = NSRect(x: 29, y: mid + 7, width: 7, height: 7)
        detail.frame = NSRect(x: 39, y: mid + 3, width: max(0, width - 56), height: 15)
        arrow.frame = NSRect(x: width - 12, y: mid - 7, width: 12, height: 14)
        rule.frame = NSRect(x: 0, y: bounds.height - 1, width: width, height: 1)
    }

    func configure(_ row: ActivityFeed.Row, at now: Date) {
        icon.image = SourceIcon.icons[row.source]
        icon.setAccessibilityLabel(row.source)
        heading.stringValue = row.title
        detail.stringValue = row.phase.label + "   " + row.elapsed(at: now)
        dot.layer?.backgroundColor = row.phase.indicatorColor.cgColor
        needsLayout = true
    }
}

private struct ActivityTable: NSViewRepresentable {
    let rows: [ActivityFeed.Row]
    let date: Date
    let language: Language
    let open: (String?) -> Void
    static let rowHeight: CGFloat = 54

    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        var content: ActivityTable
        init(_ content: ActivityTable) { self.content = content }
        func numberOfRows(in tableView: NSTableView) -> Int { content.rows.count }
        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            let id = NSUserInterfaceItemIdentifier("activity")
            let cell = tableView.makeView(withIdentifier: id, owner: nil) as? ActivityCell ?? ActivityCell(frame: .zero)
            cell.identifier = id
            cell.configure(content.rows[row], at: content.date)
            return cell
        }
        @objc func select(_ table: NSTableView) {
            let row = table.clickedRow >= 0 ? table.clickedRow : table.selectedRow
            guard content.rows.indices.contains(row) else { return }
            table.deselectAll(nil)
            content.open(content.rows[row].id)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = false
        let table = NSTableView()
        table.backgroundColor = .clear
        table.headerView = nil
        table.style = .plain
        table.intercellSpacing = .zero
        table.rowHeight = Self.rowHeight
        table.selectionHighlightStyle = .none
        let column = NSTableColumn(identifier: .init("chat"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.autoresizingMask = [.width]
        table.dataSource = context.coordinator
        table.delegate = context.coordinator
        table.target = context.coordinator
        table.action = #selector(Coordinator.select(_:))
        scroll.documentView = table
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let table = scroll.documentView as? NSTableView else { return }
        let old = context.coordinator.content
        context.coordinator.content = self
        if old.rows != rows {
            table.reloadData()
        } else if old.date != date || old.language != language {
            let visible = table.rows(in: table.visibleRect)
            for i in visible.location..<NSMaxRange(visible) where rows.indices.contains(i) {
                let cell = table.view(atColumn: 0, row: i, makeIfNecessary: false) as? ActivityCell
                cell?.configure(rows[i], at: date)
            }
        }
    }
}

struct AgentPanel: View {
    @ObservedObject var feed: ActivityFeed
    let open: (String?) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("对话动态").font(.headline)
                Spacer()
                Button("打开 Relay") { open(nil) }.buttonStyle(.link)
            }
            if feed.rows.isEmpty {
                Text("暂无对话动态").foregroundStyle(.secondary).padding(.vertical, 12)
            } else {
                TimelineView(.everyMinute) { clock in
                    ActivityTable(rows: feed.rows, date: clock.date, language: Language.current, open: open)
                        .frame(height: CGFloat(min(7, feed.rows.count)) * ActivityTable.rowHeight)
                }
            }
        }.padding(16).frame(width: 336)
        .environment(\.locale, Language.current.locale)
    }
}
