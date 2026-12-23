import Foundation

struct AgentActivity: Equatable {
    let phase: AgentPhase
    let since: Date
    let updated: Date

    init(_ phase: AgentPhase, at date: Date, since: Date? = nil) {
        self.phase = phase
        self.updated = date
        self.since = since ?? date
    }

    func current(at now: Date) -> Bool {
        let elapsed = now.timeIntervalSince(updated)
        switch phase {
        case .running: return elapsed < 3600
        case .permission: return elapsed < 1800
        case .completed, .failed, .interrupted: return true
        }
    }
}

extension AgentPhase {
    var label: String {
        switch self {
        case .running: tr("执行中")
        case .permission: tr("等待授权")
        case .completed: tr("已完成")
        case .failed: tr("执行失败")
        case .interrupted: tr("已中断")
        }
    }
    var priority: Int {
        switch self {
        case .permission: 0
        case .running: 1
        case .failed: 2
        case .interrupted, .completed: 3
        }
    }
}

func codexActivity(_ history: URL) -> [String:AgentActivity] {
    // Older projections only contain messages. A tool failure alone does not end a turn.
    let sql = """
    SELECT t.thread_id,t.status,t.started_at,t.completed_at,
           (SELECT max(i.created_at_ms) FROM thread_items i
             WHERE i.thread_id=t.thread_id AND i.turn_id=t.turn_id)
    FROM thread_turns t WHERE t.rollout_ordinal =
       (SELECT max(o.rollout_ordinal) FROM thread_turns o WHERE o.thread_id=t.thread_id)
    """
    guard let turns = try? rows(history, sql) else { return [:] }
    func date(_ field: String) -> Date? {
        guard let value = Double(field), value > 0 else { return nil }
        return Date(timeIntervalSince1970: value > 1e11 ? value / 1000 : value)
    }
    var result = [String:AgentActivity]()
    for turn in turns {
        let phase: AgentPhase
        switch turn[1] {
        case "inProgress", "in_progress": phase = .running
        case "completed": phase = .completed
        case "failed", "error": phase = .failed
        case "interrupted", "cancelled": phase = .interrupted
        case "waitingForApproval", "pendingApproval": phase = .permission
        default: continue
        }
        guard let updated = date(turn[3]) ?? date(turn[4]) ?? date(turn[2]) else { continue }
        result[turn[0]] = AgentActivity(phase, at: updated, since: date(turn[2]))
    }
    return result
}

extension Chat {
    func liveStatus(_ signal: AgentActivity?, at now: Date) -> AgentActivity? {
        if let signal, signal.current(at: now) {
            if let activity, activity.updated > signal.updated { return activity.current(at: now) ? activity : nil }
            return signal
        }
        return activity?.current(at: now) == true ? activity : nil
    }
}
