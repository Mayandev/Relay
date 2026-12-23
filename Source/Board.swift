import SwiftUI
import AppKit

enum Bucket: String, CaseIterable, Identifiable {
    case inbox = "待处理", waiting = "等待中", later = "稍后", done = "已完成", ignored = "已忽略", chats = "全部对话"
    case suggestions = "建议"
    var id: String { rawValue }
    var sidebarColor: Color {
        switch self {
        case .inbox: .blue
        case .waiting: .orange
        case .later: .purple
        case .suggestions: .indigo
        case .done: .green
        case .ignored: .gray
        case .chats: .accentColor
        }
    }
    var icon: String {
        switch self {
        case .inbox: "tray.fill"
        case .waiting: "hourglass"
        case .later: "clock.fill"
        case .suggestions: "lightbulb.fill"
        case .done: "checkmark.circle.fill"
        case .ignored: "eye.slash.fill"
        case .chats: "bubble.left.and.bubble.right.fill"
        }
    }
}

private struct StatusIcon: View {
    let bucket: Bucket
    @Environment(\.backgroundProminence) private var prominence

    var body: some View {
        Image(systemName: bucket.icon)
            .foregroundStyle(prominence == .increased ? Color.white : bucket.sidebarColor)
    }
}

struct SourceIcon: View {
    let source: String
    var size: CGFloat = 20
    static let icons: [String:NSImage] = {
        let names = [Client.cursor: "Cursor", .codex: "ChatGPT", .claude: "Claude", .gemini: "GeminiCLI"]
        var result = [String:NSImage]()
        for (client, name) in names {
            result[client.name] = Bundle.main.url(forResource: name, withExtension: "png").flatMap(NSImage.init(contentsOf:))
        }
        return result
    }()
    var body: some View {
        if let image = Self.icons[source] {
            let side = source == Client.codex.name ? size * 1.24 : size
            Image(nsImage: image).renderingMode(.original).resizable().scaledToFit()
                .frame(width: side, height: side)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.23))
                .frame(width: size, height: size)
                .accessibilityLabel(source).help(source)
        } else {
            Text(String(source.prefix(1))).frame(width: size, height: size)
        }
    }
}

struct Detail: Identifiable {
    let chat: Chat
    let focus: String?
    var task: Entry? = nil
    var id: String { chat.source + ":" + chat.id }
}

struct ReplySheet: View {
    @ObservedObject var model: Model
    let detail: Detail
    @Environment(\.dismiss) var dismiss
    @State private var note = ""
    @State private var copied = false
    private var ordered: [Reply] {
        let replies = model.chats.first { $0.sourceKey == detail.chat.sourceKey }?.replies ?? detail.chat.replies
        return replies.filter { $0.id == detail.focus } + replies.reversed().filter { $0.id != detail.focus }
    }
    private func formatted(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
    private func add() {
        let reply = Reply(text: "", date: Date(), id: ordered.first?.id ?? "")
        let entry = Entry(detail.chat, reply, "手动添加", note.trimmingCharacters(in: .whitespacesAndNewlines), unique: UUID().uuidString)
        model.change(entry, Bucket.inbox.rawValue)
        dismiss()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 7) { SourceIcon(source: detail.chat.source, size: 16); Text(detail.chat.source).foregroundStyle(.secondary) }
                    Text(detail.task?.localizedAction ?? detail.chat.title).font(.title2.bold()).lineLimit(2).textSelection(.enabled)
                }
                Spacer()
                if let command = detail.chat.resumeCommand {
                    Button("复制恢复命令") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(command, forType: .string)
                    }.help(command)
                }
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(detail.chat.title, forType: .string)
                    copied = true
                } label: { Image(systemName: copied ? "checkmark" : "doc.on.doc") }
                .help("复制对话标题").accessibilityLabel(tr(copied ? "已复制对话标题" : "复制对话标题"))
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding(22)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if let task = detail.task {
                        if !task.taskDescription.isEmpty {
                            Text(task.taskDescription).font(.system(size: 14)).textSelection(.enabled)
                        }
                        TaskLinkButton(links: task.links ?? [])
                        if let proof = model.book.items[task.id]?.resolutionEvidence {
                            VStack(alignment: .leading, spacing: 5) {
                                Label(tr("自动完成依据"), systemImage: "checkmark.circle").foregroundStyle(.green)
                                Text(proof).textSelection(.enabled)
                            }
                        }
                        if let evidence = task.evidence {
                            Text(evidence).textSelection(.enabled).foregroundStyle(.secondary)
                                .padding(.leading, 12).overlay(alignment: .leading) { Capsule().fill(.tertiary).frame(width: 3) }
                        }
                        Text(tr("来源") + " · " + detail.chat.title).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                        if !ordered.contains(where: { $0.id == task.replyID }) {
                            Text(task.excerpt).textSelection(.enabled)
                        }
                        Divider()
                    }
                    if model.continuations[detail.chat.activityKey] != nil {
                        HStack { ProgressView().controlSize(.small); Text("正在原对话排查…") }
                    } else if let task = detail.task, let answer = model.answers[task.id], !ordered.contains(where: { $0.text == answer }) {
                        Text("排查结果").font(.headline)
                        Text(answer).textSelection(.enabled)
                        Divider()
                    }
                    ForEach(ordered) { reply in
                        Label(tr(reply.id == detail.focus ? "关联回复" : "对话回复"), systemImage: "text.bubble")
                            .font(.headline).foregroundStyle(Color.accentColor)
                        Text(formatted(reply.text)).textSelection(.enabled).lineSpacing(5).font(.system(size: 14))
                        Divider()
                    }
                    if ordered.isEmpty { Text("暂无可读取的完整回复").foregroundStyle(.secondary) }
                    DisclosureGroup("对话 ID") { Text(detail.chat.id).font(.callout.monospaced()).textSelection(.enabled) }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(24)
            }.environment(\.openURL, OpenURLAction { url in
                ["http", "https"].contains(url.scheme?.lowercased() ?? "") ? .systemAction : .discarded
            })
            Divider()
            HStack(spacing: 12) {
                TextField("为这段对话添加待办", text: $note).textFieldStyle(.roundedBorder).onSubmit {
                    if !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { add() }
                }
                Button("添加", action: add).buttonStyle(.borderedProminent)
                    .disabled(note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }.controlSize(.large).padding(18)
        }.frame(minWidth: 500, idealWidth: 660, minHeight: 380, idealHeight: 540)
    }
}

struct TaskLinkButton: View {
    let links: [TaskLink]
    var compact = false
    @State private var copied = false

    func copy(_ link: TaskLink, to pasteboard: NSPasteboard = .general) {
        pasteboard.clearContents()
        copied = pasteboard.setString(link.url.absoluteString, forType: .string)
    }

    @ViewBuilder private var copyReviewLink: some View {
        let reviews = links.filter { TaskLink.mrNumber($0.url.path) != nil }
        if let first = reviews.first {
            let title = reviews.count == 1 ? tr("复制「%@」链接", first.label) : tr("选择要复制的评审链接")
            let symbol = Image(systemName: copied ? "checkmark" : "doc.on.doc")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(copied ? Color.green : Color.primary.opacity(0.72))
                .frame(width: 24, height: compact ? 28 : 20).contentShape(Rectangle())
            Group {
                if reviews.count == 1 {
                    Button { copy(first) } label: { symbol }.buttonStyle(.plain)
                } else {
                    Menu {
                        ForEach(reviews, id: \.url) { link in
                            Button(link.label + " · " + link.url.path) { copy(link) }
                        }
                    } label: { symbol }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                }
            }
            .accessibilityLabel(copied ? tr("已复制") : title)
            .help(copied ? tr("已复制") : title)
            .task(id: copied) {
                guard copied else { return }
                try? await Task.sleep(for: .seconds(1.3))
                if !Task.isCancelled { copied = false }
            }
        }
    }

    @ViewBuilder private var copyActions: some View {
        ForEach(links, id: \.url) { link in
            Button(links.count == 1 ? tr("复制链接") : tr("复制「%@」链接", link.label),
                   systemImage: "doc.on.doc") { copy(link) }
        }
    }

    private func label(_ title: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "link")
            if !compact { Text(title).lineLimit(1).truncationMode(.middle) }
        }
        .font(.system(size: compact ? 14 : 12, weight: .medium))
        .foregroundStyle(compact ? Color.primary.opacity(0.72) : Color.accentColor)
        .frame(minWidth: 24, minHeight: compact ? 28 : 18)
        .contentShape(Rectangle())
    }

    var body: some View {
        if !links.isEmpty {
            HStack(spacing: 4) {
                openLink
                copyReviewLink
            }
        }
    }

    @ViewBuilder private var openLink: some View {
        if let first = links.first {
            Group {
                if links.count == 1 {
                    Link(destination: first.url) { label(first.label) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(tr("打开%@", first.label))
                        .help(first.label + " · " + (first.url.host ?? ""))
                } else {
                    Menu {
                        ForEach(links, id: \.url) { link in
                            Link(destination: link.url) {
                                Label(link.label + " · " + (link.url.host ?? ""), systemImage: "arrow.up.right")
                            }
                        }
                        Divider()
                        Menu("复制链接") { copyActions }
                    } label: { label(quantity("%@ 个相关链接", links.count)) }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .help(quantity("查看 %@ 个相关链接", links.count))
                    .accessibilityLabel(quantity("查看 %@ 个相关链接", links.count))
                }
            }
            .contextMenu { copyActions }
        }
    }
}

extension Entry {
    var conversationURL: URL? { Chat.url(source: source, chatID: chatID) }
    func openConversation(fallback: @escaping () -> Void) {
        Chat.open(conversationURL, fallback: fallback)
    }
}

extension Chat {
    static func url(source: String, chatID: String) -> URL? {
        guard UUID(uuidString: chatID) != nil else { return nil }
        switch source {
        case "Codex": return URL(string: "codex://threads/" + chatID)
        case "Cursor": return URL(string: "cursor://anysphere.cursor-deeplink/agent?id=" + chatID)
        default: return nil
        }
    }

    static func open(_ url: URL?, fallback: @escaping () -> Void) {
        guard let url, NSWorkspace.shared.urlForApplication(toOpen: url) != nil else {
            fallback()
            return
        }
        NSWorkspace.shared.open(url, configuration: .init()) { _, error in
            if error != nil { DispatchQueue.main.async { fallback() } }
        }
    }
}

struct TaskRow: View {
    @ObservedObject var model: Model
    let item: Entry
    let bucket: Bucket
    let due: Date?
    let show: () -> Void
    let mark: (Bucket, Date?) -> Void
    @State private var hovered = false
    @State private var copiedCommand = false
    @State private var selectedLink: TaskLink?
    @State private var stepTitle = ""
    @Environment(\.colorSchemeContrast) private var contrast
    private var done: Bool { bucket == .done }
    @ViewBuilder private var actions: some View {
        if bucket == .suggestions {
            Button(tr("采纳建议"), systemImage: "plus.circle") { mark(.inbox, nil) }
        }
        if model.tracking && bucket != .suggestions && bucket != .ignored {
            ForEach(item.trackableLinks, id: \.url) { link in
                if let target = FollowTarget(link.url) {
                    Button(tr("%@提醒我…", target.condition) + " · " + link.label, systemImage: "arrow.turn.down.right") {
                        stepTitle = ""
                        selectedLink = link
                    }
                }
            }
        }
        FollowUpActions(model: model, item: item, show: show)
        Divider()
        Button("查看原文", systemImage: "text.bubble", action: show)
        Button(tr(done ? "恢复待处理" : "标记完成"), systemImage: "checkmark.circle") {
            mark(done ? .inbox : .done, nil)
        }
        Divider()
        if bucket == .inbox || bucket == .later {
            Button("移到等待中", systemImage: "hourglass") { mark(.waiting, nil) }
        }
        if bucket == .waiting || (bucket == .inbox && due != nil) {
            Button("现在处理", systemImage: "tray") { mark(.inbox, nil) }
        }
        Button("30 分钟后", systemImage: "clock") { mark(.later, Date().addingTimeInterval(1800)) }
        Button("2 小时后", systemImage: "clock") { mark(.later, Date().addingTimeInterval(7200)) }
        Button("明早 9 点", systemImage: "sunrise") {
            let calendar = Calendar.current
            if let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: Date())) {
                mark(.later, calendar.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow))
            }
        }
        Divider()
        if bucket == .later || bucket == .ignored {
            Button("恢复待处理", systemImage: "tray") { mark(.inbox, nil) }
        }
        if bucket != .ignored { Button("忽略", systemImage: "eye.slash") { mark(.ignored, nil) } }
        if bucket != .done && bucket != .ignored && item.kind != "手动添加" {
            Button(tr("误报，忽略相同事项"), systemImage: "hand.thumbsdown") { model.dismissNoise(item) }
        }
    }
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button { mark(done || bucket == .suggestions ? .inbox : .done, nil) } label: {
                Image(systemName: bucket == .suggestions ? "plus.circle" : done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 21, weight: .regular))
                    .foregroundStyle(done ? Color.green : hovered ? .accentColor : .secondary)
                    .frame(width: 25, height: 24).contentShape(Rectangle())
            }.buttonStyle(.plain).help(tr(bucket == .suggestions ? "采纳建议" : done ? "恢复待处理" : "标记完成"))
                .accessibilityLabel(tr(bucket == .suggestions ? "采纳建议" : done ? "恢复待处理" : "标记完成") + " " + item.localizedAction)
            VStack(alignment: .leading, spacing: 4) {
                Button { item.openConversation(fallback: show) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.localizedAction)
                            .foregroundStyle(bucket == .waiting && contrast == .standard ? Color.secondary : Color.primary)
                            .font(.system(size: 15, weight: .medium)).strikethrough(done)
                            .fixedSize(horizontal: false, vertical: true).frame(minHeight: 24, alignment: .leading)
                        if !item.currentDescription.isEmpty {
                            Text(item.currentDescription)
                                .font(.body).foregroundStyle(.secondary)
                                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        }
                        if bucket == .suggestions {
                            Text(item.evidence ?? item.excerpt).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                        }
                        if let prerequisite = item.prerequisite, bucket == .waiting {
                            Label(tr("%@提醒我", prerequisite.condition), systemImage: "arrow.turn.down.right")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                        if let record = item.follow {
                            Label(record.label, systemImage: record.state.error ? "exclamationmark.circle" : "arrow.triangle.2.circlepath")
                                .font(.callout)
                                .foregroundStyle(record.state.error || record.state == .failed ? Color.orange : Color.secondary)
                                .help(tr("上次检查 %@", record.checked.localDate()))
                        }
                        if let due {
                            Label {
                                Text((bucket == .inbox ? model.book.categoryName(item.taskType) + " · " : "") + due.formatted(.dateTime.month().day().hour().minute().locale(Language.current.locale)))
                                    .foregroundStyle(.secondary)
                            } icon: {
                                Image(systemName: "clock").foregroundStyle(.orange)
                            }.font(.callout)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain).help(tr("打开 %@ 原对话", item.source))
                let related = model.taskIndex.otherSteps(item)
                HStack(spacing: 10) {
                    TaskLinkButton(links: item.links ?? [])
                    if !related.isEmpty {
                        Menu {
                            ForEach(related) { step in
                                Button(step.localizedAction) { model.showOriginal(step) }
                            }
                        } label: {
                            Text(quantity("另有 %@ 步", related.count))
                        }.menuStyle(.borderlessButton).fixedSize().font(.callout).foregroundStyle(.secondary)
                    }
                }
                if let members = model.taskIndex.members[item.id] {
                    Menu {
                        ForEach(members) { member in
                            Button(member.source + " · " + member.title) {
                                member.openConversation { model.showOriginal(member) }
                            }
                        }
                    } label: {
                        Label(quantity("%@ 个来源", members.count), systemImage: "bubble.left.and.bubble.right")
                    }.menuStyle(.borderlessButton).fixedSize().font(.callout)
                }
                if let chat = model.chat(for: item), model.continuations[chat.activityKey] != nil {
                    Label("正在排查", systemImage: "hourglass").font(.callout).foregroundStyle(.secondary)
                } else if model.answers[item.id] != nil {
                    Button("查看排查结果", action: show).buttonStyle(.link)
                }
            }
            if bucket == .suggestions {
                Button { mark(.ignored, nil) } label: {
                    Image(systemName: "xmark").frame(width: 24, height: 24)
                }.buttonStyle(.plain).help(tr("忽略"))
            }
            if hovered && (bucket == .inbox || bucket == .waiting) {
                let cli = model.chat(for: item)?.resumeCommand != nil
                Button {
                    model.continueTask(item, fallback: show)
                    copiedCommand = cli
                } label: {
                    Image(systemName: copiedCommand ? "checkmark" : "arrowshape.turn.up.right").frame(width: 24, height: 24)
                }.buttonStyle(.plain).help(tr(cli ? "复制续聊命令，在原项目目录粘贴执行" : "复制跟进内容并打开原对话，粘贴后发送"))
                    .task(id: copiedCommand) {
                        guard copiedCommand else { return }
                        try? await Task.sleep(for: .seconds(1.3))
                        if !Task.isCancelled { copiedCommand = false }
                    }
            }
            Button { item.openConversation(fallback: show) } label: {
                SourceIcon(source: item.source, size: 18).frame(width: 24, height: 24)
            }.buttonStyle(.plain).help(tr("打开 %@ 原对话", item.source))
                .accessibilityLabel(tr("打开 %@ 原对话", item.source))
            Menu { actions } label: {
                Image(systemName: "ellipsis.circle").font(.system(size: 17))
                    .foregroundStyle(hovered ? Color.accentColor : Color.secondary)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().frame(width: 24, height: 24).help("更多操作").accessibilityLabel(tr("更多操作") + " " + item.localizedAction)
        }
        .padding(.vertical, 11).padding(.horizontal, 9)
        .background(hovered ? Color.primary.opacity(0.035) : .clear, in: RoundedRectangle(cornerRadius: 12))
        .onHover { hovered = $0 }.contextMenu { actions }
        .sheet(isPresented: Binding(get: { selectedLink != nil }, set: { if !$0 { selectedLink = nil } })) {
            if let link = selectedLink, let target = FollowTarget(link.url) {
                VStack(alignment: .leading, spacing: 14) {
                    Text(tr("%@提醒我", target.condition)).font(.title2.bold())
                    Link(link.label, destination: link.url).lineLimit(1)
                    TextField(tr("下一步要做什么？"), text: $stepTitle).textFieldStyle(.roundedBorder)
                    HStack {
                        Spacer()
                        Button(tr("取消")) { selectedLink = nil }.keyboardShortcut(.cancelAction)
                        Button(tr("添加")) {
                            if let step = item.nextStep(stepTitle, after: link, at: Date()) { model.addStep(step) }
                            selectedLink = nil
                        }.disabled(stepTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).keyboardShortcut(.defaultAction)
                    }
                }.padding(24).frame(width: 380)
            }
        }
    }
}

private struct RelayWordmark: View {
    var body: some View {
        HStack(spacing: 5) {
            Canvas { context, _ in
                let stroke = StrokeStyle(lineWidth: 3.4, lineCap: .round, lineJoin: .round)
                var check = Path()
                check.move(to: CGPoint(x: 2, y: 10))
                check.addLine(to: CGPoint(x: 7, y: 15))
                check.addLine(to: CGPoint(x: 16, y: 4))
                context.stroke(check, with: .linearGradient(
                    Gradient(colors: [.cyan, .blue]), startPoint: CGPoint(x: 2, y: 12),
                    endPoint: CGPoint(x: 16, y: 4)), style: stroke)
                var echo = Path()
                echo.move(to: CGPoint(x: 13, y: 14))
                echo.addLine(to: CGPoint(x: 14, y: 15))
                echo.addLine(to: CGPoint(x: 23, y: 4))
                context.stroke(echo, with: .linearGradient(
                    Gradient(colors: [.blue, .indigo]), startPoint: CGPoint(x: 14, y: 15),
                    endPoint: CGPoint(x: 23, y: 4)), style: stroke)
            }
            .frame(width: 25, height: 19)
            .accessibilityHidden(true)
            Text("Relay")
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .tracking(-0.5)
        }
        .fixedSize()
        .padding(.leading, 24)
        .allowsHitTesting(false)
    }
}

struct Board: View {
    @ObservedObject var model: Model
    @State private var bucket: Bucket = .inbox
    @State private var collapsedWaiting = Set<String>()
    @State private var query = ""
    private var source: String { model.sourceFilter }
    private var sources: [String] { model.sources }
    private var tasks: [Entry] {
        let index = source == Model.allSources ? model.taskIndex : TaskIndex(model.book, at: model.now, source: source)
        return index.rows.filter {
            model.book.status($0.id, at: model.now) == bucket.rawValue && include($0.source, [model.book.categoryName($0.taskType), $0.title, $0.excerpt, $0.localizedAction, $0.taskDescription].joined(separator: " "))
        }.sorted { $0.date > $1.date }
    }
    private var chats: [Chat] { model.visibleChats.filter { include($0.source, $0.title) } }
    private func include(_ app: String, _ value: String) -> Bool {
        (source == sources[0] || source == app) && (query.isEmpty || value.localizedCaseInsensitiveContains(query))
    }
    private func count(_ section: Bucket) -> Int {
        if section == .chats { return model.visibleChats.count }
        return model.taskIndex.rows.filter { model.book.status($0.id, at: model.now) == section.rawValue }.count
    }
    private enum Destination: Hashable {
        case tasks(Bucket)
        case chats(String)
    }
    private var selection: Binding<Destination?> {
        Binding(get: {
            bucket == .chats ? .chats(source) : .tasks(bucket)
        }, set: { destination in
            guard let destination else { return }
            query = ""
            switch destination {
            case .tasks(let section):
                bucket = section
                model.sourceFilter = sources[0]
            case .chats(let app):
                bucket = .chats
                model.sourceFilter = app
            }
        })
    }
    private var sidebar: some View {
        VStack(spacing: 0) {
            List(selection: selection) {
                Section("清单") {
                    ForEach([Bucket.inbox, .waiting, .later, .suggestions, .done, .ignored]) { section in
                        Label {
                            Text(tr(section.rawValue))
                        } icon: {
                            StatusIcon(bucket: section)
                        }
                        .badge(count(section)).tag(Destination.tasks(section))
                    }
                }
                if !model.installedClients.isEmpty {
                    Section("对话") {
                        ForEach(sources, id: \.self) { app in
                            let all = app == sources.first
                            Label {
                                Text(all ? tr("全部对话") : app)
                            } icon: {
                                if all, let url = Bundle.main.url(forResource: "AllChats", withExtension: "png"),
                                   let logo = NSImage(contentsOf: url) {
                                    Image(nsImage: logo).resizable().scaledToFit().frame(width: 20, height: 20)
                                } else if all {
                                    Image(systemName: Bucket.chats.icon)
                                } else { SourceIcon(source: app, size: 17) }
                            }
                            .badge(all ? model.visibleChats.count : model.chats.filter { $0.source == app }.count)
                            .tag(Destination.chats(app))
                        }
                    }
                }
            }.listStyle(.sidebar).environment(\.defaultMinListRowHeight, 32)
            HStack {
                SettingsLink {
                    Image(systemName: "gearshape").font(.system(size: 16))
                        .frame(width: 26, height: 26).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("设置 (⌘,)").accessibilityLabel("设置")
                Spacer()
                if model.last != .distantPast {
                    Label(tr(model.organizing ? "正在整理清单" : model.listening ? "监听中" : "监听重试中"), systemImage: model.organizing ? "sparkles" : "waveform")
                        .font(.callout).foregroundStyle(model.listening ? Color.secondary : .orange)
                        .help(tr("上次检查 %@", model.last.localDate(.omitted)))
                }
            }.padding(19)
        }.navigationSplitViewColumnWidth(min: 228, ideal: 252, max: 315)
    }
    private func groupHeader(_ kind: String, _ count: Int) -> some View {
        let (icon, color): (String, Color) = switch kind {
        case "到期检查": ("alarm.fill", .red)
        case "审批": ("checkmark.seal.fill", .teal)
        case "权限与授权": ("key.fill", .orange)
        case "沟通": ("bubble.left.fill", .blue)
        case "调研": ("magnifyingglass", .purple)
        case "测试验证": ("checklist.checked", .green)
        case "合并请求": ("arrow.triangle.merge", .indigo)
        case "发布与上线": ("paperplane.fill", .orange)
        case "界面验收": ("macwindow", .teal)
        default: ("tag.fill", .secondary)
        }
        return HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 16, weight: .semibold)).foregroundStyle(color).frame(width: 25, height: 24)
            Text(model.book.categoryName(kind)).font(.title3.weight(.semibold))
            Text(String(count)).font(.body.monospacedDigit()).foregroundStyle(.secondary)
        }.padding(.leading, 9)
    }
    private func taskList(_ entries: [Entry]) -> some View {
        let grouped = Dictionary(grouping: entries) { item in
            model.book.isDue(item.id, at: model.now) ? "到期检查" : item.taskType
        }
        let kinds = grouped.keys.sorted { left, right in
            if left == "到期检查" || right == "到期检查" { return left != right && left == "到期检查" }
            let l = grouped[left]?.first?.date ?? .distantPast
            let r = grouped[right]?.first?.date ?? .distantPast
            return l == r ? left < right : l > r
        }
        return ForEach(kinds, id: \.self) { kind in
            if let members = grouped[kind] {
                let group = members.sorted {
                    let l = model.book.checkTime($0.id) ?? .distantFuture
                    let r = model.book.checkTime($1.id) ?? .distantFuture
                    return l == r ? $0.date > $1.date : l < r
                }
                let collapsed = bucket == .waiting && collapsedWaiting.contains(kind)
                if bucket == .waiting {
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            if collapsed { collapsedWaiting.remove(kind) }
                            else { collapsedWaiting.insert(kind) }
                        }
                    } label: {
                        HStack {
                            groupHeader(kind, group.count)
                            Spacer()
                            Image(systemName: collapsed ? "chevron.right" : "chevron.down")
                                .font(.callout.bold()).foregroundStyle(.secondary)
                                .frame(width: 24, height: 24).padding(.trailing, 9)
                        }.padding(.vertical, 4).contentShape(Rectangle())
                    }.buttonStyle(.plain).padding(.top, 18).accessibilityValue(tr(collapsed ? "已折叠" : "已展开"))
                } else {
                    groupHeader(kind, group.count).padding(.top, 22).padding(.bottom, 4)
                }
                ForEach(collapsed ? [] : group) { item in
                    TaskRow(model: model, item: item, bucket: bucket, due: model.book.isOpen(item.id) ? model.book.checkTime(item.id) : nil) {
                        model.showOriginal(item)
                    } mark: { action, date in
                        withAnimation(.easeInOut(duration: 0.2)) { model.change(item, action.rawValue, date) }
                    }
                    if item.id != group.last?.id { Divider().padding(.leading, 46) }
                }
            }
        }
    }
    private func chatList(_ conversations: [Chat]) -> some View {
        ForEach(conversations, id: \.sourceKey) { chat in
            Button { model.detail = Detail(chat: chat, focus: nil) } label: {
                HStack(spacing: 12) {
                    SourceIcon(source: chat.source, size: 22).frame(width: 25)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(chat.title).font(.system(size: 15, weight: .medium)).lineLimit(2)
                        Text(chat.source + " · " + quantity("%@ 条回复", chat.replies.count)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let state = model.activity(for: chat, at: Date()) { ActivityLabel(phase: state.phase) }
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }.padding(.vertical, 15).padding(.horizontal, 9).contentShape(Rectangle())
            }.buttonStyle(.plain)
            Divider().padding(.leading, 46)
        }
    }
    @ViewBuilder private var content: some View {
        let entries = tasks
        let conversations = chats
        let total = bucket == .chats ? conversations.count : entries.count
        let title = HStack {
            Text(bucket == .chats && source != sources.first ? source : tr(bucket.rawValue))
                .font(.largeTitle.bold()).lineLimit(1)
            Spacer()
            Text(String(total)).font(.largeTitle).monospacedDigit().contentTransition(.numericText())
        }
        .foregroundStyle(bucket.sidebarColor)
        .padding(.horizontal, 33).padding(.top, 12).padding(.bottom, 5)
        let list = ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if bucket == .suggestions {
                    Text(tr("归属存疑的事项只在这里显示。点加号采纳，点叉号忽略。"))
                        .font(.callout).foregroundStyle(.secondary).padding(.horizontal, 9)
                }
                if model.modelOffline {
                    HStack {
                        Label(tr("%@ 暂不可用，正在使用本地规则。稍后自动重试。", model.engine.model), systemImage: "wifi.exclamationmark")
                        Spacer()
                        Button("重试") { model.scan(force: true) }.disabled(model.scanning || model.organizing)
                    }
                        .font(.callout).foregroundStyle(.secondary).padding(8)
                }
                if !model.warning.isEmpty {
                    Label { Text(model.warning) } icon: {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }.padding(8)
                }
                if total == 0 {
                    ContentUnavailableView(tr(query.isEmpty && source == sources.first ? (bucket == .chats ? "暂无对话" : bucket == .waiting ? "暂无等待中的事项" : bucket == .inbox ? "当前没有需要处理的事项" : "暂无记录") : "没有匹配的结果"), systemImage: query.isEmpty ? bucket.icon : "magnifyingglass")
                        .frame(maxWidth: .infinity).padding(.top, 100)
                } else if bucket == .chats {
                    chatList(conversations)
                } else {
                    taskList(entries)
                }
            }.padding(.horizontal, 25).padding(.bottom, 30)
        }
        .id(bucket)
        .background(Color(nsColor: .textBackgroundColor))
        if #available(macOS 26, *) {
            list.safeAreaBar(edge: .top, spacing: 0) { title }
                .scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            list.safeAreaInset(edge: .top, spacing: 0) { title.background(.regularMaterial) }
                .toolbarBackground(.visible, for: .windowToolbar)
        }
    }
    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            content
                .navigationTitle("Relay")
                .toolbar {
                    if #available(macOS 26, *) {
                        ToolbarItem(placement: .navigation) { RelayWordmark() }
                            .sharedBackgroundVisibility(.hidden)
                        ToolbarSpacer(.flexible, placement: .primaryAction)
                    } else {
                        ToolbarItem(placement: .navigation) { RelayWordmark() }
                    }
                    ToolbarItemGroup(placement: .primaryAction) {
                        Button { model.togglePin?() } label: {
                            Label(tr(model.pinned ? "取消置顶" : "置顶小窗"), systemImage: model.pinned ? "pin.fill" : "pin")
                        }.help(tr(model.pinned ? "取消置顶" : "切换到置顶小窗"))
                            .accessibilityLabel(tr(model.pinned ? "取消置顶" : "置顶小窗"))
                        Menu {
                            Picker("来源", selection: $model.sourceFilter) {
                                ForEach(sources, id: \.self) { Text(tr($0)).tag($0) }
                            }.pickerStyle(.inline)
                        } label: {
                            Label(tr(source), systemImage: source == sources.first ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                        }.help(tr("筛选来源") + " · " + tr(source)).disabled(model.installedClients.isEmpty)
                    }
                }
                .searchable(text: $query, placement: .toolbar, prompt: "搜索")
                .onChange(of: query) { _, value in
                    if !value.isEmpty { collapsedWaiting.removeAll() }
                }
        }
        .sheet(item: $model.detail) { ReplySheet(model: model, detail: $0) }
        .onChange(of: model.installedClients) { _, clients in
            if clients.isEmpty && bucket == .chats { bucket = .inbox }
        }
        .frame(minWidth: 765, minHeight: 510)
    }
}
