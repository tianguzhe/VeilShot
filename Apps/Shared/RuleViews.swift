import RedactCore
import SwiftUI

struct RuleSettings: View {
    @Bindable var prefs: Preferences
    @State private var editing: RedactRule?
    @State private var advanced = false
    var body: some View {
        Form {
            Section("自定义规则") {
                ForEach(prefs.rules.custom) { rule in
                    HStack {
                        Toggle(rule.name, isOn: Binding(get: { rule.enabled }, set: { flag in
                            prefs.update { config in
                                if let i = config.custom.firstIndex(where: { $0.id == rule.id }) { config.custom[i].enabled = flag }
                            }
                        }))
                        Spacer()
                        Button("编辑") { editing = rule }.buttonStyle(.borderless)
                        Button("删除", systemImage: "trash", role: .destructive) {
                            prefs.update { $0.custom.removeAll { $0.id == rule.id } }
                        }.labelStyle(.iconOnly).buttonStyle(.borderless)
                    }
                }
                Button("添加规则", systemImage: "plus.circle") { editing = RedactRule(style: prefs.rules.style) }
            }
            Section {
                group("联系方式与网络", "at", [.contact, .email, .phoneCN, .phoneIntl, .ipv4, .ipv6, .macAddress, .url])
                group("证件与账户", "person.text.rectangle", [.idCardCN, .bankCard, .licensePlateCN, .tracking])
                group("密钥与令牌", "key", [.password, .jwt, .apiKeyPrefix, .longHex, .longBase64])
                group("图像", "viewfinder", [.face, .qrCode, .barcode])
            } header: { Text("内置规则") }
                footer: { Text("展开分类可单独开关规则。修改后，从下一张图片开始生效。") }
            Section {
                DisclosureGroup("长串熵阈值", isExpanded: $advanced) {
                    threshold("十六进制", prefs.binding(\.hexEntropy), 4)
                    threshold("Base64", prefs.binding(\.base64Entropy), 6)
                }
            } header: { Text("高级") } footer: { if advanced { Text("提高阈值可减少误报，也可能漏掉部分密钥。") } }
        }.formStyle(.grouped).navigationTitle("识别规则")
            .sheet(item: $editing) { rule in RuleForm(prefs: prefs, rule: rule) }
    }

    private func group(_ title: String, _ icon: String, _ rules: [BuiltInRule]) -> some View {
        DisclosureGroup {
            builtins(rules)
        } label: {
            HStack {
                Image(systemName: icon).foregroundStyle(Color.veil)
                    .frame(width: 30, height: 30)
                    .background(Color.veil.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                    .accessibilityHidden(true)
                Text(title).fontWeight(.medium)
                Spacer()
                let count = prefs.rules.enabled.intersection(rules).count
                Text("\(count) / \(rules.count)").monospacedDigit().foregroundStyle(.secondary)
                    .accessibilityLabel("已开启 \(count) 项，共 \(rules.count) 项")
            }.padding(.vertical, 5)
        }
    }

    private func threshold(_ label: String, _ value: Binding<Double>, _ max: Double) -> some View {
        VStack(alignment: .leading) {
            Text("\(label) · \(value.wrappedValue, specifier: "%.1f")")
            Slider(value: value, in: 0 ... max, step: 0.1).accessibilityLabel(label)
        }
    }

    private func builtins(_ rules: [BuiltInRule]) -> some View {
        ForEach(rules, id: \.self) { rule in
            Toggle(rule.title, isOn: Binding(get: { prefs.rules.enabled.contains(rule) }, set: { flag in
                prefs.update {
                    if flag { $0.enabled.insert(rule) } else { $0.enabled.remove(rule) }
                }
            }))
        }
    }
}

private struct RuleForm: View {
    let prefs: Preferences
    @State var rule: RedactRule
    @State private var test = ""
    @State private var result = ""
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("规则名称", text: $rule.name)
                    Toggle("使用正则表达式", isOn: $rule.isRegex)
                    TextField(rule.isRegex ? "正则表达式" : "关键词（忽略大小写）", text: $rule.pattern)
                        .autocorrectionDisabled()
                    #if os(iOS)
                        .textInputAutocapitalization(.never)
                    #endif
                    Picker("遮蔽样式", selection: $rule.style) { StyleOptions() }
                }
                Section("测试匹配") {
                    TextField("输入示例文字", text: $test)
                    Button("测试") {
                        do {
                            let expression = try rule.expression()
                            let sample = String(test.prefix(1024))
                            Task {
                                let n = await Task.detached {
                                    expression.matches(in: sample, range: NSRange(location: 0, length: sample.utf16.count)).filter { $0.range.length > 0 }.count
                                }.value
                                result = "匹配到 \(n) 处"
                            }
                        } catch { result = error.localizedDescription }
                    }
                    if !result.isEmpty { Text(result).foregroundStyle(.secondary) }
                }
            }.formStyle(.grouped)
                .navigationTitle("自定义规则")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存") {
                            var updated = prefs.rules
                            if let i = updated.custom.firstIndex(where: { $0.id == rule.id }) { updated.custom[i] = rule }
                            else { updated.custom.append(rule) }
                            do {
                                try updated.validate()
                                prefs.update { $0 = updated }
                                dismiss()
                            } catch { self.error = error.localizedDescription }
                        }
                    }
                }
        }
        #if os(macOS)
        .frame(width: 450, height: 430)
        #endif
        .errorAlert($error)
    }
}

struct DefaultsSection: View {
    let prefs: Preferences
    var body: some View {
        #if CLOUD_RULES
            Section {
                Toggle("iCloud 同步规则", isOn: Binding(get: { prefs.syncing }, set: { prefs.setSync($0) }))
            } footer: {
                Text("包括自定义关键词与正则。开启时优先使用已有云端规则，不同步图片或历史。")
            }
        #endif
        Section("打码") {
            Picker("默认保护模式", selection: Binding(get: { prefs.mode }, set: { prefs.mode = $0 })) {
                ForEach(ProtectionMode.allCases, id: \.self) { Text($0.title).tag($0) }
            }.pickerStyle(.segmented)
            Text(prefs.mode.hint).font(.callout).foregroundStyle(.secondary)
            Picker("默认样式", selection: Binding(get: { prefs.mode.resolvedStyle(prefs.rules.style) }, set: { style in prefs.update { $0.style = style } })) {
                StyleOptions(mode: prefs.mode)
            }
            LabeledContent("打码颜色") { MaskPalette(selection: prefs.binding(\.color)) }
            Toggle("遮蔽命中内容所在的整行", isOn: prefs.binding(\.wholeLine))
            Text("新图片使用这里的设置。安全和极致模式支持色块、圆角色块和马克笔，其他样式自动改为色块。")
                .font(.callout).foregroundStyle(.secondary)
        }
    }
}
