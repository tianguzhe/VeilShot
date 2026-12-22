# VeilShot 开发约定

- 使用 Swift 6 complete concurrency，macOS 14、iOS 17 起。改 project.yml 后运行 xcodegen generate。不要手改或提交生成的 Xcode 工程。
- Packages/RedactKit 是算法和规则的唯一实现。RedactCore 管模型、校验、匹配，RedactVision 管检测，RedactRender 管像素与编码。Apps 只负责界面和系统集成。
- 检测坐标一律为左下原点单位矩形。渲染裁剪统一转换到左上像素空间。为坐标、每项规则和回归样本保留测试。
- 原图、OCR 全文、matchedText 只在内存中使用，不写日志、临时文件、历史或同步。历史仅时间与类型计数。输出重新编码清除 EXIF。iCloud 只存用户主动同步的规则。
- 用 swift test --package-path Packages/RedactKit 验证包，用 bash Scripts/build.sh 验证交付，赶时间可加 --skip-tests。交付包只认 dist/VeilShot-macOS-universal.zip，中间文件放 .build，不要另建输出目录。外部图片、规则需校验，向用户给出错误。
- M1 规则变更需要正反例。自定义规则导入一律使用 RuleSet.decode。
- M2 运行 swift run --package-path Packages/RedactKit VeilCheck 检查合成样本。通过 ImageCodec 输出 PNG 并检查无 eXIf 块。
- M3 导出只读取当前编辑完成的 output，处理期间禁用导出。
- M4 自动剪贴板任务提交前必须复核 changeCount，监听测试只用 NSPasteboard.withUniqueName()。
- M5 iOS 与分享扩展使用同一 App Group。扩展限长边 1600px，检测串行。project-cloud.yml 仅用于已启用 iCloud 的签名。
- M6 提交前运行 SwiftFormat。历史由 SwiftData 保存在本地，严禁存储截图路径和匹配值。
- 终端字段补遮与普通正则共用规则开关。带明确标签时才允许跳过卡号、证件的校验位。规范化 OCR 标点时保留原文 UTF-16 偏移。VeilCheck 需同时通过类别与覆盖范围检查。
- 外部七图使用 VeilCheck --bech 输入目录 [新输出目录] [--compact]。预期坐标只进入测试代码，禁止在检测、渲染逻辑中针对文件名、图片位置或样本内容作特判。
- 大样本测试先用 VeilCheck --prepare 固定开发集和独立盲测集。指纹不符、漏检和多余遮罩均不得跳过。只在冻结算法后运行完整盲测，查阅过的盲测结果以后仅用于回归，继续调整前用 --reserve 固定新盲测集。命令与门槛见 README。
