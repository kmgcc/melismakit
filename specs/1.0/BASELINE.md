# MelismaKit 1.0 Phase 0 Baseline (Pre-Refactor Reference)

> 基线提交：`362c19a`（`develop/1.0` 归档起点，等价于 `v0.5.2` 歌词引擎 + 已调优 `MelismaBackground`）  
> 采集环境：Apple Silicon macOS（arm64）、Apple Swift 6.4.2、Release 构建（`-c release`）  
> 仅用于重构前后同设备、同样本、等效配置的性能与视觉对照（允许合理测量波动，不以牺牲视觉质量为代价追求单一指标）。

## 1. `MelismaKitBench --scale 120`（120 行逐字 / 760×720 / 10.0s @ 120fps）

| 指标 | Phase 0 基线值 |
|---|---:|
| 解码耗时 (`decodeMS`) | `12.63 ms` |
| 装载耗时 (`installMS`) | `84.03 ms` |
| 首帧渲染 (`firstRenderMS`) | `0.95 ms` |
| 装载总计 (`totalMS`) | `96.66 ms` |
| 稳态帧耗时 P50 (`n = 1200`) | `0.093 ms` |
| 稳态帧耗时 P95 | `0.376 ms` |
| 稳态帧耗时 P99 | `0.979 ms` |
| 最大单帧耗时 (`max`) | `3.113 ms` |
| 超 8.33 ms / 超 16.67 ms 帧数 | `0 / 0` |
| 字形缓存占用 (`cacheBytes`) | `6,123,600 B`（`5,980 KB`） |

## 2. `MelismaKitProbe`（`complex.ttml` / 760×720 / 361 帧 / `--paused`）

| 指标 | Phase 0 基线值 |
|---|---:|
| 分组数 (`groups`) | `8` |
| 稳态帧耗时 P50 | `0.026 ms` |
| 稳态帧耗时 P95 | `0.237 ms` |
| 稳态帧耗时 P99 | `5.503 ms` |
| 字形缓存占用 (`cacheBytes`) | `6,222,992 B` |
