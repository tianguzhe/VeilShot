import RedactCore
import RedactRender
import SwiftUI

struct PreviewCanvas: View {
    @Bindable var editor: Editor
    @State private var drag: CGRect?
    var body: some View {
        ZStack {
            if let image = editor.preview ?? (editor.failed ? editor.source : nil) {
                Image(decorative: image, scale: 1)
                    .resizable().scaledToFit()
                    .overlay {
                        GeometryReader { proxy in
                            let size = proxy.size
                            ZStack(alignment: .topLeading) {
                                Color.clear
                                ForEach(editor.boxes) { box in
                                    let rect = box.rect.flippedUnit.applying(.init(scaleX: size.width, y: size.height))
                                    let highlighted = editor.hovered == box.id
                                    Rectangle().fill(Color.veil.opacity(highlighted ? 0.15 : 0))
                                        .stroke(highlighted ? Color.veil : (box.enabled ? Color.clear : Color.orange), style: StrokeStyle(lineWidth: highlighted ? 2.5 : 1.5, dash: box.enabled ? [] : [4, 3]))
                                        .frame(width: rect.width, height: rect.height).offset(x: rect.minX, y: rect.minY)
                                }
                                if let drag {
                                    Rectangle().fill(.mint.opacity(0.3)).border(.mint, width: 2)
                                        .frame(width: drag.width, height: drag.height).offset(x: drag.minX, y: drag.minY)
                                }
                            }
                            .contentShape(Rectangle())
                            #if os(macOS)
                                .onContinuousHover { phase in
                                    switch phase {
                                    case let .active(location):
                                        let point = CGPoint(x: location.x / size.width, y: 1 - location.y / size.height)
                                        let id = editor.boxes.last { $0.rect.contains(point) }?.id
                                        if editor.hovered != id { editor.hovered = id }
                                    case .ended: editor.hovered = nil
                                    }
                                }
                            #endif
                                .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                                    drag = rectangle(value, size)
                                }.onEnded { value in
                                    drag = nil
                                    let r = rectangle(value, size)
                                    if r.width >= 4, r.height >= 4 {
                                        editor.add(r.applying(.init(scaleX: 1 / size.width, y: 1 / size.height)).flippedUnit)
                                    } else {
                                        let point = CGPoint(x: value.startLocation.x / size.width, y: 1 - value.startLocation.y / size.height)
                                        if let box = editor.boxes.last(where: { $0.rect.contains(point) }) { editor.toggle(box.id) }
                                    }
                                })
                        }
                    }
                    .shadow(color: .black.opacity(0.13), radius: 12, y: 4)
                    .allowsHitTesting(!editor.loading)
            }
            if editor.loading {
                ProgressView("正在处理…").padding(24).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func rectangle(_ value: DragGesture.Value, _ size: CGSize) -> CGRect {
        CGRect(origin: value.startLocation, size: value.translation).standardized.intersection(CGRect(origin: .zero, size: size))
    }
}

extension ProtectionMode {
    var hint: String {
        switch self {
        case .normal: "点击切换遮蔽，拖动新增。"
        case .secure: "锁定识别结果，导出前复检。切换到普通模式可取消遮蔽。"
        case .extreme: "遮住敏感信息所在的整行文字，导出前复检。"
        }
    }
}

struct ModePicker: View {
    let editor: Editor
    var body: some View {
        Picker("保护模式", selection: Binding(get: { editor.mode }, set: { editor.setMode($0) })) {
            ForEach(ProtectionMode.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        .labelsHidden().pickerStyle(.segmented).disabled(editor.loading)
        .accessibilityHint("仅用于当前图片，默认模式可在设置中修改")
    }
}

struct ProtectionStatus: View {
    let editor: Editor
    var body: some View {
        if editor.failed {
            Button("处理失败，点此重试", systemImage: "arrow.clockwise") { editor.render() }
        } else {
            let verified = editor.canExport && editor.mode.isProtected
            Label(editor.status, systemImage: verified ? "checkmark.shield" : "info.circle")
                .foregroundStyle(verified ? Color.verified : Color.secondary)
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct BoxRows: View {
    let editor: Editor
    var body: some View {
        ForEach(Array(editor.boxes.enumerated()), id: \.element.id) { index, box in
            let highlighted = editor.hovered == box.id
            HStack(spacing: 6) {
                let title = "\(index + 1) · \(box.kind.label)"
                if editor.mode.isProtected {
                    Image(systemName: box.kind.symbol)
                        .foregroundStyle(Color.veil)
                        .frame(width: 26, height: 26)
                        .background(Color.veil.opacity(0.09), in: RoundedRectangle(cornerRadius: 7))
                        .accessibilityHidden(true)
                    Text(box.kind.label)
                        .font(.body.weight(.medium))
                        .accessibilityValue("已遮蔽")
                    Spacer(minLength: 0)
                    if editor.supplementary.contains(box.id) {
                        Text("补遮").font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    Button { editor.toggle(box.id) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: box.enabled ? "checkmark.circle.fill" : "circle")
                                .frame(width: 18).foregroundStyle(box.enabled ? Color.veil : .secondary)
                                .contentTransition(.identity)
                            Text(title)
                            Spacer(minLength: 0)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                        .accessibilityValue(box.enabled ? "已遮蔽" : "未遮蔽")
                    Menu {
                        Picker("样式", selection: Binding(get: { box.style }, set: { editor.changeStyle($0, for: box.id) })) {
                            StyleOptions()
                        }
                    } label: {
                        Image(systemName: box.style.symbol).frame(width: 24, height: 24)
                    }
                    #if os(macOS)
                    .menuStyle(.borderlessButton).fixedSize()
                    #endif
                    .help("更换样式 · " + box.style.rawValue)
                    .accessibilityLabel("打码样式")
                    .accessibilityValue(box.style.rawValue)
                }
                if box.kind != .manual, editor.mode.isProtected {
                    Image(systemName: "lock.fill").font(.caption).foregroundStyle(.secondary)
                }
                if box.kind == .manual {
                    Button("删除", systemImage: "trash", role: .destructive) { editor.remove(box.id) }
                        .labelStyle(.iconOnly).buttonStyle(.borderless)
                }
            }
            #if os(macOS)
            .padding(.horizontal, 6).padding(.vertical, 5)
            .background(Color.veil.opacity(highlighted ? 0.14 : 0), in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
            .onHover { inside in
                if inside { editor.hovered = box.id }
                else if editor.hovered == box.id { editor.hovered = nil }
            }
            .onDisappear { if editor.hovered == box.id { editor.hovered = nil } }
            #endif
        }
    }
}

struct StyleOptions: View {
    var mode = ProtectionMode.normal
    var body: some View {
        ForEach(MaskStyle.allCases.filter { !mode.isProtected || $0.supportsVerification }, id: \.self) { style in
            Label(style.rawValue, systemImage: style.symbol).tag(style)
        }
    }
}

private extension MaskStyle {
    var symbol: String {
        switch self {
        case .solidBar: "rectangle.fill"
        case .rounded: "capsule.fill"
        case .marker: "highlighter"
        case .emoji: "face.smiling"
        case .pixelate: "square.grid.3x3.fill"
        case .blur: "drop.halffull"
        case .hideText: "eraser.fill"
        }
    }
}

struct MaskPalette: View {
    @Binding var selection: BarColor

    var body: some View {
        HStack(spacing: 0) {
            ForEach(BarColor.allCases, id: \.self) { swatch in
                let (r, g, b) = swatch.components
                let selected = selection == swatch
                Button { selection = swatch } label: {
                    Circle()
                        .fill(Color(.sRGB, red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255))
                        .overlay(Circle().strokeBorder(.primary.opacity(0.18), lineWidth: 1))
                        .overlay {
                            if selected {
                                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(swatch == .white || swatch == .mint ? Color.black : Color.white)
                            }
                        }
                        .frame(width: 20, height: 20)
                        .padding(.horizontal, 4)
                    #if os(iOS)
                        .frame(minHeight: 44)
                    #else
                        .frame(height: 28)
                    #endif
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(swatch.rawValue)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .help(swatch.rawValue)
            }
        }
    }
}

struct MaskControls: View {
    let editor: Editor
    private var color: Binding<BarColor> { Binding(get: { editor.color }, set: { editor.changeColor($0) }) }
    private var picker: some View {
        Picker("打码样式", selection: Binding(get: { editor.style }, set: { editor.changeStyle($0) })) {
            StyleOptions(mode: editor.mode)
        }.labelsHidden().pickerStyle(.menu).fixedSize()
    }

    var body: some View {
        let showPalette = editor.style != .blur && editor.style != .pixelate || editor.boxes.contains { $0.style.supportsVerification || $0.style == .emoji }
        #if os(macOS)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("打码样式").font(.headline)
                    Spacer()
                    picker
                }
                if showPalette {
                    MaskPalette(selection: color)
                }
            }.disabled(editor.loading)
        #else
            HStack(spacing: 6) {
                picker
                if showPalette {
                    Spacer(minLength: 0)
                    ViewThatFits(in: .horizontal) {
                        MaskPalette(selection: color).fixedSize()
                        Picker("颜色", selection: color) {
                            ForEach(BarColor.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }.labelsHidden().pickerStyle(.menu)
                    }
                }
            }.disabled(editor.loading)
        #endif
    }
}

extension RedactionKind {
    var symbol: String {
        switch self {
        case .manual: "rectangle.dashed"
        case .custom: "text.magnifyingglass"
        case .builtin(.email): "envelope"
        case .builtin(.phoneCN), .builtin(.phoneIntl): "phone"
        case .builtin(.face): "face.smiling"
        case .builtin(.contact), .builtin(.idCardCN): "person.text.rectangle"
        case .builtin(.tracking): "shippingbox"
        case .builtin(.url), .builtin(.ipv4), .builtin(.ipv6), .builtin(.macAddress): "globe"
        case .builtin(.barcode): "barcode"
        case .builtin(.qrCode), .suspectedMatrix: "qrcode"
        case .builtin(.bankCard): "creditcard"
        case .builtin(.licensePlateCN): "car"
        default: "key"
        }
    }
}

struct SavedNotice: View {
    let editor: Editor
    var body: some View {
        if let message = editor.notice {
            Label(message, systemImage: "checkmark.circle.fill")
                .font(.body.weight(.medium)).foregroundStyle(Color.verified)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(.regularMaterial, in: Capsule())
                .allowsHitTesting(false)
                .task(id: message) {
                    try? await Task.sleep(for: .seconds(2))
                    if !Task.isCancelled, editor.notice == message { editor.notice = nil }
                }
        }
    }
}
