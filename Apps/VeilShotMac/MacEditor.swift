import RedactCore
import RedactRender
import SwiftUI
import UniformTypeIdentifiers

struct MacEditor: View {
    @Bindable var editor: Editor
    let prefs: Preferences
    let monitor: Monitor
    @State private var targeted = false
    @State private var importing = false

    @State private var inspect = true

    private var editing: Bool { editor.source != nil || editor.busy }

    var body: some View {
        Group {
            if editing {
                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        PreviewCanvas(editor: editor).padding(26)
                        HStack {
                            if let image = editor.source {
                                Text("\(String(image.width)) × \(String(image.height)) px")
                                    .font(.caption.monospacedDigit())
                            }
                            Spacer()
                            if !editor.loading {
                                Label("拖动补框", systemImage: "rectangle.dashed")
                            }
                        }.font(.callout).foregroundStyle(Color.detailInk).padding(16)
                    }.frame(minWidth: 270).background { PaperCanvas().ignoresSafeArea() }
                    if inspect {
                        Divider()
                        inspector
                    }
                }
            } else {
                Welcome(editor: editor, prefs: prefs, targeted: targeted) {
                    HStack(spacing: 12) {
                        Button { importing = true } label: {
                            Label("选择图片", systemImage: "photo").frame(minWidth: 102)
                        }.buttonStyle(ImportButtonStyle(primary: true))
                        Button {
                            if let data = monitor.read() { editor.load(data, rules: prefs.rules, mode: prefs.mode) }
                            else { editor.error = "剪贴板中没有可用的图片。" }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "doc.on.clipboard")
                                Text("粘贴图片")
                                Text("⌘V").foregroundStyle(.secondary)
                            }
                        }.buttonStyle(ImportButtonStyle(primary: false))
                    }.font(.system(size: 14, weight: .semibold))
                }
            }
        }
        .navigationTitle(editing ? "编辑图片" : "图片打码")
        .toolbar {
            if editing {
                ToolbarItem(placement: .navigation) {
                    Button("移除图片", systemImage: "xmark") { editor.reset() }
                        .help("移除图片并返回")
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button("保存 PNG", systemImage: "square.and.arrow.down") { save() }
                        .disabled(!editor.canExport).keyboardShortcut("s").help("保存为 PNG")
                    Button { copyResult() } label: { Label("复制图片", systemImage: "doc.on.doc").labelStyle(.titleAndIcon) }
                        .buttonStyle(.borderedProminent).disabled(!editor.canExport)
                    Button("遮蔽明细", systemImage: "sidebar.trailing") { inspect.toggle() }
                        .help(inspect ? "隐藏打码工具" : "显示打码工具")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button("打开图片", systemImage: "folder") { importing = true }.keyboardShortcut("o")
                    .help("打开图片")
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
        .overlay(alignment: .bottom) { SavedNotice(editor: editor).padding(.bottom, 22) }
        .errorAlert($editor.error)
        .onChange(of: editing) { _, active in if active { inspect = true } }
    }

    private var inspector: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                Text("保护模式").font(.headline)
                ModePicker(editor: editor)
                Text(editor.mode.hint).font(.callout).foregroundStyle(Color.detailInk)
                    .fixedSize(horizontal: false, vertical: true)
                Divider().padding(.vertical, 3)
                MaskControls(editor: editor)
            }.padding(18)
            Divider()
            HStack {
                Text("遮蔽明细").font(.headline)
                Spacer()
                Text("已遮蔽 \(editor.count) 处").font(.callout.monospacedDigit()).foregroundStyle(Color.veil)
            }.padding(.horizontal, 18).padding(.vertical, 14)
            ScrollView {
                LazyVStack(spacing: 3) {
                    BoxRows(editor: editor)
                    if editor.boxes.isEmpty, !editor.busy {
                        Label("在图片上拖动即可添加", systemImage: "rectangle.dashed.badge.record")
                            .foregroundStyle(.secondary).padding(.top, 20)
                    }
                }.padding(.horizontal, 10)
            }
            Divider()
            ProtectionStatus(editor: editor).padding(16)
        }.frame(width: 274)
    }

    private func copyResult() {
        guard let output = editor.result, editor.canExport else { return }
        do {
            try monitor.copy(output)
            History.shared.record(editor.boxes)
            editor.notice = "已复制打码图"
        } catch { editor.error = error.localizedDescription }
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

private struct ImportButtonStyle: ButtonStyle {
    let primary: Bool
    @Environment(\.colorScheme) private var scheme
    @State private var hovered = false
    func makeBody(configuration: Configuration) -> some View {
        let base = primary ? Color.veil : (scheme == .dark ? Color.white.opacity(0.08) : .white)
        configuration.label
            .padding(.horizontal, 20).frame(height: 44)
            .foregroundStyle(primary ? (scheme == .dark ? Color.black : .white) : Color.ink)
            .background(base, in: RoundedRectangle(cornerRadius: 13))
            .overlay {
                RoundedRectangle(cornerRadius: 13)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.14 : hovered ? 0.06 : 0))
                    .strokeBorder(Color.detailInk.opacity(primary ? 0 : 0.18))
            }
            .shadow(color: Color.veil.opacity(primary ? 0.15 : 0.05), radius: 6, y: 3)
            .contentShape(Rectangle())
            .onHover { hovered = $0 }
    }
}
