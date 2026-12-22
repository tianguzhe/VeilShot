#if os(macOS)
    import AppKit
    import CoreImage
    import RedactCore
    import RedactRender
    import RedactVision

    /// Synthetic fixtures carry only dummy data. The unmasked bitmap never leaves memory.
    @MainActor
    enum Scenarios {
        private struct Row {
            let prefix: String
            let value: String
            let kind: RedactionKind?

            init(_ prefix: String, _ value: String, _ rule: BuiltInRule) {
                self.prefix = prefix
                self.value = value
                kind = .builtin(rule)
            }

            init(_ prefix: String, _ value: String, custom: RedactRule) {
                self.prefix = prefix
                self.value = value
                kind = .custom(custom.id)
            }

            init(keep text: String) {
                prefix = ""
                value = text
                kind = nil
            }
        }

        private struct Scene {
            let id: String
            let title: String
            var dark = false
            var size: CGFloat = 28
            var scale = 1
            var mono = false
            var custom: [RedactRule] = []
            var codes = false
            let rows: [Row]
        }

        private static var scenes: [Scene] {
            let keyword = RedactRule(name: "项目代号", pattern: "sky garden")
            let serial = RedactRule(name: "工单", pattern: #"QA-\d{4}-[A-Z]{2}"#, isRegex: true)
            return [
                Scene(id: "01-delivery", title: "快递助手   /   配送详情", rows: [
                    Row("姓名：", "林小禾", .contact),
                    Row("联系电话：", "139 0000 1234", .phoneCN),
                    Row("收货地址：", "示例市云杉路 36 号", .contact),
                    Row("运单号：", "YT202603280091", .tracking),
                    Row(keep: "预计送达  14:30  至  16:00"),
                ]),
                Scene(id: "02-parking", title: "停车服务   /   临时通行", dark: true, rows: [
                    Row("车牌号：", "粤B12345", .licensePlateCN),
                    Row("手机：", "13612345678", .phoneCN),
                    Row(keep: "停车时长  2 小时 18 分钟"),
                    Row(keep: "本次支付  12.00 元"),
                ]),
                Scene(id: "03-payment", title: "支付中心   /   卡片信息", rows: [
                    Row("银行卡号：", "4111 1111 1111 1111", .bankCard),
                    Row("有效期：", "09/29", .bankCard),
                    Row("身份证号：", "11010519491231002X", .idCardCN),
                    Row(keep: "支付金额  CNY 129.80"),
                ]),
                Scene(id: "04-office", title: "Contact directory", rows: [
                    Row("Full name: ", "Morgan Reed", .contact),
                    Row("Email: ", "qa+alerts@example.org", .email),
                    Row("Phone: ", "+1 (202) 555-0143", .phoneIntl),
                    Row(keep: "Desk 18   /   Building 4   /   09:00 - 17:30"),
                ]),
                Scene(id: "05-router", title: "Network settings", dark: true, mono: true, rows: [
                    Row("Gateway: ", "192.0.2.123", .ipv4),
                    Row("IPv6: ", "2001:db8:cc::1234", .ipv6),
                    Row("MAC: ", "02-AB-34-CD-56-EF", .macAddress),
                    Row("WiFi password: ", "Blue-Desk!2027", .password),
                    Row(keep: "Channel 36    5 GHz    1200 Mbps"),
                ]),
                Scene(id: "06-small-log", title: "Worker logs   /   16 px", dark: true, size: 16, mono: true, rows: [
                    Row("08:15:12  INFO   client=", "198.51.100.24", .ipv4),
                    Row("08:15:14  WARN   token=", "demo_1234567890_example", .apiKeyPrefix),
                    Row("08:15:15  INFO   user=", "test_account", .contact),
                    Row(keep: "08:15:18  INFO   GET /v2/tasks  200  37ms"),
                    Row(keep: "08:15:20  INFO   release 3.8.7  build 2098"),
                ]),
                Scene(id: "07-secrets", title: "Environment   /   staging", size: 23, mono: true, rows: [
                    Row("DB_PASSWORD=", "test-only!42", .password),
                    Row("API_KEY=", "sk-demo-1234567890", .apiKeyPrefix),
                    Row("DATABASE_URL=", "postgresql://demo:fake@db.example.org:5432/demo", .url),
                    Row(keep: "MAX_RETRIES=3   TIMEOUT=1500"),
                ]),
                Scene(id: "08-custom", title: "Issue tracker", dark: true, custom: [keyword, serial], rows: [
                    Row("Project: ", "Sky Garden", custom: keyword),
                    Row("Ticket: ", "QA-2386-XY", custom: serial),
                    Row(keep: "Ticket: QA-123"),
                    Row(keep: "Sprint 14   /   6 tasks"),
                ]),
                Scene(id: "09-wide", title: "Operations dashboard   /   4096 px", size: 26, scale: 4, mono: true, rows: [
                    Row("Alert email: ", "ops@example.org", .email),
                    Row("Service: ", "https://status.example.org/health", .url),
                    Row("IPv4: ", "203.0.113.42", .ipv4),
                    Row(keep: "Requests 12,345   /   success 99.98%"),
                ]),
                Scene(id: "10-codes", title: "Visitor pass   /   Test", codes: true, rows: [
                    Row(keep: "North lobby"),
                    Row(keep: "Gate 3"),
                    Row(keep: "09:30 - 14:00"),
                ]),
                Scene(id: "11-receipt", title: "收款记录   /   普通数字", rows: [
                    Row(keep: "订单号：202601080035"),
                    Row(keep: "交易时间：2026-01-08  13:05:42"),
                    Row(keep: "金额：￥129.00"),
                    Row(keep: "门店编号：0158"),
                ]),
                Scene(id: "12-release", title: "Release notes", dark: true, mono: true, rows: [
                    Row(keep: "Version: 1.2.3.4"),
                    Row(keep: "Build: 20260815"),
                    Row(keep: "Order: 12345678901234567890123456789012"),
                    Row(keep: "Commit: 2abc491"),
                    Row(keep: "Retry in 30 seconds"),
                ]),
            ]
        }

        private struct Region {
            let rect: CGRect // independent pixel coordinates, top-left
            let kind: RedactionKind?
        }

        private static func generate(_ scene: Scene) throws -> (CGImage, [Region]) {
            let s = CGFloat(scene.scale)
            let w = 1024 * scene.scale, h = 580 * scene.scale
            guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
                let bytes = ctx.data?.assumingMemoryBound(to: UInt8.self) else { throw ImageError.render }
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            let frame = CGRect(x: 0, y: 0, width: w, height: h)
            let background: CGFloat = scene.dark ? 0.11 : 0.98
            NSColor(white: background, alpha: 1).setFill()
            frame.fill()
            let band = CGRect(x: 0, y: frame.height - 94 * s, width: frame.width, height: 94 * s)
            NSColor(red: 0.035, green: 0.26, blue: 0.28, alpha: 1).setFill()
            band.fill()
            (scene.title as NSString).draw(at: CGPoint(x: 48 * s, y: frame.height - 66 * s), withAttributes: [
                .font: NSFont.systemFont(ofSize: 30 * s, weight: .semibold), .foregroundColor: NSColor.white,
            ])
            var regions = [Region(rect: CGRect(x: 0, y: 0, width: frame.width, height: 94 * s), kind: nil)]
            let font = scene.mono ? NSFont(name: "Menlo", size: scene.size * s)! : NSFont.systemFont(ofSize: scene.size * s)
            let ink = NSColor(white: scene.dark ? 0.93 : 0.13, alpha: 1)
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: ink]
            func inkBounds(in area: CGRect, background bg: Int) throws -> CGRect {
                guard frame.contains(area) else { throw ImageError.size }
                ctx.flush()
                var minX = w, minY = h, maxX = -1, maxY = -1
                for py in Int(area.minY) ..< Int(area.maxY) {
                    for px in Int(area.minX) ..< Int(area.maxX) {
                        if abs(Int(bytes[py * ctx.bytesPerRow + px * 4]) - bg) > 12 {
                            minX = min(px, minX); maxX = max(px, maxX)
                            minY = min(py, minY); maxY = max(py, maxY)
                        }
                    }
                }
                guard minX <= maxX, minY <= maxY else { throw ImageError.render }
                return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
            }
            for (i, row) in scene.rows.enumerated() {
                let y = CGFloat(580 - 162 - i * 84) * s
                let x = 48 * s
                let start = x + (row.prefix as NSString).size(withAttributes: attributes).width
                let width = (row.value as NSString).size(withAttributes: attributes).width
                guard start + width < frame.width - 8 * s else { throw ImageError.size }
                // Draw the value first and measure its ink before drawing the label.
                (row.value as NSString).draw(at: CGPoint(x: start, y: y), withAttributes: attributes)
                let bg = Int(bytes[ctx.bytesPerRow * Int(frame.height - y)])
                let area = CGRect(x: start - 4 * s, y: frame.height - y - 55 * s, width: width + 8 * s, height: 63 * s).integral
                try regions.append(Region(rect: inkBounds(in: area, background: bg), kind: row.kind))
                (row.prefix as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: attributes)
            }
            if scene.codes {
                let ci = CIContext()
                for (type, rule, zoom, cy) in [("CIQRCodeGenerator", BuiltInRule.qrCode, 10, 340), ("CICode128BarcodeGenerator", .barcode, 4, 124)] {
                    guard let filter = CIFilter(name: type) else { throw ImageError.render }
                    filter.setValue(Data("12345678".utf8), forKey: "inputMessage")
                    guard let source = filter.outputImage else { throw ImageError.render }
                    let code = source.transformed(by: .init(scaleX: CGFloat(zoom), y: CGFloat(zoom)))
                    guard let bitmap = ci.createCGImage(code, from: code.extent) else { throw ImageError.render }
                    let target = CGRect(x: 688 - bitmap.width / 2, y: cy - bitmap.height / 2, width: bitmap.width, height: bitmap.height)
                    ctx.draw(bitmap, in: target)
                    // The outer white quiet zone is not part of the barcode.
                    let area = CGRect(x: target.minX, y: frame.height - target.maxY, width: target.width, height: target.height)
                    try regions.append(Region(rect: inkBounds(in: area, background: 255), kind: .builtin(rule)))
                }
            }
            guard let image = ctx.makeImage() else { throw ImageError.render }
            return (image, regions)
        }

        static func run(folder: URL, compact: Bool, mode: ProtectionMode) async throws -> Bool {
            var passed = 0, targets = 0, hits = 0, controls = 0, over = 0
            for scene in scenes {
                let (source, regions) = try generate(scene)
                let image = try ImageCodec.decode(ImageCodec.encode(source), maxEdge: compact ? 1600 : nil)
                var rules = RuleSet()
                rules.custom = scene.custom
                let result = try await RedactionPipeline.process(image, rules: rules, mode: mode, compact: compact)
                let boxes = result.masks
                let pixels = CGAffineTransform(scaleX: CGFloat(image.width), y: CGFloat(image.height))
                let ratio = CGAffineTransform(scaleX: CGFloat(image.width) / CGFloat(source.width), y: CGFloat(image.height) / CGFloat(source.height))
                let decoded = try result.png.map { try ImageCodec.decode($0) } ?? result.image
                guard decoded.width == image.width, decoded.height == image.height else { throw ImageError.render }
                let masks = boxes.map { $0.rect.flippedUnit.applying(pixels).integral }
                var unused = Set(boxes.indices)
                var issues: [String] = []
                if (result.png == nil) != (mode.isProtected && regions.allSatisfy { $0.kind == nil }) { issues.append("导出状态异常") }
                for region in regions {
                    let expected = region.rect.applying(ratio).integral
                    guard let kind = region.kind else {
                        controls += 1
                        if masks.contains(where: { $0.intersects(expected) }) { issues.append("误遮"); over += 1 }
                        continue
                    }
                    targets += 1
                    if let index = unused.first(where: { boxes[$0].kind == kind && masks[$0].contains(expected) }),
                       try Regression.isBlack(expected, in: decoded)
                    {
                        unused.remove(index)
                        hits += 1
                    } else {
                        issues.append(kind.label)
                        print("CHECK", scene.id, kind.label, expected, boxes.indices.filter { masks[$0].intersects(expected) }.map { (boxes[$0].kind.label, masks[$0]) })
                    }
                }
                if !unused.isEmpty { issues.append("未配对：" + unused.map { boxes[$0].kind.label }.joined(separator: ",")) }
                print(scene.id, issues.isEmpty ? "OK" : issues.joined(separator: " / "))
                if issues.isEmpty {
                    passed += 1
                    try result.png?.write(to: folder.appendingPathComponent(scene.id + ".png"))
                }
            }
            print("新增样本 \(passed)/\(scenes.count)，字段 \(hits)/\(targets)，对照 \(controls - over)/\(controls)")
            return passed == scenes.count
        }
    }
#endif
