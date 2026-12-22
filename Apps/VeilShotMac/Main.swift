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
    /// The page shown in the settings window.
    @State private var page = Page.settings

    @Environment(\.openWindow) private var openWindow
    var body: some Scene {
        Window("VeilShot", id: WorkspaceWindow.id) {
            WorkspaceWindow(prefs: prefs, monitor: monitor, editor: editor)
                .onAppear {
                    if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
                       let icon = NSImage(contentsOf: url) { NSApp.applicationIconImage = icon }
                    monitor.start(prefs)
                    if !HotKey.shared.install({
                        openWindow(id: WorkspaceWindow.id)
                        NSApp.activate()
                    }) { monitor.hotKeyUnavailable = true }
                }
        }.defaultSize(width: 1060, height: 700)
            .commands {
                CommandGroup(replacing: .appSettings) {
                    Button("设置…") { openWindow(id: SettingsWindow.id) }.keyboardShortcut(",")
                }
                CommandGroup(replacing: .pasteboard) {
                    Button("剪切") { NSApp.sendAction(#selector(NSText.cut(_:)), to: nil, from: nil) }.keyboardShortcut("x")
                    Button("复制") {
                        if WorkspaceWindow.isKey { editor.copyResult(using: monitor) }
                        else { NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil) }
                    }.keyboardShortcut("c")
                    Button("粘贴") {
                        if WorkspaceWindow.isKey, let data = monitor.read() { editor.load(data, rules: prefs.rules, mode: prefs.mode) }
                        else { NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil) }
                    }.keyboardShortcut("v")
                    Button("全选") { NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil) }.keyboardShortcut("a")
                }
            }

        // A plain window rather than the Settings scene, which insists on an opaque title bar.
        Window("设置", id: SettingsWindow.id) {
            SettingsWindow(prefs: prefs, monitor: monitor, page: $page)
        }
        .windowStyle(.hiddenTitleBar).windowResizability(.contentSize)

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
    let monitor: Monitor
    let editor: Editor

    static let id = "main"
    /// Read when a command runs: ⌘C and ⌘V act on the image here, but must keep editing text in Settings.
    static var isKey: Bool { NSApp.keyWindow?.identifier?.rawValue == id }

    var body: some View {
        MacEditor(editor: editor, prefs: prefs, monitor: monitor)
            .frame(minWidth: 880, minHeight: 560)
            .tint(.brand).errorAlert($prefs.error)
    }
}

struct SettingsWindow: View {
    static let id = "settings"
    @Bindable var prefs: Preferences
    let monitor: Monitor
    @Binding var page: Page

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            VStack(alignment: .leading, spacing: 0) {
                Text(label(page)).font(.title2.weight(.semibold)).foregroundStyle(Color.ink)
                    .padding(.horizontal, 32).padding(.top, 24).padding(.bottom, 16)
                Group {
                    switch page {
                    case .rules: RuleSettings(prefs: prefs)
                    case .history: HistoryScreen()
                    case .settings, .editor: MonitorSettings(monitor: monitor, prefs: prefs)
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Color.desk)
        }
        .ignoresSafeArea(edges: .top)
        .frame(width: 780, height: 640)
        .tint(.brand).errorAlert($prefs.error)
    }

    private func label(_ item: Page) -> String { item == .settings ? "通用" : item.rawValue }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach([Page.settings, .rules, .history], id: \.self) { item in
                let selected = page == item
                Button { page = item } label: {
                    HStack(spacing: 10) {
                        Image(systemName: item.symbol).frame(width: 20)
                        Text(label(item))
                        Spacer(minLength: 0)
                    }
                    .fontWeight(selected ? .semibold : .regular)
                    .foregroundStyle(selected ? Color.brand : Color.ink)
                    .padding(.horizontal, 12).frame(height: 36)
                    .background(selected ? Color.sheet : .clear, in: RoundedRectangle(cornerRadius: 9))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
            }
            Spacer()
        }
        .padding(.horizontal, 12).padding(.top, 52)
        .frame(width: 184)
        .background {
            PixelField().overlay(alignment: .bottom) {
                Image("Ghost").resizable().interpolation(.high).scaledToFit().frame(width: 132)
                    .offset(y: 34).accessibilityHidden(true)
            }
            .clipped()
        }
    }
}
