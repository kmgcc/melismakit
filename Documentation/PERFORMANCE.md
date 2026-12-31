[简体中文](PERFORMANCE.md) | [English](en/PERFORMANCE.md)

# 性能与基准

## Metal 实测（1.0）

普通 `--scale ... --json` CPU 基准创建未挂窗的视图，只计主线程布局和场景快照。使用 Release 构建的 `--gpu` 测量命令缓冲，在 macOS 上用 `--present` 检查实际呈现。两个模式都输出 JSON。可省略 `--song` 使用合成语料，或传入含 `lyrics.ttml` 和可选 `cover.jpg` 的本地目录。

```sh
swift build -c release --product MelismaKitBench
.build/release/MelismaKitBench --gpu --scene stage --seconds 5
.build/release/MelismaKitBench --present --seconds 10
swift run -c release MelismaKitParity transition
```

- 离屏测试用 2× 纹理，宽高参数以点计。时间轴每步 1/120 秒，先预热 60 帧。每次提交后等待 GPU 完成。可选场景包括关闭模糊的 `plain`、默认歌词 `blur`、关闭行复用的 `uncached`、关闭辉光的 `noGlow`、歌词和流动背景合成的 `stage`。用 `--start` 指定歌曲起点。
- `gpuMS` 按命令缓冲的开始和结束时间计算，包含已编码的背景。`cpuMS` 统计主线程场景构建，`encodeMS` 统计编码和提交。超时帧数没有计入实际屏幕调度。行缓存峰值只统计帧间保留的纹理，不代表整进程 GPU 内存。
- 真实窗口以屏幕刷新率运行，关闭指针悬停响应。采样区间排除首秒。按 drawable 的 `presentedTime` 计算相邻帧间隔，超过屏幕标称周期 1.5 倍记一次长间隔。测试期间保持窗口可见。HUD 的 CPU 值来自当前帧，GPU 时间和歌词绘制次数来自最近完成的提交。

### M3 样本

使用本地《夜に駆ける》同一份逐字歌词和翻译（受版权限制未随仓库分发；外部复现可省略 `--song` 使用仓库内置合成语料，或传入自己的本地 `--song` 目录），45 秒起，流动背景每两帧重绘，未输入音频能量。在 macOS 27.2.1 上每组测量 600 个离屏帧。单位为毫秒。优化前用临时探针直接驱动同一编码入口。共享画布还修正了浅色窗口自动配色，默认歌词组隔离了这项变化。

| 目标像素 | 场景 | GPU P50 前 → 后 | GPU P95 前 → 后 | 超过 8.33 ms 前 → 后 |
|---|---|---:|---:|---:|
| 1520×1440 | 默认歌词 | 3.90 → 1.64 | 8.05 → 3.72 | 23 → 0 |
| 1520×1440 | 含背景 | 4.39 → 2.08 | 9.21 → 3.18 | 43 → 1 |
| 2880×1800 | 默认歌词 | 5.55 → 2.16 | 8.11 → 3.51 | 21 → 0 |
| 2880×1800 | 含背景 | 6.44 → 2.49 | 9.72 → 4.77 | 86 → 2 |

同批样本的模糊池保留峰值分别为 16.3 和 23.0 MiB。一次真实 60 Hz 窗口测量在 10 秒内呈现 600 帧，另一次 15 秒可读性检查呈现 898 帧。不同负载和采样窗口会改变尾延迟。120 Hz 设备需要单独实测。

## 历史基线（v0.5.2）

下列第 1–3 节是**旧版 CPU 路径**的历史记录，不是 1.0 Metal 的 GPU 耗时或实际显示帧率。不能据此推断 1.0 的加速倍数。对比候选版本请在同一硬件、同一系统与相同歌曲/视口下重新运行候选提交与基准提交，保留原始 JSON 和提交号。

## 1. 测量环境与口径

- **构建模式**：Release（`swift run -c release MelismaKitBench`）
- **视口尺寸**：`760×720`（可通过参数覆盖）
- **装载耗时**：TTML 解码（`decode`）+ 文档安装与首次视口布局（`install`）+ 首帧渲染（`firstFrame`）
- **稳态帧耗时**：120 fps 连续渲染 10.0 秒（`n = 1200`，丢弃包含装载布局的首帧），nearest-rank 百分位，统计超过 120 Hz 预算（`>8.33 ms`）与 60 Hz 预算（`>16.67 ms`）的帧数
- **测试平台**：Apple M3（arm64），macOS 27.2.1（26B131），Apple Swift 6.4.2，2026 年 12 月 6 日实测

## 2. 装载耗时（毫秒）

| 语料档位 | 行数 | decode | install | first frame | decode + install |
|---|---:|---:|---:|---:|---:|
| 合成逐字（`word`） | 120 | 10.0 | 25.6 | 0.9 | 35.6 |
| 合成逐字（`word`） | 400 | 28.1 | 28.1 | 1.0 | 56.2 |
| Ruby 注音（`ruby`） | 120 | 11.3 | 41.9 | 5.9 | 53.2 |
| 行级计时（`line`） | 120 | 3.2 | 29.3 | 0.9 | 32.4 |
| 长词压力（`longWord`） | 120 | 5.2 | 34.6 | 6.7 | 39.8 |

- 首次安装主要开销集中在视口内的 Core Text shaping、字形位图光栅化与图层树物化；得益于视口有界裁剪，400 行文档的 `install` 耗时与 120 行处于同一量级。
- 字体解析与度量按 key 缓存在进程内；连续切歌可直接命中已缓存字体。
- 较大文档建议使用 `TTMLDecoder().decodeAsync(_:)` 在后台解码，避免在主线程叠加上 `decode` 耗时。

## 3. 稳态帧耗时（毫秒，120 fps，n = 1200）

| 语料档位 | p50 | p95 | p99 | max | >8.33 ms | >16.67 ms | 缓存峰值 |
|---|---:|---:|---:|---:|---:|---:|---:|
| 120 行 `word` | 0.091 | 0.392 | 0.677 | 1.578 | 0 | 0 | 5980 KB |
| 400 行 `word` | 0.259 | 0.938 | 1.694 | 2.317 | 0 | 0 | 5980 KB |
| 120 行 `ruby` | 0.084 | 0.288 | 0.737 | 1.561 | 0 | 0 | 3888 KB |
| 120 行 `line` | 0.083 | 0.385 | 0.649 | 1.198 | 0 | 0 | 6002 KB |
| 120 行 `longWord` | 0.196 | 4.284 | 6.665 | 33.246 | 2 | 1 | 1449 KB |

- 120 行与 400 行常规逐字、Ruby 注音、行级计时文档在 120 fps 下均实现零超预算帧（`>8.33 ms` 为 `0`），p50 低于 `0.3 ms`。
- `longWord` 为每行包含超长单音节的极端压力语料，仅作为回归锚点保留。

## 4. 1.0 Metal 渲染策略

- 每行仅处理字形包围盒加滤波边缘，按像素网格对齐。以目标像素计算的高斯 σ 超过 5、20 时分别降至 1/2、1/4 分辨率。相邻采样用线性插值合并，稀疏核保留原始间距。
- `effects.bakesSettledBlur` 控制稳定行复用。字形、颜色、变换、图集代次、半径或内容透明度发生变化时重新滤波。行整体透明度在最终合成时应用。行池跨帧保留上限 48 MiB，关闭模糊后在下次渲染释放。
- 光栅掩膜使用单通道图集，辉光通过局部多尺度滤波处理。iOS 模拟器不创建要求 framebuffer fetch 的管线。请在支持该特性的设备上检查背景混色和自适应辉光。

## 5. 本地复现命令

```sh
# 五档基线（Release）
swift run -c release MelismaKitBench --scale 120 --mode word
swift run -c release MelismaKitBench --scale 400 --mode word
swift run -c release MelismaKitBench --scale 120 --mode ruby
swift run -c release MelismaKitBench --scale 120 --mode line
swift run -c release MelismaKitBench --scale 120 --mode longWord

# 机器可读 JSON（本地 CPU 回归检查输入）
swift run -c release MelismaKitBench --scale 120 --json

# Probe 口径（--load-timing 输出 decode / install / 首帧）
swift run -c release MelismaKitProbe --scale 120 --load-timing /tmp/probe 10 760 720

# 校验合成语料库完整性
swift run --quiet MelismaKitBench --verify-fixtures
```

若改动了合成语料生成器，可运行 `MelismaKitBench --emit-fixtures` 重新生成 `Fixtures/` 与 `SHA256SUMS.txt` 并随改动一并提交。

## 6. 性能门禁脚本

仓库提供 `script/bench_gate.py` 作为回归护栏，接收 `MelismaKitBench --scale 120 --json` 的输出并校验以下阈值。常规 PR 不默认运行该脚本，避免共享 Runner 的虚拟化波动造成误报；`bash script/verify.sh release` 与 `Release candidate` 工作流在确认 Metal 可用后，于候选版本上运行同一宽松阈值检查。它只拦截数量级回退，不替代真机 `--gpu` / `--present` 测量：

| 指标 | 门禁上限 |
|---|---:|
| `installMS` | `4000 ms` |
| `frameP50` | `50 ms` |
| `frameP99` | `100 ms` |
| `frameMax` | `600 ms` |
| `>8.33 ms` 帧数 | `900` |
| `>16.67 ms` 帧数 | `300` |

这些上限只拦截数量级的 CPU 回退，不是 GPU 或 120 Hz 放行标准。候选版本需另跑 `--gpu`、`--present` 和真机交互，参见[硬件验收清单](TESTING.md#hardware)。

## 7. 调优建议

- **大文档切歌**：使用 `TTMLDecoder().decodeAsync(_:)` 后台解码后再回到主线程 `install`。
- **低功耗或全屏常驻**：结合 `performance.renderScale`（如 `0.75`）、`performance.fpsCap`（如 `60`）以及按需开关 `effects.isBlurEnabled` / `effects.isGlowEnabled` 控制 GPU 与能耗预算。
- **视图大于可见区**：用 `LyricsView.visibleCanvasRect` 把 drawable 缩小到实际可见的矩形，参见[可见画布](LYRICS.md#visible-canvas)。
- **紧凑 drawable（默认开启）**：`LyricsView.prefersCompactDrawable` 默认为 `true`，以抖动后的 8 位 drawable 换取一半占用，参见[紧凑 drawable](LYRICS.md#compact-drawable)。

  以下为 Apple M3、macOS 27.3、60 Hz 下的单机参考值。视图 893 × 1463.5 pt（@2x），可见高度 1043.5 pt，用 `vmmap -interleaved` 统计 3 个 drawable 的 IOSurface：

  | 设置 | drawable（像素） | IOSurface |
  |---|---|---:|
  | 关闭 `prefersCompactDrawable` | 1786 × 2927，16 位 | 120.9 MB |
  | 仅 `visibleCanvasRect`（16 位） | 1786 × 2087，16 位 | 86.7 MB |
  | 默认（`prefersCompactDrawable`） | 1786 × 2927，8 位 | 60.9 MB |
  | 默认 + `visibleCanvasRect` | 1786 × 2087，8 位 | 43.8 MB |
  | `releaseRenderingResources()` 之后 | 1 × 1 | 0 MB |

- **后台与不可见状态**：页面不可见时关闭 `automaticDisplayUpdates`，进入后台或收到内存压力时调用 `pruneTransientCaches()`。
- **宿主侧 Profiling**：仓库提供 `script/summarize_profile.py` 辅助汇总 Xcode Instruments 导出结果；涉及真实窗口合成、透明背景或移动端热节流时请直接在宿主应用中测量。

提交性能相关 PR 时，请附上同环境下的优化前后基准对比与复现命令；视觉改动与纯性能优化建议拆分提交。

## 8. 背景音频响应延迟与补偿

`MelismaBackground` 的丝绸背景按四段能量（`BackdropAudioEnergy`）呼吸。从音频到画面经过一条固定链路，每一段都有自己的延迟，宿主能控制的只有其中一部分。

### 8.1 延迟链路

| 环节 | 典型耗时 | 归属 |
|---|---|---|
| 分析窗口 | 10–12 ms（1024 点 Hann 窗，窗中心落后最新采样半个窗） | 宿主 |
| 采样节拍 | 10–21 ms（tap 缓冲 512–1024 帧，48 kHz） | 宿主 |
| 主线程投递 | 1–2 帧（`Task { @MainActor }` 排队、SwiftUI 更新、`updateNSView`） | 宿主 |
| 组件包络 | 随输入和刷新率变化，见 8.2 | 组件 |
| 渲染与上屏 | 1–2 帧 | 系统 |

### 8.2 组件包络

`FluidBackdropState` 把输入能量经过三级处理：

1. 低频先扣除门槛并把剩余范围映射到 0…1。各频段按每帧实际时长进行时间常数为 25 ms 的指数滤波。
2. 各频段独立保持峰值。低频默认以 0.40 s 的时间常数衰减，中低频为 0.9 s，中高频为 2.5 s，高频为 0.9 s。
3. 非对称跟随的起音时间常数为 8 ms，释放为 120 ms。最后用五次 smootherstep 压低弱信号。

`BackdropConfiguration.audioResponse` 可调低频门槛、中低频混入比例、缩放幅度、低频回落和中高频染色。默认只有低频参与缩放，满幅时放大 0.17 × 0.85 = 14.45%。宿主若只提供总响度，组件无法从中区分人声和鼓点。

Playground 对本地文件预分析。在 44.1/48 kHz 下用 2048 点 Hann 窗，每 512 帧记录一次窗中心能量。80–115 Hz 之间逐渐降低权重，再按低频占 500 Hz 以下总能量的比例抑制漏音。分析器会比较当前低频振幅和最近约 200 ms 的基线，让持续低音缓和下来，保留新鼓点的起伏。绘制时按播放位置预读 20 ms，分析窗长度不会直接叠加到播放延迟上。

### 8.3 降低延迟的做法

- 分析端用 512 帧的 tap（48 kHz 下约 94 Hz），让分析窗口每次前移半个窗。
- 用 `FluidBackdropView.audioEnergyProvider`（或 `MelismaBackdropView(audioEnergyProvider:)`）在每帧渲染时直接读最新能量，跳过主线程投递与 SwiftUI 更新。分析线程把结果写进一个加锁或无锁的最新值盒子即可。
- 继续给 `audioEnergy` 赋值时，每次赋值都会触发一次主线程更新，频率越高开销越大。

### 8.4 音频输出延迟与补偿

tap 挂在 `mainMixerNode` 上时，采样点位于输出设备之前，所以画面比耳朵听到的声音早出输出延迟那么多：内置扬声器约 10–30 ms，蓝牙耳机可达 150–300 ms。

组件不做任何补偿。需要音画对齐的宿主自行测量输出延迟，并把喂给背景的能量延后同样的时间：

- iOS：`AVAudioSession.sharedInstance().outputLatency`（先 `setActive(true)`）。
- macOS：`AVAudioEngine.outputNode.presentationLatency` 加上当前输出设备的延迟。

补偿方向是延后画面，不是提前画面。

### 8.5 SwiftUI 注意事项

- `MelismaBackdropView` 是 representable，`audioEnergy` 的变化要等下一次 SwiftUI 事务才到 `updateNSView`；用 `@Published` 驱动时，每个采样还要多一次主线程排队。
- 承载它的视图应当是只观察 `isPlaying` 的叶子视图，避免高频能量让工具栏和参数面板一起重算。
- 渲染循环仍由 `isPlaying` 与 `pauseWhenIdle` 决定；provider 只在已经渲染的帧上被采样。

### 8.6 宿主需要自己弄清的部分

音频图结构、tap 的位置与缓冲大小、输出设备延迟、是否经过变速或混音节点，都属于宿主。组件只对能量到达视图之后的行为负责。
