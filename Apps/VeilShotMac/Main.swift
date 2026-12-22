import RedactCore
import RedactRender
import SwiftUI
import UniformTypeIdentifiers

enum Page: String, CaseIterable {
    case editor = "图片打码", rules = "识别规则", history = "处理记录", settings = "设置"
    var symbol: String {
        switch self {
        case .editor: "viewfinder"
        case .rules: "checklist"
        case .history: "clock"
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
            NavigationSplitView {
                List(Page.allCases, id: \.self, selection: $page) { item in
                    Label(item.rawValue, systemImage: item.symbol).padding(.vertical, 5).tag(item)
                }
                .navigationSplitViewColumnWidth(min: 168, ideal: 190, max: 235)
                .navigationTitle("VeilShot")
                .safeAreaInset(edge: .bottom) {
                    Toggle("自动打码", isOn: $monitor.enabled).toggleStyle(.switch).padding()
                }
            } detail: {
                switch page {
                case .editor: MacEditor(editor: editor, prefs: prefs, monitor: monitor)
                case .rules: RuleSettings(prefs: prefs)
                case .history: HistoryScreen()
                case .settings: MonitorSettings(monitor: monitor, prefs: prefs)
                }
            }.frame(minWidth: 820, minHeight: 520)
                .tint(.veil).errorAlert($prefs.error).onAppear { monitor.start(prefs)
                    if !HotKey.shared.install({
                        page = .editor
                        openWindow(id: "main")
                        NSApp.activate()
                    }) { monitor.hotKeyUnavailable = true }
                }
        }.defaultSize(width: 1000, height: 680)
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

        MenuBarExtra("VeilShot", systemImage: monitor.symbol) {
            StatusMenu(monitor: monitor, page: $page)
        }.menuBarExtraStyle(.window)
    }
}
