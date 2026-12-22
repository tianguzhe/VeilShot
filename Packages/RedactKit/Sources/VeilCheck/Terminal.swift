#if os(macOS)
    import AppKit
    import RedactCore
    import RedactRender
    import RedactVision

    @MainActor
    extension Check {
        /// Render an unredacted synthetic terminal entirely in memory. Check field
        /// coverage in pixels, not only whether a category appeared somewhere.
        static func checkTerminal(in folder: URL, compact: Bool, mode: ProtectionMode) async throws -> Bool {
            let rows: [(String, [(BuiltInRule, String)])] = [
                ("$ ssh root@192.0.2.10", [(.ipv4, "192.0.2.10")]),
                (#"$ curl -H "Authorization: Bearer demo_value.1234567890-abcdefXYZ""#, [(.apiKeyPrefix, "demo_value.1234567890-abcdefXYZ")]),
                ("email: demo.user@example.org  phone: 13800138000", [(.email, "demo.user@example.org"), (.phoneCN, "13800138000")]),
                ("ID: 110105194912310026   card: 4111 1111 1111 1112", [(.idCardCN, "110105194912310026"), (.bankCard, "4111 1111 1111 1112")]),
                ("JWT: eyJexample.demoPayload1234567.fakeSignature123", [(.jwt, "eyJexample.demoPayload1234567.fakeSignature123")]),
                ("GitHub token: ghp_demo1234567890abcdef1234567890", [(.apiKeyPrefix, "ghp_demo1234567890abcdef1234567890")]),
                ("server: edge.lab.example.org   IPv6: 2001:db8:2:3::ab:1234", [(.url, "edge.lab.example.org"), (.ipv6, "2001:db8:2:3::ab:1234")]),
                ("password: Demo!2025   plate: □B54321", [(.password, "Demo!2025"), (.licensePlateCN, "□B54321")]),
                ("normal text: hello world, version 1.2.3, order 2025123101", []),
            ]
            let frame = CGRect(x: 0, y: 0, width: 1200, height: 800)
            let ctx = CGContext(data: nil, width: 1200, height: 800, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            NSColor(white: 0.12, alpha: 1).setFill()
            frame.fill()
            let attributes: [NSAttributedString.Key: Any] = [.font: NSFont(name: "Menlo", size: 26)!, .foregroundColor: NSColor.white]
            var expected: [(BuiltInRule, CGRect)] = []
            for (index, row) in rows.enumerated() {
                let origin = CGPoint(x: 32, y: 680 - index * 64)
                (row.0 as NSString).draw(at: origin, withAttributes: attributes)
                for (rule, value) in row.1 {
                    let start = row.0.range(of: value)!.lowerBound
                    let prefix = String(row.0[..<start]) as NSString
                    let x = origin.x + prefix.size(withAttributes: attributes).width
                    let w = (value as NSString).size(withAttributes: attributes).width
                    expected.append((rule, CGRect(x: x + 2, y: origin.y + 7, width: w - 4, height: 17)))
                }
            }
            NSGraphicsContext.restoreGraphicsState()
            let image = ctx.makeImage()!
            let result = try await RedactionPipeline.process(image, rules: RuleSet(), mode: mode, compact: compact)
            let boxes = result.masks
            guard let png = result.png else { return false }
            let decoded = try ImageCodec.decode(png)
            var ok = boxes.count == expected.count
            for (rule, rect) in expected {
                let hits = boxes.filter { $0.kind == .builtin(rule) }.map { $0.rect.applying(.init(scaleX: frame.width, y: frame.height)).integral }
                let pixels = CGRect(x: rect.minX, y: frame.height - rect.maxY, width: rect.width, height: rect.height).integral
                let covered = try Regression.isBlack(pixels, in: decoded)
                if !covered || !hits.contains(where: { $0.contains(rect) }) {
                    print("CHECK", rule.title, rect, hits)
                    ok = false
                }
            }
            print("Terminal", ok ? "OK" : "CHECK", boxes.map(\.kind.label))
            if ok {
                try png.write(to: folder.appendingPathComponent("terminal.png"))
            }
            return ok
        }
    }
#endif
