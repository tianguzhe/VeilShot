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
        @State private var showSettings = false
        @State private var saving = false
        private let panelHeight: CGFloat = 292
        private var png: Data? { editor.png }

        var body: some View {
            NavigationStack {
                Group {
                    if editor.source == nil, !editor.busy, finish == nil {
                        Welcome(editor: editor, prefs: prefs) {
                            PhotosPicker(selection: $item, matching: .images) {
                                Text("选择照片").frame(maxWidth: .infinity, minHeight: 30)
                            }.buttonStyle(.borderedProminent).controlSize(.large)
                        } footer: { EmptyView() }
                    } else {
                        GeometryReader { geo in
                            if geo.size.width >= 700 {
                                HStack(spacing: 0) {
                                    canvas
                                    ScrollView {
                                        VStack(alignment: .leading, spacing: 18) {
                                            controls(showsFindings: true)
                                            if ready {
                                                Divider()
                                                findings
                                            }
                                        }.padding(20)
                                    }
                                    .safeAreaInset(edge: .bottom) {
                                        if ready { exportButtons.padding(20).background(Color.sheet) }
                                    }
                                    .frame(width: 340).background { Color.sheet.ignoresSafeArea() }
                                }
                            } else {
                                // The panel scrolls away on short screens instead of crushing the image.
                                ScrollView {
                                    VStack(spacing: 0) {
                                        canvas.frame(height: max(232, geo.size.height - panelHeight))
                                        VStack(spacing: 8) {
                                            controls(showsFindings: false)
                                            if ready { exportButtons.padding(.top, 4) }
                                        }.padding(.horizontal, 20).padding(.vertical, 14)
                                            .frame(maxWidth: .infinity, minHeight: panelHeight, alignment: .top)
                                            .background(Color.sheet)
                                    }
                                }.scrollBounceBehavior(.basedOnSize)
                                    .background { Color.sheet.ignoresSafeArea() }
                            }
                        }
                    }
                }
                .navigationTitle("")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if let finish { ToolbarItem(placement: .confirmationAction) { Button("完成", action: finish) } }
                    else if editor.source != nil || editor.busy { ToolbarItem(placement: .cancellationAction) { Button("关闭") { editor.reset(); item = nil } } }
                    else {
                        ToolbarItem(placement: .principal) { Wordmark() }
                        ToolbarItem(placement: .primaryAction) {
                            Button("设置", systemImage: "gearshape") { showSettings = true }
                        }
                    }
                }
                .sheet(isPresented: $showSettings) { MobileSettings(prefs: prefs) }
                .sheet(isPresented: $showBoxes) {
                    NavigationStack {
                        List {
                            Section { findings } footer: {
                                Text(editor.mode.hint + (finish == nil ? "" : "从分享菜单打码时，图片长边最多 1600 像素。"))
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
            .tint(.brand).errorAlert($editor.error)
        }

        private var ready: Bool { editor.source != nil && !editor.loading }

        private var canvas: some View {
            PreviewCanvas(editor: editor).padding(16)
                .background { Color.desk.ignoresSafeArea(edges: [.top, .horizontal]) }
                .overlay(alignment: .bottom) { SavedNotice(editor: editor).padding(.bottom, 12) }
        }

        private func controls(showsFindings: Bool) -> some View {
            VStack(alignment: .leading, spacing: 8) {
                if ready {
                    HStack {
                        ProtectionStatus(editor: editor).font(.subheadline)
                        Spacer(minLength: 4)
                        if !showsFindings {
                            Button("查看 \(editor.count) 处") { showBoxes = true }
                                .font(.subheadline.weight(.medium)).fixedSize().frame(minHeight: 44)
                        }
                    }
                }
                ModePicker(editor: editor)
                StylePicker(editor: editor)
                MaskColorPicker(editor: editor)
            }
        }

        @ViewBuilder private var findings: some View {
            if editor.boxes.isEmpty {
                Text("没有发现敏感内容。在图片上拖动，框住要遮的地方。").foregroundStyle(Color.detailInk)
            }
            ForEach(editor.boxesTopDown) { FindingRow(editor: editor, box: $0) }
        }

        private var exportButtons: some View {
            HStack(spacing: 10) {
                Button {
                    if let png {
                        UIPasteboard.general.setData(png, forPasteboardType: UTType.png.identifier)
                        History.shared.record(editor.boxes)
                        editor.notice = "已复制"
                    }
                } label: { Text("复制").frame(maxWidth: .infinity) }.buttonStyle(.bordered)
                Button { save() } label: { Text("保存").frame(maxWidth: .infinity) }.buttonStyle(.bordered)
                if let png {
                    ShareLink(item: PNGExport(data: png, record: { [boxes = editor.boxes] in History.shared.record(boxes) }), preview: SharePreview("VeilShot", image: Image(systemName: "photo"))) {
                        Text("分享").frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent)
                } else {
                    // Same footprint as the link, so the row does not jump while masks are redrawn.
                    Button {} label: { Text("分享").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent)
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

    private struct MobileSettings: View {
        let prefs: Preferences
        @Environment(\.dismiss) private var dismiss
        var body: some View {
            NavigationStack {
                Form {
                    Section {
                        NavigationLink("识别规则") { RuleSettings(prefs: prefs).navigationTitle("识别规则") }
                        NavigationLink("处理记录") { HistoryScreen().navigationTitle("处理记录") }
                    }
                    DefaultsSection(prefs: prefs)
                }
                .navigationTitle("设置").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("完成") { dismiss() } }
            }.tint(.brand)
        }
    }
#endif
