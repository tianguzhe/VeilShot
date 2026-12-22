import RedactCore
import RedactRender
import SwiftUI

extension Color {
    private static func adaptive(_ light: Int, _ dark: Int) -> Color {
        func components(_ value: Int) -> (CGFloat, CGFloat, CGFloat) {
            (CGFloat(value >> 16) / 255, CGFloat(value >> 8 & 255) / 255, CGFloat(value & 255) / 255)
        }
        let day = components(light), night = components(dark)
        #if os(macOS)
            return Color(nsColor: NSColor(name: nil) { appearance in
                let (r, g, b) = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? night : day
                return NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
            })
        #else
            return Color(uiColor: UIColor { traits in
                let (r, g, b) = traits.userInterfaceStyle == .dark ? night : day
                return UIColor(red: r, green: g, blue: b, alpha: 1)
            })
        #endif
    }

    // Sampled from the mascot: violet body light, navy visor, mint eyes.
    static let brand = adaptive(0x5145DC, 0xA9A5FF)
    static let desk = adaptive(0xECECF7, 0x171729)
    static let sheet = adaptive(0xFFFFFF, 0x24243B)
    static let ink = adaptive(0x1D1C3F, 0xF3F3FD)
    static let detailInk = adaptive(0x5A5C7A, 0xB4B5D0)
    static let verified = adaptive(0x0F7657, 0x85FBE3)
    static let exposed = adaptive(0xC5323B, 0xFF8F86)
    static let field = adaptive(0xE4E3FD, 0x262450)
    static let visor = Color(red: 0x16 / 255, green: 0x16 / 255, blue: 0x34 / 255)
    static let eye = Color(red: 0xBD / 255, green: 1, blue: 0xF0 / 255)
}

/// The mosaic trailing off the mascot's visor. It scatters across empty screens and,
/// at full coverage, stands in for an image that has not been masked yet.
struct PixelField: View {
    var full = false
    var body: some View {
        Canvas { context, size in
            let side: CGFloat = 24
            let columns = Int(ceil(size.width / side)), rows = Int(ceil(size.height / side))
            for column in 0 ..< columns {
                for row in 0 ..< rows {
                    // A fixed hash keeps the pattern still while the window resizes.
                    var hash = UInt64(column) << 32 | UInt64(row)
                    hash = (hash ^ hash >> 30) &* 0xBF58_476D_1CE4_E5B9
                    hash = (hash ^ hash >> 27) &* 0x94D0_49BB_1331_11EB
                    hash ^= hash >> 31
                    let noise = Double(hash & 1023) / 1023
                    // Tiles thicken toward the bottom trailing corner.
                    let reach = (Double(column) / Double(columns) + Double(row) / Double(rows)) * 0.6
                    guard full || noise < (reach - 0.55) * 1.3 else { continue }
                    let tile = Path(CGRect(x: CGFloat(column) * side, y: CGFloat(row) * side, width: side, height: side))
                    context.fill(tile, with: .color(Color.brand.opacity(0.07 + Double(hash >> 20 & 3) * (full ? 0.09 : 0.06))))
                }
            }
        }
        .background(Color.field)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// The mascot's visor, glancing side to side while Vision reads the image.
struct ScanningVisor: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let tiles: [[Double]] = [[1, 0.7, 0.4], [0.8, 0.95, 0], [1, 0.6, 0.3], [0.7, 0.35, 0]]
    var body: some View {
        HStack(spacing: 0) {
            UnevenRoundedRectangle(topLeadingRadius: 22, bottomLeadingRadius: 22).fill(Color.visor)
                .frame(width: 112, height: 48)
                .overlay {
                    if reduceMotion { eyes } else {
                        eyes.phaseAnimator([-16.0, 16.0]) { view, x in view.offset(x: x) }
                            animation: { _ in .easeInOut(duration: 0.8).delay(0.25) }
                    }
                }
            VStack(spacing: 0) {
                ForEach(tiles.indices, id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach(0 ..< 3, id: \.self) { column in
                            Rectangle().fill(row == 1 && column == 1 ? Color.eye : Color(red: 0.43, green: 0.39, blue: 0.96))
                                .opacity(tiles[row][column]).frame(width: 12, height: 12)
                        }
                    }
                }
            }
        }.accessibilityHidden(true)
    }

    private var eyes: some View {
        HStack(spacing: 18) {
            Capsule().fill(Color.eye).frame(width: 11, height: 24)
            Capsule().fill(Color.eye).frame(width: 11, height: 24)
        }
    }
}

struct Wordmark: View {
    var body: some View {
        HStack(spacing: 8) {
            Image("VeilMark").resizable().interpolation(.high).frame(width: 30, height: 30)
                .accessibilityHidden(true)
            Text("VeilShot").font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.ink)
        }
    }
}

struct Card<Content: View>: View {
    var active = false
    @ViewBuilder let content: () -> Content
    var body: some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.sheet, in: RoundedRectangle(cornerRadius: 20))
            .overlay {
                RoundedRectangle(cornerRadius: 20)
                    .strokeBorder(Color.brand.opacity(active ? 1 : 0.16), lineWidth: active ? 3 : 1)
            }
    }
}

/// The mascot looking over the top of a card. It rises when an image is about to land.
struct PeekingCard<Content: View>: View {
    var active = false
    @ViewBuilder let content: () -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        VStack(spacing: -42) {
            Image("Ghost").resizable().interpolation(.high).scaledToFit().frame(height: 150)
                .offset(y: active && !reduceMotion ? -18 : 0)
                .animation(reduceMotion ? nil : .spring(duration: 0.35, bounce: 0.4), value: active)
                .accessibilityHidden(true)
            Card(active: active, content: content)
        }
    }
}

struct Welcome<Actions: View, Footer: View>: View {
    let editor: Editor
    let prefs: Preferences
    var targeted = false
    @ViewBuilder let actions: () -> Actions
    @ViewBuilder let footer: () -> Footer

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 12) {
                    PeekingCard(active: targeted) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(title).font(.system(.largeTitle, weight: .semibold))
                                .foregroundStyle(Color.ink)
                            Text("手机号、邮箱、证件和密钥会自动找出并遮住，漏掉的可以自己框选。图片只在本机处理。")
                                .font(.body).lineSpacing(3).foregroundStyle(Color.detailInk)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.top, 10)
                            actions().padding(.top, 28)
                            Button("用示例图试一下") { editor.loadExample(rules: prefs.rules, mode: prefs.mode) }
                                .buttonStyle(.plain).foregroundStyle(Color.brand)
                                .frame(minHeight: 44).contentShape(Rectangle())
                                .padding(.top, 6)
                        }
                        .padding(.horizontal, 30).padding(.top, 30).padding(.bottom, 16)
                    }
                    footer()
                }
                .frame(maxWidth: 520)
                .padding(20)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background { PixelField().ignoresSafeArea() }
    }

    private var title: String {
        #if os(macOS)
            targeted ? "松手，开始打码" : "把图片拖到这里"
        #else
            "选张图片打码"
        #endif
    }
}

/// Draw a fictitious order locally. It takes the same import and detection path as a photo.
private struct SampleOrder: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack {
                Text("订单详情").font(.system(size: 31, weight: .bold))
                Spacer()
                Text("已发货").foregroundStyle(Color.verified).font(.system(size: 19, weight: .medium))
            }
            Divider()
            HStack(spacing: 20) {
                Image(systemName: "headphones").font(.system(size: 42)).foregroundStyle(Color.brand)
                    .frame(width: 82, height: 82).background(Color.brand.opacity(0.09), in: RoundedRectangle(cornerRadius: 16))
                VStack(alignment: .leading, spacing: 8) {
                    Text("无线耳机").font(.system(size: 24, weight: .semibold))
                    Text("雾紫色   ×  1").font(.system(size: 19)).foregroundStyle(Color.detailInk)
                }
                Spacer()
                Text("¥ 399.00").font(.system(size: 25, weight: .semibold))
            }
            Divider()
            VStack(spacing: 43) {
                line("联系电话", "138 0013 8000")
                line("电子邮箱", "demo@example.org")
                line("快递单号", "SF1234567890123")
            }.padding(.vertical, 10)
            Divider()
            Text("示例订单 · 信息均为虚构").font(.system(size: 17)).foregroundStyle(Color.detailInk)
        }.padding(40).frame(width: 630).foregroundStyle(Color.ink).background(Color.white)
            .environment(\.colorScheme, .light)
    }

    private func line(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name + "：").frame(width: 116, alignment: .leading).foregroundStyle(Color.detailInk)
            Text(value).monospacedDigit()
            Spacer()
        }.font(.system(size: 23))
    }
}

extension Editor {
    func loadExample(rules: RuleSet, mode: ProtectionMode) {
        let renderer = ImageRenderer(content: SampleOrder())
        renderer.scale = 2
        do {
            guard let sample = renderer.cgImage else { throw ImageError.render }
            try load(ImageCodec.encode(sample), rules: rules, mode: mode)
        } catch { self.error = error.localizedDescription }
    }
}
