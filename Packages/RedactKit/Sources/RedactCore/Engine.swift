import CoreGraphics
import Darwin
import Foundation

extension BuiltInRule {
    var pattern: String? {
        switch self {
        case .macAddress: #"(?i)(?<![a-z0-9:-])(?:(?:[a-f0-9]{2}:){5}|(?:[a-f0-9]{2}-){5})[a-f0-9]{2}(?![a-z0-9:-])"#
        case .contact, .tracking: nil
        case .email: #"(?i)[a-z0-9._%+-]+@[a-z0-9-]+(?:\.[a-z0-9-]+)*\.[a-z]{2,}"#
        case .phoneCN: #"(?<!\d)(?:\+?86[ -]?)?1[3-9]\d[ -]?\d{4}[ -]?\d{4}(?!\d)"#
        case .phoneIntl: #"(?<!\d)\+[1-9](?:[ ()-]*\d){7,14}(?!\d)"#
        case .ipv4: #"(?<![\d.])(?:[0-9]{1,3}\.){3}[0-9]{1,3}(?![\d.])"#
        case .ipv6: #"(?i)(?:\bipv6\h*:\h*|(?<![a-z0-9:]))([a-f0-9:]*:[a-f0-9:]+(?:\.[0-9]{1,3}){0,3})(?![a-f0-9:])"#
        case .url: #"(?i)(?:(?:https?|postgres(?:ql)?|mysql|mariadb|redis(?:s)?|mongodb(?:\+srv)?|amqps?)://|www\.)[a-z0-9\[][^\s<>"'，。；）]*|(?<![a-z0-9._@-])(?:[a-z0-9][a-z0-9-]*\.)+(?:com|net|org|cn|io|dev|app|cc|co|edu|gov)(?![a-z0-9.-])"#
        case .idCardCN: #"(?<!\d)[1-9]\d{5}(?:19|20)\d{2}(?:0[1-9]|1[0-2])(?:0[1-9]|[12]\d|3[01])\d{3}[\dXx](?!\d)"#
        case .bankCard: #"(?<!\d)[0-9](?:[ -]?[0-9]){12,18}(?!\d)"#
        case .licensePlateCN: #"[京津沪渝冀豫云辽黑湘皖鲁新苏浙赣鄂桂甘晋蒙陕吉闽贵粤青藏川宁琼][A-HJ-NP-Z]·?[A-HJ-NP-Z0-9]{5,6}(?![A-Z0-9])"#
        case .jwt: #"eyJ[A-Za-z0-9_-]+\h*\.\h*[A-Za-z0-9_-]+\h*\.\h*[A-Za-z0-9_-]+"#
        case .apiKeyPrefix: #"(?:sk-|gh[pousr]_|github_pat_|AKIA|xox[baprs]-|AIza)[A-Za-z0-9_-]{8,}"#
        case .longHex: #"(?i)(?<![a-z0-9])[0-9a-f]{32,}(?![a-z0-9])"#
        case .longBase64: #"[a-zA-Z0-9+/_-]{32,}={0,2}"#
        case .password, .face, .qrCode, .barcode: nil
        }
    }

    /// These patterns require a field label. Only capture 1 is sensitive. A label
    /// supplies enough context to protect OCR-damaged or synthetic check digits.
    var fieldPatterns: [String] {
        switch self {
        case .contact:
            [#"(?i)(?:\b(?:user(?:name)?|login)|用户名|账号)\h*[=:]\h*["']?([a-z0-9_\p{Han}][\w.@+-]*(?:\h+\d{2,8}(?=\h*$))?)"#,
             #"(?i)(?:\b(?:(?:full\h+)?name|(?:shipping\h+|billing\h+)?address)|姓名|(?:收货)?地址)\h*[=:]\h*([^\r\n;|]+?)(?=\h+[\p{L}_]+\h*[=:]|[;|]|$)"#]
        case .ipv6:
            [#"(?i)\bipv6\h*[:=]\h*([a-z0-9]{0,4}(?:\h*:\h*[a-z0-9]{0,4}){2,7})(?![a-z0-9:])"#]
        case .tracking:
            [#"(?i)(?:\btracking(?:[ _-]?(?:no|number|id))?|运单号|快递单号)\h*[=:#]\h*((?=[a-z0-9-]*\d)[a-z0-9-]{8,40})\b"#]
        case .macAddress:
            [#"(?i)\b[m\x{041C}\x{039C}][a\x{0410}\x{0391}][c\x{0421}\x{03F9}](?:\h+address)?\h*[=:]\h*((?:[\p{L}\d]{2}[:-]){5}[\p{L}\d]{2})(?![\p{L}\d:-])"#]
        case .idCardCN:
            [#"(?i)(?:\bid(?:[ _-]?card)?|身份证(?:号(?:码)?)?)(?:\h*[=:]\h*|\h+)([1-9][0-9ol]{5}(?:19|20)[0-9ol]{9}[0-9olx])(?!\d)"#]
        case .bankCard:
            [#"(?i)(?:\b(?:bank[ _-]?)?card(?:[ _-]?(?:no|number))?|银行卡(?:号)?)(?:\h*[=:]\h*|\h+)((?:[0-9a-z]{4}[ -]){3}[0-9a-z]{4}(?![ -]?[0-9])|[0-9](?:[ -]?[0-9ol]){12,18})(?![ -]?\d)"#,
             #"(?i)(?:\bexp(?:iry|ires)?|有效期)(?:\h*[=:]\h*|\h+)((?:0[1-9]|1[0-2])/(?:20)?\d{2})(?!\d)"#]
        case .licensePlateCN:
            [#"(?i)(?:\b(?:license[ _-]?)?plate|车牌(?:号)?)\h*[=:]\h*([^\s:]?[a-hj-np-z]·?[a-z0-9]{5,6})(?![a-z0-9])"#]
        case .password:
            [#"(?i)(?:\b(?:[a-z0-9]+_)*(?:password|passwd|pwd)|密码)["']?\h*[=:]\h*("[^"\r\n]+"|'[^'\r\n]+'|[^\s"']+)"#]
        case .email:
            [#"(?i)(?:\be-?mail|邮箱)\h*[=:]\h*([a-z0-9_%+-]+(?:\h*\.\h*[a-z0-9_%+-]+)*(?:\h*@\h*[a-z0-9.-]+)?)"#]
        case .url:
            [#"(?i)\b(https?:/[a-z0-9-]+(?:\.[a-z0-9-]+)+/[^\s<>"'，。；）]*)"#,
             #"(?i)(?:\b(?:server|hostname|host|domain|url)|服务器|域名)\h*[=:]\h*((?:[a-z0-9][a-z0-9-]*\.)+[a-z]{2,63})(?![a-z0-9-])"#]
        case .apiKeyPrefix:
            [#"(?i)\b(?:bearer\h+|(?:github[ _-]?)?(?:access[ _-]?)?token\h*[=:]\h*)["']?([a-z0-9._~+/-]{4,}=*)"#,
             #"(?i)\b(?:[a-z0-9]+_)*(?:api_key|access_key_id|secret_key|token)\h*[=:]\h*["']?([a-z0-9._~+/-]{8,}=*)"#,
             #"(?i)\bsession(?:[ _-]?id)?(?:\h*[=:]\h*|\h+)["']?([a-z0-9_-]{16,})\b"#]
        case .jwt:
            [#"(?i)\bjwt\h*[=:]\h*["']?([a-z0-9._-]{8,}(?:\h+(?![a-z]+\h*[=:])[a-z0-9._-]+)*)"#]
        default: []
        }
    }

    func accepts(_ value: String, rules: RuleSet) -> Bool {
        switch self {
        case .ipv4, .ipv6:
            var address = in6_addr()
            return inet_pton(self == .ipv4 ? AF_INET : AF_INET6, value, &address) == 1
        case .bankCard:
            let digits = value.compactMap(\.wholeNumberValue)
            guard Set(digits).count > 1 else { return false }
            return digits.reversed().enumerated().reduce(0) { sum, item in
                let n = item.element * (item.offset.isMultiple(of: 2) ? 1 : 2)
                return sum + (n > 9 ? n - 9 : n)
            }.isMultiple(of: 10)
        case .idCardCN:
            let weights = [7, 9, 10, 5, 8, 4, 2, 1, 6, 3, 7, 9, 10, 5, 8, 4, 2]
            let sum = zip(weights, value.compactMap(\.wholeNumberValue)).reduce(0) { $0 + $1.0 * $1.1 }
            return Array("10X98765432")[sum % 11] == value.uppercased().last
        case .longHex, .longBase64:
            guard !value.allSatisfy(\.isNumber), self == .longHex || !value.allSatisfy(\.isHexDigit) else { return false }
            let counts = Dictionary(grouping: value, by: { $0 })
            let size = Double(value.count)
            let entropy = counts.values.reduce(0.0) { sum, chars in
                let p = Double(chars.count) / size
                return sum - p * log2(p)
            }
            return entropy >= (self == .longHex ? rules.hexEntropy : rules.base64Entropy)
        default: return true
        }
    }
}

public struct RuleEngine: Sendable {
    private let rules: RuleSet
    private struct Matcher: Sendable {
        let kind: RedactionKind
        let regex: NSRegularExpression
        let style: MaskStyle
        let isField: Bool
    }

    /// Keep context tied to a particular value. A second OCR pass can lose
    /// the Chinese label while still reading the digits correctly.
    public struct Exclusion: Sendable {
        fileprivate let rect: CGRect
        fileprivate let kinds: Set<BuiltInRule>

        public func rejects(_ box: RedactionBox) -> Bool {
            guard case let .builtin(rule) = box.kind, kinds.contains(rule) else { return false }
            let overlap = rect.intersection(box.rect)
            return !overlap.isEmpty && overlap.width >= min(rect.width, box.rect.width) * 0.7 && overlap.height >= min(rect.height, box.rect.height) * 0.65
        }
    }

    private static let ordinaryFields: [(NSRegularExpression, Set<BuiltInRule>)] = [
        (try! NSRegularExpression(pattern: #"(?i)(?:\bversion|版本号?)\h*[:=]?\h*v?(\d{1,3}(?:\h*[.,]\h*\d{1,3}){3})(?![\d.])"#), [.ipv4]),
        (try! NSRegularExpression(pattern: #"(?i)(?:\border(?:[ _-]?(?:id|no|number))?|订单(?:编号|号))\h*[:=#]\h*(\d{12,32})(?!\d)"#), [.bankCard, .idCardCN]),
    ]
    private let patterns: [Matcher]
    public init(_ rules: RuleSet) throws {
        try rules.validate()
        self.rules = rules
        var compiled: [Matcher] = []
        for rule in BuiltInRule.allCases where rules.enabled.contains(rule) {
            if let pattern = rule.pattern {
                try compiled.append(Matcher(kind: .builtin(rule), regex: NSRegularExpression(pattern: pattern), style: rules.style, isField: false))
            }
            for field in rule.fieldPatterns {
                try compiled.append(Matcher(kind: .builtin(rule), regex: NSRegularExpression(pattern: field), style: rules.style, isField: true))
            }
        }
        for rule in rules.custom where rule.enabled {
            try compiled.append(Matcher(kind: .custom(rule.id), regex: rule.expression(), style: rule.style, isField: false))
        }
        patterns = compiled
    }

    public func boxes(in text: String, line: CGRect, bounds: (Range<String.Index>) -> CGRect? = { _ in nil }) -> [RedactionBox] {
        analyze(in: text, line: line, bounds: bounds).boxes
    }

    public func analyze(in text: String, line: CGRect, bounds: (Range<String.Index>) -> CGRect? = { _ in nil }) -> (boxes: [RedactionBox], exclusions: [Exclusion]) {
        var boxes: [RedactionBox] = []
        var seen: [BuiltInRule: Set<NSRange>] = [:]
        let length = text.utf16.count
        // Width-fold ASCII one UTF-16 code unit at a time. Vision needs the
        // original string indices, and custom patterns must see the original text.
        var normalized = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0xFF01 ... 0xFF5E: normalized.append(UnicodeScalar(scalar.value - 0xFEE0)!)
            case 0x3002: normalized.append(".")
            case 0x3000: normalized.append(" ")
            default: normalized.append(scalar)
            }
        }
        let folded = String(normalized)
        func rectangle(_ span: NSRange, _ range: Range<String.Index>) -> CGRect {
            let unit = line.width / CGFloat(length)
            return bounds(range) ?? CGRect(x: line.minX + unit * CGFloat(span.location), y: line.minY, width: unit * CGFloat(span.length), height: line.height)
        }
        var exclusions: [Exclusion] = []
        var ignored: [BuiltInRule: Set<NSRange>] = [:]
        for (regex, kinds) in Self.ordinaryFields where !rules.enabled.isDisjoint(with: kinds) {
            for match in regex.matches(in: folded, range: NSRange(location: 0, length: length)) {
                let span = match.range(at: 1)
                guard let range = Range(span, in: text) else { continue }
                exclusions.append(Exclusion(rect: rectangle(span, range), kinds: kinds))
                for rule in kinds { ignored[rule, default: []].insert(span) }
            }
        }
        for matcher in patterns {
            let kind = matcher.kind
            let builtin: BuiltInRule? = if case let .builtin(rule) = kind { rule } else { nil }
            let input = builtin == nil ? text : folded
            let capture = matcher.isField || builtin == .ipv6 ? 1 : 0
            for match in matcher.regex.matches(in: input, range: NSRange(location: 0, length: length)) {
                let span = match.range(at: capture)
                guard span.length > 0, let range = Range(span, in: text) else { continue }
                let value = String(text[range])
                if let builtin, ignored[builtin]?.contains(span) == true { continue }
                if builtin == .bankCard, matcher.isField, !value.contains("/"), !value.contains("／") {
                    // A single OCR substitution is plausible in a long, labelled
                    // number. Never relax the check for unlabelled strings.
                    let letters = value.filter(\.isLetter)
                    guard letters.count <= 1 || (letters.count <= 2 && letters.allSatisfy { "oOlL".contains($0) }) else { continue }
                }
                if builtin == .ipv6, matcher.isField {
                    // A clearly labelled address can contain an OCR substitution.
                    // Still require a valid IPv6 group structure, including ::.
                    guard let normalizedRange = Range(span, in: folded) else { continue }
                    let compact = folded[normalizedRange].filter { !$0.isWhitespace }
                    let uncertain = compact.filter { $0 != ":" && !$0.isHexDigit }
                    guard uncertain.count <= 1 else { continue }
                    let repaired = String(compact.map { $0 == ":" || $0.isHexDigit ? $0 : "0" })
                    guard BuiltInRule.ipv6.accepts(repaired, rules: rules) else { continue }
                }
                if builtin == .ipv6, !matcher.isField, value.allSatisfy({ $0 == ":" || $0 == "：" }) {
                    // Bare punctuation without a label is not sufficient OCR evidence.
                    continue
                }
                if let builtin, !matcher.isField {
                    guard let normalizedRange = Range(span, in: folded),
                          builtin.accepts(String(folded[normalizedRange]), rules: rules) else { continue }
                }
                if let builtin, !seen[builtin, default: []].insert(span).inserted { continue }
                let rect = rules.wholeLine ? line : rectangle(span, range)
                var box = RedactionBox(rect, kind: kind, text: value, style: matcher.style)
                box.textLine = line.intersection(.unitRect)
                boxes.append(box)
            }
        }
        return (boxes, exclusions)
    }

    public static func merge(_ boxes: [RedactionBox]) -> [RedactionBox] {
        var output: [RedactionBox] = []
        for var box in boxes where !box.rect.isEmpty {
            while let i = output.firstIndex(where: { previous in
                let intersection = previous.rect.intersection(box.rect)
                guard !intersection.isEmpty else { return false }
                let overlap = intersection.width * intersection.height
                let first = previous.rect.width * previous.rect.height
                let second = box.rect.width * box.rect.height
                // A URL can contain an email-like credential or a token. Keep
                // a single mask for the full field, including a padded edge.
                // Independent OCR passes can return a short prefix and the full
                // field with slightly different baselines.
                if previous.kind == box.kind, case .builtin = box.kind, previous.style == box.style,
                   overlap >= 0.70 * min(first, second) { return true }
                if case .builtin = previous.kind, case .builtin = box.kind, previous.style == box.style,
                   overlap >= 0.96 * min(first, second) { return true }
                return overlap / (first + second - overlap) > 0.5
            }) {
                let other = output.remove(at: i)
                let union = other.rect.union(box.rect)
                let textLine = other.textLine.union(box.textLine)
                if other.kind == .builtin(.url) || box.kind == .builtin(.url), case .builtin = other.kind, case .builtin = box.kind,
                   abs(other.rect.width - box.rect.width) > union.width * 0.10
                {
                    if other.rect.width > box.rect.width { box = other }
                } else if other.kind == .builtin(.tracking), box.kind == .builtin(.bankCard) {
                    // A labelled tracking number may contain a Luhn-valid substring.
                    box = other
                } else if other.kind == .builtin(.email), box.kind == .builtin(.url) {
                    box = other
                } else if other.kind.priority > box.kind.priority { box = other }
                box.rect = union
                box.textLine = textLine
            }
            output.append(box)
        }
        return output
    }
}
