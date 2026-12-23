import Foundation

enum Platform: String, CaseIterable {
    case github = "gh"
    case gitlab = "glab"
    case vercel = "vercel"

    var name: String {
        switch self {
        case .github: "GitHub"
        case .gitlab: "GitLab.com"
        case .vercel: "Vercel"
        }
    }

    var guide: URL? {
        switch self {
        case .github: URL(string: "https://cli.github.com/")
        case .gitlab: URL(string: "https://docs.gitlab.com/cli/")
        case .vercel: URL(string: "https://vercel.com/docs/cli")
        }
    }

    var executable: URL? {
        let directories = Accounts.executableDirectories + [home.path + "/.volta/bin", home.path + "/.npm-global/bin", home.path + "/Library/pnpm"]
        return directories.lazy.map { URL(fileURLWithPath: $0 + "/" + rawValue) }.first { fm.isExecutableFile(atPath: $0.path) }
    }
}

extension FollowTarget {
    var platform: Platform? {
        switch self {
        case .merge(let url) where url.hasPrefix("https://github.com/"): .github
        case .merge(let url) where url.hasPrefix("https://gitlab.com/"): .gitlab
        case .deployment(let url) where url.hasPrefix("https://vercel.com/") || url.hasSuffix(".vercel.app"): .vercel
        default: nil
        }
    }

    static func external(host: String, path: String) -> FollowTarget? {
        switch host {
        case "github.com":
            guard let route = path.range(of: #"^/[a-zA-Z0-9][a-zA-Z0-9-]*/[\w.-]+/pull/[1-9][0-9]*(?=/|$)"#, options: .regularExpression),
                  !path.contains("/../"), !path.contains("/./") else { return nil }
            return .merge("https://github.com" + path[route].lowercased())
        case "gitlab.com":
            guard let route = path.range(of: #"^/(?:[\w-][\w.-]*/){2,}-/merge_requests/[1-9][0-9]*(?=/|$)"#, options: .regularExpression) else { return nil }
            return .merge("https://gitlab.com" + String(path[route]))
        case "vercel.com":
            guard let route = path.range(of: #"^/[a-zA-Z0-9][\w-]*/[a-zA-Z0-9][\w.-]*/(?:dpl_)?[a-zA-Z0-9]{16,64}(?=/|$)"#, options: .regularExpression) else { return nil }
            return .deployment("https://vercel.com" + String(path[route]))
        default:
            guard matches(host, #"^[a-z0-9][a-z0-9-]{0,61}[a-z0-9]\.vercel\.app$"#) else { return nil }
            return .deployment("https://" + host)
        }
    }

    var command: [String] {
        switch (platform, self) {
        case (.github, .merge(let url)):
            return ["pr", "view", url, "--json", "url,state,isDraft,reviewDecision,mergeStateStatus,statusCheckRollup"]
        case (.gitlab, .merge(let url)):
            let parts = url.dropFirst("https://gitlab.com/".count).split(separator: "/")
            let project = parts.dropLast(3).joined(separator: "%2F")
            return ["api", "--hostname", "gitlab.com", "--method", "GET", "projects/\(project)/merge_requests/\(parts.last!)"]
        case (.vercel, .deployment(let url)):
            let parts = url.dropFirst(8).split(separator: "/").map(String.init)
            if parts.count == 1 { return ["api", "/v13/deployments/" + parts[0], "-X", "GET"] }
            let id = parts[3].hasPrefix("dpl_") ? parts[3] : "dpl_" + parts[3]
            return ["api", "/v13/deployments/" + id, "-X", "GET", "--scope", parts[1]]
        default: return []
        }
    }

    func externalState(_ data: [String:Any]) -> FollowState {
        switch platform {
        case .github, .gitlab:
            let github = platform == .github
            guard let address = data[github ? "url" : "web_url"] as? String,
                  let url = URL(string: address), FollowTarget(url) == self else { return .unavailable }
            switch data["state"] as? String {
            case "merged", "MERGED": return .merged
            case "closed", "CLOSED": return .closed
            case "opened", "OPEN": break
            default: return .unavailable
            }
            let gate = data[github ? "mergeStateStatus" : "detailed_merge_status"] as? String
            let ci = github ? Self.githubChecks(data["statusCheckRollup"]) : Self.gitlabPipeline(data)
            if ci == .failed || gate == "ci_failed" { return .failed }
            if data["reviewDecision"] as? String == "CHANGES_REQUESTED" || gate == "requested_changes" { return .changes }
            if data[github ? "isDraft" : "draft"] as? Bool == true || gate == "draft_status" { return .draft }
            if gate == "conflict" || gate == "DIRTY" { return .conflicts }
            if ci == .running || gate == "ci_still_running" { return .running }
            if ci == .partial || ci == .ciManual { return ci }
            if gate == "mergeable" || (gate == "CLEAN" && data["reviewDecision"] as? String != "REVIEW_REQUIRED") { return .ready }
            return ci
        case .vercel:
            guard case .deployment(let address) = self, let url = URL(string: address) else { return .unavailable }
            if url.host == "vercel.com" {
                let id = url.lastPathComponent
                guard data["id"] as? String == (id.hasPrefix("dpl_") ? id : "dpl_" + id),
                      data["name"] as? String == url.deletingLastPathComponent().lastPathComponent else { return .unavailable }
            } else {
                guard let host = url.host, data["url"] as? String == host || (data["alias"] as? [String])?.contains(host) == true else { return .unavailable }
            }
            switch data["readyState"] as? String {
            case "INITIALIZING", "QUEUED", "BUILDING", "PENDING": return .deploying
            case "READY": return .previewReady
            case "CANCELED", "ERROR": return .stopped
            default: return .unavailable
            }
        case nil: return .unavailable
        }
    }

    private static func githubChecks(_ value: Any?) -> FollowState {
        guard let checks = value as? [[String:Any]], !checks.isEmpty else { return .open }
        var result = FollowState.passed
        for check in checks {
            let status = check["conclusion"] as? String ?? ""
            let code = status.isEmpty ? (check["state"] ?? check["status"]) as? String : status
            switch code {
            case "FAILURE", "ERROR", "CANCELLED", "TIMED_OUT", "ACTION_REQUIRED", "STARTUP_FAILURE": return .failed
            case "IN_PROGRESS", "PENDING", "QUEUED", "WAITING", "REQUESTED", "EXPECTED": result = .running
            case "SUCCESS", "NEUTRAL", "SKIPPED": break
            default: if result != .running { result = .partial }
            }
        }
        return result
    }

    private static func gitlabPipeline(_ data: [String:Any]) -> FollowState {
        guard let pipeline = data["head_pipeline"] as? [String:Any] else { return .open }
        switch pipeline["status"] as? String {
        case "failed", "canceled": return .failed
        case "created", "waiting_for_resource", "preparing", "pending", "running", "scheduled": return .running
        case "manual": return .ciManual
        case "success": return .passed
        case "skipped": return .open
        default: return .partial
        }
    }
}
