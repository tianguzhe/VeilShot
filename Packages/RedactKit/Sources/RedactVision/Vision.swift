import CoreImage
import RedactCore
import Vision

public enum Detector {
    public static func detect(_ original: CGImage, rules: RuleSet, compact: Bool = false) async throws -> [RedactionBox] {
        let image = try downsample(original, limit: compact ? 1600 : 3000)
        let engine = try RuleEngine(rules)
        if compact {
            let words = try text(image, rules, engine, limit: compact ? 1600 : 3000)
            try Task.checkCancellation()
            return try RuleEngine.merge(words + faces(image, rules) + codes(image, rules))
        }
        async let words = text(image, rules, engine, limit: compact ? 1600 : 3000)
        async let people = faces(image, rules)
        async let symbols = codes(image, rules)
        let boxes = try await words + people + symbols
        try Task.checkCancellation()
        return RuleEngine.merge(boxes)
    }

    private static func downsample(_ image: CGImage, limit: Int) throws -> CGImage {
        let factor = Double(limit) / Double(max(image.width, image.height))
        guard factor < 1 else { return image }
        let w = max(1, Int(Double(image.width) * factor)), h = max(1, Int(Double(image.height) * factor))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw CocoaError(.coderInvalidValue) }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let result = ctx.makeImage() else { throw CocoaError(.coderInvalidValue) }
        return result
    }

    private static let ci = CIContext(options: [.cacheIntermediates: false])

    /// Normalize the luminance of text screenshots before a supplementary OCR
    /// pass. Use the same scale in both axes so unit coordinates remain valid.
    private static func enhanced(_ image: CGImage, limit: Int) -> CGImage? {
        guard let sample = CGContext(data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let data = sample.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        sample.draw(image, in: CGRect(x: 0, y: 0, width: 16, height: 16))
        var dark = 0
        for y in 0 ..< 16 {
            for x in 0 ..< 16 where data[y * sample.bytesPerRow + x] < 128 { dark += 1 }
        }
        let scale = min(1.6, CGFloat(limit) / CGFloat(max(image.width, image.height)))
        var input = CIImage(cgImage: image)
        if dark > 128 { input = input.applyingFilter("CIColorInvert") }
        let scaled = input.transformed(by: .init(scaleX: scale, y: scale))
        let contrast = scaled.clampedToExtent().applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0, kCIInputContrastKey: 1.25])
        let sharp = contrast.applyingFilter("CIUnsharpMask", parameters: [kCIInputRadiusKey: 1.6, kCIInputIntensityKey: 0.9])
        return ci.createCGImage(sharp, from: scaled.extent.integral)
    }

    private static func text(_ image: CGImage, _ rules: RuleSet, _ engine: RuleEngine, limit: Int) throws -> [RedactionBox] {
        guard !rules.enabled.isSubset(of: [.face, .qrCode, .barcode]) || rules.custom.contains(where: \.enabled) else { return [] }
        // Vision's first language drives script recognition. Latin-first OCR can
        // drop entire Chinese labels, while Chinese-first OCR can join digits
        // and punctuation in credentials. Run sequentially to limit peak memory.
        let latin = try recognize(image, engine, languages: ["en-US", "zh-Hans"])
        try Task.checkCancellation()
        let chinese = try recognize(image, engine, languages: ["zh-Hans", "en-US"])
        try Task.checkCancellation()
        var all = latin.boxes + chinese.boxes
        var exclusions = latin.exclusions + chinese.exclusions
        if let retry = enhanced(image, limit: limit) {
            let extra = try recognize(retry, engine, languages: ["zh-Hans", "en-US"])
            all += extra.boxes
            exclusions += extra.exclusions
        }
        // A whole-line mask can also contain another legitimate address.
        if rules.wholeLine { return all }
        return all.filter { box in
            !exclusions.contains { $0.rejects(box) }
        }
    }

    private static func recognize(_ image: CGImage, _ engine: RuleEngine, languages: [String]) throws -> (boxes: [RedactionBox], exclusions: [RuleEngine.Exclusion]) {
        let request = VNRecognizeTextRequest()
        request.recognitionLanguages = languages
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: image).perform([request])
        var output: [RedactionBox] = []
        var exclusions: [RuleEngine.Exclusion] = []
        let observations = request.results ?? []
        for observation in observations {
            guard let candidate = observation.topCandidates(1).first else { continue }
            let line = observation.boundingBox
            let text = candidate.string
            let analysis = engine.analyze(in: text, line: line) { range in
                guard let rect = try? candidate.boundingBox(for: range)?.boundingBox, !rect.isEmpty else { return nil }
                // When Vision reports the entire key=value word, split within
                // that word. The shared padding below covers the start of the value.
                let prefix = text[..<range.lowerBound]
                if prefix.last == "=", text[range].allSatisfy({ $0.isASCII && !$0.isWhitespace }) {
                    let start = prefix.lastIndex(where: { $0.isWhitespace }).map { prefix.index(after: $0) } ?? prefix.startIndex
                    let key = prefix[start...]
                    if key.count >= 4, key.dropLast().allSatisfy({ $0.isASCII && ($0.isLetter || $0 == "_") }),
                       let word = try? candidate.boundingBox(for: key.startIndex ..< range.upperBound)?.boundingBox,
                       abs(word.minX - rect.minX) < line.height * 0.25
                    {
                        let unit = word.width / CGFloat(key.count + text[range].count)
                        let inset = unit * CGFloat(key.count)
                        if inset < rect.width {
                            return CGRect(x: rect.minX + inset, y: rect.minY, width: rect.width - inset, height: rect.height)
                        }
                    }
                }
                // Accurate OCR can return the whole word even for a small substring.
                let fraction = Double(candidate.string[range].utf16.count) / Double(candidate.string.utf16.count)
                if rect.width > line.width * (fraction * 1.5 + 0.08) { return nil }
                return rect
            }
            exclusions += analysis.exclusions
            var boxes = analysis.boxes
            // OCR sometimes separates a field label, or breaks an account at
            // a faint underscore. Only consider the nearest same-line fragment.
            let separator = text.last.map { ":：=＝".contains($0) } ?? false
            let tail = boxes.last { ($0.kind == .builtin(.contact) || $0.kind == .builtin(.password)) && $0.matchedText.map(text.hasSuffix) == true }
            let phonePrefix = text.contains("+") || text.contains("＋")
            if separator || tail != nil || phonePrefix {
                let gap = 1.8 * line.height * CGFloat(image.height) / CGFloat(image.width)
                let nearby = observations.filter { other in
                    let rect = other.boundingBox
                    return other !== observation && rect.minX >= line.maxX - gap * 0.22 && rect.minX <= line.maxX + gap &&
                        abs(rect.midY - line.midY) < line.height * 0.45 && rect.height > line.height * 0.45
                }
                if let next = nearby.min(by: { $0.boundingBox.minX < $1.boundingBox.minX }),
                   let fragment = next.topCandidates(1).first,
                   case let suffix = fragment.string
                {
                    let numeric = (2 ... 8).contains(suffix.count) && suffix.allSatisfy(\.isNumber)
                    let address = text.contains("地址") && suffix.contains(where: \.isNumber) && suffix.contains(where: { !$0.isASCII && $0.isLetter })
                    let joined = text + " " + suffix
                    let right = next.boundingBox
                    let pair = engine.analyze(in: joined, line: line.union(right)) { range in
                        let span = NSRange(range, in: joined)
                        if span.location > text.utf16.count {
                            let offset = span.location - text.utf16.count - 1
                            if let part = Range(NSRange(location: offset, length: span.length), in: suffix),
                               let rect = try? fragment.boundingBox(for: part)?.boundingBox, !rect.isEmpty { return rect }
                            return right
                        }
                        if span.location + span.length <= text.utf16.count { return nil }
                        if let tail { return tail.rect.union(right) }
                        if phonePrefix, let part = Range(NSRange(location: span.location, length: text.utf16.count - span.location), in: text),
                           let rect = try? candidate.boundingBox(for: part)?.boundingBox { return rect.union(right) }
                        return nil
                    }
                    exclusions += pair.exclusions
                    if separator {
                        // Only add newly contextualized fields. Standalone matches
                        // and user patterns are processed on their own observation.
                        let standalone = engine.boxes(in: suffix, line: right)
                        boxes += pair.boxes.filter { candidate in
                            guard case .builtin = candidate.kind, candidate.rect.intersects(right) else { return false }
                            return !standalone.contains { $0.kind == candidate.kind && $0.matchedText == candidate.matchedText }
                        }
                    } else if var tail, numeric || (address && tail.kind == .builtin(.contact)) {
                        tail.rect = tail.rect.union(right)
                        boxes.append(tail)
                    } else if phonePrefix {
                        boxes += pair.boxes.filter { $0.kind == .builtin(.phoneIntl) && $0.rect.intersects(line) && $0.rect.intersects(right) }
                    }
                }
            }
            for var box in boxes {
                // A faint underscore can fall outside Vision's baseline.
                let height = max(line.height, box.rect.height)
                let padding = height * 0.15
                var rect = box.rect.insetBy(dx: -max(2 / CGFloat(image.width), line.height * 0.12), dy: -padding)
                if box.kind == .builtin(.contact) || box.kind == .builtin(.password), let value = box.matchedText,
                   value.contains("_") || (value.contains(" ") && value.last?.isNumber == true)
                {
                    let below = padding + 1 / CGFloat(image.height)
                    rect.origin.y -= below
                    rect.size.height += below
                }
                box.rect = rect.intersection(.unitRect)
                output.append(box)
            }
        }
        return (output, exclusions)
    }

    static func faceBox(_ rect: CGRect, rules: RuleSet) -> RedactionBox? {
        guard rules.enabled.contains(.face) else { return nil }
        return RedactionBox(rect.expanded(0.15), kind: .builtin(.face), style: rules.style)
    }

    static func codeBox(_ rect: CGRect, qr: Bool, rules: RuleSet) -> RedactionBox? {
        let rule: BuiltInRule = qr ? .qrCode : .barcode
        guard rules.enabled.contains(rule) else { return nil }
        return RedactionBox(rect.expanded(0.05), kind: .builtin(rule), style: rules.style)
    }

    private static func faces(_ image: CGImage, _ rules: RuleSet) throws -> [RedactionBox] {
        guard rules.enabled.contains(.face) else { return [] }
        let request = VNDetectFaceRectanglesRequest()
        try VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap { faceBox($0.boundingBox, rules: rules) }
    }

    private static func codes(_ image: CGImage, _ rules: RuleSet) throws -> [RedactionBox] {
        guard !rules.enabled.isDisjoint(with: [.qrCode, .barcode]) else { return [] }
        let request = VNDetectBarcodesRequest()
        try VNImageRequestHandler(cgImage: image).perform([request])
        let confirmed = (request.results ?? []).compactMap { codeBox($0.boundingBox, qr: $0.symbology == .qr || $0.symbology == .microQR, rules: rules) }
        let candidates = MatrixCandidate.find(in: image, rules: rules).filter { candidate in
            !confirmed.contains { $0.rect.intersects(candidate.rect) }
        }
        return confirmed + candidates
    }
}
