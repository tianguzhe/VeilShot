#if os(macOS)
    import AppKit
    import RedactCore
    import RedactRender
    import RedactVision

    @main
    struct Check {
        @MainActor
        static func sample(_ title: String, _ content: String, dark: Bool) throws -> (CGImage, CGRect) {
            let ctx = CGContext(data: nil, width: 1280, height: 460, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)!
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            let bg = dark ? NSColor(white: 0.12, alpha: 1) : .white
            bg.setFill()
            NSRect(x: 0, y: 0, width: 1280, height: 460).fill()
            for (i, string) in [title, content, "VeilShot   /   Local preview"].enumerated() {
                let font = i == 1 ? NSFont.monospacedSystemFont(ofSize: 36, weight: .regular) : NSFont.systemFont(ofSize: 28, weight: .medium)
                (string as NSString).draw(at: NSPoint(x: 64, y: 340 - i * 140), withAttributes: [.font: font, .foregroundColor: dark ? NSColor.white : NSColor.black])
            }
            // For single-field samples scan the middle row, skipping the fixed
            // prefix. Measure the rendered ink independently of Vision.
            ctx.flush()
            guard let image = ctx.makeImage(), let ptr = ctx.data?.assumingMemoryBound(to: UInt8.self) else { throw ImageError.render }
            let prefix = ["ping ", "Email: "].first(where: content.hasPrefix) ?? ""
            let offset = (prefix as NSString).size(withAttributes: [.font: NSFont.monospacedSystemFont(ofSize: 36, weight: .regular)]).width
            var bounds = CGRect.null
            for y in 160 ..< 285 {
                let row = y * ctx.bytesPerRow
                for x in Int(64 + offset) ..< 1280 where abs(Int(ptr[row + 4 * x]) - Int(ptr[row])) > 10 {
                    bounds = bounds.union(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
            guard !bounds.isNull else { throw ImageError.render }
            return (image, bounds)
        }

        static func main() async throws {
            if CommandLine.arguments.dropFirst().first == "--benchmark" {
                do {
                    if try await !Benchmark.run(Array(CommandLine.arguments.dropFirst(2))) { exit(EXIT_FAILURE) }
                } catch {
                    print("无法完成回归，请检查参数、清单及输出文件是否已存在。", error.localizedDescription)
                    exit(EXIT_FAILURE)
                }
                return
            }
            if CommandLine.arguments.count == 3, ["--prepare", "--reserve"].contains(CommandLine.arguments[1]) {
                do { try Benchmark.prepare(URL(fileURLWithPath: CommandLine.arguments[2]), reserve: CommandLine.arguments[1] == "--reserve") }
                catch {
                    print("无法创建测试清单，请使用新目录。", error.localizedDescription)
                    exit(EXIT_FAILURE)
                }
                return
            }
            if CommandLine.arguments.dropFirst().first == "--bech" {
                let options = CommandLine.arguments.dropFirst(2)
                let paths = options.filter { !["--compact", "--secure", "--rounded", "--marker"].contains($0) }
                guard (1 ... 2).contains(paths.count), !options.contains("--rounded") || !options.contains("--marker") else {
                    print("VeilCheck --bech INPUT [NEW_OUTPUT] [--compact] [--secure] [--rounded | --marker]")
                    exit(EXIT_FAILURE)
                }
                let input = URL(fileURLWithPath: paths[0])
                let output = paths.count == 2 ? URL(fileURLWithPath: paths[1]) : nil
                let style: MaskStyle = options.contains("--rounded") ? .rounded : (options.contains("--marker") ? .marker : .solidBar)
                if try await !Regression.run(input: input, output: output, compact: options.contains("--compact"), mode: options.contains("--secure") ? .secure : .normal, style: style) { exit(EXIT_FAILURE) }
                return
            }
            let args = CommandLine.arguments.dropFirst()
            let paths = args.filter { !["--extra", "--compact", "--secure"].contains($0) }
            guard paths.count <= 1, paths.first?.hasPrefix("--") != true else {
                print("VeilCheck [--extra] [OUTPUT] [--compact] [--secure]")
                exit(EXIT_FAILURE)
            }
            let mode: ProtectionMode = args.contains("--secure") ? .secure : .normal
            let compact = args.contains("--compact")
            let folder = URL(fileURLWithPath: paths.first ?? "build/check")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let extra = folder.appendingPathComponent("scenarios")
            try FileManager.default.createDirectory(at: extra, withIntermediateDirectories: true)
            let ok = try await Scenarios.run(folder: extra, compact: compact, mode: mode)
            if args.contains("--extra") {
                if !ok { exit(EXIT_FAILURE) }
                return
            }
            let cases: [(String, String, BuiltInRule?)] = [
                ("Terminal", "ping 192.168.10.24", .ipv4),
                ("Chat", "Email: alice@example.com", .email),
                ("Browser", "https://example.org/docs", .url),
                ("Contact", "13800138000", .phoneCN),
                ("Document", "11010519491231002X", .idCardCN),
                ("Billing", "4111 1111 1111 1111", .bankCard),
                ("API", "sk-example123456789", .apiKeyPrefix),
                ("Support", "help@sample.org", .email),
                ("Server", "10.100.123.45", .ipv4),
                ("Notes", "No private data here", nil),
            ]
            var misses = ok ? 0 : 1
            for (i, item) in cases.enumerated() {
                let (image, field) = try sample(item.0, item.1, dark: i.isMultiple(of: 2))
                let start = ContinuousClock.now
                let result = try await RedactionPipeline.process(image, rules: RuleSet(), mode: mode, compact: compact)
                let boxes = result.masks
                let ok: Bool
                if let rule = item.2 {
                    guard let png = result.png else { misses += 1; print(i, "CHECK blocked"); continue }
                    let decoded = try ImageCodec.decode(png)
                    let covered = try Regression.isBlack(field, in: decoded)
                    ok = covered && boxes.map(\.kind) == [.builtin(rule)]
                } else { ok = boxes.isEmpty && (!mode.isProtected || result.png == nil) }
                if !ok { misses += 1 }
                print(i, ok ? "OK" : "CHECK", boxes.map(\.kind.label), start.duration(to: .now))
                guard ok else { continue }
                try result.png?.write(to: folder.appendingPathComponent("\(i).png"))
            }
            if try await !checkTerminal(in: folder, compact: compact, mode: mode) { misses += 1 }
            if misses > 0 { exit(EXIT_FAILURE) }
        }
    }
#else
    @main struct Check { static func main() {} }
#endif
