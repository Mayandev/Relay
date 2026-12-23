import Foundation

// Only recognized resource IDs go to the authenticated CLI. Never fetch arbitrary chat URLs.
enum FollowTarget: Hashable, Codable {
    case merge(String), deployment(String), experiment(String)

    init?(_ url: URL) {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased(),
              url.port == nil, url.user == nil, url.password == nil,
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        guard let target = Self.external(host: host, path: parts.percentEncodedPath) else { return nil }
        self = target
    }

    var address: String? {
        switch self {
        case .merge(let url), .deployment(let url): url
        case .experiment: nil
        }
    }

    var supported: Bool {
        guard let address, let url = URL(string: address) else { return false }
        return FollowTarget(url) == self
    }

    func decode(_ bytes: Data) -> FollowState {
        guard supported, let data = try? JSONSerialization.jsonObject(with: bytes) as? [String:Any] else {
            return .unavailable
        }
        return externalState(data)
    }

    func check() async -> FollowState {
        guard supported, let platform else { return .unavailable }
        guard let cli = platform.executable else { return .missingCLI }
        do {
            let result = try await Accounts.run(cli, arguments: command, seconds: 35,
                                                executableDirectory: cli.deletingLastPathComponent())
            return decode(result)
        } catch { return .checkCLI }
    }
}

enum FollowState: String, Codable {
    case merged = "MR 已合入", closed = "MR 已关闭，未合入", draft = "MR 仍是草稿", open = "MR 待合入"
    case failed = "CI 失败", running = "CI 运行中", passed = "CI 已通过", partial = "CI 结果不完整"
    case changes = "评审要求修改", ready = "可以合入"
    case deploying = "发布进行中", gate = "发布节点等待确认", stopped = "发布中断", deployed = "发布成功，待验收"
    case testing = "实验运行中", ended = "实验已结束，查看报告", paused = "实验暂停或被拒"
    case scheduled = "实验尚未开始", approval = "实验待审批"
    case unavailable = "暂时无法读取状态"

    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        self = FollowState(rawValue: value) ?? .unavailable
    }
    case conflicts = "合并有冲突", ciManual = "CI 等待手动操作", previewReady = "部署已就绪，待验收"
    case missingCLI = "需要安装命令行工具", checkCLI = "检查登录、权限或网络"

    var actionable: Bool {
        switch self {
        case .failed, .changes, .ready, .closed, .gate, .stopped, .deployed, .ended, .paused, .approval, .conflicts, .ciManual, .previewReady: true
        default: false
        }
    }
    var error: Bool { self == .unavailable || self == .missingCLI || self == .checkCLI }
}

struct FollowRecord: Codable {
    let target: FollowTarget
    let checked: Date
    let state: FollowState
    let lastKnown: FollowState?
    var effective: FollowState? { state.error ? lastKnown : state }
    var label: String {
        let text = tr(state.rawValue)
        if let platform = target.platform, state == .missingCLI || state == .checkCLI {
            return platform.rawValue + " · " + text
        }
        if target.platform == .github { return text.replacingOccurrences(of: "MR", with: "PR") }
        return text
    }
}

extension Entry {
    var currentDescription: String {
        guard let state = follow?.effective, case .merge = follow?.target else { return taskDescription }
        if state == .merged && mergeConfirmation { return "" }
        return taskDescription.components(separatedBy: "，").filter {
            !matches($0, #"^\s*CI\s*(?:已|正在|未|is |has )?(?:失败|通过|运行中|排队中|完成|失敗|通過|執行中|排隊中|実行中|成功|failed|passed|running|queued|complete)[.。 ]*$"#)
        }.joined(separator: "，")
    }

    var followTarget: FollowTarget? {
        if let prerequisite, prerequisite.supported, links?.contains(where: { FollowTarget($0.url) == prerequisite }) == true { return prerequisite }
        let candidates = Set((links ?? []).compactMap { FollowTarget($0.url) }.filter { target in
            switch target {
            case .merge(let url):
                guard kind == "确认 MR 合入" || taskType == "合并请求" || matches(displayAction, #"\bCI\b"#) else { return false }
                return TaskLink.mrNumber(displayAction).map { $0 == TaskLink.mrNumber(url) } ?? true
            case .deployment: return kind == "跟进发布" || taskType == "发布与上线" || taskType == "审批" || (target.platform == .vercel && kind == "检查界面")
            case .experiment: return false
            }
        })
        return candidates.count == 1 ? candidates.first : nil
    }

    var mergeConfirmation: Bool {
        guard prerequisite == nil, kind == "确认 MR 合入", TaskLink.mrNumbers(displayAction).count <= 1 else { return false }
        let context = action == nil ? excerpt : taskDescription
        guard !matches(context, #"(?:合入|合并)后.{0,12}(?:验收|验证|部署|发布|通知|同步|检查)|(?:after (?:the )?merge|once merged).{0,24}(?:test|check|verify|review)"#) else { return false }
        guard !matches(context, #"手動|轉發|取消草稿|合併後.{0,12}(驗收|驗證|部署|發布|通知|檢查)|マージ後.{0,16}(検証|確認|通知|デプロイ)|手作業|\b(manually|forward|notify|deploy|publish|retest|re-run|remove draft)\b"#) else { return false }
        guard !matches(context, #"取消草稿|手动|转发|关联工单|发给|请.{0,8}评审"#) else { return false }
        if matches(displayAction, #"^(?:check|verify|confirm|monitor) (?:if |that |whether )?(?:the )?(?:[\w.-]+ )?(?:MR|PR)\s*[!#]?\d*\s+(?:(?:was|is|has been) (?:successfully )?merged|merge(?: status)?)[?.]?$"#) { return true }
        if matches(displayAction, #"^(?:MR|PR)\s*[!#]?\d*\s*(?:の|が)?マージ(?:状況|済み|されたか|されたかどうか)?(?:を)?(?:確認|チェック)(?:する)?$"#) { return true }
        if matches(displayAction, #"^(確認|檢查|查看|跟進|等待|核實)(?:後端|前端)?\s*(MR|PR)\s*[!#]?\d*\s*(是否)?(已)?(合入|合併)(狀態|結果|進度|主分支|成功|完成|情況)?[?？]?$"#) { return true }
        guard !matches(displayAction, #"依赖|取消草稿|验收|发布|部署|审批|评审|通知|转发|修复|重跑|测试|验证|然后|之后|并且|同时|CI\b"#) else { return false }
        return matches(displayAction, #"^(确认|检查|查看|跟进|等待|核实)[^，。、；：+和并且再]{0,60}(?:合入|合并)(?:状态|结果|进度|主分支|成功|完成|情况)?[?？]?$"#)
    }

    var followNeedsAction: Bool {
        guard let state = follow?.effective else { return false }
        if let prerequisite { return prerequisite.releases(state) }
        return state.actionable || state == .merged || (state == .passed && matches(displayAction, #"\bCI\b"#))
    }
}

extension Checklist {
    func trackingTargets(at date: Date, force: Bool = false) -> [FollowTarget:[String]] {
        var groups = [FollowTarget:[String]]()
        for item in items.values where canTrack(item.id) {
            guard let target = item.followTarget else { continue }
            if !force, let previous = item.follow, previous.target == target {
                let elapsed = date.timeIntervalSince(previous.checked)
                if elapsed >= 0 && elapsed < (previous.state.error ? 1800 : 300) { continue }
            }
            groups[target, default: []].append(item.id)
        }
        return groups
    }

    mutating func observe(_ state: FollowState, target: FollowTarget, ids: [String], at now: Date) -> Entry? {
        var alert: Entry?
        for id in ids where canTrack(id) {
            guard var item = items[id], item.followTarget == target else { continue }
            let old = item.follow?.target == target ? item.follow?.effective : nil
            item.follow = FollowRecord(target: target, checked: now, state: state, lastKnown: state.error ? old : nil)
            items[id] = item
            let complete = state == .merged && item.mergeConfirmation
            if complete { completed.insert(id) }
            let ciRecovered = item.prerequisite == nil && state == .passed && (old == .running || old == .failed)
            if !state.error && state != old && (complete || item.followNeedsAction || ciRecovered) {
                if alert == nil || (alert?.mergeConfirmation == true && !complete) || item.prerequisite != nil { alert = item }
            }
        }
        return alert
    }
}
