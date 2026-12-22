import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Regenerate both catalogs with swift Scripts/Icons.swift.
func makeIcon(_ size: Int, mac: Bool, at url: URL) {
    let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: mac ? CGImageAlphaInfo.premultipliedLast.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue)!
    let scale = CGFloat(size) / 1024
    context.scaleBy(x: scale, y: scale)
    if mac {
        context.translateBy(x: 100, y: 100)
        context.scaleBy(x: 0.805, y: 0.805)
        let shape = CGPath(roundedRect: CGRect(x: 0, y: 0, width: 1024, height: 1024), cornerWidth: 230, cornerHeight: 230, transform: nil)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -15), blur: 30, color: CGColor(gray: 0, alpha: 0.25))
        context.addPath(shape)
        context.fillPath()
        context.restoreGState()
        context.addPath(shape)
        context.clip()
    }
    let colors = [CGColor(red: 0.10, green: 0.45, blue: 0.46, alpha: 1),
                  CGColor(red: 0.025, green: 0.17, blue: 0.24, alpha: 1),
                  CGColor(red: 0.012, green: 0.075, blue: 0.15, alpha: 1)]
    let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: nil)!
    context.drawLinearGradient(gradient, start: CGPoint(x: 230, y: 1024), end: CGPoint(x: 800, y: 0), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    context.translateBy(x: 512, y: 512)
    context.setStrokeColor(CGColor(gray: 1, alpha: 0.98))
    context.setLineCap(.round)
    context.setLineWidth(56)
    for _ in 0 ..< 4 {
        context.move(to: CGPoint(x: 154, y: 294))
        context.addLine(to: CGPoint(x: 214, y: 294))
        context.addArc(center: CGPoint(x: 214, y: 214), radius: 80, startAngle: .pi / 2, endAngle: 0, clockwise: true)
        context.addLine(to: CGPoint(x: 294, y: 154))
        context.strokePath()
        context.rotate(by: .pi / 2)
    }
    context.addPath(CGPath(roundedRect: CGRect(x: -288, y: -108, width: 576, height: 216), cornerWidth: 28, cornerHeight: 28, transform: nil))
    context.clip()
    let squares = [[1, 5, 3, 2, 4, 1, 3, 4], [4, 2, 1, 5, 3, 2, 5, 1], [2, 3, 5, 1, 2, 4, 1, 3]]
    for (y, row) in squares.enumerated() {
        for (x, value) in row.enumerated() {
            let tone = CGFloat(value) / 5
            context.setFillColor(CGColor(red: tone * 0.43, green: 0.46 + tone * 0.54, blue: 0.46 + tone * 0.39, alpha: 1))
            context.fill(CGRect(x: x * 72 - 288, y: y * 72 - 108, width: 73, height: 73))
        }
    }
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, context.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(dest))
}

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
