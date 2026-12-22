#if os(macOS)
    import CoreGraphics
    import CryptoKit
    import Foundation
    import RedactCore
    import RedactRender
    import RedactVision

    @MainActor
    enum Benchmark {
        struct Entry: Codable {
            let seed: UInt64
            let fingerprint: String
        }

        static let count = 300

        static func fingerprint(_ fixture: RandomScenes.Fixture) -> String {
            var hash = SHA256()
            hash.update(data: fixture.encoded)
            for region in fixture.regions {
                hash.update(data: Data("\(region.field.variant) \(region.field.kind?.rawValue ?? "-") \(region.rect)".utf8))
            }
            return Data(hash.finalize()).base64EncodedString()
        }

        static func prepare(_ directory: URL, reserve: Bool) throws {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var seen = Set<String>()
            var seeds = Set<UInt64>()
            for split in reserve ? ["blind"] : ["dev", "blind"] {
                var entries: [Entry] = []
                for i in 0 ..< count {
                    let seed = UInt64.random(in: .min ... .max)
                    let digest = try autoreleasepool { try fingerprint(RandomScenes.generate(seed, index: i)) }
                    guard seen.insert(digest).inserted, seeds.insert(seed).inserted else { throw ImageError.input }
                    entries.append(Entry(seed: seed, fingerprint: digest))
                    if (i + 1).isMultiple(of: 50) { progress("\(split) \(i + 1)/\(count)") }
                }
                try JSONEncoder().encode(entries).write(to: directory.appendingPathComponent(split + ".json"), options: .withoutOverwriting)
            }
        }

        static func progress(_ message: String) {
            FileHandle.standardOutput.write(Data((message + "\n").utf8))
        }
    }
#endif
#if os(macOS)
    extension Benchmark {
        struct Score: Codable {
            let index: Int
            let tags: [String]
            let targets: [String]
            let controls: [String]
            let masks: Int
            let hits: Int
            let full: Int
            let over: Int
            let issues: [String]
        }

        static func evaluate(_ fixture: RandomScenes.Fixture, index: Int, image: CGImage, boxes: [RedactionBox]) throws -> Score {
            let width = CGFloat(image.width), height = CGFloat(image.height)
            let png = try ImageCodec.encode(Renderer.render(image, boxes: boxes))
            let output = try ImageCodec.decode(png)
            guard output.width == image.width, output.height == image.height else { throw ImageError.render }
            let masks = boxes.map { $0.rect.flippedUnit.applying(.init(scaleX: width, y: height)).integral }
            var unused = Set(boxes.indices)
            var issues: [String] = [], targets: [String] = [], controls: [String] = []
            var hits = 0, full = 0, over = 0
            for region in fixture.regions {
                let target = region.rect
                let name = region.field.variant
                let overlaps = boxes.indices.filter { masks[$0].intersects(target) }
                guard let rule = region.field.kind else {
                    controls.append(name)
                    if !overlaps.isEmpty { over += 1; issues.append(name + " over") }
                    continue
                }
                targets.append(name)
                func area(_ rect: CGRect) -> CGFloat { rect.width * rect.height }
                let matches = overlaps.filter { unused.contains($0) && boxes[$0].kind == .builtin(rule) && area(masks[$0].intersection(target)) >= 0.5 * area(target) }
                guard let best = matches.max(by: { area(masks[$0].intersection(target)) < area(masks[$1].intersection(target)) }) else {
                    issues.append(name + (overlaps.isEmpty ? " miss" : " unmatched"))
                    continue
                }
                unused.remove(best)
                hits += 1
                let rect = masks[best]
                if rect.contains(target), try Regression.isBlack(target, in: output) {
                    full += 1
                } else {
                    let gaps = [rect.minX - target.minX, rect.minY - target.minY, target.maxX - rect.maxX, target.maxY - rect.maxY].map { String(max(0, Int($0))) }
                    issues.append(name + " partial " + gaps.joined(separator: ","))
                }
            }
            issues += unused.sorted().map { "extra " + boxes[$0].kind.label }
            return Score(index: index, tags: fixture.tags, targets: targets, controls: controls, masks: masks.count, hits: hits, full: full, over: over, issues: issues)
        }

        static func run(_ args: [String]) async throws -> Bool {
            guard args.count >= 3, ["dev", "blind"].contains(args[0]) else { throw ImageError.input }
            let split = args[0], base = URL(fileURLWithPath: args[1]), result = URL(fileURLWithPath: args[2])
            let plan = try Data(contentsOf: base.appendingPathComponent(split + ".json"))
            let entries = try JSONDecoder().decode([Entry].self, from: plan)
            guard entries.count == count, Set(entries.map(\.fingerprint)).count == count else { throw ImageError.input }
            var indices = Array(entries.indices)
            if args.count > 3 {
                guard split == "dev" else { throw ImageError.input }
                indices = try args.dropFirst(3).map { s in
                    guard let i = Int(s), entries.indices.contains(i) else { throw ImageError.input }
                    return i
                }
            }
            var scores: [Score] = []
            for i in indices {
                let entry = entries[i]
                let fixture = try autoreleasepool { try RandomScenes.generate(entry.seed, index: i) }
                guard fingerprint(fixture) == entry.fingerprint else {
                    progress("样本指纹不符 \(i)")
                    throw ImageError.input
                }
                let image = try ImageCodec.decode(fixture.encoded)
                let boxes = try await Detector.detect(image, rules: RuleSet())
                let row = try autoreleasepool { try evaluate(fixture, index: i, image: image, boxes: boxes) }
                scores.append(row)
                if split == "dev",!row.issues.isEmpty { progress("\(i) \(row.tags.joined(separator: " ")) \(row.issues)") }
                if scores.count.isMultiple(of: 25) { progress("\(split) \(scores.count)/\(indices.count)") }
            }
            let encoded = JSONEncoder()
            encoded.outputFormatting = [.sortedKeys, .prettyPrinted]
            try encoded.encode(scores).write(to: result, options: .withoutOverwriting)
            let targets = scores.reduce(0) { $0 + $1.targets.count }, controls = scores.reduce(0) { $0 + $1.controls.count }
            let masks = scores.reduce(0) { $0 + $1.masks }, hits = scores.reduce(0) { $0 + $1.hits }, full = scores.reduce(0) { $0 + $1.full }, over = scores.reduce(0) { $0 + $1.over }
            let passed = scores.filter(\.issues.isEmpty).count
            progress("\(split) 全对 \(passed)/\(scores.count) 召回 \(hits)/\(targets) 精确 \(hits)/\(masks) 完整 \(full)/\(targets) 误遮 \(over)/\(controls)")
            if args.count > 3 { return passed == scores.count }
            guard targets == 720, controls == 780, masks > 0 else { return false }
            return hits * 100 >= targets * 98 && hits * 100 >= masks * 98 && full * 100 >= targets * 99 && over * 100 <= controls
        }
    }
#endif
