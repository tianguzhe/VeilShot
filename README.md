# VeilShot

给截图打码的 macOS 14+ 与 iOS 17+ 原生应用。使用 Apple Vision 在本机识别中英文、面孔、二维码及条形码。无需服务端或账号。

![Mac 工作台](Docs/Start.png)

## 在 Mac 上使用

1. 解压 `dist/VeilShot-macOS-universal.zip`，将 `VeilShot.app` 拖到「应用程序」。更新时先从菜单栏退出旧版，再替换。识别规则、处理记录和登录时启动都在「设置」（⌘,）。
2. 拖入图片，或按 ⌘O 选图、⌘V 粘贴。识别期间图片被像素块盖住，完成后揭开。底部切换当前图片的保护模式、样式和颜色，拖动可补框。每处遮蔽在图片右侧对应高度有一条批注，悬停时连线并高亮对应区域。批注放不下时改为可滚动列表。普通模式下可点击已有框或批注切换遮蔽，红色虚线表示未遮蔽。
3. ⌘C 复制结果，⌘S 导出 PNG。⌃⌥V 全局呼出窗口。关闭窗口后仍可从菜单栏打开，完全退出请在菜单栏点「退出 VeilShot」。

![Mac 打码预览](Docs/macOS.png)

### 打码样式

在编辑区底部切换整张图的样式和颜色，每个按钮就是该样式的效果缩图。仅普通模式可用的样式在其他模式下变淡。要单独调整某处，切到普通模式，在批注中选择样式。「设置」中的默认值用于下一张图和自动剪贴板。

![七种样式在浅色和深色截图上的效果](Docs/Styles.png)

色块、圆角色块和马克笔都用纯色填满选区。圆角只向上下延伸。马克笔在色块外再来回涂几笔，两端参差出头，只涂进空白背景，紧挨文字或线条的一侧不会伸出去，四周都没有空白时看起来与色块相同。表情贴纸在不透明底色上绘制 🙈，数量随选区宽度变化。隐去文字会采样边缘背景，背景复杂时改用不透明色块。马赛克和模糊的强度随选区尺寸调整。

### 三种保护模式

| 模式 | 遮蔽和导出 |
|---|---|
| 普通 | 支持全部七种样式，可勾选或取消单个框。无二次复检，取消全部遮罩后可以导出未遮挡的图。 |
| 安全（默认） | 锁定自动识别框，在原有遮罩四周增加 1 至 8 像素余量。支持色块、圆角色块和马克笔，其他样式自动转为色块。 |
| 极致 | 使用安全模式的检查，按识别到的实际文字行范围遮挡。手动框、人脸和条码等保持各自的遮挡范围。 |

在「设置」选择新图片和自动剪贴板的默认模式。模式保存在本机，iOS 主应用与分享扩展通过 App Group 共用。编辑区底部切换仅影响当前图。进入安全或极致模式会重新启用所有遮罩，手动框可在批注中删除。快速切换勾选时保留上一帧预览，处理完成前不能复制、保存或分享。

安全和极致模式会对打码后的图片重新运行启用的识别规则。发现残留时自动补遮并复检，最多补两轮。最终检查重新编码的 PNG 遮罩区域每个像素的颜色与不透明度，Mac 写入剪贴板还检查 TIFF。没有遮罩、复检仍有残留、识别或像素校验失败时不能导出。未发现遮罩时可以拖动补框。自动剪贴板未命中或失败时原剪贴板仍可能含明文。

不透明色块会替换所覆盖区域的原始像素。未识别到的内容、关闭的规则和上下文仍然可能泄露信息。模糊与马赛克保留部分原始信息，涉及密码、证件、密钥请使用安全或极致模式并检查预览。

### 剪贴板自动打码

在首页、菜单栏或「设置」中打开「复制时自动打码」，默认关闭。只监听之后复制的图片。每 0.5 秒检查一次变化，仅命中时用 PNG 和 TIFF 写回。沙漏表示正在识别，带勾的盾牌表示已写回。点击菜单查看分类数量，或在下次复制之前撤销。撤销恢复图像内容，不恢复其他剪贴板类型。无命中时原内容保持不变。

**请等到勾选盾牌出现再粘贴打码图。** 系统不会拦截你提前粘贴原图，Vision 首次运行可能需要较长时间。失败时菜单栏显示警告。需要核对时，建议使用手动模式。

设置可指定仅按住 Option 时处理，或填写排除的应用名称、Bundle ID（英文逗号分隔）。修饰键状态在轮询时检查，请保持按住直至开始识别。来源应用优先使用剪贴板提供的标记，缺失时按当时的前台应用估计。

## 在 iPhone 或 iPad 上使用

在首页选照片，或从系统分享菜单选择「VeilShot 打码」。在图片下方选择保护模式、样式和颜色，拖动补框。点「查看 N 处」打开明细，普通模式下可切换遮罩、调整单处样式。宽屏上明细直接显示在图片右侧。识别规则、处理记录和默认值在右上角「设置」。检查后复制、存入相册或分享。仅在点击保存时申请添加照片权限。主应用按原分辨率导出，分享扩展使用最长边 1600 像素的预览和输出，串行检测以降低内存峰值。文件不超过 100 MB，主应用最多 4800 万像素，动图只处理首帧。

<img src="Docs/iOS.png" alt="iOS 主界面" width="285">

## 规则与隐私

- 内置 17 类文字规则和 3 类视觉规则，可单独或按分类关闭。规则旁附有样例。支持忽略大小写的关键词、ICU 正则、规则测试、整行模式、长串熵阈值、默认样式和色块颜色。规则变更在下次识别时生效。
- 终端截图支持明文密码、Bearer、JWT、服务器域名及被截断的邮箱前缀。支持带前缀的密码环境变量，四段数字紧跟 Version 或版本号标签时不按 IPv4 处理。内置规则容忍全角标点。带明确字段名的身份证号和银行卡号按格式补遮，无字段名时仍检查校验位，降低普通数字串误报。可在「识别规则」单独关闭「明文密码」。
- 姓名、用户名、地址、运单号及卡片有效期依赖字段标签。普通聊天称呼不做姓名推断。带明确订单号标签的数字不按证件、卡号处理。OCR 将相近内容拆成多块时会尝试拼接，可能多遮相邻数字。网络规则覆盖常见域名、数据库连接串、MAC 地址和标明的会话令牌。升级旧设置时，若内置规则未全部关闭，会自动加入新增类别，可在规则页关闭。
- 系统识别不到二维码时，还会检查高对比度、正方形、模块排列规则的图形并标为「疑似矩阵码」。此类命中表示图形相似，不代表能解码。它与二维码共用同一开关，可能误遮像素图案或漏掉倾斜、低对比度、复杂背景上的码图。
- 证件、密钥、可扫码内容建议用不透明色块。小字号、低对比度、OCR 拼写错误都可能导致漏遮，导出前请人工核对。
- 图片、OCR 原文与命中值只在内存中处理，不写入应用日志、临时文件或历史。导出的 PNG 从新位图生成，并清除 EXIF。自动模式只在内存保留最近一次可撤销的原图。剪贴板、相册、系统分享目标和用户保存的文件由系统或目标应用管理。
- SwiftData 本地记录只包含时间、类别及数量，可在「处理记录」清空。自定义规则以 JSON 存在本机，规则中填写的内容会被保存。可选 iCloud 只同步规则配置，包括关键词和正则，切勿把真实密钥全文写进规则。

## 构建与验证

使用带 macOS 与 iOS SDK 的 Xcode、Swift 6、XcodeGen。已在 Xcode 27.2 和 XcodeGen 2.49.1 构建。生成的 Xcode 工程不入库。

```sh
brew install xcodegen swiftformat
xcodegen generate
open VeilShot.xcodeproj
# 或执行测试、生成工程、Mac 通用包签名及压缩、iOS 无签名构建
bash Scripts/build.sh
```

脚本依次生成工程、运行测试、构建并校验双架构 App，全部通过后才更新产物。测试与构建并行，日志在 `.build/tests.log`。加 `--skip-tests` 可跳过测试直接打包。

| 路径 | 内容 |
|---|---|
| `dist/VeilShot-macOS-universal.zip` | 交付包，支持 Apple Silicon 与 Intel |
| `.build/DerivedData` | 构建中间文件，可随时删除 |
| `build/` | VeilCheck 等命令的本地输出，不参与打包 |

Mac 包使用 ad-hoc 签名并开启 Hardened Runtime，未经公证，在其他 Mac 上首次打开需到「系统设置 → 隐私与安全性」允许。iOS 无签名构建用于验证编译，无法直接安装到真机。推送到 `main`、向 `main` 提交 Pull Request 或手动运行工作流时，GitHub Actions 会执行同一脚本，并把 ZIP 上传到该次运行的 Artifacts。

```sh
swift test --package-path Packages/RedactKit
swift run --package-path Packages/RedactKit VeilCheck build/check
# 使用实际安全模式管线，纯负样本检查无导出结果
swift run --package-path Packages/RedactKit VeilCheck --secure build/secure
swift run --package-path Packages/RedactKit VeilCheck --bech ~/Downloads/bech --secure --compact
swift run --package-path Packages/RedactKit VeilCheck --bech ~/Downloads/bech --secure --rounded
swift run --package-path Packages/RedactKit VeilCheck --bech ~/Downloads/bech --secure --marker
xcodebuild -scheme VeilShotMac -destination 'platform=macOS' test
swiftformat . --lint
```

VeilCheck 在内存生成 23 张合成图，包括 10 张单项样本、1 张多字段终端截图及 12 张场景图。默认跑全套，可用 `--extra` 单独跑场景图，用 `--compact` 验证最长边 1600 像素及串行检测。只保存通过检查的 PNG。建议每次使用新目录，避免看到前一次的结果。

```sh
swift run --package-path Packages/RedactKit VeilCheck --extra build/extra
swift run --package-path Packages/RedactKit VeilCheck --extra --compact build/extra-compact
```

[场景图](Packages/RedactKit/Sources/VeilCheck/Scenarios.swift) 覆盖中文快递、停车、支付、英文通讯录、网络设置、小字号日志、环境变量、自定义规则、4096 像素宽截图、二维码与条码，以及两张无需遮挡的普通数字截图。测试根据合成时绘制的像素独立确定 29 个目标区域，检查识别类别、遮罩边界、导出后每个目标区域的黑色不透明像素、36 个对照区及多余遮罩。结果放在输出目录的 `scenarios` 下。

终端用例检查 12 处敏感字段的实际覆盖范围，并保留普通文字、版本号、订单号作对照。Mac 集成测试在独立的命名剪贴板中验证写回、防回环、撤销和并发复制。重新生成图标可运行 `swift Scripts/Icons.swift`。

识别以英文、简体中文分别优先运行 Vision，然后用灰度、对比度和锐度调整后的图像再做一次文字识别。深色背景会先反色。增强图只在内存中用于定位，最终在原始分辨率的输出画布上打码。多次识别会增加处理时间。

### 随机图、盲测和回归

在 macOS 上运行。先固定样本，再修改识别代码。生成器在内存中渲染图片，只写入可复现的随机种子及图片和标注的 SHA-256 指纹。指纹不符会中止测试。系统字体或渲染版本改变后需重新建组并明确记录变化。

```sh
swift run -c release --package-path Packages/RedactKit VeilCheck --prepare build/set1
swift run -c release --package-path Packages/RedactKit VeilCheck --benchmark dev build/set1 build/baseline.json
# 冻结检测代码后运行。使用新的输出目录。
bash Scripts/regression.sh build/set1 ~/Downloads/bech build/run1
```

每次准备两组，每组 300 张，含 60 张纯负样本。每组有 720 个敏感字段和 780 个普通字段。聊天、终端、订单、网页、表格各占 60 张。随机选择字体、颜色、字号、位置、内容、尺寸以及原样、压缩、模糊、噪点、倾斜或低对比度。字段类别由生成器指定，范围按绘制前后的像素差确定。检测器只接收图片和默认规则。随机测试使用 macOS 普通模式和不透明黑色色块。

| 指标 | 计数方法 | 门槛 |
|---|---|---|
| 召回率 | 类别一致且遮罩覆盖字段矩形面积至少一半的字段数 ÷ 全部敏感字段数，每个遮罩只匹配一次 | ≥ 98% |
| 精确率 | 上述匹配数 ÷ 全部遮罩数，多余框和类别错误均计入分母 | ≥ 98% |
| 完整覆盖率 | 匹配成功、单框完整覆盖且导出 PNG 解码后整个目标矩形均为不透明黑色的字段数 ÷ 全部敏感字段数 | ≥ 99% |
| 普通内容误遮率 | 与任一遮罩相交的普通字段数 ÷ 全部普通字段数 | ≤ 1% |
| 历史通过率 | 原有 23 张合成图和 7 张外部图，普通和缩图模式分别验收 | 100% |

脚本按未舍入计数判断。任一组未达标返回非零。开发集可以在输出文件名后追加用空格分隔的样本编号来复测局部，盲测集只允许整组检测。分数文件可独立复核和生成分组报告。下例比较调整前后的同一批开发集，若当前组未达标，脚本输出报告后返回非零。

```sh
python3 Scripts/score_report.py build/run1/dev-final.json --previous build/baseline.json
python3 Scripts/score_report.py build/run1/blind-final.json
```

分数文件只包含编号、场景标签、类别、计数和几何误差信息。普通字段不涵盖所有像素或前缀标点，独立抽样仍共享合成模板，分数不能推断为真实截图的准确率。

查看过的盲测结果以后只作回归。可将旧 `blind.json` 复制到新目录并命名为 `dev.json`，在继续调整前运行 `VeilCheck --reserve 新目录` 固定下一组独立盲测样本。另行复跑初始开发集，避免旧样本退化。不要删除失败样本或覆盖旧成绩。

本轮四组清单已归档到 [Docs/Benchmarks](Docs/Benchmarks)。每组 300 张，A 为开发集，B、C、D 为依次生成的三组独立样本。这些样本在报告发布后都只作回归，归档时统一改名为 `dev.json` 以便定位单例。用相同的 macOS、字体与工具链复测，例如运行以下命令。

```sh
swift run -c release --package-path Packages/RedactKit VeilCheck --benchmark dev Docs/Benchmarks/A build/recheck-a.json
```

### 本地七图回归

用原始尺寸的七张外部 PNG 执行回归，输入文件名与标注见 [Regression.swift](Packages/RedactKit/Sources/VeilCheck/Regression.swift)。样本和字段明文不进仓库。测试在默认规则下运行识别和渲染，重新解码 PNG，先检查类别和单框覆盖，再逐像素检查 43 个标注区域是否完全不透明且为黑色，检查 11 个对照区是否被遮挡，以及有无不与标注相交的框。上述标注只用于检查，不传入检测器。对照区之外的遮罩宽度仍需人工核对。

```sh
swift run --package-path Packages/RedactKit VeilCheck --bech ~/Downloads/bech
swift run --package-path Packages/RedactKit VeilCheck --bech ~/Downloads/bech --compact
```

可在输入目录后加一个新的输出目录，仅导出通过检查的图片，已有同名输出不会覆盖。`--compact` 使用扩展的降采样上限与串行识别路径，运行环境仍为 macOS。

### iOS 真机与 iCloud

1. 在 Xcode 给 iOS 主应用和分享扩展选开发团队，为两者配置相同的 App Group（默认 `group.app.veilshot.rules`）。更换为团队可用的标识时，同时更新 Signing 下的 entitlements 及 Apps/Shared 中的组名。同步修改 project.yml 中的包标识，扩展使用主应用标识加后缀。
2. 希望同步时，用 `xcodegen generate --spec project-cloud.yml` 生成工程。为 Mac 和 iOS 主应用开启 iCloud Key-value storage，使用同一个开发团队、相同的完整 ubiquity-kvstore-identifier 和有效描述文件。两个 Cloud entitlements 中的后缀需对应已注册的 iOS 主应用标识。分享扩展通过 App Group 读取本地规则。
3. 在同一 Apple 账号下，在两端设置中开启「iCloud 同步规则」。首次开启优先读取现有云端配置，后续按完整规则集覆盖。同步时间取决于系统。普通 `xcodegen generate` 和构建脚本会切回本地配置。

## 验收范围

已运行核心测试、合成截图回归、独立剪贴板测试和 Mac 编辑器冒烟测试，并检查 iOS 模拟器首页。合成样本不能代表所有实际截图。真实人脸召回率、CleanShot 到具体聊天应用的完整粘贴、真机分享扩展内存峰值与相册权限、登录项和跨设备同步仍需对应环境验证。
