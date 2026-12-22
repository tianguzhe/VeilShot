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
                try paintEdges(target, of: image, in: ctx, style: box.style, color: color)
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
            try paintEdges(target, of: image, in: ctx, style: .rounded, color: color)
            ctx.fill(target)
            drawSticker(target, in: ctx)
        }
        // Even a same-color antialiased edge can introduce rounding errors
        // over an earlier fill. Paint every protected rectangle last.
        if !opaque.isEmpty {
            setColor(color, in: ctx)
            ctx.fill(opaque)
        }
        guard let result = ctx.makeImage() else { throw ImageError.render }
        return result
    }

    private static func setColor(_ color: BarColor, in ctx: CGContext) {
        let (r, g, b) = color.components
        ctx.setFillColor(red: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
        ctx.setStrokeColor(red: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
    }

    private static func paintEdges(_ target: CGRect, of image: CGImage, in ctx: CGContext, style: MaskStyle, color: BarColor) throws {
        guard style != .solidBar else { return }
        setColor(color, in: ctx)
        let side = min(target.width, target.height)
        if style == .rounded {
            // Never extend towards adjacent labels on the same line.
            let radius = min(6, max(1, (side * 0.11).rounded()))
            let outer = target.insetBy(dx: 0, dy: -radius)
            ctx.addPath(CGPath(roundedRect: outer, cornerWidth: radius, cornerHeight: radius, transform: nil))
            ctx.fillPath()
        } else if style == .marker {
            try drawMarkerEdges(target, of: image, in: ctx)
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

    /// Scribble back and forth past the mask, the way a person strikes out a line.
    /// The caller still fills the exact mask afterwards, so nothing here affects verification.
    private static func drawMarkerEdges(_ rect: CGRect, of image: CGImage, in ctx: CGContext) throws {
        let side = min(rect.width, rect.height)
        // Overshoot only blank background. A label or another line next to the mask stays readable.
        let rise = min(24, side * 0.17), reach = min(72, side * 0.5)
        let up = try blankDepth(beside: rect, .maxYEdge, limit: rise, in: image)
        let down = try blankDepth(beside: rect, .minYEdge, limit: rise, in: image)
        let tall = CGRect(x: rect.minX, y: rect.minY - down, width: rect.width, height: rect.height + up + down)
        let left = try blankDepth(beside: tall, .minXEdge, limit: reach, in: image)
        let right = try blankDepth(beside: tall, .maxXEdge, limit: reach, in: image)
        let outer = CGRect(x: tall.minX - left, y: tall.minY, width: tall.width + left + right, height: tall.height)
        guard outer != rect else { return }

        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setBlendMode(.normal)
        ctx.clip(to: outer)
        let passes = rect.width > rect.height * 1.5 ? 3 : 5
        let nib = outer.height / CGFloat(passes) * 1.3
        let step = (outer.height - nib) / CGFloat(passes - 1)
        let tilt = min(step * 0.3, outer.width * 0.04)
        // How far each end falls short of the full overshoot.
        let shortfall: [(left: CGFloat, right: CGFloat)] = [(0.3, 0), (0, 0.55), (0.6, 0.15), (0.1, 0.45), (0.45, 0)]
        let path = CGMutablePath()
        for pass in 0 ..< passes {
            let y = outer.maxY - nib / 2 - step * CGFloat(pass)
            let start = CGPoint(x: outer.minX + nib / 2 + left * shortfall[pass].left, y: max(outer.minY + nib / 2, y - tilt))
            let end = CGPoint(x: outer.maxX - nib / 2 - right * shortfall[pass].right, y: min(outer.maxY - nib / 2, y + tilt))
            let bow = CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2 + tilt * (pass.isMultiple(of: 2) ? 0.8 : -0.8))
            let forward = pass.isMultiple(of: 2)
            if pass == 0 { path.move(to: start) } else { path.addLine(to: forward ? start : end) }
            path.addQuadCurve(to: forward ? end : start, control: bow)
        }
        ctx.addPath(path)
        ctx.setLineWidth(nib)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.strokePath()
    }

    /// Pixels of plain background directly outside one edge of a rectangle, up to a limit.
    /// Edges are named in drawing coordinates, where y grows upward.
    private static func blankDepth(beside rect: CGRect, _ edge: CGRectEdge, limit: CGFloat, in image: CGImage) throws -> CGFloat {
        let frame = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let depth = limit.rounded(.down), gap: CGFloat = 2
        guard depth >= 1 else { return 0 }
        // Look slightly past the limit, so the stroke also keeps a gap to whatever comes next.
        let look = depth + gap
        let strip = switch edge {
        case .minXEdge: CGRect(x: rect.minX - look, y: rect.minY, width: look, height: rect.height)
        case .maxXEdge: CGRect(x: rect.maxX, y: rect.minY, width: look, height: rect.height)
        case .minYEdge: CGRect(x: rect.minX, y: rect.minY - look, width: rect.width, height: look)
        case .maxYEdge: CGRect(x: rect.minX, y: rect.maxY, width: rect.width, height: look)
        }
        let area = strip.integral.intersection(frame)
        guard !area.isEmpty, let crop = image.cropping(to: CGRect(x: area.minX, y: frame.height - area.maxY, width: area.width, height: area.height)) else { return 0 }
        let pixels = try canvas(crop.width, crop.height)
        pixels.setBlendMode(.copy)
        pixels.draw(crop, in: CGRect(x: 0, y: 0, width: crop.width, height: crop.height))
        guard let bytes = pixels.data?.assumingMemoryBound(to: UInt8.self) else { return 0 }
        let sideways = edge == .minXEdge || edge == .maxXEdge
        let lines = sideways ? crop.width : crop.height, length = sideways ? crop.height : crop.width
        func offset(_ line: Int, _ along: Int) -> Int {
            // Bitmap rows run from the top. Line 0 always touches the rectangle.
            let near = edge == .minXEdge || edge == .maxYEdge ? lines - 1 - line : line
            return sideways ? along * pixels.bytesPerRow + near * 4 : near * pixels.bytesPerRow + along * 4
        }
        let base = offset(0, 0)
        var blank = 0
        scan: while blank < lines {
            for along in 0 ..< length {
                let i = offset(blank, along)
                for channel in 0 ..< 4 where abs(Int(bytes[i + channel]) - Int(bytes[base + channel])) > 20 { break scan }
            }
            blank += 1
        }
        // The image border needs no gap, only content does.
        return min(depth, blank == lines ? CGFloat(blank) : max(0, CGFloat(blank) - gap))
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
