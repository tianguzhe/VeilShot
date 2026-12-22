#if os(iOS)
    import PhotosUI
    import RedactCore
    import RedactRender
    import SwiftUI
    import UniformTypeIdentifiers

    private struct PNGExport: Transferable {
        let data: Data
        let record: @MainActor @Sendable () -> Void
        static var transferRepresentation: some TransferRepresentation {
            DataRepresentation(exportedContentType: .png) { item in await item.record(); return item.data }.suggestedFileName("VeilShot.png")
        }
    }

    struct MobileEditor: View {
        @Bindable var editor: Editor
        @Bindable var prefs: Preferences
        var finish: (() -> Void)?
        @State private var item: PhotosPickerItem?
        @State private var showBoxes = false
        @State private var saving = false
        private var png: Data? { editor.png }

        var body: some View {
            NavigationStack {
                Group {
                    if editor.source == nil, !editor.busy, finish == nil {
                        Welcome(editor: editor, prefs: prefs) {
                            PhotosPicker(selection: $item, matching: .images) {
                                Label("选择照片", systemImage: "photo").frame(minWidth: 170, minHeight: 32)
                            }.buttonStyle(.borderedProminent).controlSize(.large)
                        }
                    } else {
                        GeometryReader { geo in
                            ScrollView {
                                VStack(spacing: 0) {
                                    PreviewCanvas(editor: editor)
                                        .padding(16)
                                        .frame(height: max(232, geo.size.height - 245))
                                        .background { PaperCanvas() }
                                        .overlay(alignment: .bottom) { SavedNotice(editor: editor).padding(.bottom, 12) }
                                    VStack(spacing: 10) {
                                        ModePicker(editor: editor)
                                        MaskControls(editor: editor)
                                        if editor.source != nil, !editor.loading {
                                            HStack {
                                                ProtectionStatus(editor: editor)
                                                Spacer(minLength: 4)
                                                Button("明细 · \(editor.count)", systemImage: "list.bullet") { showBoxes = true }
                                                    .font(.subheadline).fixedSize().frame(minHeight: 44)
                                            }
                                            ViewThatFits(in: .horizontal) {
                                                exportButtons.labelStyle(.titleAndIcon).fixedSize()
                                                exportButtons.labelStyle(.iconOnly)
                                            }
                                        }
                                    }.frame(maxWidth: 540).padding(.horizontal, 20).padding(.vertical, 14)
                                }.frame(maxWidth: .infinity)
                            }.scrollBounceBehavior(.basedOnSize)
                        }
                    }
                }
                .navigationTitle("编辑图片")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if let finish { ToolbarItem(placement: .confirmationAction) { Button("完成", action: finish) } }
                    else if editor.source != nil || editor.busy { ToolbarItem(placement: .cancellationAction) { Button("关闭") { editor.reset(); item = nil } } }
                    else { ToolbarItem(placement: .principal) { Wordmark() } }
                }
                .sheet(isPresented: $showBoxes) {
                    NavigationStack {
                        List {
                            if editor.boxes.isEmpty { Text("未检测到敏感信息，可在图片上拖动补框。") }
                            Section {
                                BoxRows(editor: editor)
                            } footer: {
                                Text(editor.mode.hint + (finish == nil ? "" : " 扩展长边最多 1600 像素。"))
                            }
                        }.navigationTitle("遮蔽明细")
                            .toolbar { Button("完成") { showBoxes = false } }
                    }.presentationDetents([.medium, .large])
                }
            }
            .task(id: item) {
                guard let item, editor.source == nil else { return }
                editor.reset()
                editor.busy = true
                do {
                    guard let data = try await item.loadTransferable(type: Data.self) else { throw ImageError.input }
                    try Task.checkCancellation()
                    editor.load(data, rules: prefs.rules, mode: prefs.mode)
                } catch {
                    guard !Task.isCancelled else { return }
                    editor.busy = false
                    editor.error = error.localizedDescription
                    self.item = nil
                }
            }
            .tint(.veil).errorAlert($editor.error)
        }

        private var exportButtons: some View {
            HStack(spacing: 12) {
                Button("复制", systemImage: "doc.on.doc") {
                    if let png {
                        UIPasteboard.general.setData(png, forPasteboardType: UTType.png.identifier)
                        History.shared.record(editor.boxes)
                        editor.notice = "已复制"
                    }
                }.buttonStyle(.bordered)
                Button("保存", systemImage: "square.and.arrow.down") { save() }.buttonStyle(.bordered)
                if let png {
                    ShareLink(item: PNGExport(data: png, record: { [boxes = editor.boxes] in History.shared.record(boxes) }), preview: SharePreview("VeilShot", image: Image(systemName: "photo"))) {
                        Label("分享", systemImage: "square.and.arrow.up")
                    }.buttonStyle(.borderedProminent)
                } else {
                    Label("分享", systemImage: "square.and.arrow.up").foregroundStyle(.secondary)
                }
            }.controlSize(.large).disabled(png == nil || editor.busy || saving)
        }

        private func save() {
            guard let png else { return }
            let boxes = editor.boxes
            let savedOutput = editor.output
            saving = true
            Task {
                defer { saving = false }
                let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
                guard status == .authorized || status == .limited else {
                    editor.error = "请在系统设置中允许添加照片。"
                    return
                }
                guard editor.output === savedOutput, editor.canExport else { return }
                do {
                    try await PHPhotoLibrary.shared().performChanges {
                        PHAssetCreationRequest.forAsset().addResource(with: .photo, data: png, options: nil)
                    }
                    History.shared.record(boxes)
                    editor.notice = "已保存到相册"
                } catch { editor.error = error.localizedDescription }
            }
        }
    }
#endif
