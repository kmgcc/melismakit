[简体中文](TESTING.md) | [English](en/TESTING.md)

# 测试指南

MelismaKit 的验证体系覆盖 macOS 与 iOS / iPadOS 双端，分为四层：核心解码与逻辑单元测试、跨平台渲染状态回归、macOS Demo / Probe / Bench 工具链，以及稳定行缓存与重新滤波的像素一致性诊断。性能实测与门禁详情见 [性能与基准](PERFORMANCE.md)。

## 1. 环境要求

- macOS 15 或更高版本
- Xcode（含 iOS 18+ Simulator 运行时与 Swift 6.1+ 工具链）

```sh
git clone https://github.com/kmgcc/melismakit.git
cd melismakit
swift package dump-package
bash script/check-architecture.sh --strict
```

## 2. 常用命令

### 统一入口（本地与 CI）

本地与 CI 使用同一个入口，避免两套检查逐渐分歧：

```sh
bash script/verify.sh macos    # Debug 构建/测试、语料、架构、文档链接、API 兼容性和 macOS 消费者构建与测试
bash script/verify.sh ios      # 六个公开产物的 iOS 构建、iOS 模拟器测试、iOS 消费者构建与测试
bash script/verify.sh release  # Release 严格构建、性能门禁与确定性渲染探针（需要 Metal）
bash script/verify.sh all      # 完整本地验证
```

macOS 与 iOS 模式还会用 Xcode 构建整包方案 `MelismaKit-Package`，和 Swift Package Index 使用同一方案。它会链接内部命令行工具；只构建公开库无法覆盖这一步。

验证报告默认写入 `.local/verify/<mode>-<commit>-<时间>/report.md`，记录实际验证的 Commit SHA、macOS/Xcode/Swift 工具链与目标平台、执行命令、测试数量/失败/跳过项、未覆盖范围以及日志和产物路径。可通过 `VERIFY_LOG_DIR` 修改目录，或用 `--report PATH` 指定报告。报告不提交到仓库；PR 中填写等价摘要。

日常开发可按改动范围选择本地、远程或组合验证。正式发布、重大架构重构与公共 API 变更优先考虑本地和 CI 双环境验证，但不得因 Runner 等基础设施不可用而无条件阻塞交付；未覆盖的验证范围必须明确写出。以下单项命令用于定向调试，统一入口会调用同一套底层检查。

### macOS（SwiftPM）

```sh
# Debug / Release 严格编译
swift build --configuration debug -Xswiftc -warnings-as-errors
swift build --configuration release -Xswiftc -warnings-as-errors

# 从独立的 Swift 6 包验证公开库，不使用 @testable import
swift build --package-path Examples/ConsumerSmoke --configuration release -Xswiftc -warnings-as-errors
swift test --package-path Examples/ConsumerSmoke --configuration debug -Xswiftc -warnings-as-errors

# 运行 macOS 单元测试
swift test --configuration debug

# 公共 API 兼容性、文档链接、架构与供应链静态检查
bash script/check_api_compatibility.sh
python3 script/check_docs.py
bash script/check-architecture.sh --strict

# 校验六个公开模块的 DocC 文档目录
for product in MelismaModel MelismaKit MelismaFormats MelismaBackground MelismaControls MelismaStage; do
  xcodebuild docbuild -scheme "$product" -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO -quiet || exit 1
done

# 运行 AppKit Demo
swift run MelismaKitDemo
swift run MelismaKitDemo --ttml /path/to/lyrics.ttml

# 确定性渲染探针（输出帧耗时、缓存统计与截图）
swift run MelismaKitProbe Sources/MelismaKitDemo/Resources/complex.ttml /tmp/probe 10 760 720 --paused

# 120 行 120fps 性能基准与语料库校验
swift run -c release MelismaKitBench --scale 120
swift run --quiet MelismaKitBench --verify-fixtures
```

### iOS / iPadOS（xcodebuild）

```sh
# 构建六个公开产物，不需要签名
for product in MelismaModel MelismaKit MelismaFormats MelismaBackground MelismaControls MelismaStage; do
  xcodebuild build -scheme "$product" -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO -quiet SWIFT_TREAT_WARNINGS_AS_ERRORS=YES || exit 1
done
(cd Examples/ConsumerSmoke && xcodebuild build -scheme ConsumerSmoke -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO -quiet)

# 选择一个可用的 iOS 18+ iPhone 模拟器，把下方 UDID 替换为列表中的实际 ID
xcrun simctl list devices available
xcodebuild test -scheme MelismaKitTests -destination "platform=iOS Simulator,id=$UDID" -parallel-testing-enabled NO
(cd Examples/ConsumerSmoke && xcodebuild test -scheme ConsumerSmoke -destination "platform=iOS Simulator,id=$UDID" -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO -quiet)
```

## 3. 测试套结构

Xcode 共享方案 `MelismaKitTests` 的 Build for Testing 与 Testables 都应包含 SwiftPM 下全部 7 个测试目标：Model、TTML、Formats、Kit、Background、Controls、Stage。新增测试目标时同步更新共享方案。以下列出部分测试：

| 文件 | 平台 | 覆盖内容 |
|---|---|---|
| `DecoderTests` | 双端 | TTML 基础结构、媒体绝对时间、W3C 相对时间、元数据、Ruby、翻译、罗马音、对唱与伴唱 |
| `DecoderRobustnessTests` | 双端 | 畸形 XML、命名空间、外部实体防御、异常时间属性、边界输入与确定性 XML 变异模糊测试 |
| `RobustnessAndPerformanceTests` | 双端 | 字节上限保护、结构化并发取消、超大时间戳与跨 8 种格式的确定性随机/语法模糊测试及管线不变量校验 |
| `TimelineTests` | 双端 | 播放集合、高亮集合、滚动焦点、间奏检测、结尾态与 Seek |
| `TimingPolicyTests` | 双端 | 提前量、近切换、重叠修正、倒流保护、短间隙桥接与行尾补齐 |
| `LyricsCueSheetTests` | 双端 | 时间表与原生视图预处理一致性、原始/显示时间、跳转时间、间奏/尾奏、异常时间、配置隔离与后台构造 |
| `LayoutTests` | 双端 | 字体回退、度量、CJK/拉丁分块、Ruby/翻译布局、自然/均衡换行与重排 |
| `MotionTests` | 双端 | 弹簧轨道、动态时长、重音包络、间奏采样与退场 |
| `BehaviorRegressionTests` | 双端 | 模糊过渡、双向点击级联、遮罩顺序、伴唱展开、重音清理、退出补齐与交互回调 |
| `IncrementalInstallationTests` | 双端 | 切歌重装时的图层保留、增量布局与状态迁移 |
| `SyntheticCorpusTests` | 双端 | `Fixtures/` 语料库字节级哈希与生成器一致性 |
| `IOSRenderingTests` | 双端 | 模糊半径上报、辉光字形计数、离线快照确定性与触控交互 |
| `ShowcaseCaptureTests` | iOS | iOS 展示帧截图捕获工具测试 |

新增可观察能力时，请补充确定性单元测试；修改渲染状态机或双端特有管线时，优先在 `BehaviorRegressionTests`、`IncrementalInstallationTests` 或 `IOSRenderingTests` 中添加回归用例。

## 4. 合成语料库与展示样本

- `Fixtures/` 存放可复现的合成 TTML 语料（覆盖逐字、逐行、Ruby、翻译、罗马音、对唱、间奏、CJK、Emoji、RTL、组合字符与长词压力），并通过 `Fixtures/SHA256SUMS.txt` 做字节级校验。
- `Sources/MelismaKitDemo/Resources/` 存放 Demo 与 Probe 使用的展示样本，与测试语料分开维护。

## 5. Probe 与像素一致性工具

### `MelismaKitProbe`

`MelismaKitProbe` 以确定性时间步进渲染指定文档，输出帧耗时、缓存统计与离线 PNG 截图，便于在脱离宿主应用的情况下复现布局或动画问题：

```sh
swift run MelismaKitProbe Sources/MelismaKitDemo/Resources/duet-ruby.ttml /tmp/probe 10 760 720 --paused
```

### `MelismaKitParity`

`swift run -c release MelismaKitParity` 直接读取 Metal 截图，对比稳定行缓存开关两种状态。追加 `transition` 可逐帧比较跨焦点的 150 帧。空帧、未切换焦点或像素不一致会让相应测试失败。

<a id="hardware"></a>
## 6. 正式版硬件验收

CI 只能证明对应提交在指定构建机、模拟器和可用的 Metal 能力下通过了实际执行的检查。**模拟器、手动 1/120 秒步进或离屏 GPU 时间都不能证明真机能持续 120 Hz**。跳过的用例须在放行记录里列明原因和补测结果。每条记录附提交 SHA、设备/芯片、系统、刷新率、视口、构建模式与原始结果；不支持 120 Hz 的设备只能验收其支持的刷新率。

- [ ] **Mac 真机，Release**：运行 `swift run -c release MelismaKitParity transition`、`MelismaKitBench --gpu --scene stage --seconds 5` 与 `--present --seconds 10`。分别记录 CPU/GPU P95、实际呈现间隔、长间隔数与缓存峰值；目标窗口保持可见。检查独立歌词和 Stage、缩放、换屏、隐藏恢复、鼠标悬停、右键与滚动。
- [ ] **iPhone / iPad 真机**：至少检查一台支持 ProMotion 的设备和一条 60 Hz 路径；必要时设置 `CADisableMinimumFrameDurationOnPhone`，关闭低电量模式，使用 Instruments 观察实际呈现与主线程停顿。验证触控惯性、按压、上下文菜单、自适应混色、横竖屏与窄屏换行。
- [ ] **两端**：允许 / 减少动态效果各跑一轮。播放、暂停、变速、拖动和连续反向点跳，检查字形是否闪空、歌词是否跟随、末行是否正常退场。测试空歌词、长词、Ruby、多声部、翻译、切换字体字重、透明快照和 Stage 换封面。
- [ ] **资源生命周期**：反复切歌、后台恢复、切换全屏和释放视图，检查暂停或不可见时是否仍持续提交、纹理及内存是否无界增长；若模拟器缺 Metal 或某种字体，不把该项记成通过。

## 7. GitHub Actions CI

仓库只保留一条工作流 `.github/workflows/ci.yml`，在 PR 到 `main`、push 到 `main`、推送 `v*` 标签和手工 `workflow_dispatch` 时运行。普通功能分支的 push 不再触发重复 CI。远程 CI 是可选的验证路径：`main` 的分支保护不强制要求状态检查，PR 合并前必须完成与改动匹配的验证并在 PR 中留下证据，验证可以由本地、远程或组合完成。

三个 job 都调用 `script/verify.sh` 的对应模式，和本地使用同一套底层检查：

- **`macOS`**（`script/verify.sh macos`）：manifest、全产品与测试目标的 warnings-as-errors 构建、`swift test`、`MelismaKitBench --verify-fixtures`、架构/隐私/供应链静态检查（含零第三方依赖、零网络框架导入、Required Reason API、`PrivacyInfo.xcprivacy`、`.spi.yml` 与 Actions commit SHA 锁定）、文档与双语配对检查、API 兼容性比较（拉取完整标签历史，对照最新 stable 标签）、独立 Swift 6 客户端 Release 构建与消费者测试。
- **`iOS`**（`script/verify.sh ios`）：manifest、六个公开产物的通用 iOS 构建（warnings-as-errors）、iOS 18+ 模拟器共享方案测试、独立 Swift 6 客户端 Release 构建与消费者测试。客户端由其 SwiftPM 包直接构建并运行测试；全局 warnings-as-errors 只用于公开产物构建，避免 Xcode 给包依赖附加的 `-suppress-warnings` 造成选项冲突。
- **`Release candidate`**（`script/verify.sh release`）：仅在 `v*` 标签或手工 dispatch 时运行；先校验版本与 CHANGELOG，再确认 Metal 可用并执行 Release 严格构建、性能阈值门禁和确定性渲染探针，上传 JSON 与渲染证据。手工 dispatch（填写已写入 CHANGELOG 的候选版本号）会运行 macOS/iOS job 以及 Release 构建、性能门禁与渲染探针，**不会创建或移动任何标签**；正式版本仍由维护者按发布流程创建 annotated tag。

如果主动触发或推送触发了远程 CI，需要确认工作流对应最新提交并跟踪到终态；真实编译/测试失败必须修复，Runner 容量、网络等基础设施问题可有限重试后切换到等价本地验证，并明确标注基础设施阻塞。`Release candidate` 中的性能门禁只拦截数量级回退，不能替代真机 `--gpu` / `--present` 测量；常规 PR 的性能改动仍需在本地附上同环境前后数据。模拟器、离屏渲染与 CI 均不能替代 [正式版硬件验收](#hardware)。

## 8. 编写测试的原则

- 纯逻辑（解码、计时、布局、运动采样）优先脱离窗口独立测试。
- 时间相关测试使用显式传入的 `hostTime` / 媒体时间采样，不依赖真实系统时钟等待。需要完整动画路径时用 `makeMotionTestView(frame:)`，另测 `reduceMotionOverride = true`。异步字形完成靠任务同步，不靠多跑固定帧数。
- 渲染验证通过 `LyricsView.render(at:)` 与 `snapshotImage(scale:)` 驱动，避免绑定真实显示器刷新。
- 新增测试夹具使用原创合成文本，不引入受版权保护的商业歌词。
