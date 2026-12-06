# 测试指南

MelismaKit 的验证体系覆盖 macOS 与 iOS / iPadOS 双端，分为四层：核心解码与逻辑单元测试、跨平台渲染状态回归、macOS Demo / Probe / Bench 工具链，以及烘焙模糊与实时模糊的像素一致性诊断。性能实测与门禁详情见 [性能与基准](PERFORMANCE.md)。

## 1. 环境要求

- macOS 15 或更高版本
- Xcode（含 iOS 18+ Simulator 运行时与 Swift 6.1+ 工具链）

```sh
git clone https://github.com/kmgcc/melismakit.git
cd melismakit
swift package dump-package
```

## 2. 常用命令

### macOS（SwiftPM）

```sh
# Debug / Release 严格编译
swift build --configuration debug -Xswiftc -warnings-as-errors
swift build --configuration release -Xswiftc -warnings-as-errors

# 运行 macOS 单元测试
swift test --configuration debug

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
# iOS 真机目标严格编译（两个库产物）
xcodebuild build -scheme MelismaKit -destination 'generic/platform=iOS' \
  OTHER_SWIFT_FLAGS='$(inherited) -warnings-as-errors' -quiet
xcodebuild build -scheme MelismaKitSwiftUI -destination 'generic/platform=iOS' \
  OTHER_SWIFT_FLAGS='$(inherited) -warnings-as-errors' -quiet

# 在可用 iPhone 模拟器上运行完整 iOS 测试套件
DEVICE=$(xcrun simctl list devices available | grep -m1 -oE 'iPhone [^(]+' | sed 's/ *$//')
xcodebuild test -scheme MelismaKitTests -destination "platform=iOS Simulator,name=$DEVICE"
```

## 3. 测试套结构

`Tests/MelismaKitTests/` 自动包含所有测试文件：

| 文件 | 平台 | 覆盖内容 |
|---|---|---|
| `DecoderTests` | 双端 | TTML 基础结构、媒体绝对时间、W3C 相对时间、元数据、Ruby、翻译、罗马音、对唱与伴唱 |
| `DecoderRobustnessTests` | 双端 | 畸形 XML、命名空间、外部实体防御、异常时间属性与边界输入 |
| `TimelineTests` | 双端 | 播放集合、高亮集合、滚动焦点、间奏检测、结尾态与 Seek |
| `TimingPolicyTests` | 双端 | 提前量、近切换、重叠修正、倒流保护、短间隙桥接与行尾补齐 |
| `LayoutTests` | 双端 | 字体回退、度量、CJK/拉丁分块、Ruby/翻译布局、自然/均衡换行与重排 |
| `MotionTests` | 双端 | 弹簧轨道、动态时长、重音包络、间奏采样与退场 |
| `BehaviorRegressionTests` | 双端 | 模糊过渡、双向点击级联、遮罩顺序、伴唱展开、重音清理、退出补齐与交互回调 |
| `IncrementalInstallationTests` | 双端 | 切歌重装时的图层保留、增量布局与状态迁移 |
| `SyntheticCorpusTests` | 双端 | `Fixtures/` 语料库字节级哈希与生成器一致性 |
| `BlurApproximationTests` | iOS | 4 级 vImage 渐进模糊阶梯参数与视觉近似回归 |
| `IOSRenderingTests` | iOS | 离主线程模糊烘焙、热阶梯复用、`shadowPath` 辉光、触控滚动与长按交互 |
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

`MelismaKitParity` 通过 macOS `CARenderer` 离屏渲染，逐像素对比静止行烘焙模糊（`bakeSettledBlur = true`）与实时 Core Image 模糊（`bakeSettledBlur = false`）在稳态及焦点切换边界上的差异，用于校准模糊半径与排查切换闪烁。它属于工程调试与回归诊断工具，不参与宿主应用打包。

## 6. 人工视觉检查

修改排版、动效、模糊或合成逻辑后，建议在 macOS Demo 与 iOS 宿主或模拟器中逐项确认：

- 透明窗口表面与实色/封面模糊全屏表面；
- 播放、暂停、拖动 Seek、点击歌词双向级联 Seek 与切歌；
- 窗口缩放、横竖屏切换与不同屏幕 backing scale；
- macOS 指针悬停/滚轮/右键菜单，以及 iOS 拖拽惯性滚动、按压高亮、长按菜单或 `onLongPress`；
- 长歌词折行、空歌词、对唱左右分列、伴唱展开、日文 Ruby 与多语种翻译；
- 深色/浅色调色板、`renderScale < 1` 与 60 fps / 120 fps 观感。

## 7. GitHub Actions CI

仓库在每次 `push` 与 `pull_request` 上并行运行两条工作流：

- **`.github/workflows/macos-ci.yml`**：`swift package dump-package`、Debug/Release `-warnings-as-errors` 构建、`swift test`、`MelismaKitProbe` 冒烟、`MelismaKitBench --verify-fixtures`、`script/bench_gate.py` 性能门禁。
- **`.github/workflows/ios-ci.yml`**：`swift package dump-package`、`MelismaKit` 与 `MelismaKitSwiftUI` 的 `generic/platform=iOS` `-warnings-as-errors` 构建、iOS Simulator `xcodebuild test`。

## 8. 编写测试的原则

- 纯逻辑（解码、计时、布局、运动采样）优先脱离窗口独立测试。
- 时间相关测试使用显式传入的 `hostTime` / 媒体时间采样，不依赖真实系统时钟等待。
- 渲染验证通过 `LyricsView.render(at:)` 与 `snapshotImage(scale:)` 驱动，避免绑定真实显示器刷新。
- 新增测试夹具使用原创合成文本，不引入受版权保护的商业歌词。
