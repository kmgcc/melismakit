# 性能与基准

本文记录 MelismaKit 在当前版本（`v0.5.2`）下的参考测量数据、复现命令、iOS 渲染管线优化要点以及 CI 性能门禁。性能数字用于评估量级与防止回退，跨机型比较请在同一环境下同口径复测。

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

## 4. iOS / iPadOS 渲染管线优化

`MelismaKitBench` 为 macOS 命令行基准，不直接输出 iOS 真机帧耗时；iOS / iPadOS 端的核心渲染优化体现在以下路径（由 `IOSRenderingTests` 与 `BlurApproximationTests` 在模拟器中验证行为正确性，真机帧率建议通过 Xcode Instruments 的 Core Animation / Time Profiler 实测）：

- **离主线程 4 级 vImage 渐进模糊阶梯**：UIKit 忽略 `CALayer.filters`，iOS 端在后台线程按 `1.0` 标准缩放渲染单行位图并用 `vImageBoxConvolve_ARGB8888` 生成 4 级模糊阶梯（`[0.25, 0.56, 0.82, 1.0]`），主线程仅调整透明度与缩放，避免滚动切行时卡顿。
- **热阶梯复用**：行进入焦点清晰态时隐藏烘焙层但保留标准缩放模糊阶梯，移出焦点时直接复用，减少重复卷积。
- **纯白墨水快速路径与渐变缓存**：常见纯白逐字高亮绕过不必要的颜色转换，逐行共享渐变 `[CGColor]` 数组，降低每帧 Core Animation 属性提交成本。
- **硬件加速 `shadowPath` 辉光**：重音辉光通过 `CGPath` `shadowPath` 交由 GPU 合成，避免离屏模糊回读。
- **ProMotion 120 Hz**：宿主在 `Info.plist` 中开启 `CADisableMinimumFrameDurationOnPhone = true` 后即可跑满 120 Hz。

## 5. 本地复现命令

```sh
# 五档基线（Release）
swift run -c release MelismaKitBench --scale 120 --mode word
swift run -c release MelismaKitBench --scale 400 --mode word
swift run -c release MelismaKitBench --scale 120 --mode ruby
swift run -c release MelismaKitBench --scale 120 --mode line
swift run -c release MelismaKitBench --scale 120 --mode longWord

# 机器可读 JSON（CI 门禁输入）
swift run -c release MelismaKitBench --scale 120 --json

# Probe 口径（--load-timing 输出 decode / install / 首帧）
swift run -c release MelismaKitProbe --scale 120 --load-timing /tmp/probe 10 760 720

# 校验合成语料库完整性
swift run --quiet MelismaKitBench --verify-fixtures
```

若改动了合成语料生成器，可运行 `MelismaKitBench --emit-fixtures` 重新生成 `Fixtures/` 与 `SHA256SUMS.txt` 并随改动一并提交。

## 6. 性能门禁脚本

仓库提供 `script/bench_gate.py` 作为本地回归护栏（不放在云端 CI 中以减少虚拟化环境波动），接收 `MelismaKitBench --scale 120 --json` 的输出并校验以下阈值：

| 指标 | 门禁上限 |
|---|---:|
| `installMS` | `4000 ms` |
| `frameP50` | `50 ms` |
| `frameP99` | `100 ms` |
| `frameMax` | `600 ms` |
| `>8.33 ms` 帧数 | `900` |
| `>16.67 ms` 帧数 | `300` |

门禁阈值刻意留出跨云端 Runner 负载的余量，用于拦截数量级回退；日常性能优化应以第 2、3 节的本机实测为参照。

## 7. 调优建议

- **大文档切歌**：使用 `TTMLDecoder().decodeAsync(_:)` 后台解码后再回到主线程 `install`。
- **低功耗或全屏常驻**：结合 `renderScale`（如 `0.75`）、`fpsCap`（如 `60`）以及按需开关 `blur` / `glow` 控制 GPU 与能耗预算。
- **后台与不可见状态**：页面不可见时关闭 `automaticDisplayUpdates`，进入后台或收到内存压力时调用 `pruneTransientCaches()`。
- **宿主侧 Profiling**：仓库提供 `script/summarize_profile.py` 辅助汇总 Xcode Instruments 导出结果；涉及真实窗口合成、透明背景或移动端热节流时请直接在宿主应用中测量。

提交性能相关 PR 时，请附上同环境下的优化前后基准对比与复现命令；视觉改动与纯性能优化建议拆分提交。
