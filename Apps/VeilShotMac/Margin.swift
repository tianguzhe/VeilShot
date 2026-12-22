import RedactCore
import SwiftUI

enum MarginLayout {
    /// Top edge of every note, for mask centers sorted from top to bottom.
    /// Returns nil when the notes cannot fit without overlapping.
    static func tops(for targets: [CGFloat], row: CGFloat, height: CGFloat) -> [CGFloat]? {
        guard CGFloat(targets.count) * row <= height else { return nil }
        var tops = targets.map { $0 - row / 2 }
        var floor: CGFloat = 0
        for i in tops.indices {
            tops[i] = max(tops[i], floor)
            floor = tops[i] + row
        }
        var ceiling = height
        for i in tops.indices.reversed() {
            tops[i] = min(tops[i], ceiling - row)
            ceiling = tops[i]
        }
        return tops
    }

    /// Matches scaledToFit, so the leaders land on the image drawn by PreviewCanvas.
    static func fitted(_ size: CGSize, in area: CGRect) -> CGRect {
        let scale = min(area.width / size.width, area.height / size.height)
        let width = size.width * scale, height = size.height * scale
        return CGRect(x: area.midX - width / 2, y: area.midY - height / 2, width: width, height: height)
    }
}

/// The image with its findings written in the margin, each beside the area it covers.
struct AnnotatedImage: View {
    let editor: Editor
    private let row: CGFloat = 34
    private let margin: CGFloat = 236

    var body: some View {
        GeometryReader { proxy in
            let area = CGRect(x: 24, y: 24, width: max(1, proxy.size.width - margin - 68), height: max(1, proxy.size.height - 48))
            let noteX = area.maxX + 28
            let boxes = editor.loading ? [] : editor.boxesTopDown
            ZStack(alignment: .topLeading) {
                PreviewCanvas(editor: editor)
                    .frame(width: area.width, height: area.height).offset(x: area.minX, y: area.minY)
                if boxes.isEmpty {
                    if !editor.busy, !editor.failed {
                        Text("没有发现敏感内容。\n在图片上拖动，框住要遮的地方。")
                            .lineSpacing(3).foregroundStyle(Color.detailInk)
                            .frame(width: margin - 16, alignment: .leading)
                            .frame(height: area.height).offset(x: noteX, y: area.minY)
                    }
                } else if let source = editor.source {
                    let image = MarginLayout.fitted(CGSize(width: source.width, height: source.height), in: area)
                    let targets = boxes.map { image.minY + (1 - $0.rect.midY) * image.height }
                    if let tops = MarginLayout.tops(for: targets, row: row, height: proxy.size.height) {
                        ForEach(Array(boxes.enumerated()), id: \.element.id) { index, box in
                            let active = editor.hovered == box.id
                            Leader(from: CGPoint(x: active ? image.minX + box.rect.maxX * image.width : image.maxX, y: targets[index]),
                                   turn: image.maxX, to: CGPoint(x: noteX, y: tops[index] + row / 2))
                                .stroke(active ? Color.brand : Color.detailInk.opacity(0.45), lineWidth: active ? 2 : 1)
                                .allowsHitTesting(false)
                            note(box).offset(x: noteX, y: tops[index])
                        }
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 0) { ForEach(boxes) { note($0) } }.padding(.vertical, 12)
                        }.frame(width: margin).offset(x: noteX)
                    }
                }
            }
        }
    }

    private func note(_ box: RedactionBox) -> some View {
        FindingRow(editor: editor, box: box)
            .padding(.horizontal, 8).frame(width: margin, height: row)
            .background(editor.hovered == box.id ? Color.sheet : .clear, in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
            .onHover { inside in
                if inside { editor.hovered = box.id }
                else if editor.hovered == box.id { editor.hovered = nil }
            }
            .onDisappear { if editor.hovered == box.id { editor.hovered = nil } }
    }
}

private struct Leader: Shape {
    let from: CGPoint
    /// Where the line leaves the image and starts to bend toward its note.
    let turn: CGFloat
    let to: CGPoint
    func path(in _: CGRect) -> Path {
        Path { path in
            path.move(to: from)
            path.addLine(to: CGPoint(x: turn + 4, y: from.y))
            path.addLine(to: CGPoint(x: max(turn + 4, to.x - 6), y: to.y))
            path.addLine(to: to)
        }
    }
}
