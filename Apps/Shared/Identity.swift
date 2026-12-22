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

    static let veil = adaptive(0x5148D9, 0xA9A5FF)
    static let paper = adaptive(0xFAFAFF, 0x181925)
    static let ink = adaptive(0x242641, 0xF3F3FD)
    static let detailInk = adaptive(0x586078, 0xB5B6CF)
    static let verified = adaptive(0x117455, 0x76E7C4)
}

struct Wordmark: View {
    var body: some View {
        HStack(spacing: 5) {
            Image("VeilMark").resizable().interpolation(.high).frame(width: 38, height: 38)
                .accessibilityHidden(true)
            Text("VeilShot").font(.system(size: 20, weight: .bold, design: .rounded)).tracking(-0.5)
                .foregroundStyle(Color.ink)
        }
    }
}

struct PaperCanvas: View {
    var welcome = false
    var body: some View {
        ZStack {
            Color.paper
            if welcome {
                RadialGradient(colors: [Color.veil.opacity(0.095), .clear], center: UnitPoint(x: 0.5, y: 0.36), startRadius: 0, endRadius: 320)
            }
            Canvas { context, size in
                var dots = Path()
                let spacing: CGFloat = 22
                for x in stride(from: size.width.truncatingRemainder(dividingBy: spacing) / 2, to: size.width, by: spacing) {
                    for y in stride(from: CGFloat(6), to: size.height, by: spacing) {
                        dots.addEllipse(in: CGRect(x: x, y: y, width: 1.6, height: 1.6))
                    }
                }
                context.fill(dots, with: .color(Color.detailInk.opacity(welcome ? 0.23 : 0.14)))
            }
            .mask {
                if welcome {
                    LinearGradient(colors: [.clear, .white, .white, .clear, .clear], startPoint: .top, endPoint: .bottom)
                } else { Color.white }
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct Welcome<Actions: View>: View {
    let editor: Editor
    let prefs: Preferences
    var targeted = false
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 8)
                    Image("Welcome").resizable().interpolation(.high).scaledToFit()
                        .frame(maxWidth: 332, maxHeight: max(132, min(224, proxy.size.height * 0.34)))
                        .accessibilityHidden(true)
                    VStack(spacing: 9) {
                        #if os(macOS)
                            Text(targeted ? "松手开始打码" : "拖入图片，自动打码")
                                .font(.system(size: 29, weight: .bold))
                        #else
                            Text("为图片打码").font(.largeTitle.bold())
                        #endif
                        Text("自动识别敏感信息，也可以手动框选").font(.body)
                            .foregroundStyle(Color.detailInk)
                    }.foregroundStyle(Color.ink).multilineTextAlignment(.center)
                    actions().padding(.top, 26)
                    Button { editor.loadExample(rules: prefs.rules, mode: prefs.mode) } label: {
                        HStack(spacing: 5) {
                            Text("试用示例图")
                            Image(systemName: "arrow.right").font(.caption.bold())
                        }.font(.callout.weight(.medium)).foregroundStyle(Color.veil)
                            .padding(.horizontal, 10).frame(minHeight: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain).padding(.top, 4)
                    Spacer(minLength: 12)
                    Label("图片只在本机处理", systemImage: "lock.fill")
                        .font(.footnote).foregroundStyle(Color.detailInk)
                }
                .padding(.horizontal, 22).padding(.vertical, 22)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background { PaperCanvas(welcome: true).ignoresSafeArea() }
        .overlay {
            if targeted {
                RoundedRectangle(cornerRadius: 20).strokeBorder(Color.veil, lineWidth: 2)
                    .background(Color.veil.opacity(0.06), in: RoundedRectangle(cornerRadius: 20))
                    .padding(12).allowsHitTesting(false)
            }
        }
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
                Image(systemName: "headphones").font(.system(size: 42)).foregroundStyle(Color.veil)
                    .frame(width: 82, height: 82).background(Color.veil.opacity(0.09), in: RoundedRectangle(cornerRadius: 16))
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
