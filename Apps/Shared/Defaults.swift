import RedactCore
import RedactRender
import SwiftUI

struct DefaultsSection: View {
    let prefs: Preferences
    #if os(macOS)
        private let columns = MaskStyle.allCases.count
    #else
        private let columns = 4
    #endif
    private var style: MaskStyle { prefs.mode.resolvedStyle(prefs.rules.style) }

    var body: some View {
        SettingsGroup(title: "新图片的打码方式") {
            MaskPreview(rules: prefs.rules, mode: prefs.mode)
                .listRowInsets(EdgeInsets())
            block("保护模式") {
                HStack(spacing: 8) {
                    ForEach(ProtectionMode.allCases, id: \.self) { mode in
                        ModeCard(mode: mode, selected: prefs.mode == mode) { prefs.mode = mode }
                    }
                }
            }
            block("样式", note: prefs.mode.isProtected ? "变淡的样式仅普通模式可用" : nil) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: columns), spacing: 6) {
                    ForEach(MaskStyle.allCases, id: \.self) { item in
                        StyleTile(style: item, color: prefs.rules.color, selected: style == item,
                                  available: prefs.mode.allows(item))
                        {
                            prefs.update { $0.style = item }
                        }
                    }
                }
            }
            #if os(macOS)
                SettingsRow(title: "颜色") { MaskPalette(selection: prefs.binding(\.color)) }
            #else
                // Seven full-size touch targets need the whole row.
                block("颜色") { MaskPalette(selection: prefs.binding(\.color)) }
            #endif
            SettingsToggle(title: "遮住命中内容所在的整行", isOn: prefs.binding(\.wholeLine))
        }
        #if CLOUD_RULES
            SettingsGroup(title: "同步", footer: "包括自定义关键词与正则。开启时优先使用已有云端规则，不同步图片或历史。") {
                SettingsToggle(title: "iCloud 同步规则", isOn: Binding(get: { prefs.syncing }, set: { prefs.setSync($0) }))
            }
        #endif
    }

    private func block(_ title: String, note: String? = nil, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                Spacer()
                if let note { Text(note).font(.callout).foregroundStyle(Color.detailInk) }
            }
            content()
        }.padding(.vertical, 6).settingsCell()
    }
}

/// Fictitious text at fixed positions, so the preview knows where its mask belongs.
private struct SampleLines: View {
    static let size = CGSize(width: 340, height: 104)
    static let line = CGRect(x: 24, y: 22, width: 250, height: 26)
    static let value = CGRect(x: 112, y: 22, width: 162, height: 26)

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.white
            text("联系电话", x: Self.line.minX, y: Self.line.minY, color: .detailInk)
            text("138 0013 8000", x: Self.value.minX + 6, y: Self.value.minY, color: .ink)
                .fontWeight(.semibold).monospacedDigit()
            text("备注", x: Self.line.minX, y: 58, color: .detailInk)
            text("放在门口就行", x: Self.value.minX + 6, y: 58, color: .ink)
        }
        .font(.system(size: 18)).frame(width: Self.size.width, height: Self.size.height)
        .environment(\.colorScheme, .light)
    }

    private func text(_ string: String, x: CGFloat, y: CGFloat, color: Color) -> some View {
        Text(verbatim: string).foregroundStyle(color).frame(height: Self.line.height).offset(x: x, y: y)
    }
}

/// The sample, masked by the same renderer as a real export.
private struct MaskPreview: View {
    let rules: RuleSet
    let mode: ProtectionMode

    private static let source: CGImage? = {
        let renderer = ImageRenderer(content: SampleLines())
        renderer.scale = 3
        return renderer.cgImage
    }()

    private var masked: CGImage? {
        guard let source = Self.source else { return nil }
        func unit(_ rect: CGRect) -> CGRect {
            rect.applying(.init(scaleX: 1 / SampleLines.size.width, y: 1 / SampleLines.size.height)).flippedUnit
        }
        var box = RedactionBox(unit(rules.wholeLine ? SampleLines.line : SampleLines.value), kind: .builtin(.phoneCN), style: rules.style)
        box.textLine = unit(SampleLines.line)
        return try? Renderer.render(source, boxes: mode.masks(for: [box], width: source.width, height: source.height), color: rules.color)
    }

    var body: some View {
        ZStack {
            PixelField(full: true)
            if let masked {
                Image(decorative: masked, scale: 3).resizable().scaledToFit()
                    .frame(maxWidth: SampleLines.size.width)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .shadow(color: Color.visor.opacity(0.22), radius: 10, y: 4)
                    .padding(.horizontal, 20)
            }
        }
        .frame(maxWidth: .infinity).frame(height: 168).clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("打码效果预览")
        .accessibilityValue("\(mode.title)模式，\(mode.resolvedStyle(rules.style).rawValue)，\(rules.color.rawValue)")
    }
}

private struct ModeCard: View {
    let mode: ProtectionMode
    let selected: Bool
    let action: () -> Void

    private var symbol: String {
        switch mode {
        case .normal: "hand.tap"
        case .secure: "checkmark.shield"
        case .extreme: "lock.shield"
        }
    }

    private var summary: String {
        switch mode {
        case .normal: "可取消任意一处，不复检"
        case .secure: "锁定遮罩，导出前复检"
        case .extreme: "遮住整行，导出前复检"
        }
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: symbol).font(.title3).foregroundStyle(selected ? Color.brand : Color.detailInk)
                    .frame(height: 24)
                Text(mode.title).fontWeight(.semibold).foregroundStyle(Color.ink)
                Text(summary).font(.caption).foregroundStyle(Color.detailInk)
                    .multilineTextAlignment(.leading).lineLimit(3)
            }
            .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .selectable(selected, radius: 12)
        }
        .buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct StyleTile: View {
    let style: MaskStyle
    let color: BarColor
    let selected: Bool
    let available: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                StyleSample(style: style, color: color.fill).scaleEffect(1.25).frame(height: 22)
                Text(style.rawValue).font(.caption).lineLimit(1).foregroundStyle(Color.ink)
            }
            .padding(.vertical, 9).frame(maxWidth: .infinity)
            .selectable(selected, radius: 10)
            .opacity(available ? 1 : 0.35)
        }
        .buttonStyle(.plain).disabled(!available).accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private extension View {
    func selectable(_ selected: Bool, radius: CGFloat) -> some View {
        background(selected ? Color.brand.opacity(0.1) : Color.ink.opacity(0.035), in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(selected ? Color.brand : .clear, lineWidth: 1.5))
            .contentShape(Rectangle())
    }
}
