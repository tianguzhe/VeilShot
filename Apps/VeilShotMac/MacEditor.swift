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

    var body: some View {
        Group {
            if editor.source == nil, !editor.busy {
                VStack(spacing: 16) {
                    Spacer()
                    Artwork().padding(.bottom, 18)
                    Text("拖入图片开始打码").font(.title.bold())
                    Text("自动识别敏感信息，也可以手动框选").foregroundStyle(.secondary)
                    HStack(spacing: 12) {
                        Button("选择图片", systemImage: "photo") { importing = true }
                            .buttonStyle(.borderedProminent)
                        Button("粘贴图片  ⌘V", systemImage: "doc.on.clipboard") {
                            if let data = monitor.read() { editor.load(data, rules: prefs.rules, mode: prefs.mode) }
                            else { editor.error = "剪贴板中没有可用的图片。" }
                        }
                    }.controlSize(.large).padding(.top, 8)
                    Spacer()
                    Label("图片仅在本机处理", systemImage: "lock.fill").foregroundStyle(.secondary).padding(.bottom, 24)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.veil.opacity(targeted ? 0.10 : 0.025))
                .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(Color.veil.opacity(targeted ? 1 : 0.36), style: StrokeStyle(lineWidth: 1.5, dash: [7, 6])))
                .padding(28)
            } else {
                VStack(spacing: 0) {
                    HStack {
                        ModePicker(editor: editor).frame(maxWidth: 230)
                        MaskControls(editor: editor)
                        Spacer()
                        Button("移除图片", systemImage: "xmark.circle") { editor.reset() }.labelStyle(.iconOnly).help("移除图片")
                    }.padding()
                    Divider()
                    HSplitView {
                        PreviewCanvas(editor: editor).padding(18).frame(minWidth: 290)
                            .background(.quaternary.opacity(0.45))
                        VStack(alignment: .leading, spacing: 12) {
                            Text("已遮蔽 \(editor.count) 处").font(.headline)
                            Text(editor.mode.hint).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            ProtectionStatus(editor: editor)
                            Divider()
                            ScrollView {
                                LazyVStack(spacing: 2) {
                                    BoxRows(editor: editor)
                                }
                            }
                        }.padding().frame(minWidth: 232, idealWidth: 258, maxWidth: 320)
                    }
                    Divider()
                    HStack {
                        if let message = editor.notice {
                            Label(message, systemImage: "checkmark.circle.fill").foregroundStyle(Color.veil)
                        } else if let image = editor.source {
                            Text("\(String(image.width)) × \(String(image.height)) px").foregroundStyle(.secondary).monospacedDigit()
                        }
                        Spacer()
                        Button("保存 PNG", systemImage: "square.and.arrow.down") { save() }.keyboardShortcut("s")
                        Button("复制图片", systemImage: "doc.on.doc") {
                            guard let output = editor.result, editor.canExport else { return }
                            do { try monitor.copy(output); History.shared.record(editor.boxes); editor.notice = "已复制打码图" }
                            catch { editor.error = error.localizedDescription }
                        }.buttonStyle(.borderedProminent)
                    }.controlSize(.large).disabled(!editor.canExport).padding()
                }
            }
        }
        .navigationTitle("图片打码")
        .toolbar {
            Button("打开图片", systemImage: "folder") { importing = true }.keyboardShortcut("o")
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
        .errorAlert($editor.error)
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
