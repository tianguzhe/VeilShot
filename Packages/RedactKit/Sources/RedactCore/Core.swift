import CoreGraphics
import Foundation

public enum MaskStyle: String, CaseIterable, Codable, Sendable {
    case solidBar = "色块", rounded = "圆角色块", marker = "马克笔", emoji = "表情贴纸"
    case pixelate = "马赛克", blur = "模糊", hideText = "隐去文字"

    /// These styles guarantee the exact same opaque fill over the full mask.
    public var supportsVerification: Bool {
        self == .solidBar || self == .rounded || self == .marker
    }
}

public enum BarColor: String, CaseIterable, Codable, Sendable {
    case black = "黑色", white = "白色", navy = "深蓝"
    case mint = "薄荷绿", blue = "晴蓝", violet = "紫罗兰", coral = "珊瑚红"
}

public enum BuiltInRule: String, CaseIterable, Codable, Sendable {
    case contact, tracking, macAddress, email, phoneCN, phoneIntl, ipv4, ipv6, url, idCardCN, bankCard, licensePlateCN
    case password, jwt, apiKeyPrefix, longHex, longBase64, face, qrCode, barcode
    public var title: String {
        switch self {
        case .contact: "标注的姓名、用户名与地址"
        case .tracking: "快递运单号"
        case .macAddress: "MAC 地址"
        case .email: "电子邮箱"
        case .phoneCN: "中国大陆手机号"
        case .phoneIntl: "国际电话"
        case .ipv4: "IPv4 地址"
        case .ipv6: "IPv6 地址"
        case .url: "网址与域名"
        case .idCardCN: "居民身份证号"
        case .bankCard: "银行卡号与有效期"
        case .licensePlateCN: "中国车牌号"
        case .jwt: "JWT"
        case .password: "明文密码"
        case .apiKeyPrefix: "API 密钥与会话令牌"
        case .longHex: "长十六进制串"
        case .longBase64: "长 Base64 串"
        case .face: "人脸"
        case .qrCode: "二维码与疑似矩阵码"
        case .barcode: "条形码"
        }
    }
}

public enum RedactionKind: Equatable, Sendable {
    case builtin(BuiltInRule), custom(UUID), manual, suspectedMatrix
    public var label: String {
        switch self {
        case let .builtin(rule): rule.title
        case .custom: "自定义"
        case .manual: "手动"
        case .suspectedMatrix: "疑似矩阵码"
        }
    }

    var priority: Int {
        switch self {
        case .custom, .manual: 3
        case .builtin(.longHex), .builtin(.longBase64): 0
        case .builtin(.apiKeyPrefix), .builtin(.jwt), .builtin(.idCardCN): 2
        default: 1
        }
    }
}

public struct RedactionBox: Identifiable, Sendable {
    public let id = UUID()
    public var rect: CGRect
    /// OCR line bounds in unit coordinates. Non-text masks have no line.
    public var textLine = CGRect.null
    public var kind: RedactionKind
    public var matchedText: String?
    public var style: MaskStyle
    public var enabled = true
    public init(_ rect: CGRect, kind: RedactionKind = .manual, text: String? = nil, style: MaskStyle) {
        self.rect = rect.intersection(.unitRect)
        self.kind = kind
        matchedText = text
        self.style = style
    }
}

public extension CGRect {
    static let unitRect = CGRect(x: 0, y: 0, width: 1, height: 1)
    func expanded(_ factor: CGFloat) -> CGRect {
        insetBy(dx: -width * factor, dy: -height * factor).intersection(.unitRect)
    }

    /// Vision coordinates to image crop or preview coordinates. The transform is its own inverse.
    var flippedUnit: CGRect { CGRect(x: minX, y: 1 - maxY, width: width, height: height) }
}

public struct RedactRule: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public var name: String
    public var pattern: String
    public var isRegex: Bool
    public var style: MaskStyle
    public var enabled: Bool
    public init(name: String = "", pattern: String = "", isRegex: Bool = false, style: MaskStyle = .solidBar, enabled: Bool = true) {
        id = UUID()
        self.name = name
        self.pattern = pattern
        self.isRegex = isRegex
        self.style = style
        self.enabled = enabled
    }

    public func expression() throws -> NSRegularExpression {
        guard pattern.utf16.count <= 512, !pattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw RuleError.pattern }
        do {
            return try NSRegularExpression(pattern: isRegex ? pattern : NSRegularExpression.escapedPattern(for: pattern), options: isRegex ? [] : .caseInsensitive)
        } catch { throw RuleError.pattern }
    }
}

public enum RuleError: LocalizedError {
    case pattern, invalid
    public var errorDescription: String? {
        switch self {
        case .pattern: "请检查正则语法，匹配内容须为 1 至 512 个字符。"
        case .invalid: "规则格式、数量、名称或阈值无效。"
        }
    }
}

public struct RuleSet: Codable, Equatable, Sendable {
    private var schemaVersion: Int? = 3
    public var enabled = Set(BuiltInRule.allCases)
    public var custom: [RedactRule] = []
    public var style = MaskStyle.solidBar
    public var color = BarColor.black
    public var wholeLine = false
    public var hexEntropy = 3.5
    public var base64Entropy = 4.3
    public init() {}
    public func validate() throws {
        guard (0 ... 4).contains(hexEntropy), (0 ... 6).contains(base64Entropy),
              custom.count <= 200, Set(custom.map(\.id)).count == custom.count else { throw RuleError.invalid }
        for rule in custom {
            guard !rule.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, rule.name.count <= 64 else { throw RuleError.invalid }
            _ = try rule.expression()
        }
    }

    public static func decode(_ data: Data) throws -> Self {
        guard data.count <= 900_000 else { throw RuleError.invalid }
        var rules: Self
        do { rules = try JSONDecoder().decode(Self.self, from: data) }
        catch { throw RuleError.invalid }
        let previous = rules.schemaVersion ?? 1
        if previous < 3 {
            if !rules.enabled.isEmpty {
                if previous < 2 { rules.enabled.insert(.password) }
                rules.enabled.formUnion([.contact, .tracking, .macAddress])
            }
            rules.schemaVersion = 3
        }
        try rules.validate()
        return rules
    }
}
