import Foundation
import SQLite3

@main struct Benchmark {
    static func main() throws {
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let logs = root.appendingPathComponent("project/agent-transcripts")
        try fm.createDirectory(at: logs, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let file = root.appendingPathComponent("data.sqlite")
        var db: OpaquePointer?
        precondition(sqlite3_open(file.path, &db) == SQLITE_OK)
        defer { sqlite3_close(db) }
        func sql(_ statement: String) {
            precondition(sqlite3_exec(db, statement, nil, nil, nil) == SQLITE_OK)
        }
        sql("""
        PRAGMA journal_mode=WAL;
        CREATE TABLE threads(id,rollout_path,name,title,updated_at,archived,source);
        CREATE TABLE thread_items(thread_id,created_at_ms,item_json,item_id,item_type,rollout_ordinal);
        BEGIN;
        """)
        func insert(_ i: Int) {
            let text = i % 20 == 0 ? "请确认 MR !\(i) 是否合入 https://example.org/merge_requests/\(i)" : "编译通过，检查结果已保存。"
            sql("""
            INSERT INTO thread_items VALUES('t\(i/20 % 100)',\(i),'{"phase":"final_answer","text":"\(text)"}','r\(i)','agentMessage',\(i));
            """)
        }
        for i in 0..<100 { sql("INSERT INTO threads VALUES('t\(i)','t\(i).jsonl','topic','',1,0,'vscode')") }
        for i in 0..<2000 { insert(i) }
        sql("COMMIT")
        func measure(_ name: String, runs: Int = 11, _ body: (Int) throws -> Watcher,
                     _ scan: (Watcher) -> Snapshot) rethrows {
            var times = [Double]()
            for i in 0..<runs {
                let reader = try body(i)
                let start = DispatchTime.now().uptimeNanoseconds
                let snapshot = scan(reader)
                times.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6)
                precondition(snapshot.failures.isEmpty && snapshot.chats.count >= 100)
                precondition(snapshot.tasks.count >= 100)
                if name == "cursor-add" { precondition(snapshot.tasks.count == 101+i) }
                if name == "codex-add" { precondition(snapshot.chats.flatMap(\.replies).count == 2012+i) }
            }
            print(name, "median_ms", String(format: "%.4f", times.sorted()[runs / 2]))
        }
        func make() -> Watcher { Watcher(codex:file, messages:file, projects:root, titles:file) }
        measure("cold", runs: 5, { _ in make() }, { $0.scan(force:true) })
        let reader = make()
        _ = reader.scan(force:true)
        measure("codex-repeat", { _ in reader }, { $0.scan(changes:[.codex]) })
        try measure("cursor-add", { i in
            let data = """
            {"role":"assistant","message":{"content":[{"type":"text","text":"请验收页面布局 \(i)"}]}}
            {"type":"turn_ended","status":"success"}
            """
            try data.write(to:logs.appendingPathComponent("\(i).jsonl"), atomically:true, encoding:.utf8)
            return reader
        }, { $0.scan(changes:[.cursor]) })
        measure("codex-add", { i in insert(2000+i); return reader }, { $0.scan(changes:[.codex]) })
    }
}
