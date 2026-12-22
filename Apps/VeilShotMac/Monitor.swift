import AppKit
import RedactCore
import RedactRender
import RedactVision
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

@MainActor @Observable
final class Monitor {
    private let board: NSPasteboard
    private let defaults: UserDefaults
    private var observed: Int
    private var original: CGImage?
    private var pending: Task<Void, Never>?
    private var timer: Timer?
    var enabled: Bool {
        didSet {
            defaults.set(enabled, forKey: "monitor")
            observed = board.changeCount
            stopPending()
        }
    }

    var optionOnly: Bool { didSet { defaults.set(optionOnly, forKey: "optionOnly") } }
    var exclusions: String { didSet { defaults.set(exclusions, forKey: "exclusions") } }
    var processing = false
    var hotKeyUnavailable = false
    var summary = ""
    var failed = false
    var canUndo: Bool { original != nil && board.changeCount == observed }
    var symbol: String {
        if failed { return "exclamationmark.shield" }
        if processing { return "hourglass" }
        if !enabled { return "pause.circle" }
        return original != nil ? "checkmark.shield.fill" : "viewfinder"
    }

    init(board: NSPasteboard = .general, defaults: UserDefaults = .standard) {
        self.board = board
        self.defaults = defaults
        observed = board.changeCount
        enabled = defaults.bool(forKey: "monitor")
        optionOnly = defaults.bool(forKey: "optionOnly")
        exclusions = defaults.string(forKey: "exclusions") ?? ""
    }

    func start(_ prefs: Preferences) {
        guard timer == nil else { return }
        let poll = Timer(timeInterval: 0.5, repeats: true) { [weak self, weak prefs] _ in
            MainActor.assumeIsolated {
                guard let prefs else { return }
                self?.tick(prefs.rules, mode: prefs.mode, stillCurrent: { prefs.mode == $0 && prefs.rules == $1 })
            }
        }
        RunLoop.main.add(poll, forMode: .common)
        timer = poll
    }

    private func stopPending() {
        pending?.cancel()
        pending = nil
        original = nil
        summary = ""
        failed = false
        processing = false
    }

    func read() -> Data? {
        guard let type = board.availableType(from: [.png, .tiff, NSPasteboard.PasteboardType(UTType.jpeg.identifier)]) else { return nil }
        return board.data(forType: type)
    }

    private func replace(_ png: Data, _ tiff: Data) throws {
        let item = NSPasteboardItem()
        guard item.setData(png, forType: .png), item.setData(tiff, forType: .tiff) else { throw ImageError.encode }
        board.clearContents()
        guard board.writeObjects([item]) else { throw ImageError.encode }
        observed = board.changeCount
    }

    func copy(_ result: RedactionResult) throws {
        let (png, tiff) = try result.clipboardData()
        stopPending()
        try replace(png, tiff)
    }

    func undo() {
        guard let original, canUndo else { return }
        let stamp = observed
        do {
            let png = try ImageCodec.encode(original)
            let tiff = try ImageCodec.encode(original, type: .tiff)
            guard board.changeCount == stamp else { return }
            try replace(png, tiff)
            stopPending()
            summary = "已恢复原图"
        } catch { summary = "恢复失败，请重试"; failed = true }
    }

    func tick(_ rules: RuleSet, mode: ProtectionMode = .secure, stillCurrent: @escaping @MainActor (ProtectionMode, RuleSet) -> Bool = { _, _ in true }) {
        guard enabled, board.changeCount != observed else { return }
        stopPending()
        observed = board.changeCount
        guard !optionOnly || NSEvent.modifierFlags.contains(.option) else { return }
        let app = NSWorkspace.shared.frontmostApplication
        let excluded = exclusions.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { !$0.isEmpty }
        let source = board.string(forType: .init("org.nspasteboard.source")) ?? app?.bundleIdentifier
        guard !excluded.contains(source?.lowercased() ?? ""), !excluded.contains(app?.localizedName?.lowercased() ?? ""),
              let data = read() else { return }
        processing = true
        let stamp = observed
        pending = Task {
            defer { if !Task.isCancelled { processing = false } }
            do {
                let image = try await Task.detached { try ImageCodec.decode(data) }.value
                try Task.checkCancellation()
                let result = try await RedactionPipeline.process(image, rules: rules, mode: mode)
                let boxes = result.masks
                guard !boxes.isEmpty, board.changeCount == stamp else { return }
                let (png, tiff) = try await Task.detached { try result.clipboardData() }.value
                try Task.checkCancellation()
                guard enabled, board.changeCount == stamp, stillCurrent(mode, rules) else { return }
                try replace(png, tiff)
                original = image
                if board.name == .general { History.shared.record(boxes) }
                let detail = Dictionary(grouping: boxes, by: { $0.kind.label }).map { "\($0.key) × \($0.value.count)" }.sorted().joined(separator: "、")
                summary = mode.title + (mode.isProtected ? " · 复检通过 · " : " · ") + "已遮蔽 \(boxes.count) 处\n" + detail
            } catch {
                guard !Task.isCancelled, board.changeCount == stamp else { return }
                summary = "自动打码失败，未写回打码图"
                failed = true
            }
        }
    }
}

struct MonitorSettings: View {
    @Bindable var monitor: Monitor
    @State private var login = SMAppService.mainApp.status == .enabled
    @State private var error: String?
    let prefs: Preferences
    var body: some View {
        SettingsPage {
            DefaultsSection(prefs: prefs)
            SettingsGroup(title: "剪贴板") {
                SettingsToggle(title: "复制时自动打码", note: "每 0.5 秒检查一次新图片，打码完成前请先别粘贴。", isOn: $monitor.enabled)
                SettingsToggle(title: "仅按住 Option 时处理", isOn: $monitor.optionOnly)
                SettingsRow(title: "忽略的应用", note: "应用名或 Bundle ID，用英文逗号分隔") {
                    TextField("忽略的应用", text: $monitor.exclusions, prompt: Text("无"))
                        .labelsHidden().textFieldStyle(.roundedBorder).frame(width: 240)
                }
            }
            SettingsGroup(title: "启动") {
                SettingsRow(title: "全局呼出打码窗口") {
                    Text(monitor.hotKeyUnavailable ? "快捷键已被占用" : "⌃⌥V")
                        .foregroundStyle(monitor.hotKeyUnavailable ? Color.exposed : Color.detailInk)
                }
                SettingsToggle(title: "登录时启动", isOn: Binding(get: { login }, set: { value in
                    do {
                        if value { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        login = SMAppService.mainApp.status == .enabled
                        if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
                    } catch { self.error = error.localizedDescription }
                }))
            }
        }.errorAlert($error)
    }
}

struct StatusMenu: View {
    @Bindable var monitor: Monitor
    @Binding var page: Page
    @State private var hovered: Page?
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Toggle(isOn: $monitor.enabled) {
                    Text("复制时自动打码").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                }.toggleStyle(.switch)
                status.font(.callout).fixedSize(horizontal: false, vertical: true)
                if monitor.canUndo {
                    Button("撤销，恢复原图") { monitor.undo() }
                }
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.sheet, in: RoundedRectangle(cornerRadius: 10))
            .padding(10).background { PixelField() }
            VStack(spacing: 1) {
                ForEach(Page.allCases, id: \.self) { item in
                    Button {
                        if item == .editor { openWindow(id: "main") }
                        else { page = item; openWindow(id: SettingsWindow.id) }
                        NSApp.activate()
                    } label: {
                        MenuDestinationLabel(item: item, highlighted: hovered == item)
                    }
                    .buttonStyle(.plain)
                    .onHover { inside in
                        if inside { hovered = item }
                        else if hovered == item { hovered = nil }
                    }
                }
                Divider().padding(.vertical, 5)
                Button { NSApp.terminate(nil) } label: {
                    Text("退出 VeilShot").frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 8).padding(.vertical, 6).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }.padding(8).onDisappear { hovered = nil }
        }.frame(width: 288).tint(.brand)
    }

    @ViewBuilder private var status: some View {
        if monitor.processing {
            Label("正在打码，请先别粘贴", systemImage: "hourglass")
        } else if !monitor.summary.isEmpty {
            Text(monitor.summary).foregroundStyle(monitor.failed ? Color.exposed : Color.ink)
        } else {
            Text(monitor.enabled ? "正在等待你复制图片。" : "已关闭，复制的图片保持原样。").foregroundStyle(Color.detailInk)
        }
    }
}

struct MenuDestinationLabel: View {
    let item: Page
    let highlighted: Bool
    var body: some View {
        Label(item.rawValue, systemImage: item.symbol)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8).padding(.vertical, 6)
            .foregroundStyle(highlighted ? Color(nsColor: .alternateSelectedControlTextColor) : Color.primary)
            .background(highlighted ? Color(nsColor: .selectedContentBackgroundColor) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
    }
}
