import CoreGraphics
import Foundation

public enum ProtectionMode: String, CaseIterable, Sendable {
    case normal, secure, extreme

    public var title: String {
        switch self {
        case .normal: "普通"
        case .secure: "安全"
        case .extreme: "极致"
        }
    }

    public var isProtected: Bool { self != .normal }

    public func resolvedStyle(_ style: MaskStyle) -> MaskStyle {
        isProtected && !style.supportsVerification ? .solidBar : style
    }

    /// Always start from editable geometry, never a previously padded mask.
    public func masks(for original: [RedactionBox], width: Int, height: Int) throws -> [RedactionBox] {
        guard width > 0, height > 0 else { throw ProtectionError.invalidArea }
        return try original.map { input in
            var box = input
            guard !input.rect.isEmpty, CGRect.unitRect.contains(input.rect) else { throw ProtectionError.invalidArea }
            guard isProtected else { return input }
            let rect = self == .extreme ? input.rect.union(input.textLine) : input.rect
            box.enabled = true
            box.style = resolvedStyle(input.style)
            let padding = min(8, max(2, ceil(rect.height * CGFloat(height) * 0.08)))
            // Vision already expands the left and right edges by at least
            // two pixels. Avoid doubling this margin into adjacent labels.
            let horizontal = input.kind == .manual ? padding : min(8, max(1, floor(rect.height * CGFloat(height) * 0.04)))
            box.rect = rect.insetBy(dx: -horizontal / CGFloat(width), dy: -padding / CGFloat(height)).intersection(.unitRect)
            return box
        }
    }
}

public enum ProtectionError: LocalizedError {
    case invalidArea, verification, unresolved
    public var errorDescription: String? {
        switch self {
        case .invalidArea: "遮罩超出图片范围，请重新框选。"
        case .verification: "遮罩像素校验失败，已阻止导出。请重试。"
        case .unresolved: "复检仍发现未遮蔽内容，已阻止导出。请补框或切换极致模式。"
        }
    }
}
