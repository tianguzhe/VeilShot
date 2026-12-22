import SwiftUI

@main
struct VeilShotIOS: App {
    @State private var prefs = Preferences()
    @State private var editor = Editor()
    var body: some Scene {
        WindowGroup {
            MobileEditor(editor: editor, prefs: prefs).errorAlert($prefs.error)
        }
    }
}
