#if os(macOS)
    import AppKit
    import CoreImage
    import RedactCore
    import RedactRender
    import UniformTypeIdentifiers

    /// Each case owns its RNG. Replaying a failure does not depend on which other
    /// cases ran, the detector, or the Swift standard library's shuffle algorithm.
    struct SceneRandom {
        var state: UInt64
        mutating func number(_ upper: Int) -> Int {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return Int((z ^ (z >> 31)) % UInt64(upper))
        }

        mutating func pick<T>(_ array: [T]) -> T { array[number(array.count)] }
        mutating func token(_ n: Int, _ alphabet: String = "0123456789") -> String {
            let chars = Array(alphabet)
            return String((0 ..< n).map { _ in pick(chars) })
        }
    }

    struct SceneField {
        let label: String
        let value: String
        let kind: BuiltInRule?
        let variant: String

        init(_ label: String, _ value: String, _ kind: BuiltInRule?, _ variant: String) {
            self.label = label
            self.value = value
            self.kind = kind
            self.variant = variant
        }
    }

    extension SceneRandom {
        mutating func positive(_ index: Int) -> SceneField {
            let alpha = "abcdefghijkmnopqrstuvwxyz"
            let hex = "0123456789abcdef"
            let salt = token(4)
            switch index {
            case 0:
                let prefix = pick(["手机号：", "Phone: ", "Tel: ", ""])
                let sep = pick(["", " ", "-"])
                return .init(prefix, "1" + token(1, "3456789") + token(1) + sep + salt + sep + token(4), .phoneCN, "mobile")
            case 1:
                return .init(pick(["邮箱：", "Email: ", ""]), token(6, alpha) + pick([".", "+", ""]) + salt + "@" + pick(["example.org", "example.net", "example.com"]), .email, "email")
            case 2:
                return .init(pick(["姓名：", "收件人姓名："]), token(1, "陈刘孙张赵李苏王林吴杨") + token(2, "月风杉平星明晓和安夏源清新宇航"), .contact, "name")
            case 3:
                let street = pick(["海棠", "松林", "南山", "滨江", "长安", "朝阳", "金桥"])
                return .init(pick(["地址：", "收货地址："]), street + "路 " + String(1 + number(999)) + " 号 " + String(1 + number(45)) + " 室", .contact, "street")
            case 4:
                return .init(pick(["车牌号：", "车牌："]), token(1, "京粤沪湘川苏浙") + token(1, "ABCDEFGHJKLMN") + token(5), .licensePlateCN, "plate")
            case 5:
                return .init(pick(["快递单号：", "运单号：", "Tracking: "]), pick(["YT", "SF", "JD", "ZTO"]) + token(12), .tracking, "parcel")
            case 6:
                return .init(pick(["IP: ", "Gateway: ", "client=", ""]), pick(["192.0.2.", "198.51.100.", "203.0.113."]) + String(1 + number(254)), .ipv4, "ip")
            case 7:
                return .init("IPv6: ", "2001:db8:" + token(3, hex) + "::" + token(4, hex), .ipv6, "ipv6")
            case 8:
                return .init(pick(["URL: ", "链接：", ""]), "https://" + token(4, alpha) + ".example.org/" + salt, .url, "url")
            case 9:
                return .init(pick(["API_KEY=", "token=", "Bearer "]), pick(["sk-", "ghp_", "xoxb-"]) + token(16, alpha + "0123456789"), .apiKeyPrefix, "secret")
            case 10:
                return .init(pick(["密码：", "password: ", "DB_PASSWORD=", "WiFi password: "]), token(6, alpha) + pick(["-", "!", "_"]) + salt, .password, "password")
            case 11:
                return .init(pick(["user=", "Username: ", "账号："]), token(5, alpha) + "_" + salt, .contact, "account")
            case 12:
                let separator = pick(["- ", ": "]).trimmingCharacters(in: .whitespaces)
                let pairs = (0 ..< 5).map { _ in token(2, hex.uppercased()) }
                return .init("MAC: ", (["02"] + pairs).joined(separator: separator), .macAddress, "mac")
            case 13:
                // Explicit labels deliberately exercise the documented checksum fallback.
                return .init(pick(["银行卡号：", "Card: "]), "4" + token(3) + " " + salt + " " + token(4) + " " + token(4), .bankCard, "card")
            case 14:
                return .init(pick(["身份证号：", "ID card: "]), "110105" + String(1960 + number(45)) + String(format: "%02d%02d", 1 + number(12), 1 + number(28)) + salt, .idCardCN, "identity")
            case 15:
                return .init(pick(["Phone: ", "Tel: ", ""]), "+1 (" + pick(["202", "415", "312", "408", "212"]) + ") 555-01" + token(2), .phoneIntl, "international")
            case 16:
                return .init(pick(["有效期：", "Expiry: "]), String(format: "%02d/%02d", 1 + number(12), 27 + number(12)), .bankCard, "expiry")
            default:
                return .init(pick(["Full name: ", "Name: "]), pick(["Terry", "Avery", "Jordan", "Nora", "Taylor", "Olivia", "Jamie"]) + " " + pick(["Lane", "Rivera", "Davis", "Chen", "Kim", "Reed", "Baker", "Green"]), .contact, "fullName")
            }
        }

        mutating func negative(_ index: Int) -> SceneField {
            switch index {
            case 0: .init(pick(["版本号：", "Version: "]), (0 ..< 4).map { _ in String(number(24)) }.joined(separator: "."), nil, "version")
            case 1: .init(pick(["订单号：", "Order ID: "]), "2026" + token(pick([8, 12, 14])), nil, "order")
            case 2: .init("合计：", "￥" + String(number(10000)) + "." + token(2), nil, "price")
            case 3: .init("Date: ", String(format: "2026-%02d-%02d  %02d:%02d", 1 + number(12), 1 + number(28), number(24), number(60)), nil, "date")
            case 4: .init("", "if (count < " + String(10 + number(999)) + ") return false", nil, "code")
            case 5: .init("", "GET /v2/items/" + token(5) + "   200 OK", nil, "path")
            case 6: .init("", "会议室 " + token(3) + "   下午 " + String(1 + number(5)) + " 点开会", nil, "meeting")
            case 7: .init("", "Retry in " + String(number(90) + 1) + " seconds", nil, "retry")
            case 8: .init("", "Build " + token(8) + "   commit " + token(7, "0123456789abcdef"), nil, "build")
            default: .init("", "SKU-" + token(6) + "   " + String(1 + number(15)) + " 件", nil, "sku")
            }
        }

        mutating func rows(_ layout: Int, negativeOnly: Bool) -> [SceneField] {
            var choices = [[0, 1, 2, 3, 4, 8, 15, 17], [6, 7, 8, 9, 10, 11, 12], [0, 1, 2, 3, 5, 13, 16], [0, 1, 8, 10, 11, 14, 15, 17], [0, 1, 4, 5, 6, 7, 12, 13, 14, 16]][layout]
            var controls = Array(0 ..< 10)
            var fields: [SceneField] = []
            for _ in 0 ..< (negativeOnly ? 0 : 3) {
                fields.append(positive(choices.remove(at: number(choices.count))))
            }
            while fields.count < 5 {
                fields.append(negative(controls.remove(at: number(controls.count))))
            }
            for i in 1 ..< fields.count { fields.swapAt(i, number(i + 1)) }
            return fields
        }
    }

    @MainActor
    enum RandomScenes {
        struct Region {
            let field: SceneField
            let rect: CGRect
        }

        struct Fixture {
            let encoded: Data
            let regions: [Region]
            let tags: [String]
        }

        private static let ci = CIContext(options: [.cacheIntermediates: false])
        static func generate(_ seed: UInt64, index: Int) throws -> Fixture {
            var random = SceneRandom(state: seed)
            let layout = index % 5
            let rows = random.rows(layout, negativeOnly: index / 5 % 5 == 4)
            let dark = random.number(2) == 0
            let scale: CGFloat = random.pick([0.9, 1, 1.25, 1.5, 2])
            let w = Int(CGFloat(random.pick([840, 960, 1120])) * scale)
            let h = Int(CGFloat(random.pick([480, 540, 620])) * scale)
            let size = CGFloat(random.pick([18, 21, 24, 27, 30])) * scale
            let fontName = layout == 1 ? random.pick(["Menlo", "Courier New"]) : random.pick(["System", "Helvetica Neue", "Avenir Next", "Menlo", "Georgia"])
            let effect = random.pick(["plain", "jpeg", "blur", "noise", "tilt", "lowContrast"])
            let quality = CGFloat(45 + random.number(45)) / 100
            let angle = effect == "tilt" ? CGFloat(1 + random.number(3)) * (dark ? -1 : 1) * .pi / 180 : 0
            let bg: CGFloat = dark ? 0.07 : 0.98
            let fg: CGFloat = effect == "lowContrast" ? (dark ? 0.51 : 0.57) : (dark ? 0.96 : 0.09)
            let tint = CGFloat(random.number(8)) / 100
            let frame = CGRect(x: 0, y: 0, width: w, height: h)
            guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
                  let pixels = ctx.data?.assumingMemoryBound(to: UInt8.self) else { throw ImageError.render }
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            NSColor(srgbRed: bg, green: bg, blue: dark ? bg + tint : bg - tint, alpha: 1).setFill()
            frame.fill()
            let color = NSColor(srgbRed: fg, green: dark ? fg - tint : fg + tint, blue: fg, alpha: 1)
            let font = NSFont(name: fontName, size: size) ?? NSFont.systemFont(ofSize: size)
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
            let header = ["消息  /  Chat", "Console  —  staging", "订单详情", "Account     /     账户信息", "记录    |    Records"][layout]
            let step = frame.height / 6
            let margin = (24 + CGFloat(random.number(22))) * scale
            let stripe = NSColor(srgbRed: dark ? 0.15 : 0.9, green: dark ? 0.21 : 0.94, blue: dark ? 0.25 : 0.96, alpha: 1)
            stripe.setFill()
            CGRect(x: 0, y: step * 5, width: frame.width, height: step).fill()
            (header as NSString).draw(at: .init(x: margin, y: step * 5.5 - size * 0.6), withAttributes: [.font: NSFont.boldSystemFont(ofSize: size), .foregroundColor: color])
            var regions: [Region] = []
            for (i, field) in rows.enumerated() {
                var attrs = attributes
                let whole = (field.label + field.value) as NSString
                let limit = frame.width - margin * 2 - 50 * scale
                let natural = whole.size(withAttributes: attrs).width
                if natural > limit { attrs[.font] = NSFontManager.shared.convert(font, toSize: size * limit / natural) }
                let label = (field.label as NSString).size(withAttributes: attrs)
                let value = (field.value as NSString).size(withAttributes: attrs)
                let length = label.width + value.width
                let center = step * (4.5 - CGFloat(i))
                var x = margin + CGFloat(random.number(26)) * scale
                stripe.setFill()
                switch layout {
                case 0:
                    if random.number(2) == 1 { x = frame.width - x - length }
                    NSBezierPath(roundedRect: .init(x: x - 12 * scale, y: center - step * 0.36, width: length + 24 * scale, height: step * 0.72), xRadius: 12 * scale, yRadius: 12 * scale).fill()
                case 1:
                    let prompt = (i.isMultiple(of: 2) ? "$" : ">") as NSString
                    prompt.draw(at: .init(x: margin, y: center - value.height / 2), withAttributes: attrs)
                    x = margin + size * 1.5
                case 2:
                    x += CGFloat(random.number(12)) * scale
                    CGRect(x: margin, y: center - step * 0.48, width: frame.width - 2 * margin, height: scale).fill()
                case 3:
                    NSBezierPath(roundedRect: .init(x: margin - 10 * scale, y: center - step * 0.4, width: frame.width - 2 * margin + 20 * scale, height: step * 0.8), xRadius: 6 * scale, yRadius: 6 * scale).fill()
                default:
                    if i.isMultiple(of: 2) { CGRect(x: 0, y: center - step / 2, width: frame.width, height: step).fill() }
                    let column = frame.width - margin - size * 2
                    if x + length < column - size {
                        CGRect(x: column, y: center - step / 2, width: scale, height: step).fill()
                        (String(i + 1) as NSString).draw(at: .init(x: column + size / 2, y: center - value.height / 2), withAttributes: attrs)
                    }
                }
                guard x + length < frame.width else { throw ImageError.size }
                // Only the value is drawn between snapshots. Differencing captures the
                // actual antialiased ink including descenders and rotation.
                let y0 = Int(frame.height - center - step / 2), y1 = Int(ceil(frame.height - center + step / 2))
                let stride = ctx.bytesPerRow
                ctx.flush()
                let before = Data(bytes: pixels + y0 * stride, count: (y1 - y0) * stride)
                ctx.saveGState()
                ctx.translateBy(x: x + length / 2, y: center)
                ctx.rotate(by: angle)
                (field.value as NSString).draw(at: .init(x: label.width - length / 2, y: -value.height / 2), withAttributes: attrs)
                ctx.flush()
                var left = w, right = -1, top = h, bottom = -1
                before.withUnsafeBytes { (old: UnsafeRawBufferPointer) in
                    for py in y0 ..< y1 {
                        for px in Int(x - 5 * scale) ..< min(w, Int(x + length + 6 * scale)) {
                            let pos = py * stride + px * 4
                            if abs(Int(pixels[pos]) - Int(old[pos - y0 * stride])) > 10 {
                                left = min(left, px); right = max(right, px); top = min(top, py); bottom = max(bottom, py)
                            }
                        }
                    }
                }
                guard left <= right, top > y0, bottom < y1 - 1 else { throw ImageError.render }
                regions.append(Region(field: field, rect: .init(x: left, y: top, width: right - left + 1, height: bottom - top + 1)))
                (field.label as NSString).draw(at: .init(x: -length / 2, y: -value.height / 2), withAttributes: attrs)
                ctx.restoreGState()
            }
            if effect == "noise" {
                ctx.flush()
                for _ in 0 ..< (w * h / 7) {
                    let off = random.number(h) * ctx.bytesPerRow + 4 * random.number(w)
                    let delta = random.number(85) - 42
                    for channel in 0 ..< 3 { pixels[off + channel] = UInt8(clamping: Int(pixels[off + channel]) + delta) }
                }
            }
            guard var image = ctx.makeImage() else { throw ImageError.render }
            if effect == "blur" {
                let blurred = CIImage(cgImage: image).clampedToExtent().applyingGaussianBlur(sigma: scale * 0.85)
                guard let raster = ci.createCGImage(blurred, from: frame) else { throw ImageError.render }
                image = raster
            }
            let data: Data
            if effect == "jpeg" {
                let jpeg = NSMutableData()
                guard let output = CGImageDestinationCreateWithData(jpeg, UTType.jpeg.identifier as CFString, 1, nil) else { throw ImageError.encode }
                CGImageDestinationAddImage(output, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
                guard CGImageDestinationFinalize(output) else { throw ImageError.encode }
                data = jpeg as Data
            } else { data = try ImageCodec.encode(image) }
            let tags = [["chat", "terminal", "order", "web", "table"][layout], effect, dark ? "dark" : "light", fontName, "\(w)x\(h)", "\(Int(size))px"]
            return Fixture(encoded: data, regions: regions, tags: tags)
        }
    }
#endif
