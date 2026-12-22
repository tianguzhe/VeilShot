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
                        ScrollView {
                            VStack(spacing: 20) {
                                Artwork().padding(.bottom, 16)
                                Text("为图片打码").font(.title.bold())
                                Text("自动识别敏感信息，也可以手动框选")
                                    .multilineTextAlignment(.center).foregroundStyle(.secondary)
                                PhotosPicker(selection: $item, matching: .images) {
                                    Label("选择照片", systemImage: "photo").padding(.horizontal, 20)
                                }.buttonStyle(.borderedProminent).controlSize(.large)
                                Label("图片仅在本机处理", systemImage: "lock.fill").font(.footnote).foregroundStyle(.secondary)
                            }.padding(.horizontal).frame(maxWidth: .infinity).padding(.vertical, 64)
                        }
                    } else {
                        VStack(spacing: 12) {
                            ModePicker(editor: editor)
                            MaskControls(editor: editor)
                            PreviewCanvas(editor: editor)
                            if let notice = editor.notice { Text(notice).foregroundStyle(Color.veil) }
                            if editor.source != nil, !editor.loading {
                                ProtectionStatus(editor: editor)
                                Button("已遮蔽 \(editor.count) 处 · 查看明细", systemImage: "list.bullet") { showBoxes = true }
                                Text(editor.mode.hint + (finish == nil ? "" : " 扩展长边最多 1600 像素。"))
                                    .font(.footnote).foregroundStyle(.secondary)
                                HStack(spacing: 14) {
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
                                    }
                                }.disabled(png == nil || editor.busy || saving)
                            }
                        }.padding()
                    }
                }
                .navigationTitle("VeilShot")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if let finish { Button("完成", action: finish) }
                    else if editor.source != nil || editor.busy { Button("关闭") { editor.reset(); item = nil } }
                }
                .sheet(isPresented: $showBoxes) {
                    NavigationStack {
                        List {
                            if editor.boxes.isEmpty { Text("未检测到敏感信息，可在图片上拖动补框。") }
                            BoxRows(editor: editor)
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
