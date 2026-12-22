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

private extension Locale {
    /// The interface is Chinese only, so dates follow it instead of the system language.
    static let interface = Locale(identifier: "zh_Hans_CN")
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
        }.errorAlert($history.error)
    }
}

struct HistoryList: View {
    @Query(sort: \HistoryEntry.created, order: .reverse) private var entries: [HistoryEntry]
    @State private var clearing = false
    private var days: [(day: Date, entries: [HistoryEntry])] {
        Dictionary(grouping: entries) { Calendar.current.startOfDay(for: $0.created) }
            .map { (day: $0.key, entries: $0.value) }.sorted { $0.day > $1.day }
    }

    var body: some View {
        Group {
            if entries.isEmpty {
                Card {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("还没有处理记录").font(.title2.weight(.semibold)).foregroundStyle(Color.ink)
                        Text("复制、保存或分享打码图后，这里会记下时间、类型和数量。不保存图片。")
                            .foregroundStyle(Color.detailInk)
                    }.padding(26)
                }
                .frame(maxWidth: 400).padding(20).frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { Color.desk.ignoresSafeArea() }
            } else {
                SettingsPage {
                    SettingsRow(title: "只记录时间、类型和数量，不保存图片") {
                        Button("清空记录", role: .destructive) { clearing = true }.buttonStyle(.borderless)
                            .foregroundStyle(Color.exposed)
                    }
                    #if os(macOS)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    #endif
                    ForEach(days, id: \.day) { group in
                        SettingsGroup(title: group.day.formatted(.dateTime.month().day().weekday().locale(.interface))) {
                            ForEach(group.entries) { HistoryRow(entry: $0) }
                        }
                    }
                }
            }
        }
        .confirmationDialog("清空所有记录？", isPresented: $clearing) {
            Button("清空记录", role: .destructive) { History.shared.clear() }
        }
    }
}

private struct HistoryRow: View {
    let entry: HistoryEntry
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(entry.created.formatted(.dateTime.hour().minute().locale(.interface))).monospacedDigit()
                .foregroundStyle(Color.detailInk)
            Text(entry.counts.isEmpty ? "没有遮蔽内容" : entry.counts.sorted { $0.key < $1.key }.map { $0.value > 1 ? "\($0.key) \($0.value) 处" : $0.key }.joined(separator: "、"))
                .foregroundStyle(Color.ink)
            Spacer(minLength: 0)
            Text("共 \(entry.counts.values.reduce(0, +)) 处").monospacedDigit().foregroundStyle(Color.detailInk)
        }.settingsCell().accessibilityElement(children: .combine)
    }
}
