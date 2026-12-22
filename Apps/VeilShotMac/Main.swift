import RedactCore
import RedactRender
import SwiftUI
import UniformTypeIdentifiers

enum Page: String, CaseIterable {
    case editor = "图片打码", rules = "识别规则", history = "处理记录", settings = "设置"
    var symbol: String {
        switch self {
        case .editor: "viewfinder"
        case .rules: "slider.horizontal.3"
        case .history: "clock.arrow.circlepath"
        case .settings: "gearshape"
        }
    }
}

@main
struct VeilShot: App {
    @State private var prefs = Preferences()
    @State private var monitor = Monitor()
    @State private var editor = Editor()
    @State private var page = Page.editor

    @Environment(\.openWindow) private var openWindow
    var body: some Scene {
        Window("VeilShot", id: "main") {
            WorkspaceWindow(prefs: prefs, monitor: monitor, editor: editor, page: $page)
                .onAppear {
                    if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
                       let icon = NSImage(contentsOf: url) { NSApp.applicationIconImage = icon }
                    monitor.start(prefs)
                    if !HotKey.shared.install({
                        page = .editor
                        openWindow(id: "main")
                        NSApp.activate()
                    }) { monitor.hotKeyUnavailable = true }
                }
        }.defaultSize(width: 1060, height: 700)
            .commands {
                CommandGroup(replacing: .pasteboard) {
                    Button("剪切") { NSApp.sendAction(#selector(NSText.cut(_:)), to: nil, from: nil) }.keyboardShortcut("x")
                    Button("复制") {
                        if page == .editor {
                            guard let image = editor.result, editor.canExport else { return }
                            do {
                                try monitor.copy(image)
                                History.shared.record(editor.boxes)
                                editor.notice = "已复制打码图"
                            } catch { editor.error = error.localizedDescription }
                        } else { NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil) }
                    }.keyboardShortcut("c").disabled(page == .editor && !editor.canExport)
                    Button("粘贴") {
                        if page == .editor, let data = monitor.read() { editor.load(data, rules: prefs.rules, mode: prefs.mode) }
                        else { NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil) }
                    }.keyboardShortcut("v")
                    Button("全选") { NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil) }.keyboardShortcut("a")
                }
            }

        MenuBarExtra {
            StatusMenu(monitor: monitor, page: $page)
        } label: {
            if monitor.enabled {
                Label("VeilShot", systemImage: monitor.symbol)
            } else {
                Image("MenuMark").renderingMode(.template).accessibilityLabel("VeilShot，自动打码已暂停")
            }
        }.menuBarExtraStyle(.window)
    }
}

struct WorkspaceWindow: View {
    @Bindable var prefs: Preferences
    @Bindable var monitor: Monitor
    let editor: Editor
    @Binding var page: Page

    var body: some View {
        NavigationSplitView {
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Page.allCases, id: \.self) { item in
                    SidebarDestination(item: item, selection: $page)
                }
                Spacer(minLength: 16)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onMoveCommand { direction in
                let pages = Page.allCases
                guard let index = pages.firstIndex(of: page) else { return }
                if direction == .down, index + 1 < pages.count { page = pages[index + 1] }
                if direction == .up, index > 0 { page = pages[index - 1] }
            }
            .navigationSplitViewColumnWidth(min: 184, ideal: 200, max: 224)
            .safeAreaInset(edge: .top, spacing: 0) {
                Wordmark().frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 14).padding(.top, 4).padding(.bottom, 20)
            }
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    Divider()
                    Toggle(isOn: $monitor.enabled) {
                        Label("自动打码", systemImage: "doc.on.clipboard")
                            .font(.body.weight(.medium))
                    }.toggleStyle(.switch).controlSize(.small)
                        .help("自动处理复制到剪贴板的图片")
                    Text(monitor.processing ? "正在处理剪贴板图片" : monitor.enabled ? "正在监听剪贴板" : "剪贴板监听已暂停")
                        .font(.caption).foregroundStyle(.secondary)
                }.padding(16)
            }
        } detail: {
            switch page {
            case .editor: MacEditor(editor: editor, prefs: prefs, monitor: monitor)
            case .rules: RuleSettings(prefs: prefs)
            case .history: HistoryScreen()
            case .settings: MonitorSettings(monitor: monitor, prefs: prefs)
            }
        }
        .frame(minWidth: 820, minHeight: 540)
        .tint(.veil).errorAlert($prefs.error)
    }
}

private struct SidebarDestination: View {
    let item: Page
    @Binding var selection: Page
    @State private var hovered = false
    private var selected: Bool { selection == item }

    var body: some View {
        Button { selection = item } label: {
            HStack(spacing: 11) {
                Image(systemName: item.symbol).font(.system(size: 16, weight: .medium))
                    .frame(width: 20)
                Text(item.rawValue).font(.system(size: 14, weight: selected ? .semibold : .medium))
                Spacer(minLength: 0)
            }
            .foregroundStyle(selected ? Color.veil : Color.ink)
            .padding(.horizontal, 13).frame(height: 40)
            .background(selected ? Color.veil.opacity(0.14) : Color.primary.opacity(hovered ? 0.065 : 0),
                        in: RoundedRectangle(cornerRadius: 11))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
