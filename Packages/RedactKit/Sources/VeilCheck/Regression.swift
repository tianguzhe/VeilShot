#if os(macOS)
    import AppKit
    import RedactCore
    import RedactRender
    import RedactVision

    /// Independent annotations for the seven external images. No literal values are
    /// stored. Only this test executable knows the file names and expected geometry.
    enum Regression {
        private struct Field {
            let name: String
            let bounds: CGRect
            let expected: RedactionKind?
            init(_ name: String, _ left: Int, _ top: Int, _ right: Int, _ bottom: Int, _ expected: RedactionKind? = nil) {
                self.expected = expected
                self.name = name
                bounds = CGRect(x: left, y: top, width: right - left, height: bottom - top)
            }
        }

        private struct Fixture {
            let file: String
            let width: Int
            let height: Int
            let fields: [Field]
            let keep: [Field]
        }

        private static let fixtures: [Fixture] = [
            Fixture(file: "01-chat-light", width: 1000, height: 720, fields: [
                Field("手机号", 323, 105, 479, 123, .builtin(.phoneCN)), Field("邮箱", 280, 175, 580, 197, .builtin(.email)),
                Field("卡号", 207, 245, 479, 263, .builtin(.bankCard)), Field("有效期", 553, 245, 623, 265, .builtin(.bankCard)),
                Field("身份证", 178, 385, 435, 403, .builtin(.idCardCN)),
            ], keep: [Field("时间和房间号", 32, 305, 454, 344)]),
            Fixture(file: "02-code-dark", width: 1200, height: 760, fields: [
                Field("API密钥", 186, 105, 819, 126, .builtin(.apiKeyPrefix)), Field("AWS密钥", 323, 175, 599, 192, .builtin(.apiKeyPrefix)),
                Field("数据库连接串", 256, 245, 971, 266, .builtin(.url)), Field("Slack令牌", 242, 385, 652, 406, .builtin(.apiKeyPrefix)),
            ], keep: [Field("调试开关和版本", 32, 305, 431, 342)]),
            Fixture(file: "03-browser-form", width: 1100, height: 720, fields: [
                Field("域名", 345, 17, 529, 43, .builtin(.url)), Field("用户名", 191, 115, 324, 140, .builtin(.contact)),
                Field("邮箱", 145, 187, 429, 211, .builtin(.email)), Field("国际电话", 146, 260, 399, 278, .builtin(.phoneIntl)), Field("地址", 178, 331, 580, 354, .builtin(.contact)),
            ], keep: [Field("日期和套餐", 40, 395, 580, 432)]),
            Fixture(file: "04-terminal-log", width: 1300, height: 800, fields: [
                Field("公网IP", 547, 95, 696, 110, .builtin(.ipv4)), Field("用户", 774, 95, 835, 110, .builtin(.contact)),
                Field("令牌", 610, 157, 1113, 177, .builtin(.apiKeyPrefix)), Field("会话", 484, 219, 886, 234, .builtin(.apiKeyPrefix)),
                Field("内网IP", 522, 343, 620, 358, .builtin(.ipv4)), Field("密码", 813, 343, 899, 358, .builtin(.password)),
            ], keep: [Field("日志时间和等级", 28, 90, 354, 361), Field("路径和状态码", 370, 276, 709, 305),
                      Field("用户标签", 712, 95, 759, 110), Field("令牌标签", 535, 157, 595, 173), Field("密码标签", 699, 343, 797, 358)]),
            Fixture(file: "05-order", width: 1100, height: 760, fields: [
                Field("姓名", 132, 115, 264, 139, .builtin(.contact)), Field("手机号", 418, 116, 580, 134, .builtin(.phoneCN)),
                Field("邮箱", 146, 187, 385, 211, .builtin(.email)), Field("卡号", 131, 260, 415, 278, .builtin(.bankCard)), Field("运单号", 192, 332, 414, 350, .builtin(.tracking)),
            ], keep: [Field("金额和日期", 40, 399, 580, 430)]),
            Fixture(file: "06-share-qr", width: 1100, height: 760, fields: [
                Field("重置链接", 103, 105, 792, 126, .builtin(.url)), Field("IPv6", 116, 175, 502, 192, .builtin(.ipv6)),
                Field("MAC", 102, 245, 335, 262, .builtin(.macAddress)), Field("WiFi密码", 242, 315, 625, 336, .builtin(.password)),
                Field("方阵", 820, 420, 1073, 673, .suspectedMatrix),
            ], keep: [Field("会议备注", 32, 377, 435, 410)]),
            Fixture(file: "sensitive-test", width: 1200, height: 800, fields: [
                Field("SSH地址", 205, 96, 406, 115, .builtin(.ipv4)), Field("Bearer令牌", 551, 159, 1000, 184, .builtin(.apiKeyPrefix)),
                Field("链接片段", 1037, 159, 1200, 184, .builtin(.url)), Field("邮箱", 143, 223, 500, 248, .builtin(.email)),
                Field("手机号", 645, 224, 813, 243, .builtin(.phoneCN)), Field("身份证", 97, 288, 375, 307, .builtin(.idCardCN)),
                Field("卡号", 518, 288, 813, 307, .builtin(.bankCard)), Field("JWT", 111, 351, 1200, 376, .builtin(.jwt)),
                Field("GitHub令牌", 253, 415, 814, 440, .builtin(.apiKeyPrefix)), Field("域名", 158, 479, 389, 499, .builtin(.url)),
                Field("IPv6", 519, 480, 970, 499, .builtin(.ipv6)), Field("密码", 191, 544, 390, 567, .builtin(.password)),
                Field("车牌", 534, 544, 641, 568, .builtin(.licensePlateCN)),
            ], keep: [Field("版本和订单号", 32, 600, 939, 635)]),
        ]

        /// Check the actual re-decoded PNG, including both ends of each field.
        static func isBlack(_ region: CGRect, in image: CGImage) throws -> Bool {
            guard let crop = image.cropping(to: region),
                  let ctx = CGContext(data: nil, width: crop.width, height: crop.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
                  let data = ctx.data else { throw ImageError.render }
            ctx.draw(crop, in: CGRect(origin: .zero, size: region.size))
            let rgb = data.assumingMemoryBound(to: UInt8.self)
            for y in 0 ..< crop.height {
                for x in 0 ..< crop.width {
                    let offset = y * ctx.bytesPerRow + x * 4
                    if rgb[offset] != 0 || rgb[offset + 1] != 0 || rgb[offset + 2] != 0 || rgb[offset + 3] != 255 { return false }
                }
            }
            return true
        }

        private static func pixels(_ bounds: CGRect, in image: CGImage) throws -> Data {
            guard let crop = image.cropping(to: bounds),
                  let ctx = CGContext(data: nil, width: crop.width, height: crop.height, bitsPerComponent: 8, bytesPerRow: crop.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
                  let buffer = ctx.data else { throw ImageError.render }
            ctx.draw(crop, in: CGRect(origin: .zero, size: bounds.size))
            return Data(bytes: buffer, count: ctx.bytesPerRow * crop.height)
        }

        static func run(input: URL, output: URL?, compact: Bool, mode: ProtectionMode, style: MaskStyle) async throws -> Bool {
            var rules = RuleSet()
            rules.style = style
            if let output {
                guard output.resolvingSymlinksInPath().standardizedFileURL.path != input.resolvingSymlinksInPath().standardizedFileURL.path else { throw CocoaError(.fileWriteInvalidFileName) }
                try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            }
            var total = 0, passed = 0, controls = 0, falsePositives = 0
            for fixture in fixtures {
                let file = fixture.file + ".png"
                let image = try ImageCodec.decode(Data(contentsOf: input.appendingPathComponent(file)), maxEdge: compact ? 1600 : nil)
                guard image.width == fixture.width, image.height == fixture.height else { throw ImageError.size }
                let result = try await RedactionPipeline.process(image, rules: rules, mode: mode, compact: compact)
                let boxes = result.masks
                guard let png = result.png else { return false }
                let decoded = try ImageCodec.decode(png)
                guard decoded.width == image.width, decoded.height == image.height else { throw ImageError.render }
                let masks = boxes.map { $0.rect.flippedUnit.applying(.init(scaleX: CGFloat(image.width), y: CGFloat(image.height))).integral }
                var missed: [String] = []
                for field in fixture.fields {
                    let matches = boxes.indices.filter { masks[$0].intersects(field.bounds) }
                    guard let kind = field.expected, matches.contains(where: { boxes[$0].kind == kind && masks[$0].contains(field.bounds) }) else {
                        missed.append(field.name + "（类别或边界不符）" + matches.map { boxes[$0].kind.label }.joined(separator: ","))
                        continue
                    }
                    if try !isBlack(field.bounds, in: decoded) {
                        let overlap = masks.contains { $0.intersects(field.bounds) }
                        missed.append(field.name + (overlap ? "（部分）" : "（未遮）"))
                    }
                }
                let hits = try fixture.keep.filter { area in
                    if masks.contains(where: { $0.intersects(area.bounds) }) { return true }
                    // Include decorative edges outside the verified rectangle.
                    return try pixels(area.bounds, in: image) != pixels(area.bounds, in: decoded)
                }
                let unexpected = masks.filter { mask in !fixture.fields.contains { $0.bounds.intersects(mask) } }
                let count = fixture.fields.count - missed.count
                total += fixture.fields.count
                passed += count
                controls += fixture.keep.count
                falsePositives += hits.count + unexpected.count
                print(fixture.file, "\(count)/\(fixture.fields.count)", missed, "对照误遮", hits.map(\.name), "多余框", unexpected.count)
                if let output, missed.isEmpty, hits.isEmpty, unexpected.isEmpty {
                    try png.write(to: output.appendingPathComponent(file), options: .withoutOverwriting)
                }
            }
            print("字段 \(passed)/\(total)，对照区 \(controls)，误遮或多余框 \(falsePositives)")
            return passed == total && falsePositives == 0
        }
    }
#endif
