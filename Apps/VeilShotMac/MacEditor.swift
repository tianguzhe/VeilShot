import RedactCore
import RedactRender
import SwiftUI
import UniformTypeIdentifiers

struct MacEditor: View {
    @Bindable var editor: Editor
    let prefs: Preferences
    @Bindable var monitor: Monitor
    @State private var targeted = false
    @State private var importing = false
    @Environment(\.openWindow) private var openWindow

    private var editing: Bool { editor.source != nil || editor.busy }

    var body: some View {
        Group {
            if editing {
                VStack(spacing: 0) {
                    AnnotatedImage(editor: editor).background { Color.desk.ignoresSafeArea() }
                    Divider()
                    controls
                }
            } else {
                Welcome(editor: editor, prefs: prefs, targeted: targeted) {
                    HStack(spacing: 10) {
                        Button { importing = true } label: { Text("选择图片").frame(minWidth: 84) }
                            .buttonStyle(.borderedProminent)
                        Button {
                            if let data = monitor.read() { editor.load(data, rules: prefs.rules, mode: prefs.mode) }
                            else { editor.error = "剪贴板中没有可用的图片。" }
                        } label: { Text("粘贴图片  ⌘V").frame(minWidth: 84) }
                            .buttonStyle(.bordered)
                    }.controlSize(.extraLarge)
                } footer: {
                    Card {
                        Toggle(isOn: $monitor.enabled) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("复制时自动打码").font(.headline).foregroundStyle(Color.ink)
                                Text(monitor.enabled ? "复制图片后，等菜单栏出现勾选盾牌再粘贴。" : "开启后，复制的图片会自动换成打码图。")
                                    .foregroundStyle(Color.detailInk)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }.toggleStyle(.switch).padding(.horizontal, 30).padding(.vertical, 16)
                    }
                }
            }
        }
        .toolbar {
            if editing {
                ToolbarItem(placement: .navigation) {
                    Button("关闭图片", systemImage: "xmark") { editor.reset() }.help("关闭图片，不保存")
                }
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button("打开图片", systemImage: "folder") { importing = true }.keyboardShortcut("o").help("打开图片")
                Button("设置", systemImage: "gearshape") { openWindow(id: SettingsWindow.id) }.help("规则、记录和设置")
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.image]) { result in
            do { try load(result.get()) }
            catch { editor.error = error.localizedDescription }
        }
        .onDrop(of: [UTType.fileURL, .image], isTargeted: $targeted) { providers in
            guard let item = providers.first else { return false }
            let file = item.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
            item.loadDataRepresentation(forTypeIdentifier: file ? UTType.fileURL.identifier : UTType.image.identifier) { data, _ in
                Task { @MainActor in
                    guard let data else { editor.error = ImageError.input.localizedDescription; return }
                    if file, let url = URL(dataRepresentation: data, relativeTo: nil), url.isFileURL { load(url) }
                    else { editor.load(data, rules: prefs.rules, mode: prefs.mode) }
                }
            }
            return true
        }
        .overlay(alignment: .bottom) { SavedNotice(editor: editor).padding(.bottom, 116) }
        .errorAlert($editor.error)
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 18) {
                ModePicker(editor: editor).fixedSize()
                StylePicker(editor: editor)
                MaskColorPicker(editor: editor)
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    Button("保存…") { save() }.keyboardShortcut("s").help("保存为 PNG（⌘S）")
                    Button { editor.copyResult(using: monitor) } label: { Text("复制图片").frame(minWidth: 72) }
                        .buttonStyle(.borderedProminent).help("复制打码后的图片（⌘C）")
                }.controlSize(.large).disabled(!editor.canExport).fixedSize()
            }
            HStack(spacing: 14) {
                if !editor.loading {
                    ProtectionStatus(editor: editor).fixedSize()
                    Text(editor.mode.hint).lineLimit(1).foregroundStyle(Color.detailInk).help(editor.mode.hint)
                }
                Spacer(minLength: 0)
                if let image = editor.source {
                    Text("\(String(image.width)) × \(String(image.height))").monospacedDigit()
                        .foregroundStyle(Color.detailInk).fixedSize()
                }
            }.font(.callout).frame(height: 20)
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
        .background(Color.sheet)
    }

    private func load(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do { try editor.load(Data(contentsOf: url, options: .mappedIfSafe), rules: prefs.rules, mode: prefs.mode) }
        catch { editor.error = error.localizedDescription }
    }

    private func save() {
        guard let output = editor.output, editor.canExport else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "VeilShot.png"
        guard panel.runModal() == .OK, let url = panel.url, editor.output === output, let png = editor.png else { return }
        do {
            try png.write(to: url, options: .atomic)
            History.shared.record(editor.boxes)
            editor.notice = "已保存 PNG"
        } catch { editor.error = error.localizedDescription }
    }
}

extension Editor {
    /// Shared by the copy button and ⌘C. Does nothing until an export is allowed.
    func copyResult(using monitor: Monitor) {
        guard let result, canExport else { return }
        do {
            try monitor.copy(result)
            History.shared.record(boxes)
            notice = "已复制打码图"
        } catch { self.error = error.localizedDescription }
    }
}
