import Foundation
import SQLite3
let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
let folder = root.appendingPathComponent("demo/agent-transcripts")
try fm.createDirectory(at:folder,withIntermediateDirectories:true)
defer { try? fm.removeItem(at:root) }
let file = root.appendingPathComponent("fixture.sqlite")
var db:OpaquePointer?
precondition(sqlite3_open(file.path,&db) == SQLITE_OK)
func sql(_ s:String) { precondition(sqlite3_exec(db,s,nil,nil,nil) == SQLITE_OK) }
sql("""
pragma journal_mode=WAL;
create table threads(id,rollout_path,name,title,updated_at,archived,source);
create table thread_items(thread_id,created_at_ms,item_json,item_id,item_type,rollout_ordinal);
""")
let roots: [Client:URL] = [.claude:root.appendingPathComponent("claude"), .gemini:root.appendingPathComponent("gemini")]
for dir in roots.values { try fm.createDirectory(at:dir,withIntermediateDirectories:true) }
let watcher = Watcher(codex:file,messages:file,projects:root,titles:file,extra:roots)
var book = Checklist()
precondition(book.accept(watcher.scan()) == 0)

let helper = root.appendingPathComponent("followup-stop")
try fm.copyItem(at:URL(fileURLWithPath:CommandLine.arguments[1]),to:helper)
func hook(_ source:String,_ status:String = "completed") throws {
    let task = Process()
    task.executableURL = helper
    task.arguments = [source]
    let pipe = Pipe()
    task.standardInput = pipe
    try task.run()
    pipe.fileHandleForWriting.write(try JSONSerialization.data(withJSONObject:["hook_event_name":Client(rawValue:source)!.hook,"status":status,"last_assistant_message":"secret"]))
    pipe.fileHandleForWriting.closeFile()
    task.waitUntilExit()
    precondition(task.terminationStatus == 0)
}
var events = [Set<Change>]()
let monitor = EventMonitor(databases:[file], projects:root, gateway:root.appendingPathComponent("refresh"), extra:roots) { changes in
    events.append(changes)
    print(changes,book.accept(watcher.scan(changes:changes)),book.items.count)
    fflush(stdout)
}
precondition(monitor.start())
defer { monitor.stop() }
func wait(_ seconds:Double) { RunLoop.main.run(until:Date().addingTimeInterval(seconds)) }
let gateway = EventGateway(directory:root)
var received = [String]()
precondition(gateway.start { client in received.append(client); monitor.receivedStop(from:client) })
try hook("cursor","aborted")
precondition(!fm.fileExists(atPath:root.appendingPathComponent("refresh.cursor").path))
sql("""
insert into threads values('id','id.jsonl','test','',1,0,'vscode');
insert into thread_items values('id',1,'{"phase":"commentary","text":"请检查页面"}','a','agentMessage',1);
""")
sql("insert into thread_items values('id',1,'{broken','x','agentMessage',1)")
precondition(watcher.scan().failures.isEmpty)
let log = folder.appendingPathComponent("test.jsonl")
var data = #"{"role":"assistant","message":{"content":[{"type":"text","text":"上线节点需要你手动点发布"}]}}"#
func save() throws { try data.write(to:log,atomically:true,encoding:.utf8) }
try save()
precondition(watcher.scan().tasks.isEmpty)

sql(#"insert into thread_items values('id',2,'{"phase":"final_answer","text":"MR 已创建，请确认是否合入"}','b','agentMessage',2)"#)
let end = "\n"+#"{"type":"turn_ended","status":"success"}"#+"\n"
data += end
try save()

try hook("cursor")
try hook("codex")
try hook("claude")
try hook("gemini")
wait(1.6)
precondition(events.contains{$0.contains(.stop(.cursor))} && events.contains{$0.contains(.stop(.codex))})
precondition(book.items.count == 2)
print("gateway:",received)
precondition(received.sorted() == Client.allCases.map(\.rawValue).sorted())
precondition(events.contains { $0.contains(.files(.claude)) } && events.contains { $0.contains(.files(.gemini)) })
gateway.stop()
for source in Client.allCases.map(\.rawValue) {
    precondition(!fm.fileExists(atPath:root.appendingPathComponent("refresh."+source).path))
    try hook(source)
    let timestamp = try String(contentsOf:root.appendingPathComponent("refresh."+source),encoding:.utf8)
    precondition(Double(timestamp) != nil)
}
wait(1.2)
events.removeAll()
sql(#"insert into thread_items values('id',3,'{"phase":"final_answer","text":"请打开页面检查样式"}','c','agentMessage',3)"#)
data += #"{"role":"assistant","message":{"content":[{"type":"text","text":"需要你确认权限"}]}}"# + end
try save()

let transcripts = [
    (roots[.claude]!.appendingPathComponent("project/main.jsonl"),
     #"{"type":"assistant","message":{"content":"请检查页面样式","stop_reason":"end_turn"}}"#),
    (roots[.gemini]!.appendingPathComponent("project/chats/session-1.jsonl"),
     #"{"type":"gemini","content":"请手动点击发布"}"#)
]
for (url, text) in transcripts {
    try fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
    try text.write(to:url,atomically:true,encoding:.utf8)
}
wait(3.5)
precondition(book.items.count == 6)
precondition(events.contains { $0.contains(.files(.claude)) } && events.contains { $0.contains(.files(.gemini)) })
precondition(Set(book.items.values.map(\.source)) == Set(Client.allCases.map(\.name)))
let count = events.count
wait(3)
precondition(count == events.count)
print("PASS four stop events, file fallback, no idle sweeps or self-trigger loop")
sqlite3_close(db)
monitor.stop()
let copy = root.appendingPathComponent("second/agent-transcripts/test.jsonl")
let child = folder.appendingPathComponent("subagents/child.jsonl")
for url in [copy, child] {
    try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
}
let line = #"{"role":"assistant","message":{"content":[{"type":"text","text":"请检查页面布局"}]}}"#
try (line + end).write(to: child, atomically: true, encoding: .utf8)
let stamp = Date(timeIntervalSince1970: 1700000000)
for count in 0...20 {
    data = String(repeating: line + end, count: count) + line + "\n" + #"{"type":"turn_ended","status":"aborted"}"#
    try save()
    try fm.setAttributes([.modificationDate: stamp], ofItemAtPath: log.path)
    if count.isMultiple(of: 2) {
        try data.write(to: copy, atomically: true, encoding: .utf8)
    } else {
        try fm.removeItem(at: copy)
    }
    let incremental = watcher.scan(changes: [.cursor])
    let full = Watcher(codex:file, messages:file, projects:root, titles:file, extra:roots).scan(force:true)
    precondition(incremental.failures.isEmpty && full.failures.isEmpty)
    precondition(Set(incremental.tasks.map(\.id)) == Set(full.tasks.map(\.id)))
    precondition(incremental.chats.filter { $0.source == "Cursor" }.flatMap(\.replies).count == count)
}
print("PASS incremental/full equivalence, duplicate transcripts, repeated replies, same timestamps and subagents")
