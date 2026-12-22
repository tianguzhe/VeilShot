import RedactCore
import RedactRender
import SwiftUI

/// Slides the mosaic down and off the image once every mask is in place.
private struct Uncover: ViewModifier {
    let progress: CGFloat
    func body(content: Content) -> some View {
        content.mask { Rectangle().scaleEffect(y: progress, anchor: .bottom) }
    }
}

struct PreviewCanvas: View {
    @Bindable var editor: Editor
    @State private var drag: CGRect?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
                                    Rectangle().fill(Color.brand.opacity(highlighted ? 0.22 : 0))
                                        .stroke(highlighted ? Color.brand : (box.enabled ? Color.clear : Color.exposed), style: StrokeStyle(lineWidth: highlighted ? 2.5 : 1.5, dash: box.enabled ? [] : [4, 3]))
                                        .frame(width: rect.width, height: rect.height).offset(x: rect.minX, y: rect.minY)
                                }
                                if let drag {
                                    Rectangle().fill(Color.brand.opacity(0.25)).border(Color.brand, width: 2)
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
                    .shadow(color: .black.opacity(0.16), radius: 3, y: 1)
                    .allowsHitTesting(!editor.loading)
            }
            if editor.loading {
                PixelField(full: true)
                    .aspectRatio(editor.source.map { CGFloat($0.width) / CGFloat($0.height) } ?? 4 / 3, contentMode: .fit)
                    .overlay {
                        VStack(spacing: 14) {
                            ScanningVisor()
                            Text("正在查找敏感信息").font(.headline).foregroundStyle(Color.ink)
                        }
                    }
                    .transition(reduceMotion ? .opacity : .asymmetric(
                        insertion: .identity,
                        removal: .modifier(active: Uncover(progress: 0), identity: Uncover(progress: 1))
                    ))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.easeInOut(duration: 0.45), value: editor.loading)
    }

    private func rectangle(_ value: DragGesture.Value, _ size: CGSize) -> CGRect {
        CGRect(origin: value.startLocation, size: value.translation).standardized.intersection(CGRect(origin: .zero, size: size))
    }
}

extension ProtectionMode {
    func allows(_ style: MaskStyle) -> Bool { resolvedStyle(style) == style }

    var hint: String {
        switch self {
        case .normal: "点击遮罩可取消或恢复，拖动可新增。"
        case .secure: "自动识别的遮罩已锁定。要取消某一处，请切换到普通模式。"
        case .extreme: "敏感信息所在的整行文字都会遮住。"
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
            Button("处理失败，重试", systemImage: "arrow.clockwise") { editor.render() }
        } else {
            let verified = editor.canExport && editor.mode.isProtected
            Label(editor.status, systemImage: verified ? "checkmark.shield.fill" : "info.circle")
                .foregroundStyle(verified ? Color.verified : Color.detailInk)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// One detected or hand-drawn mask, with the controls its protection mode allows.
struct FindingRow: View {
    let editor: Editor
    let box: RedactionBox
    var body: some View {
        HStack(spacing: 8) {
            if editor.mode.isProtected {
                Image(systemName: box.kind.symbol).foregroundStyle(Color.brand).frame(width: 20)
                    .accessibilityHidden(true)
                Text(box.kind.label).lineLimit(1).help(box.kind.label)
                    .accessibilityValue("已遮蔽")
                Spacer(minLength: 0)
                if editor.supplementary.contains(box.id) {
                    Text("补遮").font(.caption).foregroundStyle(Color.detailInk)
                }
            } else {
                Button { editor.toggle(box.id) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: box.enabled ? "checkmark.square.fill" : "square.dashed")
                            .frame(width: 20).foregroundStyle(box.enabled ? Color.brand : Color.exposed)
                            .contentTransition(.identity)
                        Text(box.kind.label).lineLimit(1)
                            .foregroundStyle(box.enabled ? Color.ink : Color.exposed)
                        Spacer(minLength: 0)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).help(box.kind.label)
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
                .help("只改这一处的样式，当前为" + box.style.rawValue)
                .accessibilityLabel("打码样式")
                .accessibilityValue(box.style.rawValue)
            }
            if box.kind == .manual {
                Button("删除", systemImage: "trash", role: .destructive) { editor.remove(box.id) }
                    .labelStyle(.iconOnly).buttonStyle(.borderless).help("删除这个框")
            }
        }
    }
}

struct StyleOptions: View {
    var body: some View {
        ForEach(MaskStyle.allCases, id: \.self) { style in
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

extension BarColor {
    var fill: Color {
        let (r, g, b) = components
        return Color(.sRGB, red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255)
    }
}

struct MaskPalette: View {
    @Binding var selection: BarColor

    var body: some View {
        HStack(spacing: 0) {
            ForEach(BarColor.allCases, id: \.self) { swatch in
                let selected = selection == swatch
                Button { selection = swatch } label: {
                    Circle().fill(swatch.fill)
                        .overlay(Circle().strokeBorder(Color.ink.opacity(0.25), lineWidth: 1))
                        .padding(3)
                        .overlay(Circle().strokeBorder(selected ? Color.brand : .clear, lineWidth: 2))
                        .frame(width: 24, height: 24)
                    #if os(iOS)
                        .frame(minWidth: 38, maxWidth: .infinity, minHeight: 44)
                    #else
                        .frame(width: 27, height: 30)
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

/// A thumbnail of what the style does to a line of text.
struct StyleSample: View {
    let style: MaskStyle
    let color: Color
    var body: some View {
        ZStack {
            switch style {
            case .solidBar: Rectangle().fill(color)
            case .rounded: RoundedRectangle(cornerRadius: 5).fill(color)
            case .marker:
                Path { path in
                    path.move(to: CGPoint(x: 5, y: 4))
                    path.addLine(to: CGPoint(x: 22, y: 1.5))
                    path.addLine(to: CGPoint(x: 1, y: 9))
                    path.addLine(to: CGPoint(x: 19, y: 7.5))
                    path.addLine(to: CGPoint(x: 4, y: 14))
                    path.addLine(to: CGPoint(x: 24, y: 13))
                }.stroke(color, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            case .emoji: Text(verbatim: "🙈").font(.system(size: 14))
            case .pixelate:
                Canvas { context, size in
                    let side = size.height / 3
                    for column in 0 ..< Int(ceil(size.width / side)) {
                        for row in 0 ..< 3 {
                            let shade = [0.2, 0.55, 0.35, 0.75][(column * 3 + row * 5 + column * row) % 4]
                            context.fill(Path(CGRect(x: CGFloat(column) * side, y: CGFloat(row) * side, width: side, height: side)), with: .color(Color.ink.opacity(shade)))
                        }
                    }
                }
            case .blur: Text(verbatim: "138").font(.system(size: 12, weight: .bold)).fixedSize().foregroundStyle(Color.ink).blur(radius: 2.2)
            case .hideText: Rectangle().strokeBorder(Color.detailInk, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
            }
        }
        .frame(width: 24, height: 15)
        .overlay {
            // A white bar would vanish on the sheet without an outline.
            if style == .solidBar { Rectangle().strokeBorder(Color.ink.opacity(0.25), lineWidth: 1) }
            if style == .rounded { RoundedRectangle(cornerRadius: 5).strokeBorder(Color.ink.opacity(0.25), lineWidth: 1) }
        }
    }
}

struct StylePicker: View {
    let editor: Editor
    var body: some View {
        HStack(spacing: 0) {
            ForEach(MaskStyle.allCases, id: \.self) { style in
                let selected = editor.style == style
                let available = editor.mode.allows(style)
                Button { editor.changeStyle(style) } label: {
                    StyleSample(style: style, color: editor.color.fill)
                    #if os(iOS)
                        .frame(minWidth: 38, maxWidth: .infinity, minHeight: 44)
                    #else
                        .frame(width: 36, height: 30)
                    #endif
                        .background(selected ? Color.brand.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 7))
                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(selected ? Color.brand : .clear, lineWidth: 1.5))
                        .opacity(available ? 1 : 0.28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(!available)
                .accessibilityLabel(style.rawValue)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .help(available ? style.rawValue : style.rawValue + "（仅普通模式可用）")
            }
        }
        .disabled(editor.loading)
    }
}

struct MaskColorPicker: View {
    let editor: Editor
    var body: some View {
        let used = editor.style != .blur && editor.style != .pixelate || editor.boxes.contains { $0.style.supportsVerification || $0.style == .emoji }
        MaskPalette(selection: Binding(get: { editor.color }, set: { editor.changeColor($0) }))
            .disabled(editor.loading || !used)
            .opacity(used ? 1 : 0.3)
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
                .background(Color.sheet, in: RoundedRectangle(cornerRadius: 10))
                .shadow(color: .black.opacity(0.2), radius: 8, y: 2)
                .allowsHitTesting(false)
                .task(id: message) {
                    try? await Task.sleep(for: .seconds(2))
                    if !Task.isCancelled, editor.notice == message { editor.notice = nil }
                }
        }
    }
}
