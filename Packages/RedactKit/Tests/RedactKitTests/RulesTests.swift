import RedactCore
import XCTest

final class RulesTests: XCTestCase {
    func testBuiltins() throws {
        let pairs: [(BuiltInRule, String, String)] = [
            (.contact, "Username: person_example", "username not found"),
            (.tracking, "Tracking: SF1234567890", "order: 2025123101"),
            (.macAddress, "02:AB:CD:EF:00:12", "12:30:45"),
            (.email, "a+b@test.org", "a@home"),
            (.phoneCN, "138 0013 8000", "12800138000"),
            (.phoneIntl, "+1 (415) 555-1234", "+1234"),
            (.ipv4, "192.0.2.1", "256.0.1.2"),
            (.ipv6, "2001:db8::abcd", "32:5:88"),
            (.url, "https://example.org/hello", "http//invalid"),
            (.idCardCN, "11010519491231002X", "110105194912310026"),
            (.bankCard, "4111 1111 1111 1111", "4111 1111 1111 1112"),
            (.licensePlateCN, "京A12345", "京I99999"),
            (.password, "password: demo!123", "reset password"),
            (.jwt, "eyJabc.def.ghi", "eyJabc.def"),
            (.apiKeyPrefix, "sk-proj-1a2b3c4d", "sk-mini"),
            (.longHex, "0123456789abcdef0123456789abcdef", String(repeating: "a", count: 40)),
            (.longBase64, "ABCD1234efgh5678ijkLMNOPqrstUVwxYZ+/==", String(repeating: "1", count: 40)),
        ]
        XCTAssertEqual(Set(pairs.map(\.0)), Set(BuiltInRule.allCases).subtracting([.face, .qrCode, .barcode]))
        for (rule, good, bad) in pairs {
            var config = RuleSet()
            config.enabled = [rule]
            let engine = try RuleEngine(config)
            XCTAssertEqual(engine.boxes(in: good, line: .unitRect).first?.matchedText, good.components(separatedBy: ": ").last, rule.title)
            XCTAssertTrue(engine.boxes(in: bad, line: .unitRect).isEmpty, rule.title)
        }
    }

    func testCustom() throws {
        var config = RuleSet()
        config.custom = [RedactRule(name: "测试", pattern: "a.b")]
        let engine = try RuleEngine(config)
        let box = try XCTUnwrap(engine.boxes(in: "Axb A.B!", line: .unitRect).first)
        XCTAssertEqual(box.rect.minX, 0.5)
        XCTAssertEqual(box.rect.width, 0.375)
        config.custom[0].enabled = false
        XCTAssertTrue(try RuleEngine(config).boxes(in: "a.b", line: .unitRect).isEmpty)
        config.custom = [RedactRule(name: "数字", pattern: "[0-9]+", isRegex: true)]
        config.wholeLine = true
        XCTAssertEqual(try RuleEngine(config).boxes(in: "code 123", line: .unitRect).first?.rect, .unitRect)
        XCTAssertEqual(try RuleSet.decode(JSONEncoder().encode(config)), config)
        config.custom[0].pattern = "["
        XCTAssertThrowsError(try config.validate())
        XCTAssertThrowsError(try RuleSet.decode(Data()))
    }

    func testMerge() {
        let original = RedactionBox(.unitRect, kind: .builtin(.longBase64), style: .blur)
        let token = RedactionBox(.unitRect.insetBy(dx: 0.1, dy: 0.1), kind: .builtin(.jwt), style: .solidBar)
        let merged = RuleEngine.merge([token, original])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged.first?.kind, .builtin(.jwt))
        XCTAssertEqual(merged.first?.rect, .unitRect)
    }
}

extension RulesTests {
    func testUnspecifiedAddressNeedsContextAndParcelWinsLuhnCollision() throws {
        let engine = try RuleEngine(RuleSet())
        XCTAssertTrue(engine.boxes(in: "*:: text", line: .unitRect).isEmpty)
        XCTAssertEqual(engine.boxes(in: "IPv6: ::", line: .unitRect).first?.kind, .builtin(.ipv6))
        XCTAssertEqual(engine.boxes(in: "connect ::1", line: .unitRect).first?.kind, .builtin(.ipv6))
        let parcel = engine.boxes(in: "Tracking: AB4111111111111111", line: .unitRect)
        XCTAssertEqual(RuleEngine.merge(parcel).map(\.kind), [.builtin(.tracking)])
        XCTAssertEqual(RuleEngine.merge(parcel.reversed()).map(\.kind), [.builtin(.tracking)])
        XCTAssertEqual(engine.boxes(in: "4111111111111111", line: .unitRect).map(\.kind), [.builtin(.bankCard)])
    }

    func testOCRFragmentsMergeAcrossBaselinesOnly() {
        let field = RedactionBox(CGRect(x: 0.1, y: 0.1, width: 0.5, height: 0.10), kind: .builtin(.password), style: .solidBar)
        var fragment = RedactionBox(CGRect(x: 0.1, y: 0.12, width: 0.09, height: 0.10), kind: .builtin(.password), style: .solidBar)
        let merged = RuleEngine.merge([field, fragment])
        XCTAssertEqual(merged.map(\.rect), [field.rect.union(fragment.rect)])
        fragment.rect = fragment.rect.offsetBy(dx: 0, dy: 0.07)
        XCTAssertEqual(RuleEngine.merge([field, fragment]).count, 2)
    }

    func testLabelledOCRDamageIsScoped() throws {
        let engine = try RuleEngine(RuleSet())
        let damaged = "4111 1111 S111 1111"
        let hits = engine.boxes(in: "Card: " + damaged + "  exp: 04/30", line: .unitRect)
        XCTAssertEqual(hits.map(\.kind), [.builtin(.bankCard), .builtin(.bankCard)])
        XCTAssertEqual(hits.first?.matchedText, damaged)
        XCTAssertTrue(engine.boxes(in: damaged, line: .unitRect).isEmpty)
        XCTAssertTrue(engine.boxes(in: "Card: 44AA BBBB CCCC DDDD", line: .unitRect).isEmpty)
        let broken = "https:/cdn.example.org/path"
        XCTAssertEqual(RuleEngine.merge(engine.boxes(in: broken, line: .unitRect)).first?.rect, .unitRect)
        XCTAssertTrue(engine.boxes(in: "https:/relative/path", line: .unitRect).isEmpty)
        let ordinary = engine.analyze(in: "版本：10,2.1.7", line: .unitRect)
        XCTAssertEqual(ordinary.exclusions.count, 1)
        XCTAssertTrue(engine.analyze(in: "服务器：10,2.1.7", line: .unitRect).exclusions.isEmpty)
        var rules = RuleSet()
        rules.enabled = [.ipv4]
        XCTAssertTrue(try RuleEngine(rules).boxes(in: "Card: " + damaged + " " + broken, line: .unitRect).isEmpty)
    }

    func testOrdinaryFieldScopesAcrossOCRPasses() throws {
        let engine = try RuleEngine(RuleSet())
        let line = CGRect(x: 0.1, y: 0.35, width: 0.72, height: 0.07)
        let result = engine.analyze(in: "版本号：1.2.3.4  IP: 192.0.2.5", line: line)
        let excluded = try XCTUnwrap(result.exclusions.first)
        XCTAssertEqual(result.boxes.count, 1)
        XCTAssertFalse(try excluded.rejects(XCTUnwrap(result.boxes.first)))
        let version = CGRect(x: 0.21, y: 0.35, width: 0.18, height: 0.07)
        XCTAssertTrue(excluded.rejects(RedactionBox(version, kind: .builtin(.ipv4), style: .solidBar)))
        XCTAssertFalse(excluded.rejects(RedactionBox(version.offsetBy(dx: 0, dy: 0.1), kind: .builtin(.ipv4), style: .solidBar)))
        XCTAssertFalse(excluded.rejects(RedactionBox(version, kind: .custom(UUID()), style: .solidBar)))
        for prefix in ["Order ID: ", "Order number=", "订单号：", "订单编号："] {
            let text = prefix + "4111111111111111  Card: 4111111111111111"
            let hits = engine.boxes(in: text, line: line)
            XCTAssertEqual(hits.map(\.kind), [.builtin(.bankCard)])
            XCTAssertGreaterThan(try XCTUnwrap(hits.first).rect.minX, line.midX)
            XCTAssertTrue(engine.boxes(in: prefix + "11010519491231002X".replacingOccurrences(of: "X", with: "1"), line: line).isEmpty)
        }
    }

    func testSplitAccountAndLabelledIPv6() throws {
        let engine = try RuleEngine(RuleSet())
        for input in ["账号：river_ 724", "user=river 724"] {
            let match = try XCTUnwrap(engine.boxes(in: input, line: .unitRect).first)
            XCTAssertEqual(match.kind, .builtin(.contact))
            XCTAssertTrue(match.matchedText?.hasSuffix("724") == true)
        }
        XCTAssertEqual(engine.boxes(in: "user=river 200 OK", line: .unitRect).first?.matchedText, "river")
        XCTAssertTrue(engine.boxes(in: "owner river 724", line: .unitRect).isEmpty)
        for input in ["IPv6: 2001:db8:1Oa::ff", "IPv6：2001:db8:1: :ff"] {
            XCTAssertEqual(engine.boxes(in: input, line: .unitRect).map(\.kind), [.builtin(.ipv6)])
        }
        for input in ["2001:db8:1Oa::ff", "IPv6: xyz:xyz::1234", "IPv6: 11:22:33", "IPv6: 2001:abcd:12345::0123"] {
            XCTAssertTrue(engine.boxes(in: input, line: .unitRect).isEmpty)
        }
    }

    func testEmailBeatsEqualDomainButNotEnclosingURL() {
        let rect = CGRect(x: 0.3, y: 0.2, width: 0.35, height: 0.08)
        let mail = RedactionBox(rect, kind: .builtin(.email), style: .solidBar)
        var url = RedactionBox(rect, kind: .builtin(.url), style: .solidBar)
        XCTAssertEqual(RuleEngine.merge([mail, url]).first?.kind, .builtin(.email))
        XCTAssertEqual(RuleEngine.merge([url, mail]).first?.kind, .builtin(.email))
        url.rect = rect.insetBy(dx: -0.1, dy: 0)
        XCTAssertEqual(RuleEngine.merge([mail, url]).first?.kind, .builtin(.url))
    }

    func testVersionLabelOnlyExcludesAdjacentAddress() throws {
        let engine = try RuleEngine(RuleSet())
        for label in ["版本：", "版本号 = ", "Version: ", "version v"] {
            let line = label + "1.2.3.4   gateway: 192.0.2.1"
            let result = engine.boxes(in: line, line: .unitRect)
            XCTAssertEqual(result.map(\.kind), [.builtin(.ipv4)])
            XCTAssertEqual(result.first?.matchedText, "192.0.2.1")
        }
        for line in ["1.2.3.4", "version server: 1.2.3.4", "conversion: 1.2.3.4"] {
            XCTAssertEqual(engine.boxes(in: line, line: .unitRect).first?.kind, .builtin(.ipv4))
        }
    }

    func testEnvironmentPasswords() throws {
        var rules = RuleSet()
        let engine = try RuleEngine(rules)
        for key in ["DB_PASSWORD", "service_v2_passwd", "MYSQL_ROOT_PWD"] {
            let input = key + "=sample!42"
            let hits = engine.boxes(in: input, line: .unitRect)
            XCTAssertEqual(hits.map(\.kind), [.builtin(.password)])
            XCTAssertEqual(hits.first?.matchedText, "sample!42")
        }
        for input in ["DB_PASSWORD_ENABLED=true", "RESET_PASSWORD", "NOTPASSWORD=value"] {
            XCTAssertTrue(engine.boxes(in: input, line: .unitRect).isEmpty)
        }
        rules.enabled.remove(.password)
        XCTAssertTrue(try RuleEngine(rules).boxes(in: "DB_PASSWORD=sample!42", line: .unitRect).isEmpty)
    }

    func testLabelledValuesAndOCRPunctuation() throws {
        let engine = try RuleEngine(RuleSet())
        let examples: [(String, BuiltInRule, String)] = [
            ("\u{041C}\u{0410}\u{0421}: 02:AB:CD:01:EF:12", .macAddress, "02:AB:CD:01:EF:12"),
            ("Session a12bc3456789defo0 created", .apiKeyPrefix, "a12bc3456789defo0"),
            ("DATABASE_URL = \"postgres://demo:example@db.test.org:5432/demo\"", .url, "postgres://demo:example@db.test.org:5432/demo"),
            ("Name: Demo Person   Phone: 13800138000", .contact, "Demo Person"),
            ("Address: 23 Sample Rd, Room 9", .contact, "23 Sample Rd, Room 9"),
            ("user=example", .contact, "example"),
            ("exp 01/28", .bankCard, "01/28"),
            ("ID 110105194912310026", .idCardCN, "110105194912310026"),
            ("ID:110105194912310026", .idCardCN, "110105194912310026"),
            ("card：4111 1111 1111 1112", .bankCard, "4111 1111 1111 1112"),
            ("password： example!123 plate：□B54321", .password, "example!123"),
            ("plate: □B54321", .licensePlateCN, "□B54321"),
            ("邮箱：alpha", .email, "alpha"),
            ("email: alpha @ sample.org phone: 13800138000", .email, "alpha @ sample.org"),
            ("server: edge.staging.example.org IPv6:2001:db8：：7", .url, "edge.staging.example.org"),
            ("IPv6:2001:db8：：7", .ipv6, "2001:db8：：7"),
            ("JWT: eyJdemo. demoPayload .fakeSig status: ok", .jwt, "eyJdemo. demoPayload .fakeSig"),
            ("Authorization: Bearer abc.123_xyz-456=", .apiKeyPrefix, "abc.123_xyz-456="),
            (#""password": "demo value""#, .password, #""demo value""#),
        ]
        for (input, rule, value) in examples {
            let boxes = RuleEngine.merge(engine.boxes(in: input, line: .unitRect))
            let matching = boxes.filter { $0.kind == .builtin(rule) }
            XCTAssertEqual(matching.count, 1, rule.title)
            let box = try XCTUnwrap(matching.first)
            XCTAssertEqual(box.matchedText, value)
            let span = (input as NSString).range(of: value)
            XCTAssertEqual(box.rect.minX, Double(span.location) / Double(input.utf16.count), accuracy: 0.00001)
            XCTAssertEqual(box.rect.width, Double(span.length) / Double(input.utf16.count), accuracy: 0.00001)
        }
    }

    func testLabelledValuesAreScoped() throws {
        let engine = try RuleEngine(RuleSet())
        for text in ["normal text: hello world, version 1.2.3, order 2025123101",
                     "order: 4111 1111 1111 1112", "order_id:110105194912310026",
                     "card: 12345", "password reset", "IPv6:32:5:88", "Bearer ", "plate: AB-1"]
        {
            XCTAssertTrue(engine.boxes(in: text, line: .unitRect).isEmpty)
        }
        var rules = RuleSet()
        rules.enabled = [.ipv6]
        let boxes = try RuleEngine(rules).boxes(in: "password: demo! plate: □B54321 card: 4111 1111 1111 1112", line: .unitRect)
        XCTAssertTrue(boxes.isEmpty)
    }

    func testOriginalRangesAndCustomPatterns() throws {
        var rules = RuleSet()
        rules.custom = [RedactRule(name: "标点", pattern: "[：]{2}", isRegex: true)]
        let engine = try RuleEngine(rules)
        let input = "🔐 IPv6：2001:db8：：5"
        var values: [String] = []
        _ = engine.boxes(in: input, line: .unitRect) {
            values.append(String(input[$0]))
            return nil
        }
        XCTAssertEqual(values, ["2001:db8：：5", "：："])
        let hits = engine.boxes(in: "email: user@example.org", line: .unitRect)
        XCTAssertEqual(hits.count, 1)
    }

    func testPasswordMigration() throws {
        var rules = RuleSet()
        rules.enabled = [.ipv6]
        let data = try JSONEncoder().encode(rules)
        XCTAssertEqual(try RuleSet.decode(data).enabled, [.ipv6])
        var previous = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        previous.removeValue(forKey: "schemaVersion")
        let migrated = try RuleSet.decode(JSONSerialization.data(withJSONObject: previous))
        XCTAssertEqual(migrated.enabled, [.ipv6, .password, .contact, .macAddress, .tracking])
        previous["schemaVersion"] = 2
        let updated = try RuleSet.decode(JSONSerialization.data(withJSONObject: previous))
        XCTAssertFalse(updated.enabled.contains(.password))
        previous["enabled"] = []
        XCTAssertTrue(try RuleSet.decode(JSONSerialization.data(withJSONObject: previous)).enabled.isEmpty)
    }
}
