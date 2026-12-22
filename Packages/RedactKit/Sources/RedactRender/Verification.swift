import CoreGraphics
import Foundation
import ImageIO
import RedactCore

public extension BarColor {
    var components: (UInt8, UInt8, UInt8) {
        switch self {
        case .black: (0, 0, 0)
        case .white: (255, 255, 255)
        case .navy: (15, 31, 56)
        case .mint: (66, 190, 128)
        case .blue: (61, 138, 242)
        case .violet: (139, 109, 226)
        case .coral: (239, 105, 97)
        }
    }
}

public enum MaskVerifier {
    /// Only accepts the in-memory PNG or TIFF just encoded by ImageCodec.
    /// Compare all four channels with the intended fill, including border pixels.
    public static func check(_ encoded: Data, width: Int, height: Int, masks: [RedactionBox], color: BarColor) throws {
        guard !masks.isEmpty, let source = CGImageSourceCreateWithData(encoded as CFData, nil),
              CGImageSourceGetCount(source) == 1,
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.width == width, image.height == height else { throw ProtectionError.verification }
        let frame = CGRect(x: 0, y: 0, width: width, height: height)
        let (r, g, b) = color.components
        let pixel: [UInt8] = [r, g, b, 255]
        let expected = Array(repeating: pixel, count: width).flatMap(\.self)
        for mask in masks {
            try Task.checkCancellation()
            guard mask.enabled, mask.style.supportsVerification, !mask.rect.isEmpty, CGRect.unitRect.contains(mask.rect) else { throw ProtectionError.invalidArea }
            let area = mask.rect.flippedUnit.applying(.init(scaleX: frame.width, y: frame.height)).integral.intersection(frame)
            guard !area.isEmpty else { throw ProtectionError.invalidArea }
            // Limit scratch memory even for a full-frame manual selection.
            for y in stride(from: Int(area.minY), to: Int(area.maxY), by: 128) {
                try Task.checkCancellation()
                let tile = CGRect(x: Int(area.minX), y: y, width: Int(area.width), height: min(128, Int(area.maxY) - y))
                guard let crop = image.cropping(to: tile), crop.width == Int(tile.width), crop.height == Int(tile.height),
                      let ctx = CGContext(data: nil, width: crop.width, height: crop.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
                      let buffer = ctx.data else { throw ProtectionError.verification }
                ctx.setBlendMode(.copy)
                ctx.draw(crop, in: CGRect(origin: .zero, size: tile.size))
                try expected.withUnsafeBytes { bytes in
                    for row in 0 ..< crop.height where memcmp(buffer.advanced(by: row * ctx.bytesPerRow), bytes.baseAddress!, crop.width * 4) != 0 {
                        throw ProtectionError.verification
                    }
                }
            }
        }
    }
}
