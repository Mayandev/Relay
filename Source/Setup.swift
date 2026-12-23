import SwiftUI
import AppKit

struct HookSetup {
    let client: Client
    var app: String { client.name }
    var base = home
    var support = folder
    var bundle = Bundle.main.bundleURL
    private var cursor: Bool { client == .cursor }
    private var key: String { client.hook }
    private var file: URL { base.appendingPathComponent(client.config) }
    private var helper: URL { support.appendingPathComponent("followup-stop") }
    private var command: String {
        "'" + helper.path.replacingOccurrences(of: "'", with: "'\\''") + "' " + client.rawValue
    }
    private func matches(_ group: [String:Any]) -> Bool {
        if cursor { return group["command"] as? String == command }
        let nested = group["hooks"] as? [[String:Any]]
        return nested?.count == 1 && nested?.first?["command"] as? String == command
    }
    private func config() throws -> [String:Any] {
        guard fm.fileExists(atPath: file.path) else { return cursor ? ["version":1] : [:] }
        guard let object = try JSONSerialization.jsonObject(with:Data(contentsOf:file)) as? [String:Any] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return object
    }
    var installed: Bool { configured([key]) }
    var statusInstalled: Bool { configured(client.statusHooks) }
    private func configured(_ keys: [String]) -> Bool {
        guard !keys.isEmpty, let config = try? config(), let hooks = config["hooks"] as? [String:Any],
              fm.isExecutableFile(atPath: helper.path) else { return false }
        return keys.allSatisfy { key in
            (hooks[key] as? [[String:Any]])?.contains(where: matches) == true
        }
    }
    func updateHelper() throws {
        try fm.createDirectory(at: support, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let executable = try Data(contentsOf: bundle.appendingPathComponent("Contents/Helpers/followup-stop"))
        guard (try? Data(contentsOf: helper)) != executable || !fm.isExecutableFile(atPath: helper.path) else { return }
        let staged = support.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: staged) }
        try executable.write(to: staged, options: .withoutOverwriting)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: staged.path)
        guard rename(staged.path, helper.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
    }
    func set(_ enable: Bool, statusOnly: Bool = false) throws {
        let original = try config()
        var object = original
        guard var hooks = (object["hooks"] ?? [:]) as? [String:Any] else { throw CocoaError(.fileReadCorruptFile) }
        if enable { try updateHelper() }
        let keys = statusOnly ? client.statusHooks : [key] + (enable ? [] : client.statusHooks)
        for event in keys {
            guard var groups = (hooks[event] ?? []) as? [[String:Any]] else { throw CocoaError(.fileReadCorruptFile) }
            if enable {
                if groups.contains(where:matches) { continue }
                if cursor { groups.append(["command":command]) }
                else {
                    let timeout = client == .gemini ? 3000 : 3
                    groups.append(["hooks":[["type":"command","command":command,"timeout":timeout]]])
                }
            } else {
                guard groups.contains(where:matches) else { continue }
                groups.removeAll(where:matches)
            }
            hooks[event] = groups.isEmpty ? nil : groups
        }
        if (hooks as NSDictionary).isEqual(to: original["hooks"] as? [String:Any] ?? [:]) { return }
        object["hooks"] = hooks
        let data = try JSONSerialization.data(withJSONObject:object,options:[.prettyPrinted,.withoutEscapingSlashes])
        try fm.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        guard (try config() as NSDictionary).isEqual(to:original) else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: file, options:.atomic)
        try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:file.path)
    }
}

struct HookControl: View {
    let setup: HookSetup
    let last: Date
    @State private var installed: Bool
    @State private var statusInstalled = false
    @State private var failed = false
    init(client: Client, last: Date) {
        self.last = last
        setup = HookSetup(client:client)
        _installed = State(initialValue:setup.installed)
    }
    var body: some View {
        HStack {
            SourceIcon(source:setup.app)
            VStack(alignment: .leading, spacing: 3) {
                Text(setup.app)
                if installed {
                    Text(last == .distantPast ? tr("尚未收到结束事件") : tr("上次收到 %@", last.localDate()))
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if failed { Text("请检查配置权限与格式").foregroundStyle(.orange) }
            if installed && !setup.client.statusHooks.isEmpty {
                Toggle("授权状态", isOn: Binding(get: { statusInstalled }, set: { value in
                    do {
                        try setup.set(value, statusOnly: true)
                        statusInstalled = setup.statusInstalled
                        failed = false
                    } catch { failed = true }
                })).toggleStyle(.checkbox).help("安装状态 Hook，在菜单栏显示等待授权的对话。授权仍由你在原客户端处理。")
            }
            Button(tr(installed ? "移除 Hook" : "安装 Hook")) {
                do {
                    try setup.set(!installed)
                    installed = setup.installed
                    statusInstalled = setup.statusInstalled
                    failed = false
                } catch { failed = true }
            }.accessibilityLabel(tr(installed ? "移除 %@ Hook" : "安装 %@ Hook", setup.app))
        }
        .onAppear { installed = setup.installed; statusInstalled = setup.statusInstalled }
    }
}

struct ReminderOptions: View {
    @ObservedObject var model: Model
    var body: some View {
        Section("提醒") {
            Toggle("新待办和到期提醒", isOn: Binding(get: { model.notifications }, set: { _ in model.toggleNotifications() }))
            if !model.notifications {
                Button("打开系统通知设置…") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=" + (Bundle.main.bundleIdentifier ?? "")) {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
        }
    }
}

private struct LanguagePicker: View {
    let output: Bool
    @Binding var selection: Language?

    var body: some View {
        Picker(tr(output ? "待办生成语言" : "界面语言"), selection: $selection) {
            Text(tr(output ? "跟随界面" : "跟随系统")).tag(nil as Language?)
            ForEach(Language.allCases, id: \.self) { language in
                Text(language.name).tag(Optional(language))
            }
        }
    }
}

struct Preferences: View {
    @State private var showWelcome = false
    @State private var installedTools = Set<Platform>()
    @ObservedObject var model: Model
    var body: some View {
        TabView {
            Form {
                Section {
                    LanguagePicker(output: false, selection: Binding(
                        get: { LanguageSettings.shared.selection }, set: model.selectLanguage))
                }
                ReminderOptions(model: model)
                UpdateSettings()
                Section {
                    Toggle("智能跟进", isOn: $model.tracking)
                    if model.tracking {
                        HStack {
                            Text(quantity("可跟进 %@ 个链接", model.book.trackingTargets(at: Date(), force: true).count))
                                .foregroundStyle(.secondary)
                            Spacer()
                            if model.checkingProgress { ProgressView().controlSize(.small) }
                            Button("立即检查") { model.checkProgress(force: true) }
                                .disabled(model.checkingProgress || model.blocked)
                        }
                        ForEach(Platform.allCases, id: \.self) { service in
                            HStack {
                                Text(service.name)
                                Spacer()
                                if installedTools.contains(service) {
                                    Label(service.rawValue, systemImage: "checkmark.circle").foregroundStyle(.secondary)
                                } else if let guide = service.guide {
                                    Link(tr("安装 %@", service.rawValue), destination: guide)
                                }
                            }.font(.callout)
                        }
                    }
                } footer: {
                    Text(tr("通过本机已登录的命令行工具，每 5 分钟只读检查关联链接。勾号表示已安装。合入确认会自动完成，后续验收会回到待处理。"))
                }
                .task(id: model.checkingProgress) {
                    installedTools = await Task.detached { Set(Platform.allCases.filter { $0.executable != nil }) }.value
                }
                Section("本机监听") {
                    LabeledContent("内置事件网关", value: tr(model.gatewayReady ? "运行中" : "暂不可用"))
                    LabeledContent("文件监听", value: tr(model.listening ? "运行中" : "正在重试"))
                    if model.pulse != .distantPast {
                        LabeledContent("上次外部网关事件", value: model.pulse.localDate())
                    }
                    HStack {
                        Button("刷新对话") { model.scan(force: true) }.disabled(model.scanning)
                        Spacer()
                        if model.scanning {
                            ProgressView().controlSize(.small)
                        } else if model.last != .distantPast {
                            Text(tr("上次检查 %@", model.last.localDate(.omitted)))
                                .foregroundStyle(.secondary)
                        }
                    }
                    if model.helperError { Text("Hook 更新失败，请重新安装。").foregroundStyle(.secondary) }
                }
                Section {
                    ForEach(Client.allCases, id: \.self) { client in
                        HookControl(client: client, last: model.lastStop[client] ?? .distantPast)
                    }
                } header: { Text("对话结束 Hook") } footer: {
                    Text("勾选「授权状态」可将会话 ID 和状态发给本机 Relay，在菜单栏查看等待授权的对话。请在 Codex 的 Hooks 设置里信任新增命令。")
                }
                .id(showWelcome)
                Section {
                    Button("查看使用引导…") { showWelcome = true }
                }
            }.formStyle(.grouped).tabItem { Label("通用", systemImage: "gearshape") }
            SummarySettings(model: model)
                .tabItem { Label("待办总结", systemImage: "text.badge.checkmark") }
        }.frame(width: 560, height: 590)
        .sheet(isPresented: $showWelcome) {
            Welcome(model: model) { showWelcome = false }
        }
    }
}

struct SummarySettings: View {
    var back: (() -> Void)? = nil
    var next: (() -> Void)? = nil
    @ObservedObject var model: Model
    @State private var draft = SummaryEngine()
    @State private var choices = [String]()
    @State private var test: Task<Void, Never>?
    @State private var feedback = ""
    @State private var catalogError: String?
    @State private var reload = 0
    @State private var login: Task<Void, Never>?
    @State private var checking = false
    @State private var connected = false
    @State private var needsRuntime = false
    @State private var loginError = ""
    private var account: Bool { draft.provider == .cursor || draft.provider == .codex }
    private var ready: Bool { draft.valid && (!account || connected) }

    private var instructions: String {
        switch draft.provider {
        case .rules: return "在这台 Mac 上按关键词生成待办，适合离线使用。"
        case .cursor: return "可复用 Cursor CLI 登录，或用浏览器登录。授权信息保存在本机钥匙串，生成待办会使用账号额度。"
        case .codex: return "通过本机已登录的 Codex 生成待办，使用账号额度。首次连接可能需要几分钟。"
        case .local: return "适用于已启动的 Ollama 等兼容 OpenAI 的本机服务。使用已登录的 Codex 时，请选择「Codex 账号」。"
        case .magpie: return "通过本机 3425 端口的 magpie 调用所选模型。"
        }
    }

    private func signIn(_ method: String) {
        loginError = ""
        cancelTest()
        login = Task { @MainActor in
            defer { if !Task.isCancelled { login = nil } }
            do {
                if draft.provider == .cursor {
                    _ = try await Accounts.cursor(method)
                } else {
                    try await Accounts.codex(login: true)
                }
                if !Task.isCancelled { reload += 1 }
            } catch {
                guard !Task.isCancelled else { return }
                if case AccountError.keychain = error {
                    loginError = "无法保存到钥匙串，请检查访问权限。"
                } else {
                    loginError = method == "cli" ? "未能复用 Cursor CLI 登录，请改用浏览器登录。" : "登录未完成，请重试。"
                }
            }
        }
    }

    private func installRuntime() {
        loginError = ""
        login = Task { @MainActor in
            defer { if !Task.isCancelled { login = nil } }
            do {
                try await CursorRuntime.download()
                try Task.checkCancellation()
                reload += 1
            } catch {
                if !Task.isCancelled { loginError = "下载或校验失败，请重新下载。" }
            }
        }
    }

    private func cancelLogin() {
        login?.cancel()
        login = nil
        loginError = ""
    }

    @ViewBuilder private var accountControls: some View {
        HStack {
            SourceIcon(source: draft.provider == .cursor ? "Cursor" : "Codex", size: 18)
            if checking || login != nil {
                ProgressView().controlSize(.small)
                Text(tr(login == nil ? "正在检查账号…" : (needsRuntime ? "正在下载并校验组件…" : "正在等待登录…")))
                Spacer()
                if login != nil { Button("取消") { cancelLogin() } }
            } else if draft.provider == .cursor && needsRuntime {
                Text("Cursor 账号需要 Node.js")
                Spacer()
                Button(tr("下载组件（%@）", CursorRuntime.downloadSize)) { installRuntime() }
            } else if connected {
                Text("已连接")
                Spacer()
                if draft.provider == .cursor {
                    Button("断开连接") {
                        do {
                            try Accounts.disconnectCursor()
                            cancelTest()
                            connected = false
                            if model.engine.provider == .cursor {
                                var rules = model.engine
                                rules.provider = .rules
                                model.configure(rules)
                            }
                            reload += 1
                        } catch { loginError = "无法移除钥匙串中的授权。" }
                    }
                }
            } else if draft.provider == .codex && SummaryEngine.executable == nil {
                Text("未检测到 Codex，请先安装桌面端或 CLI。")
            } else {
                Text("尚未连接")
                Spacer()
                if draft.provider == .cursor {
                    Button("复用 CLI 登录") { signIn("cli") }
                }
                Button("浏览器登录") { signIn("browser") }
            }
        }
        if !loginError.isEmpty {
            HStack {
                Text(tr(loginError)).foregroundStyle(.secondary)
                Spacer()
                if !needsRuntime { Button("重试") { loginError = ""; reload += 1 } }
            }
        }
    }

    private func cancelTest() {
        test?.cancel()
        test = nil
        feedback = ""
    }

    private func check() {
        test = Task { @MainActor [draft] in
            do {
                try await draft.test()
                guard !Task.isCancelled else { return }
                feedback = "连接成功，已验证 JSON 输出"
            } catch {
                guard !Task.isCancelled else { return }
                if error is DecodingError || (error as? URLError)?.code == .cannotParseResponse {
                    feedback = "模型未返回有效 JSON，请换一个模型"
                } else if draft.provider == .cursor {
                    feedback = "请检查 Cursor 授权、网络和模型额度。"
                    reload += 1
                } else if draft.provider == .codex {
                    feedback = "请检查 Codex 安装、登录状态、网络和模型权限"
                } else { feedback = "请检查本机服务、端口和模型名称" }
            }
            test = nil
        }
    }

    var body: some View {
        Form {
            Section {
                Picker("整理方式", selection: $draft.provider) {
                    ForEach(SummaryEngine.Provider.allCases, id: \.self) { Text(tr($0.rawValue)).tag($0) }
                }
                if draft.provider != .rules {
                    LanguagePicker(output: true, selection: $draft.outputLanguage)
                }
                if account { accountControls }
                if draft.provider == .local {
                    TextField("服务端口", text: $draft.port).monospacedDigit()
                }
                if draft.provider != .rules && (!account || connected) {
                    HStack {
                        TextField("模型", text: $draft.model, prompt: Text("输入模型 ID"))
                        Menu {
                            ForEach(choices, id: \.self) { id in
                                Button(id) { draft.model = id }
                            }
                            Divider()
                            Button("重新读取模型列表") { reload += 1 }
                        } label: { Text("选择模型") }.fixedSize()
                    }
                    if let catalogError {
                        HStack {
                            Text(tr(catalogError, draft.port)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            Spacer()
                            if draft.provider != .local || draft.endpoint != nil {
                                Button("重新读取") { reload += 1 }
                            }
                        }
                    }
                }
            } footer: {
                Text(tr(instructions))
            }
            if next != nil && draft.provider == .rules {
                Section {
                    ForEach([SummaryEngine.Provider.cursor, .codex], id: \.self) { provider in
                        Button {
                            draft.provider = provider
                        } label: {
                            HStack(spacing: 12) {
                                SourceIcon(source: provider == .cursor ? "Cursor" : "Codex", size: 24)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(tr(provider.rawValue)).fontWeight(.medium)
                                    Text(tr(provider == .cursor ? "复用 CLI 登录或在浏览器授权" : "使用本机 Codex 桌面端或 CLI"))
                                        .font(.callout).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                } header: {
                    Text("也可以使用账号智能总结")
                } footer: {
                    Text("模型可以拆分多个动作、提炼标题和识别检查时间。启用后会将相关对话片段交给所选服务，并使用账号额度。")
                }
            }
            if draft.provider != .rules {
                Section {
                    LabeledContent("连接测试") {
                        if test != nil { ProgressView().controlSize(.small) }
                        Button(tr(test == nil ? "测试连接" : "取消测试")) {
                            if test == nil { check() } else { cancelTest() }
                        }.disabled(!ready)
                    }
                    if !feedback.isEmpty { Text(tr(feedback)).foregroundStyle(.secondary) }
                } footer: {
                    Text("测试仅使用示例数据。应用后，对话标题、回复片段、链接标签和相关待办会交给所选服务处理。")
                }
            }
        }
        .formStyle(.grouped)
        .safeAreaInset(edge: .bottom) {
            HStack {
                if let back, let next {
                    Button("上一步", action: back)
                    Spacer()
                    if draft != model.engine {
                        Button("沿用当前设置", action: next)
                    }
                    Button(tr(draft == model.engine ? "继续" : "应用并继续")) {
                        if draft != model.engine { model.configure(draft) }
                        next()
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(test != nil || login != nil || (draft != model.engine && !ready))
                } else {
                    Text(tr("当前使用") + " · " + (model.aiEnabled ? model.engine.model : tr("本地规则")))
                        .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                    Spacer()
                    Button("还原") { draft = model.engine }.disabled(draft == model.engine)
                    Button("应用") { model.configure(draft) }
                        .keyboardShortcut(.defaultAction)
                        .disabled(!ready || draft == model.engine || test != nil)
                }
            }.padding(.horizontal, 20).padding(.vertical, 12).background(.bar)
        }
        .onAppear { draft = model.engine }
        .onDisappear { cancelTest(); cancelLogin() }
        .onChange(of: draft.provider) { _, _ in
            cancelLogin()
            connected = false
        }
        .onChange(of: draft) { _, _ in cancelTest() }
        .task(id: draft.provider.rawValue + draft.port + String(reload)) {
            choices = []
            catalogError = nil
            connected = false
            needsRuntime = false
            checking = account
            defer { if !Task.isCancelled { checking = false } }
            guard draft.provider != .rules else { return }
            if draft.provider == .local && draft.endpoint == nil {
                catalogError = "请输入 1 到 65535 之间的端口号。"
                return
            }
            do {
                try await Task.sleep(for: .milliseconds(250))
                if draft.provider == .cursor {
                    let runtime = await CursorRuntime.find()
                    try Task.checkCancellation()
                    guard runtime != nil else {
                        needsRuntime = true
                        return
                    }
                    try await Accounts.reuseCursorIfAvailable()
                }
                try Task.checkCancellation()
                let list = try await draft.models()
                guard !Task.isCancelled else { return }
                choices = Array(Set(list)).sorted()
                connected = account
                if choices.isEmpty {
                    catalogError = "模型列表为空。请先添加模型，或手动输入模型 ID。"
                }
            } catch {
                guard !Task.isCancelled else { return }
                if account {
                    switch error {
                    case AccountError.signIn, AccountError.missing: break
                    case AccountError.keychain: loginError = "请允许 Relay 访问钥匙串。"
                    default: loginError = "读取账号模型失败，请检查网络后重试。"
                    }
                    return
                }
                switch (error as? URLError)?.code {
                case .cannotConnectToHost:
                    catalogError = draft.provider == .magpie
                        ? "无法连接 magpie。请确认它已启动并监听 3425 端口。"
                        : "无法连接本机端口 %@。请先启动模型服务，或检查端口号。"
                case .timedOut:
                    catalogError = "读取模型列表超时，请检查服务状态。"
                default:
                    catalogError = "请检查服务是否支持 /v1/models，也可以手动输入模型 ID。"
                }
            }
        }
    }
}
