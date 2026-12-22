import CoreGraphics
import Foundation
import RedactCore
import RedactRender
import UniformTypeIdentifiers

/// A single immutable snapshot backs preview, export and clipboard.
public struct RedactionResult: Sendable {
    public let image: CGImage
    public let png: Data?
    public let masks: [RedactionBox]
    public let edits: [RedactionBox]
    public let repaired: Set<UUID>
    public let mode: ProtectionMode
    fileprivate let color: BarColor

    public func clipboardData() throws -> (png: Data, tiff: Data) {
        guard let png else { throw ProtectionError.verification }
        let tiff = try ImageCodec.encode(image, type: .tiff)
        if mode.isProtected {
            try MaskVerifier.check(tiff, width: image.width, height: image.height, masks: masks, color: color)
        }
        return (png, tiff)
    }
}

public enum RedactionPipeline {
    public static func process(_ source: CGImage, rules: RuleSet, mode: ProtectionMode = .secure,
                               compact: Bool = false, edits: [RedactionBox]? = nil) async throws -> RedactionResult
    {
        try rules.validate()
        return try await run(source, mode: mode, color: rules.color, edits: edits) { image in
            try await Detector.detect(image, rules: rules, compact: compact)
        }
    }

    /// Inject the scanner in tests to force residual matches and failures.
    static func run(_ source: CGImage, mode: ProtectionMode, color: BarColor, edits: [RedactionBox]?,
                    scan: @Sendable (CGImage) async throws -> [RedactionBox]) async throws -> RedactionResult
    {
        try Task.checkCancellation()
        var raw: [RedactionBox] = if let edits { edits } else { try await scan(source) }
        var repaired = Set<UUID>()
        let width = source.width, height = source.height
        // A successful protected result always ends on a clean re-scan.
        // Bound retries in case a rule keeps matching the masked image.
        for pass in 0 ... 2 {
            try Task.checkCancellation()
            let masks = try mode.masks(for: raw, width: width, height: height)
            let rendered = try Renderer.render(source, boxes: masks, color: color)
            if mode.isProtected {
                let found = try await scan(rendered)
                try Task.checkCancellation()
                let residual = found.filter { hit in
                    !masks.contains { $0.rect.contains(hit.rect) }
                }
                if !residual.isEmpty {
                    guard pass < 2 else { throw ProtectionError.unresolved }
                    for hit in residual {
                        // A fragment at the edge of an existing mask expands it
                        // without creating another row or repadding every edit.
                        if let index = raw.firstIndex(where: { previous in
                            guard previous.kind == hit.kind, previous.kind != .manual else { return false }
                            let overlap = previous.rect.intersection(hit.rect)
                            return !overlap.isEmpty && overlap.height >= min(previous.rect.height, hit.rect.height) * 0.5
                        }) {
                            raw[index].rect = raw[index].rect.union(hit.rect)
                            raw[index].textLine = raw[index].textLine.union(hit.textLine)
                            repaired.insert(raw[index].id)
                        } else {
                            raw.append(hit)
                            repaired.insert(hit.id)
                        }
                    }
                    continue
                }
                if masks.isEmpty {
                    return RedactionResult(image: rendered, png: nil, masks: [], edits: [], repaired: [], mode: mode, color: color)
                }
            }
            let png = try ImageCodec.encode(rendered)
            if mode.isProtected {
                try MaskVerifier.check(png, width: width, height: height, masks: masks, color: color)
            }
            try Task.checkCancellation()
            return RedactionResult(image: rendered, png: png, masks: masks, edits: raw, repaired: repaired, mode: mode, color: color)
        }
        throw ProtectionError.unresolved
    }
}
