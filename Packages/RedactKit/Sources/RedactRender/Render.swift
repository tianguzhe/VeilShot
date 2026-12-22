import CoreImage
import CoreText
import ImageIO
import RedactCore
import UniformTypeIdentifiers

public enum ImageError: LocalizedError {
    case input, size, render, encode
    public var errorDescription: String? {
        switch self {
        case .input: "图片损坏或格式不支持，请选择 PNG、JPEG、HEIC 或 TIFF 图片。"
        case .size: "图片过大，请先缩小图片。"
        case .render: "打码失败，未输出图片。请尝试更小的图片。"
        case .encode: "图片编码失败。"
        }
    }
}

public enum ImageCodec {
    public static func decode(_ data: Data, maxEdge: Int? = nil) throws -> CGImage {
        guard data.count <= 100_000_000 else { throw ImageError.size }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = info[kCGImagePropertyPixelWidth] as? Int, let h = info[kCGImagePropertyPixelHeight] as? Int,
              w > 0, h > 0 else { throw ImageError.input }
        guard w <= 60000, h <= 60000, w * h <= (maxEdge == nil ? 48_000_000 : 150_000_000) else { throw ImageError.size }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceThumbnailMaxPixelSize: min(maxEdge ?? max(w, h), max(w, h)),
                                        kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { throw ImageError.input }
        return image
    }

    public static func encode(_ image: CGImage, type: UTType = .png) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { throw ImageError.encode }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw ImageError.encode }
        // ImageIO may add eXIf even to a fresh bitmap. Strip whole chunks, including CRC.
        if type == .png {
            var offset = 8
            while offset + 12 <= data.length {
                let bytes = data.bytes.assumingMemoryBound(to: UInt8.self)
                let length = (0 ..< 4).reduce(0) { $0 * 256 + Int(bytes[offset + $1]) }
                guard length <= data.length - offset - 12 else { throw ImageError.encode }
                if memcmp(bytes + offset + 4, "eXIf", 4) == 0 {
                    data.replaceBytes(in: NSRange(location: offset, length: length + 12), withBytes: nil, length: 0)
                } else {
                    offset += 12 + length
                }
            }
        }
        return data as Data
    }
}

public enum Renderer {
    private static let ci = CIContext(options: [.cacheIntermediates: false])
    private static func canvas(_ w: Int, _ h: Int) throws -> CGContext {
        guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { throw ImageError.render }
        return context
    }

    public static func render(_ image: CGImage, boxes: [RedactionBox], color: BarColor = .black) throws -> CGImage {
        let ctx = try canvas(image.width, image.height)
        let frame = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        ctx.draw(image, in: frame)
        ctx.setBlendMode(.copy)
        ctx.interpolationQuality = .none
        // Draw irreversible fills last so a weaker overlapping effect cannot reveal their pixels.
        var opaque: [CGRect] = []
        var stickers: [CGRect] = []
        for box in boxes where box.enabled {
            try Task.checkCancellation()
            let crop = box.rect.flippedUnit.applying(.init(scaleX: frame.width, y: frame.height)).integral.intersection(frame)
            guard !crop.isEmpty else { throw ImageError.render }
            let target = CGRect(x: crop.minX, y: frame.height - crop.maxY, width: crop.width, height: crop.height)
            if box.style.supportsVerification {
                paintEdges(target, in: ctx, style: box.style, color: color)
                opaque.append(target)
                continue
            }
            if box.style == .emoji {
                stickers.append(target)
                continue
            }
            guard let region = image.cropping(to: crop) else { throw ImageError.render }
            let shortSide = min(crop.width, crop.height)
            if box.style == .hideText {
                if let background = try background(region) {
                    ctx.setFillColor(background)
                    ctx.fill(target)
                } else {
                    opaque.append(target)
                }
            } else if box.style == .blur {
                let input = CIImage(cgImage: region)
                let blurred = input.clampedToExtent().applyingGaussianBlur(sigma: max(4, min(shortSide * 0.32, 80)))
                guard let result = ci.createCGImage(blurred, from: input.extent) else { throw ImageError.render }
                ctx.draw(result, in: target)
            } else {
                let cell = min(80, max(8, shortSide * (shortSide < 96 ? 0.32 : 0.16)))
                let w = max(1, Int((crop.width / cell).rounded())), h = max(1, Int((crop.height / cell).rounded()))
                let small = try canvas(w, h)
                small.interpolationQuality = .high
                small.draw(region, in: CGRect(x: 0, y: 0, width: w, height: h))
                guard let result = small.makeImage() else { throw ImageError.render }
                ctx.draw(result, in: target)
            }
        }
        for target in stickers {
            paintEdges(target, in: ctx, style: .rounded, color: color)
            ctx.fill(target)
            drawSticker(target, in: ctx)
        }
        // Even a same-color antialiased edge can introduce rounding errors
        // over an earlier fill. Paint every protected rectangle last.
        if !opaque.isEmpty {
            setFill(color, in: ctx)
            ctx.fill(opaque)
        }
        guard let result = ctx.makeImage() else { throw ImageError.render }
        return result
    }

    private static func setFill(_ color: BarColor, in ctx: CGContext) {
        let (r, g, b) = color.components
        ctx.setFillColor(red: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
    }

    private static func paintEdges(_ target: CGRect, in ctx: CGContext, style: MaskStyle, color: BarColor) {
        guard style != .solidBar else { return }
        setFill(color, in: ctx)
        let side = min(target.width, target.height)
        if style == .rounded {
            // Never extend towards adjacent labels on the same line.
            let radius = min(6, max(1, (side * 0.11).rounded()))
            let outer = target.insetBy(dx: 0, dy: -radius)
            ctx.addPath(CGPath(roundedRect: outer, cornerWidth: radius, cornerHeight: radius, transform: nil))
            ctx.fillPath()
        } else if style == .marker {
            drawMarkerEdges(target, in: ctx)
        }
    }

    private static func drawSticker(_ target: CGRect, in ctx: CGContext) {
        let side = min(target.width, target.height)
        if side >= 8 {
            ctx.saveGState()
            defer { ctx.restoreGState() }
            ctx.textPosition = .zero
            ctx.clip(to: target)
            ctx.setBlendMode(.normal)
            let font = CTFontCreateWithName("AppleColorEmoji" as CFString, side * 0.82, nil)
            let string = NSAttributedString(string: "🙈", attributes: [.init(kCTFontAttributeName as String): font])
            let line = CTLineCreateWithAttributedString(string)
            let bounds = CTLineGetImageBounds(line, ctx)
            let count = max(1, min(9, Int(target.width / (side * 1.2))))
            let step = target.width / CGFloat(count)
            for index in 0 ..< count {
                ctx.textPosition = CGPoint(x: target.minX + step * (CGFloat(index) + 0.5) - bounds.midX, y: target.midY - bounds.midY)
                CTLineDraw(line, ctx)
            }
        }
    }

    private static func drawMarkerEdges(_ rect: CGRect, in ctx: CGContext) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setBlendMode(.normal)
        let nib = min(5, min(rect.width, rect.height) * 0.13)
        // Sweep along the top and bottom, keeping the nib within the line width.
        for (offset, opacity) in [(0.0, 0.94), (0.65, 0.48), (1.0, 0.22)] as [(CGFloat, CGFloat)] {
            let y = rect.minY - nib * offset * 0.6
            let top = rect.maxY + nib * offset * 0.6
            let inset = nib * (1.4 - offset)
            ctx.setAlpha(opacity)
            ctx.move(to: CGPoint(x: rect.minX, y: y - nib * 0.7))
            ctx.addLine(to: CGPoint(x: rect.minX + inset, y: top + nib * 0.8))
            ctx.addCurve(to: CGPoint(x: rect.maxX, y: top + nib),
                         control1: CGPoint(x: rect.minX + rect.width * 0.22, y: top - nib * 0.3),
                         control2: CGPoint(x: rect.midX, y: top + nib * 1.3))
            ctx.addLine(to: CGPoint(x: rect.maxX - inset, y: y - nib * 0.25))
            ctx.addQuadCurve(to: CGPoint(x: rect.minX, y: y - nib * 0.7),
                             control: CGPoint(x: rect.midX, y: y - nib * 1.4))
            ctx.closePath()
            ctx.fillPath()
        }
    }

    private static func background(_ region: CGImage) throws -> CGColor? {
        let ctx = try canvas(32, 32)
        ctx.interpolationQuality = .none
        ctx.draw(region, in: CGRect(x: 0, y: 0, width: 32, height: 32))
        guard let bytes = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        var samples: [[Int]] = []
        for y in 0 ..< 32 {
            for x in 0 ..< 32 where x < 2 || y < 2 || x >= 30 || y >= 30 {
                let i = y * ctx.bytesPerRow + x * 4
                guard bytes[i + 3] == 255 else { return nil }
                samples.append([Int(bytes[i]), Int(bytes[i + 1]), Int(bytes[i + 2])])
            }
        }
        let median = (0 ..< 3).map { channel in samples.map { $0[channel] }.sorted()[samples.count / 2] }
        let near = samples.filter { rgb in (0 ..< 3).allSatisfy { abs(rgb[$0] - median[$0]) < 15 } }
        guard near.count * 10 >= samples.count * 8 else { return nil }
        return CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, components: median.map { CGFloat($0) / 255 } + [1])
    }
}
