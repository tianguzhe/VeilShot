import SwiftUI

@main
struct VeilShotIOS: App {
    @State private var prefs = Preferences()
    @State private var editor = Editor()
    var body: some Scene {
        WindowGroup {
            TabView {
                MobileEditor(editor: editor, prefs: prefs)
                    .tabItem { Label("打码", systemImage: "viewfinder") }
                NavigationStack { RuleSettings(prefs: prefs) }
                    .tabItem { Label("规则", systemImage: "checklist") }
                NavigationStack { HistoryScreen() }.tabItem { Label("记录", systemImage: "clock") }
                NavigationStack {
                    Form { DefaultsSection(prefs: prefs) }.navigationTitle("设置")
                }.tabItem { Label("设置", systemImage: "gearshape") }
            }.tint(.veil).errorAlert($prefs.error)
        }
    }
}
