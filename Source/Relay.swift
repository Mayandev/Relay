import AppKit
import SwiftUI
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    let model: Model

    override init() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: "didFinishWelcome") == nil {
            defaults.set(fm.fileExists(atPath: saveFile.path), forKey: "didFinishWelcome")
        }
        let legacyID = "local.followup.checklist"
        if Bundle.main.bundleIdentifier != legacyID, !defaults.bool(forKey: "migratedChecklistPreferences") {
            let legacy = defaults.persistentDomain(forName: legacyID) ?? [:]
            let keys = ["luna", "notify", "pinEnabled", "pinTopLeft", "NSWindow Frame board",
                        "NSSplitView Subview Frames board, SidebarNavigationSplitView"]
            for key in keys where defaults.object(forKey: key) == nil {
                if let value = legacy[key] { defaults.set(value, forKey: key) }
            }
            defaults.set(true, forKey: "migratedChecklistPreferences")
        }
        model = Model()
        super.init()
    }
    var open: (() -> Void)?
    private var panel: PinPanel?
    private weak var board: NSWindow?
    private let activityPanel = NSPopover()

    @objc private func toggleActivity() {
        if activityPanel.isShown { activityPanel.performClose(nil); return }
        guard let button = model.status?.button else { return }
        if activityPanel.contentViewController == nil {
            activityPanel.behavior = .transient
            activityPanel.contentViewController = NSHostingController(rootView: AgentPanel(feed: model.activityFeed) { [weak self] key in
                self?.openActivity(key)
            })
        }
        activityPanel.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        model.refreshClients()
    }
    private func openActivity(_ key: String?) {
        activityPanel.performClose(nil)
        guard let key, let chat = model.chats.first(where: { $0.sourceKey == key }) else { show(); return }
        Chat.open(Chat.url(source: chat.source, chatID: chat.id)) {
            self.show()
            self.model.detail = Detail(chat: chat, focus: nil)
        }
    }
    private func setPinned(_ enabled: Bool) {
        model.pinned = enabled
        UserDefaults.standard.set(enabled, forKey: "pinEnabled")
        if enabled {
            board = NSApp.windows.first { $0.styleMask.contains(.titled) && !($0 is NSPanel) && $0.isVisible }
            let window = PinPanel(model: model, expand: { [weak self] in self?.show() },
                                  unpin: { [weak self] in self?.setPinned(false) })
            panel = window
            window.orderFrontRegardless()
            board?.orderOut(nil)
        } else {
            panel?.orderOut(nil)
            panel = nil
            show()
        }
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let id = response.notification.request.content.userInfo["entry"] as? String
        DispatchQueue.main.async {
            self.show()
            if let id, let item = self.model.book.items[id] { self.model.showOriginal(item) }
            completionHandler()
        }
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
        NSApp.setActivationPolicy(.regular)
        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        model.status = status
        status.button?.image = NSImage(systemSymbolName: "checklist", accessibilityDescription: "Relay")
        status.button?.target = self
        status.button?.action = #selector(toggleActivity)
        model.togglePin = { [weak self] in
            guard let self else { return }
            self.setPinned(!self.model.pinned)
        }
        model.start()
        if UserDefaults.standard.bool(forKey: "didFinishWelcome") { AppUpdates.shared.start() }
        if model.notifications {
            model.requestNotifications {
                if CommandLine.arguments.contains("--test-notification") {
                    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
                    self.model.notify(tr("通知图标测试") + " · Relay " + version)
                }
            }
        }
        if model.pinned {
            DispatchQueue.main.async { self.setPinned(true) }
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
    }
    @objc func show() {
        if let board, !board.isVisible {
            board.makeKeyAndOrderFront(nil)
        } else {
            open?()
        }
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationDidBecomeActive(_ notification: Notification) {
        model.refreshClients()
        if UserDefaults.standard.bool(forKey: "didFinishWelcome") { AppUpdates.shared.checkIfDue() }
    }
    func applicationWillTerminate(_ notification: Notification) { model.stopReview() }
}

struct BoardCommands: Commands {
    @ObservedObject var model: Model
    var body: some Commands {
        CommandGroup(after: .appInfo) { UpdateButton() }
        CommandGroup(after: .toolbar) {
            Button(tr(model.pinned ? "取消置顶" : "置顶小窗")) { model.togglePin?() }
                .keyboardShortcut("p", modifiers: [.command, .shift])
            Menu(tr("筛选来源")) {
                Picker(tr("来源"), selection: $model.sourceFilter) {
                    ForEach(model.sources, id: \.self) { Text(tr($0)).tag($0) }
                }.pickerStyle(.inline)
            }
            Button(tr("刷新对话")) { model.scan(force: true) }
                .keyboardShortcut("r").disabled(model.scanning)
        }
    }
}

struct MainWindow: View {
    let delegate: AppDelegate
    @Environment(\.openWindow) private var openWindow
    @State private var showWelcome = !UserDefaults.standard.bool(forKey: "didFinishWelcome")
    var body: some View {
        Board(model: delegate.model).onAppear {
            let open = openWindow
            delegate.open = { open(id: "board") }
        }
        .sheet(isPresented: $showWelcome) {
            Welcome(model: delegate.model) {
                UserDefaults.standard.set(true, forKey: "didFinishWelcome")
                showWelcome = false
                AppUpdates.shared.start()
            }
        }
    }
}

@main
struct RelayApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    var body: some Scene {
        Window("Relay", id: "board") {
            MainWindow(delegate: delegate).environment(\.locale, Language.current.locale)
        }
        .defaultSize(width: 980, height: 700)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands { BoardCommands(model: delegate.model) }
        Settings {
            Preferences(model: delegate.model).environment(\.locale, Language.current.locale)
        }
    }
}
