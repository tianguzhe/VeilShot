import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Regenerate the launch icons and the shared illustrations with swift Scripts/Icons.swift.
func rgb(_ value: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(value >> 16) / 255, green: CGFloat(value >> 8 & 255) / 255, blue: CGFloat(value & 255) / 255, alpha: alpha)
}

struct Art {
    let c: CGContext
    init(width: Int, height: Int, scale: CGFloat, alpha: Bool = true) {
        c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: alpha ? CGImageAlphaInfo.premultipliedLast.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue)!
        c.translateBy(x: 0, y: CGFloat(height))
        c.scaleBy(x: scale, y: -scale)
    }

    func layer(_ body: () -> Void) {
        c.saveGState()
        body()
        c.restoreGState()
    }

    func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ radius: CGFloat) -> CGPath {
        CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: radius, cornerHeight: radius, transform: nil)
    }

    func shadow(_ blur: CGFloat, _ dy: CGFloat, alpha: CGFloat = 0.22) {
        c.setShadow(offset: CGSize(width: 0, height: -dy * abs(c.ctm.d)), blur: blur * abs(c.ctm.d), color: rgb(0x15144A, alpha))
    }

    func fill(_ path: CGPath, _ value: Int, _ alpha: CGFloat = 1) {
        c.addPath(path); c.setFillColor(rgb(value, alpha)); c.fillPath()
    }

    func gradient(_ path: CGPath, _ stops: [Int], diagonal: CGFloat = 0) {
        layer {
            let b = path.boundingBox
            c.addPath(path); c.clip()
            let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: stops.map { rgb($0) } as CFArray, locations: nil)!
            c.drawLinearGradient(gradient, start: CGPoint(x: b.minX, y: b.minY), end: CGPoint(x: b.minX + b.width * diagonal, y: b.maxY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
    }

    private var silhouette: CGPath {
        let g = CGMutablePath()
        g.move(to: .init(x: 192, y: 760))
        g.addLine(to: .init(x: 199, y: 467))
        g.addCurve(to: .init(x: 512, y: 144), control1: .init(x: 202, y: 268), control2: .init(x: 334, y: 144))
        g.addCurve(to: .init(x: 825, y: 467), control1: .init(x: 690, y: 144), control2: .init(x: 822, y: 268))
        g.addLine(to: .init(x: 832, y: 760))
        g.addCurve(to: .init(x: 727, y: 824), control1: .init(x: 834, y: 833), control2: .init(x: 789, y: 868))
        g.addCurve(to: .init(x: 584, y: 831), control1: .init(x: 660, y: 775), control2: .init(x: 644, y: 775))
        g.addCurve(to: .init(x: 440, y: 831), control1: .init(x: 532, y: 880), control2: .init(x: 492, y: 880))
        g.addCurve(to: .init(x: 297, y: 824), control1: .init(x: 380, y: 775), control2: .init(x: 364, y: 775))
        g.addCurve(to: .init(x: 192, y: 760), control1: .init(x: 235, y: 868), control2: .init(x: 190, y: 833))
        g.closeSubpath()
        return g
    }

    func menuMark() {
        c.translateBy(x: -126, y: -126)
        fill(silhouette, 0)
        c.setBlendMode(.clear)
        fill(box(154, 357, 730, 240, 112), 0)
        c.setBlendMode(.normal)
        for x: CGFloat in [370, 550] { fill(box(x, 405, 94, 144, 47), 0) }
    }

    func ghost() {
        let g = silhouette
        layer { shadow(34, 30, alpha: 0.35); fill(g, 0xAFAFFA) }
        gradient(g, [0xFFFFFF, 0xFAFBFF, 0xD1D9FF], diagonal: 0.18)
        layer {
            c.addPath(g); c.clip()
            c.setStrokeColor(rgb(0xFFFFFF, 0.74)); c.setLineWidth(16); c.addPath(g); c.strokePath()
        }
        let visor = box(159, 372, 706, 234, 104)
        layer { shadow(14, 11); fill(visor, 0x211E50) }
        gradient(visor, [0x333267, 0x161634, 0x10102B])
        for x: CGFloat in [392, 564] {
            gradient(box(x, 423, 68, 132, 34), [0xFFFFFF, 0xBDFFF0])
        }
        let tiles = [0x8788FF, 0xACAAFF, 0x736EFF, 0x5045DC, 0x4841BF, 0x91F4DC, 0x8CA4FF, 0x635DEF, 0x454898, 0x6A6DF1, 0xA8AEFF, 0x635BD7]
        for (i, t) in tiles.enumerated() {
            let row = i / 3
            fill(box(700 + CGFloat(i % 3) * 59, 372 + CGFloat(row) * 58.5, 60, 59, 2), t)
        }
        fill(box(888, 431, 52, 52, 6), 0x85FBE3)
    }

    func save(_ url: URL) {
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, c.makeImage()!, nil)
        precondition(CGImageDestinationFinalize(dest))
    }

    func welcome() {
        layer {
            c.translateBy(x: 106, y: -21); c.rotate(by: 0.105); c.scaleBy(x: 0.21, y: 0.21)
            ghost()
        }
        layer {
            c.translateBy(x: 65, y: 126); c.rotate(by: -0.07)
            let paper = box(0, 0, 250, 115, 18)
            layer { shadow(16, 12, alpha: 0.19); fill(paper, 0xC1C8EE) }
            gradient(paper, [0xFFFFFF, 0xF4F6FF])
            c.addPath(paper); c.setLineWidth(1.3); c.setStrokeColor(rgb(0xCDD3F4)); c.strokePath()
            let portrait = box(15, 16, 78, 83, 11)
            gradient(portrait, [0xA9CDFE, 0xEAEDFD])
            layer {
                c.addPath(portrait); c.clip()
                fill(box(32, 29, 28, 28, 14), 0xFFF9C3)
                for (x, y, t) in [(78, 53, 0x777CEE), (28, 62, 0x4440AC)] {
                    layer {
                        c.translateBy(x: CGFloat(x), y: CGFloat(y)); c.rotate(by: .pi / 4)
                        fill(box(0, 0, 92, 92, 10), t)
                    }
                }
            }
            fill(box(111, 23, 73, 9, 4.5), 0x2B3061)
            fill(box(111, 79, 100, 7, 3.5), 0xCBCFE6)
            for (row, values) in [[2, 1, 3, 2, 4, 5, 1, 3, 4, 1, 3, 2], [3, 5, 2, 4, 1, 3, 2, 1, 5, 2, 4, 1]].enumerated() {
                for (col, v) in values.enumerated() {
                    fill(box(CGFloat(111 + col * 10), CGFloat(45 + row * 10), 10.3, 10.3, 0), [0, 0x5945DF, 0x8791FF, 0x393BBB, 0xADB8FF, 0x7563F8][v])
                }
            }
            let selection = box(106, 40, 130, 30, 2)
            c.setStrokeColor(rgb(0x5945DF)); c.setLineWidth(1.6); c.addPath(selection); c.strokePath()
            for x: CGFloat in [106, 236] {
                for y: CGFloat in [40, 70] {
                    let knob = box(x - 3, y - 3, 6, 6, 1)
                    fill(knob, 0xFFFFFF); c.addPath(knob); c.strokePath()
                }
            }
        }
        for (x, y, r, t) in [(90, 83, 14, 0x8278FF), (315, 53, 10, 0x8F86F5), (53, 185, 6, 0x8D97ED), (327, 213, 9, 0x42CCA9)] {
            layer {
                c.translateBy(x: CGFloat(x), y: CGFloat(y))
                c.scaleBy(x: CGFloat(r), y: CGFloat(r))
                let star = CGMutablePath()
                star.move(to: .init(x: 0, y: -1))
                for p in [CGPoint(x: 1, y: 0), CGPoint(x: 0, y: 1), CGPoint(x: -1, y: 0), CGPoint(x: 0, y: -1)] { star.addQuadCurve(to: p, control: .zero) }
                fill(star, t)
            }
        }
        layer {
            c.translateBy(x: 280, y: 172); c.rotate(by: -0.13)
            let cursor = CGMutablePath()
            cursor.addLines(between: [.zero, .init(x: 8, y: 39), .init(x: 16, y: 28), .init(x: 25, y: 45), .init(x: 33, y: 41), .init(x: 24, y: 24), .init(x: 38, y: 23)])
            cursor.closeSubpath()
            c.setLineJoin(.round); c.setLineWidth(5); c.setStrokeColor(rgb(0xFFFFFF))
            layer { shadow(4, 3); c.addPath(cursor); c.strokePath() }
            fill(cursor, 0x171735)
        }
    }
}

func makeIcon(_ size: Int, mac: Bool, at url: URL) {
    let art = Art(width: size, height: size, scale: CGFloat(size) / 1024, alpha: mac)
    let c = art.c
    if mac {
        c.translateBy(x: 100, y: 100); c.scaleBy(x: 0.805, y: 0.805)
        let shape = art.box(0, 0, 1024, 1024, 230)
        art.layer { art.shadow(30, 15); art.fill(shape, 0x292848) }
        c.addPath(shape); c.clip()
    }
    art.gradient(art.box(0, 0, 1024, 1024, 0), [0xA7ACFF, 0x7665FC, 0x4F3EDA, 0x26248A], diagonal: 0.4)
    art.ghost()
    art.save(url)
}

let shared = URL(fileURLWithPath: "Apps/Shared/Identity.xcassets")
try FileManager.default.createDirectory(at: shared, withIntermediateDirectories: true)
let metadata = ["author": "xcode", "version": 1] as [String: Any]
try JSONSerialization.data(withJSONObject: ["info": metadata]).write(to: shared.appendingPathComponent("Contents.json"))
for name in ["Welcome", "VeilMark"] {
    let dir = shared.appendingPathComponent(name + ".imageset")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let file = dir.appendingPathComponent(name + ".png")
    if name == "Welcome" {
        let art = Art(width: 1200, height: 810, scale: 3)
        art.welcome()
        art.save(file)
    } else { makeIcon(256, mac: true, at: file) }
    let info: [String: Any] = ["info": metadata, "images": [["idiom": "universal", "filename": file.lastPathComponent, "scale": "1x"]]]
    try JSONSerialization.data(withJSONObject: info, options: [.prettyPrinted, .sortedKeys]).write(to: dir.appendingPathComponent("Contents.json"))
}

let menu = URL(fileURLWithPath: "Apps/VeilShotMac/Assets.xcassets/MenuMark.imageset")
try FileManager.default.createDirectory(at: menu, withIntermediateDirectories: true)
var menuImages: [[String: String]] = []
for scale in [1, 2] {
    let art = Art(width: 18 * scale, height: 18 * scale, scale: CGFloat(18 * scale) / 772)
    art.menuMark()
    let name = "Menu-\(scale).png"
    art.save(menu.appendingPathComponent(name))
    menuImages.append(["filename": name, "scale": "\(scale)x", "idiom": "mac"])
}

let menuInfo: [String: Any] = ["info": metadata, "images": menuImages, "properties": ["template-rendering-intent": "template"]]
try JSONSerialization.data(withJSONObject: menuInfo, options: [.prettyPrinted, .sortedKeys]).write(to: menu.appendingPathComponent("Contents.json"))

for mac in [true, false] {
    let root = URL(fileURLWithPath: mac ? "Apps/VeilShotMac/Assets.xcassets" : "Apps/VeilShotIOS/Assets.xcassets")
    let folder = root.appendingPathComponent("AppIcon.appiconset")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let info: [String: Any] = ["version": 1, "author": "xcode"]
    var images: [[String: String]] = []
    for size in mac ? [16, 32, 128, 256, 512] : [1024] {
        for scale in mac ? [1, 2] : [1] {
            let name = "Veil-\(size)-\(scale).png"
            makeIcon(size * scale, mac: mac, at: folder.appendingPathComponent(name))
            var item = ["size": "\(size)x\(size)", "idiom": mac ? "mac" : "universal", "filename": name]
            if mac { item["scale"] = "\(scale)x" } else { item["platform"] = "ios" }
            images.append(item)
        }
    }
    try JSONSerialization.data(withJSONObject: ["info": info]).write(to: root.appendingPathComponent("Contents.json"))
    try JSONSerialization.data(withJSONObject: ["info": info, "images": images], options: [.prettyPrinted, .sortedKeys]).write(to: folder.appendingPathComponent("Contents.json"))
}
