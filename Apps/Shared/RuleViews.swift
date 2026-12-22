import RedactCore
import SwiftUI

struct RuleSettings: View {
    @Bindable var prefs: Preferences
    @State private var editing: RedactRule?
    var body: some View {
        SettingsPage {
            SettingsGroup(title: "自定义规则", footer: "修改后从下一张图片开始生效。") {
                if prefs.rules.custom.isEmpty {
                    Text("还没有自定义规则。可以添加公司名、项目代号等关键词。")
                        .foregroundStyle(Color.detailInk).settingsCell()
                }
                ForEach(prefs.rules.custom) { rule in
                    SettingsRow(title: rule.name) {
                        Button("编辑") { editing = rule }.buttonStyle(.borderless)
                        Button("删除", systemImage: "trash", role: .destructive) {
                            prefs.update { $0.custom.removeAll { $0.id == rule.id } }
                        }.labelStyle(.iconOnly).buttonStyle(.borderless)
                        Toggle(rule.name, isOn: Binding(get: { rule.enabled }, set: { flag in
                            prefs.update { config in
                                if let i = config.custom.firstIndex(where: { $0.id == rule.id }) { config.custom[i].enabled = flag }
                            }
                        })).settingsSwitch()
                    }
                }
            } accessory: {
                Button("添加规则", systemImage: "plus") { editing = RedactRule(style: prefs.rules.style) }
                    .buttonStyle(.borderless).font(.callout)
            }
            group("联系方式", [.contact, .phoneCN, .phoneIntl, .email, .tracking])
            group("证件与账户", [.idCardCN, .bankCard, .licensePlateCN])
            group("密码与密钥", [.password, .apiKeyPrefix, .jwt, .longHex, .longBase64])
            group("网络", [.url, .ipv4, .ipv6, .macAddress])
            group("图像", [.face, .qrCode, .barcode])
            SettingsGroup(title: "长串熵阈值", footer: "提高阈值可减少误报，也可能漏掉部分密钥。") {
                threshold("十六进制", prefs.binding(\.hexEntropy), 4)
                threshold("Base64", prefs.binding(\.base64Entropy), 6)
            }
        }
        .sheet(item: $editing) { rule in RuleForm(prefs: prefs, rule: rule) }
    }

    private func group(_ title: String, _ rules: [BuiltInRule]) -> some View {
        let all = prefs.rules.enabled.isSuperset(of: rules)
        return SettingsGroup(title: title) {
            ForEach(rules, id: \.self) { rule in
                SettingsRow(title: rule.title, note: stackedSample(rule)) {
                    #if os(macOS)
                        RuleSample(rule: rule)
                    #endif
                    Toggle(rule.title, isOn: Binding(get: { prefs.rules.enabled.contains(rule) }, set: { flag in
                        prefs.update {
                            if flag { $0.enabled.insert(rule) } else { $0.enabled.remove(rule) }
                        }
                    })).settingsSwitch()
                }
            }
        } accessory: {
            Button(all ? "全部关闭" : "全部开启") {
                prefs.update {
                    if all { $0.enabled.subtract(rules) } else { $0.enabled.formUnion(rules) }
                }
            }.buttonStyle(.borderless).font(.callout)
                .accessibilityLabel(title + (all ? "，全部关闭" : "，全部开启"))
        }
    }

    /// Phones are too narrow for the title and a full example on one line.
    private func stackedSample(_ rule: BuiltInRule) -> String? {
        #if os(iOS)
            rule.sample.isEmpty ? nil : rule.sample
        #else
            nil
        #endif
    }

    private func threshold(_ label: String, _ value: Binding<Double>, _ max: Double) -> some View {
        SettingsRow(title: label) {
            HStack(spacing: 12) {
                // Rounded here instead of using step, which draws a row of tick marks on macOS.
                Slider(value: Binding(get: { value.wrappedValue }, set: { next in
                    let rounded = (next * 10).rounded() / 10
                    if rounded != value.wrappedValue { value.wrappedValue = rounded }
                }), in: 0 ... max)
                    .labelsHidden().accessibilityLabel(label).frame(maxWidth: 220)
                Text("\(value.wrappedValue, specifier: "%.1f")").monospacedDigit()
                    .foregroundStyle(Color.ink).frame(width: 30, alignment: .trailing)
            }
        }
    }
}

#if os(macOS)
    /// An example of what a rule catches.
    private struct RuleSample: View {
        let rule: BuiltInRule
        var body: some View {
            Group {
                switch rule {
                case .face: Image(systemName: "person.crop.square")
                case .qrCode: Image(systemName: "qrcode")
                case .barcode: Image(systemName: "barcode")
                default: Text(verbatim: rule.sample).lineLimit(1)
                }
            }
            .font(.callout.monospacedDigit()).foregroundStyle(Color.detailInk)
            .accessibilityHidden(true)
        }
    }
#endif

private extension BuiltInRule {
    /// Fictitious values from documentation ranges.
    var sample: String {
        switch self {
        case .contact: "收件人 张三"
        case .tracking: "SF1234567890123"
        case .macAddress: "00:00:5E:00:53:01"
        case .email: "demo@example.org"
        case .phoneCN: "138 0013 8000"
        case .phoneIntl: "+1 202 555 0143"
        case .ipv4: "192.0.2.10"
        case .ipv6: "2001:db8::1"
        case .url: "www.example.org"
        case .idCardCN: "11010519491231002X"
        case .bankCard: "4111 1111 1111 1111"
        case .licensePlateCN: "京A·12345"
        case .password: "correct-horse"
        case .jwt: "eyJhbGciOiJI…"
        case .apiKeyPrefix: "sk-example-key"
        case .longHex: "9f86d081884c…"
        case .longBase64: "ZXhhbXBsZSBr…"
        case .face, .qrCode, .barcode: ""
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
