import AppKit
import SwiftUI
import Combine

struct PinGroups {
    var active = [Entry]()
    var waiting = [Entry]()
    let collapsed: Bool
    var compact: Bool { waiting.isEmpty && active.count < 2 }
    var mixed: Bool { !active.isEmpty && !waiting.isEmpty }
    var height: CGFloat {
        if compact { return 56 }
        let visible = active.count + (collapsed ? 0 : waiting.count)
        return 55 + CGFloat(min(visible, 6)) * PinPanel.rowHeight + (mixed ? 32 : 0)
    }

    init(_ model: Model) {
        collapsed = model.pinWaitingCollapsed
        for item in model.taskIndex.rows {
            switch model.book.status(item.id, at: model.now) {
            case "待处理": active.append(item)
            case "等待中": waiting.append(item)
            default: continue
            }
        }
        func ordered(_ lhs: Entry, _ rhs: Entry) -> Bool {
            let a = model.book.checkTime(lhs.id) ?? .distantFuture
            let b = model.book.checkTime(rhs.id) ?? .distantFuture
            if a != b { return a < b }
            if lhs.date != rhs.date { return lhs.date > rhs.date }
            return lhs.id < rhs.id
        }
        active.sort(by: ordered)
        waiting.sort(by: ordered)
    }
}

private struct DragSurface: NSViewRepresentable {
    var click: (() -> Void)? = nil
    final class Handle: NSView {
        var click: (() -> Void)?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {
            guard let click else { window?.performDrag(with: event); return }
            while let next = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
                let point = next.locationInWindow
                if next.type == .leftMouseUp {
                    if bounds.contains(convert(point, from: nil)) { click() }
                    return
                }
                if hypot(point.x - event.locationInWindow.x, point.y - event.locationInWindow.y) > 3 {
                    window?.performDrag(with: event)
                    return
                }
            }
        }
    }
    func makeNSView(context: Context) -> Handle { Handle() }
    func updateNSView(_ nsView: Handle, context: Context) { nsView.click = click }
}

private struct PinScrollView<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @State private var bounds = CGRect.zero
    @State private var visible = false
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        ScrollView {
            content()
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .scrollView) } action: { frame in
                    visible = bounds.height == frame.height && bounds.minY != frame.minY
                    bounds = frame
                }
        }
        .scrollIndicators(.never)
        .scrollBounceBehavior(.basedOnSize)
        .overlay {
            GeometryReader { viewport in
                let height = viewport.size.height
                let overflow = bounds.height - height
                if overflow > 0.5 && height > 24 {
                    let track = height - 24
                    let thumb = min(track, max(18, track * height / bounds.height))
                    let fraction = min(1, max(0, -bounds.minY / overflow))
                    Capsule()
                        .fill(.primary.opacity(contrast == .increased ? 0.65 : 0.32))
                        .frame(width: 3, height: thumb)
                        .offset(x: viewport.size.width - 8, y: 8 + fraction * (track - thumb))
                        .opacity(visible ? 1 : 0)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .task(id: bounds.minY) {
            guard visible else { return }
            do { try await Task.sleep(for: .milliseconds(550)) } catch { return }
            withAnimation(.easeOut(duration: 0.2)) { visible = false }
        }
    }
}

private struct PinView: View {
    @ObservedObject var model: Model
    let expand: () -> Void
    let unpin: () -> Void

    @State private var hovered: String?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    private var ink: Color { .primary }

    private var tools: some View {
        HStack(spacing: 6) {
            Button(action: expand) {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .frame(width: 31, height: 31).background(ink.opacity(0.085), in: Circle())
            }.help("打开完整清单").accessibilityLabel("打开完整清单")
            Button(action: unpin) {
                Image(systemName: "pin.fill")
                    .foregroundStyle(.white)
                    .frame(width: 31, height: 31)
                    .background(Color.blue.gradient, in: Circle())
            }.help("取消置顶并返回主窗口").accessibilityLabel("取消置顶")
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(ink.opacity(0.65))
        .buttonStyle(.plain)
    }

    private func row(_ item: Entry, compact: Bool) -> some View {
        let due = model.book.isDue(item.id, at: model.now)
        let waiting = model.book.status(item.id, at: model.now) == "等待中"
        let open = {
            item.openConversation {
                expand()
                model.showOriginal(item)
            }
        }
        return HStack(spacing: 7) {
            Button { model.change(item, "已完成") } label: {
                Image(systemName: waiting ? "clock" : "circle").font(.system(size: 17, weight: .medium))
                    .foregroundStyle(due ? Color.orange : hovered == item.id ? .accentColor : ink.opacity(0.65))
                    .frame(width: 25, height: 32).contentShape(Rectangle())
            }.buttonStyle(.plain).help(tr(waiting ? "等待中 · 标记完成" : "标记完成"))
                .accessibilityLabel(tr(waiting ? "等待中 · 标记完成" : "完成") + " " + item.localizedAction)
            Button(action: open) {
                Text(item.localizedAction)
                    .font(.system(size: 13.5, weight: compact ? .semibold : .medium))
                    .foregroundStyle(waiting && contrast == .standard ? ink.opacity(0.68) : ink)
                    .lineLimit(2).multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityHint(tr("打开 %@ 原对话", item.source))
                .overlay { if compact { DragSurface(click: open) } }
                .help([tr("打开 %@ 原对话", item.source), item.localizedAction, item.taskDescription].filter { !$0.isEmpty }.joined(separator: "\n"))
            if let record = item.follow, let state = record.effective, item.followNeedsAction {
                Image(systemName: state == .failed || state == .stopped ? "exclamationmark.circle.fill" : "bell.fill")
                    .font(.system(size: 12)).foregroundStyle(.orange).help(record.label)
                    .accessibilityLabel(record.label)
            }
            TaskLinkButton(links: item.links ?? [], compact: true).id(item.id)
        }
        .frame(height: PinPanel.rowHeight)
        .contextMenu {
            FollowUpActions(model: model, item: item) { expand(); model.showOriginal(item) }
            if let members = model.taskIndex.members[item.id] {
                ForEach(members) { member in
                    Button(member.source + " · " + member.title) {
                        member.openConversation { expand(); model.showOriginal(member) }
                    }
                }
            }
        }
        .onHover { inside in
            if inside { hovered = item.id }
            else if hovered == item.id { hovered = nil }
        }
    }

    private func waitingHeader(_ count: Int) -> some View {
        Button { model.pinWaitingCollapsed.toggle() } label: {
            HStack(spacing: 6) {
                Text(tr("等待中") + " " + String(count)).font(.system(size: 14, weight: .semibold)).monospacedDigit()
                Image(systemName: model.pinWaitingCollapsed ? "chevron.right" : "chevron.down")
                    .font(.system(size: 10, weight: .bold))
            }.foregroundStyle(ink.opacity(0.7)).frame(height: 32).contentShape(Rectangle())
        }.buttonStyle(.plain).help(tr(model.pinWaitingCollapsed ? "展开等待中" : "折叠等待中"))
            .accessibilityValue(tr(model.pinWaitingCollapsed ? "已折叠" : "已展开"))
    }

    private func rows(_ items: [Entry]) -> some View {
        ForEach(items) { item in
            row(item, compact: false).padding(.horizontal, 7)
                .background(Color.primary.opacity(hovered == item.id ? 0.055 : 0),
                            in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
    }

    var body: some View {
        let groups = PinGroups(model)
        Group {
            if groups.compact {
                HStack(spacing: 9) {
                    if let item = groups.active.first {
                        row(item, compact: true)
                    } else {
                        Text("暂无待办").font(.system(size: 13, weight: .medium))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.leading, 5).overlay(DragSurface())
                    }
                    tools
                }.padding(.leading, 13).padding(.trailing, 12)
            } else {
                VStack(spacing: 0) {
                    HStack {
                        if groups.active.isEmpty {
                            waitingHeader(groups.waiting.count)
                        } else {
                            Text(tr("待处理") + " " + String(groups.active.count)).font(.system(size: 14, weight: .semibold))
                                .monospacedDigit().overlay(DragSurface())
                        }
                        DragSurface().frame(maxWidth: .infinity).help("拖动小窗")
                        tools
                    }.frame(height: 35).padding(.leading, 20).padding(.trailing, 12).padding(.top, 9)
                    PinScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            rows(groups.active)
                            if groups.mixed { waitingHeader(groups.waiting.count).padding(.leading, 11) }
                            if !groups.collapsed { rows(groups.waiting) }
                        }.padding(.horizontal, 9)
                    }.id(groups.active.first?.id)
                }.padding(.bottom, 11)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.locale, Language.current.locale)
        .overlay {
            RoundedRectangle(cornerRadius: PinPanel.radius, style: .continuous)
                .strokeBorder(.white.opacity(scheme == .dark ? 0.24 : 0.60), lineWidth: 1)
                .allowsHitTesting(false)
        }
    }
}

private final class PanelBackdrop: NSVisualEffectView {
    override func layout() {
        super.layout()
        guard maskImage?.size != bounds.size else { return }
        maskImage = NSImage(size: bounds.size, flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: PinPanel.radius, yRadius: PinPanel.radius).fill()
            return true
        }
    }
}

final class PinPanel: NSPanel {
    static let rowHeight: CGFloat = 38
    static let radius: CGFloat = 28
    private var updates: AnyCancellable?
    private var screens: AnyCancellable?
    private var movement: AnyCancellable?
    private static let originKey = "pinTopLeft"

    init(model: Model, expand: @escaping () -> Void, unpin: @escaping () -> Void) {
        let size = NSSize(width: 322, height: PinGroups(model).height)
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isFloatingPanel = true
        // Stay above app palettes and status-level overlays, below pop-up menus.
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        canHide = false
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        collectionBehavior = [.canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary,
                              .stationary, .ignoresCycle]
        let view = PinView(model: model, expand: expand, unpin: unpin)
        let host = NSHostingView(rootView: view)
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: size)
        host.autoresizingMask = [.width, .height]
        if #available(macOS 26, *) {
            let glass = NSGlassEffectView(frame: host.frame)
            glass.style = .regular
            glass.cornerRadius = Self.radius
            glass.contentView = host
            contentView = glass
        } else {
            let backdrop = PanelBackdrop(frame: host.frame)
            backdrop.blendingMode = .behindWindow
            backdrop.material = .hudWindow
            backdrop.state = .active
            backdrop.addSubview(host)
            contentView = backdrop
        }
        let bounds = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        var point = NSPoint(x: bounds.maxX - size.width - 18, y: bounds.maxY - 18)
        if let saved = UserDefaults.standard.string(forKey: Self.originKey) { point = NSPointFromString(saved) }
        place(topLeft: point, height: size.height)
        movement = NotificationCenter.default.publisher(for: NSWindow.didMoveNotification, object: self)
            .sink { [weak self] _ in
                guard let self else { return }
                let point = NSPoint(x: frame.minX, y: frame.maxY)
                UserDefaults.standard.set(NSStringFromPoint(point), forKey: Self.originKey)
            }
        updates = model.$book.combineLatest(model.$now, model.$pinWaitingCollapsed).receive(on: RunLoop.main).sink { [weak self, weak model] _ in
            guard let self, let model else { return }
            let height = PinGroups(model).height
            if frame.height != height { place(topLeft: NSPoint(x: frame.minX, y: frame.maxY), height: height) }
        }
        screens = NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in
                guard let self else { return }
                place(topLeft: NSPoint(x: frame.minX, y: frame.maxY), height: frame.height)
            }
    }

    private func place(topLeft: NSPoint, height: CGFloat) {
        let center = NSPoint(x: topLeft.x + frame.width / 2, y: topLeft.y - 20)
        guard let bounds = (NSScreen.screens.first { $0.frame.contains(center) } ?? NSScreen.main)?.visibleFrame else { return }
        let x = max(bounds.minX, min(topLeft.x, bounds.maxX - frame.width))
        let y = max(bounds.minY, min(topLeft.y - height, bounds.maxY - height))
        setFrame(NSRect(x: x, y: y, width: frame.width, height: height), display: true)
    }

}
