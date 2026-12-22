import RedactCore
import RedactRender
import RedactVision
import SwiftUI

@MainActor @Observable
final class Preferences {
    private(set) var rules = RuleSet()
    var mode = ProtectionMode.secure {
        didSet { local.set(mode.rawValue, forKey: "protection.mode") }
    }

    var error: String?
    #if os(iOS)
        private let local = UserDefaults(suiteName: "group.app.veilshot.rules") ?? .standard
    #else
        private let local = UserDefaults.standard
    #endif
    #if CLOUD_RULES
        private let cloud = NSUbiquitousKeyValueStore.default
        private(set) var syncing = false

        func setSync(_ flag: Bool) {
            syncing = flag
            local.set(flag, forKey: "sync")
            guard flag else { return }
            cloud.synchronize()
            if cloud.data(forKey: key) != nil { receive() }
            else { update { _ in } }
        }

        private func receive() {
            guard syncing, let data = cloud.data(forKey: key) else { return }
            do {
                let decoded = try RuleSet.decode(data)
                rules = decoded
                local.set(data, forKey: key)
            } catch { self.error = error.localizedDescription }
        }
    #endif
    private let key = "rules.v1"

    init() {
        mode = ProtectionMode(rawValue: local.string(forKey: "protection.mode") ?? "") ?? .secure
        if let data = local.data(forKey: key) {
            do { rules = try RuleSet.decode(data) }
            catch { self.error = error.localizedDescription }
        }
        #if CLOUD_RULES
            syncing = local.bool(forKey: "sync")
            if syncing {
                cloud.synchronize()
                receive()
            }
            NotificationCenter.default.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: cloud, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.receive() }
            }
        #endif
    }

    func update(_ transform: (inout RuleSet) -> Void) {
        var next = rules
        transform(&next)
        do {
            try next.validate()
            let data = try JSONEncoder().encode(next)
            guard data.count <= 900_000 else { throw RuleError.invalid }
            local.set(data, forKey: key)
            rules = next
            #if CLOUD_RULES
                if syncing { cloud.set(data, forKey: key) }
            #endif
        } catch { self.error = error.localizedDescription }
    }

    func binding<T>(_ path: WritableKeyPath<RuleSet, T>) -> Binding<T> {
        Binding(get: { self.rules[keyPath: path] }, set: { value in self.update { $0[keyPath: path] = value } })
    }
}

@MainActor @Observable
final class Editor {
    private(set) var source: CGImage?
    private var edits: [RedactionBox] = []
    private var rules = RuleSet()
    private var compact = false
    private var needsDetection = false
    private(set) var mode = ProtectionMode.secure
    var style: MaskStyle { mode.resolvedStyle(rules.style) }
    var color: BarColor { rules.color }
    private var work: Task<Void, Never>?
    private var snapshot: RedactionResult?
    private(set) var preview: CGImage?
    private(set) var supplementary = Set<UUID>()
    var busy = false
    var error: String?
    var hovered: UUID?
    var notice: String?

    // Keep the displayed image during edits. Never expose that previous frame to export.
    var result: RedactionResult? { busy ? nil : snapshot }
    var output: CGImage? { result?.image }
    var png: Data? { result?.png }
    var canExport: Bool { png != nil }
    var loading: Bool { busy && preview == nil }
    var failed: Bool { !busy && source != nil && snapshot == nil }
    var boxes: [RedactionBox] {
        if let snapshot { return snapshot.masks }
        guard let source else { return [] }
        return (try? mode.masks(for: edits, width: source.width, height: source.height)) ?? []
    }

    /// Boxes from the top of the image to the bottom. Vision coordinates grow upward.
    var boxesTopDown: [RedactionBox] { boxes.sorted { $0.rect.midY > $1.rect.midY } }

    var count: Int { boxes.filter(\.enabled).count }
    var status: String {
        if failed { return "处理未完成，已阻止导出" }
        if busy, mode.isProtected { return "正在复检遮罩…" }
        if mode.isProtected {
            if count == 0 { return "未发现敏感内容，请手动框选后导出" }
            return supplementary.isEmpty ? "复检完成，遮罩像素已校验" : "复检补遮 \(supplementary.count) 处，像素已校验"
        }
        return "普通模式不复检，请核对后导出"
    }

    func reset() {
        work?.cancel()
        work = nil
        busy = false
        source = nil
        preview = nil
        snapshot = nil
        edits = []
        supplementary = []
        needsDetection = false
        hovered = nil
        notice = nil
        error = nil
    }

    func load(_ data: Data, rules: RuleSet, compact: Bool = false, mode: ProtectionMode = .secure) {
        reset()
        self.rules = rules
        self.compact = compact
        self.mode = mode
        busy = true
        needsDetection = true
        work = Task {
            do {
                let image = try await Task.detached { try ImageCodec.decode(data, maxEdge: compact ? 1600 : nil) }.value
                try Task.checkCancellation()
                source = image
                try await update(image)
            } catch { handle(error) }
        }
    }

    func setMode(_ value: ProtectionMode) {
        guard value != mode, !loading else { return }
        mode = value
        if value.isProtected {
            for i in edits.indices { edits[i].enabled = true }
        }
        render()
    }

    func toggle(_ id: UUID) {
        guard !mode.isProtected, !loading, let i = edits.firstIndex(where: { $0.id == id }) else { return }
        edits[i].enabled.toggle()
        render()
    }

    func changeStyle(_ value: MaskStyle, for id: UUID? = nil) {
        guard !loading, !mode.isProtected || (value.supportsVerification && id == nil) else { return }
        if id == nil { rules.style = value }
        for i in edits.indices where id == nil || edits[i].id == id { edits[i].style = value }
        render()
    }

    func changeColor(_ value: BarColor) {
        guard !loading, color != value else { return }
        rules.color = value
        render()
    }

    func add(_ rect: CGRect) {
        guard !loading, source != nil, !rect.intersection(.unitRect).isEmpty else { return }
        edits.append(RedactionBox(rect, style: rules.style))
        render()
    }

    func remove(_ id: UUID) {
        guard !loading, edits.contains(where: { $0.id == id && $0.kind == .manual }) else { return }
        edits.removeAll { $0.id == id }
        render()
    }

    func render() {
        guard let source else { return }
        work?.cancel()
        busy = true
        snapshot = nil
        notice = nil
        error = nil
        work = Task {
            do {
                // Coalesce rapid edits and keep row identities stable throughout.
                try await Task.sleep(for: .milliseconds(60))
                try await update(source)
            } catch { handle(error) }
        }
    }

    private func update(_ image: CGImage) async throws {
        if needsDetection {
            let detected = try await Detector.detect(image, rules: rules, compact: compact)
            try Task.checkCancellation()
            edits = detected + edits.filter { $0.kind == .manual }
            needsDetection = false
        }
        let next = try await RedactionPipeline.process(image, rules: rules, mode: mode, compact: compact, edits: edits)
        try Task.checkCancellation()
        edits = next.edits
        supplementary.formUnion(next.repaired)
        preview = next.image
        snapshot = next
        busy = false
    }

    private func handle(_ problem: Error) {
        guard !Task.isCancelled else { return }
        snapshot = nil
        busy = false
        error = problem.localizedDescription
    }
}

extension View {
    func errorAlert(_ message: Binding<String?>) -> some View {
        alert("VeilShot", isPresented: Binding(get: { message.wrappedValue != nil }, set: { if !$0 { message.wrappedValue = nil }})) {
            Button("好", role: .cancel) {}
        } message: { Text(message.wrappedValue ?? "") }
    }
}
