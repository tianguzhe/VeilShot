import RedactCore
import SwiftData
import SwiftUI

@Model
final class HistoryEntry {
    var created: Date
    var counts: [String: Int]

    init(boxes: [RedactionBox]) {
        created = Date()
        counts = Dictionary(grouping: boxes.filter(\.enabled), by: { $0.kind.label }).mapValues(\.count)
    }
}

@MainActor @Observable
final class History {
    static let shared = History()
    private(set) var container: ModelContainer?
    var error: String?

    private init() {
        do {
            #if os(iOS)
                let group = ModelConfiguration.GroupContainer.identifier("group.app.veilshot.rules")
            #else
                let group = ModelConfiguration.GroupContainer.none
            #endif
            let configuration = ModelConfiguration("VeilShotHistory", groupContainer: group, cloudKitDatabase: .none)
            container = try ModelContainer(for: HistoryEntry.self, configurations: configuration)
        } catch { self.error = "记录存储不可用，图片处理仍可使用。" }
    }

    func record(_ boxes: [RedactionBox]) {
        guard let context = container?.mainContext else { return }
        context.insert(HistoryEntry(boxes: boxes))
        do { try context.save() }
        catch {
            context.rollback()
            self.error = "无法保存本次记录。"
        }
    }

    func clear() {
        guard let context = container?.mainContext else { return }
        do { try context.delete(model: HistoryEntry.self); try context.save() }
        catch { self.error = "无法清空记录。" }
    }
}

struct HistoryScreen: View {
    @State private var history = History.shared
    var body: some View {
        Group {
            if let container = history.container {
                HistoryList().modelContainer(container)
            } else {
                ContentUnavailableView("记录不可用", systemImage: "externaldrive.badge.exclamationmark", description: Text(history.error ?? ""))
            }
        }.navigationTitle("处理记录").errorAlert($history.error)
    }
}

private struct HistoryList: View {
    @Query(sort: \HistoryEntry.created, order: .reverse) private var entries: [HistoryEntry]
    @State private var clearing = false
    var body: some View {
        List {
            Section {
                ForEach(entries) { entry in
                    HStack(spacing: 14) {
                        VStack(spacing: 2) {
                            Text("\(entry.counts.values.reduce(0, +))").font(.title2.bold().monospacedDigit())
                            Text("处遮蔽").font(.caption)
                        }.foregroundStyle(Color.veil).frame(minWidth: 52, minHeight: 54)
                            .background(Color.veil.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
                        VStack(alignment: .leading, spacing: 5) {
                            Text(entry.counts.isEmpty ? "未遮蔽" : entry.counts.map { "\($0.key) × \($0.value)" }.sorted().joined(separator: "、")).font(.headline)
                            Text(entry.created.formatted(date: .abbreviated, time: .standard)).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }.padding(.vertical, 8).accessibilityElement(children: .combine)
                }
            } footer: {
                if !entries.isEmpty { Text("仅保存处理时间、类型和数量。") }
            }
        }
        .overlay {
            if entries.isEmpty {
                VStack(spacing: 12) {
                    Image("VeilMark").resizable().scaledToFit().frame(width: 86, height: 86).accessibilityHidden(true)
                    Text("暂无处理记录").font(.title2.bold()).foregroundStyle(Color.ink)
                    Text("导出后，这里只保留时间、类型和数量。").foregroundStyle(Color.detailInk)
                }.multilineTextAlignment(.center).padding(20).frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background { PaperCanvas(welcome: true).ignoresSafeArea() }
            }
        }
        .toolbar { Button("清空", role: .destructive) { clearing = true }.disabled(entries.isEmpty) }
        .confirmationDialog("清空所有记录？", isPresented: $clearing) {
            Button("清空记录", role: .destructive) { History.shared.clear() }
        }
    }
}
