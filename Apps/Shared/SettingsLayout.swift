import SwiftUI

// The grouped Form on macOS ignores row backgrounds, so settings there are laid out as
// plain cards. iOS keeps the system list, which already matches the rest of the platform.

struct SettingsPage<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        #if os(macOS)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 26) { content() }
                    .padding(.horizontal, 28).padding(.top, 4).padding(.bottom, 28)
            }
        #else
            Form { content() }
        #endif
    }
}

struct SettingsGroup<Content: View, Accessory: View>: View {
    let title: String
    var footer: String?
    @ViewBuilder let content: () -> Content
    @ViewBuilder let accessory: () -> Accessory

    var body: some View {
        #if os(macOS)
            VStack(alignment: .leading, spacing: 8) {
                header.padding(.horizontal, 4)
                // The gap between opaque rows shows the backing color as a hairline.
                VStack(spacing: 1) { content() }
                    .background(Color.ink.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .shadow(color: Color.visor.opacity(0.06), radius: 6, y: 2)
                if let footer {
                    Text(footer).font(.callout).foregroundStyle(Color.detailInk).padding(.horizontal, 4)
                }
            }
        #else
            Section { content() } header: { header } footer: { if let footer { Text(footer) } }
        #endif
    }

    private var header: some View {
        HStack {
            Text(title).fontWeight(.semibold).foregroundStyle(Color.detailInk)
            Spacer()
            accessory()
        }
    }
}

extension SettingsGroup where Accessory == EmptyView {
    init(title: String, footer: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.init(title: title, footer: footer, content: content, accessory: { EmptyView() })
    }
}

/// A label on the left with its control on the right.
struct SettingsRow<Control: View>: View {
    let title: String
    var note: String?
    @ViewBuilder let control: () -> Control
    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).foregroundStyle(Color.ink)
                if let note { Text(note).font(.callout).foregroundStyle(Color.detailInk) }
            }
            Spacer(minLength: 0)
            control()
        }.settingsCell()
    }
}

struct SettingsToggle: View {
    let title: String
    var note: String?
    @Binding var isOn: Bool
    var body: some View {
        SettingsRow(title: title, note: note) {
            Toggle(title, isOn: $isOn).settingsSwitch()
        }
    }
}

extension View {
    func settingsSwitch() -> some View {
        labelsHidden().toggleStyle(.switch)
        #if os(macOS)
            .controlSize(.small)
        #endif
    }

    func settingsCell() -> some View {
        #if os(macOS)
            padding(.horizontal, 16).padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .background(Color.sheet)
        #else
            self
        #endif
    }
}
