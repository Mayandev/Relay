import SwiftUI

struct Welcome: View {
    @ObservedObject var model: Model
    let finish: () -> Void
    private enum Step { case welcome, summary, reminders }
    @State private var step = Step.welcome

    var body: some View {
        VStack(spacing: 0) {
            switch step {
            case .welcome:
                introduction
            case .summary:
                heading("如何整理待办？", "可以先用本地规则，稍后在设置里切换到模型。")
                SummarySettings(back: { step = .welcome }, next: { step = .reminders }, model: model)
            case .reminders:
                heading("及时收到提醒", "Relay 会监听本机对话文件。以下选项随时可以调整。")
                reminders
            }
        }
        .frame(width: 520, height: 500)
        .background(Color(nsColor: .windowBackgroundColor))
        .interactiveDismissDisabled()
        .onExitCommand(perform: finish)
    }

    private func heading(_ title: String, _ message: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(tr(title)).font(.title.bold()).accessibilityAddTraits(.isHeader)
            Text(tr(message)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 25).padding(.top, 25)
    }

    private var introduction: some View {
        VStack(spacing: 0) {
            ZStack {
                if let url = Bundle.main.url(forResource: "Welcome", withExtension: "jpg"),
                   let image = NSImage(contentsOf: url) {
                    Image(nsImage: image).resizable().scaledToFill()
                        .frame(width: 520, height: 166).clipped().accessibilityHidden(true)
                }
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 100, height: 100)
                    .shadow(color: .black.opacity(0.14), radius: 8, y: 5).accessibilityHidden(true)
            }
            Text("欢迎使用 Relay").font(.system(size: 27, weight: .bold))
                .padding(.top, 20).accessibilityAddTraits(.isHeader)
            Text("从 Cursor、Codex、Claude Code 和 Gemini CLI 对话中提取待办。")
                .foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal, 20).padding(.top, 6)
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    SourceIcon(source: "Cursor", size: 17)
                    Text("示例").foregroundStyle(.secondary)
                    Text("“MR 已提交，合入后请检查手机上的播放页。”")
                }
                Divider()
                Label("确认 MR 是否合入", systemImage: "clock").foregroundStyle(.secondary)
                Label("验收移动端播放页", systemImage: "circle")
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.horizontal, 30).padding(.top, 18)
            Spacer()
            HStack {
                Button("跳过引导", action: finish).buttonStyle(.plain).foregroundStyle(.secondary)
                Spacer()
                Button("继续") { step = .summary }.keyboardShortcut(.defaultAction)
            }.controlSize(.large).padding(.horizontal, 30).padding(.bottom, 22)
        }
    }

    private var reminders: some View {
        Form {
            ReminderOptions(model: model)
            Section {
                ForEach(Client.allCases, id: \.self) { client in
                    HookControl(client: client, last: model.lastStop[client] ?? .distantPast)
                }
            } header: {
                Text("对话结束时立即整理")
            } footer: {
                Text("安装 Hook 会更新对应客户端的 hooks.json 或 settings.json。使用 Codex 时，还需在 Codex 的 Hooks 设置里信任 Relay 的 followup-stop 命令。")
            }
        }
        .formStyle(.grouped)
        .safeAreaInset(edge: .bottom) {
            HStack {
                Button("上一步") { step = .summary }
                Spacer()
                Label("按 ⇧⌘P 打开置顶小窗", systemImage: "pin")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("开始使用", action: finish).keyboardShortcut(.defaultAction)
            }.padding(.horizontal, 20).padding(.vertical, 12).background(.bar)
        }
    }
}
