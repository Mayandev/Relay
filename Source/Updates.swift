import AppKit
import SwiftUI

struct RelayRelease: Equatable {
    private static let releases = "https://github.com/Mayandev/Relay/releases/"
    let version: String
    private let numbers: [Int]

    init?(_ version: String) {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { Int($0) }
        guard numbers.count == 3, numbers.allSatisfy({ $0 >= 0 }),
              numbers.map(String.init).joined(separator: ".") == version else { return nil }
        self.version = version
        self.numbers = numbers
    }

    var page: URL { URL(string: Self.releases + "tag/v" + version)! }

    func isNewer(than installed: RelayRelease) -> Bool {
        installed.numbers.lexicographicallyPrecedes(numbers)
    }

    static func latest(session: URLSession) async throws -> RelayRelease {
        var request = URLRequest(url: URL(string: releases + "latest")!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpMethod = "HEAD"
        request.setValue("Relay (macOS)", forHTTPHeaderField: "User-Agent")
        let (_, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let url = http.url, let result = RelayRelease(String(url.lastPathComponent.dropFirst())),
              url.absoluteString == result.page.absoluteString else { throw URLError(.badServerResponse) }
        return result
    }
}

@MainActor final class AppUpdates: ObservableObject {
    static let shared = AppUpdates(version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
    private let defaults: UserDefaults
    private let session: URLSession
    private var timer: Timer?
    private var retryAfter = Date.distantPast
    let version: String
    @Published private(set) var checking = false
    @Published private(set) var lastCheck: Date?
    @Published private(set) var available: RelayRelease?
    @Published var automatic: Bool {
        didSet {
            defaults.set(automatic, forKey: "automaticUpdateChecks")
            if automatic { checkIfDue() }
        }
    }

    init(version: String, defaults: UserDefaults = .standard, session: URLSession = URLSession(configuration: .ephemeral)) {
        self.version = version
        self.defaults = defaults
        self.session = session
        automatic = defaults.object(forKey: "automaticUpdateChecks") as? Bool ?? true
        lastCheck = defaults.object(forKey: "lastUpdateCheck") as? Date
        if let cached = defaults.string(forKey: "latestRelease").flatMap(RelayRelease.init),
           let installed = RelayRelease(version), cached.isNewer(than: installed) {
            available = cached
        }
    }

    func start() {
        guard timer == nil else { return }
        checkIfDue()
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkIfDue() }
        }
        timer?.tolerance = 120
    }

    func isDue(at now: Date) -> Bool {
        guard automatic, !checking, now >= retryAfter else { return false }
        guard let lastCheck else { return true }
        let elapsed = now.timeIntervalSince(lastCheck)
        return elapsed < 0 || elapsed >= 24 * 3600
    }

    func checkIfDue() {
        if isDue(at: Date()) {
            Task { await check(manual: false) }
        } else if automatic && !checking && retryAfter == .distantPast {
            showAvailableUpdate()
        }
    }

    func check(manual: Bool) async {
        guard !checking, manual || isDue(at: Date()), let installed = RelayRelease(version) else { return }
        checking = true
        defer { checking = false }
        do {
            let latest = try await RelayRelease.latest(session: session)
            guard manual || automatic else { return }
            available = latest.isNewer(than: installed) ? latest : nil
            lastCheck = Date()
            retryAfter = .distantPast
            defaults.set(latest.version, forKey: "latestRelease")
            defaults.set(lastCheck, forKey: "lastUpdateCheck")
            if available != nil {
                showAvailableUpdate(manual: manual)
            } else if manual {
                showMessage(tr("Relay %@ 已是最新版本", version))
            }
        } catch {
            retryAfter = Date().addingTimeInterval(3600)
            if manual { showMessage(tr("无法检查更新，请稍后重试。")) }
        }
    }

    private func showAvailableUpdate(manual: Bool = false) {
        guard let release = available else { return }
        if !manual {
            guard defaults.string(forKey: "announcedRelease") != release.version,
                  NSApp?.isActive == true, NSApp.mainWindow?.isVisible == true,
                  NSApp.mainWindow?.attachedSheet == nil, NSApp.modalWindow == nil else { return }
        }
        defaults.set(release.version, forKey: "announcedRelease")
        let alert = NSAlert()
        alert.messageText = tr("Relay %@ 可供更新", release.version)
        alert.informativeText = tr("当前版本为 %@。前往 GitHub 查看更新内容并下载安装包。", version)
        alert.addButton(withTitle: tr("查看并下载"))
        alert.addButton(withTitle: tr("稍后"))
        if alert.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(release.page) }
    }

    private func showMessage(_ text: String) {
        let alert = NSAlert()
        alert.messageText = text
        alert.runModal()
    }
}

struct UpdateButton: View {
    @ObservedObject private var updates = AppUpdates.shared
    var body: some View {
        Button(tr(updates.checking ? "正在检查更新…" : "检查更新…")) {
            Task { await updates.check(manual: true) }
        }.disabled(updates.checking)
    }
}

struct UpdateSettings: View {
    @ObservedObject private var updates = AppUpdates.shared
    var body: some View {
        Section {
            Toggle(tr("每天自动检查更新"), isOn: $updates.automatic)
            HStack {
                if let release = updates.available {
                    Link(tr("Relay %@ 可供更新", release.version), destination: release.page)
                } else if let date = updates.lastCheck {
                    Text(tr("上次检查 %@", date.localDate(.abbreviated, time: .shortened))).foregroundStyle(.secondary)
                }
                Spacer()
                UpdateButton()
            }
        } header: { Text("Relay \(updates.version)") }
    }
}
