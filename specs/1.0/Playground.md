# MelismaKit 1.0 Playground Specification (`MelismaPlayground`)

> 状态：Draft（基于 `MASTER.md` 及各模块 Spec 编写）  
> 上层基准：`specs/1.0/MASTER.md`、`Model.md`、`Lyrics.md`、`Formats.md`、`Background.md`、`Controls.md`  
> 适用范围：仓库内独立跨平台原生示例工程 `MelismaPlayground`（macOS / iOS / iPadOS）的工程组织、视觉与交互规范、六大功能页、内置样本库、默认参数验收工具与 Swift 代码生成器设计。

---

## 1. 定位与工程组织

`MelismaPlayground` 不是临时的内部调试面板，而是面向开发者与维护者的高质量原生示例 App，同时承担五项职责：
1. **全景展示** MelismaKit 1.0 全部模块的视觉质感与交互表现；
2. **直观教学**，帮助第三方开发者在几分钟内看懂公开 API 与最佳实践；
3. **模块级调试**（歌词、背景、播控、格式管线独立排查）；
4. **默认值与视觉人工验收平台**（维护者亲自对比、调优并冻结 1.0 默认参数）；
5. **多组件组合与性能实机验证**（覆盖 Mac、iPhone 与 iPad）。

### 1.1 仓库目录与依赖隔离

```text
Examples/MelismaPlayground/
├── MelismaPlayground.xcodeproj     # 单一跨平台 Multiplatform App Target (macOS 15+ / iOS 18+ / iPadOS 18+)
├── Sources/
│   ├── App/                        # 入口、跨平台导航外壳（NavigationSplitView / TabView）
│   ├── Pages/
│   │   ├── LyricsPage.swift
│   │   ├── BackgroundPage.swift
│   │   ├── ControlsPage.swift
│   │   ├── FormatsPage.swift
│   │   ├── NowPlayingPage.swift
│   │   └── PerformancePage.swift
│   ├── Components/                 # 实时参数面板、设备尺寸模拟框、尾奏快捷跳转条、Swift 代码导出弹窗
│   ├── Support/                    # 预设 JSON 存取、音频播放封装、配置 Diff 代码生成器、内置样本索引
│   └── Probes/                     # 独立隔离的性能采样桥接（不混入正常演示视图代码）
└── Resources/
    ├── Samples/                    # 覆盖全特性的内置歌词样本（TTML / LRC / YRC 等）
    └── Artworks/                   # 封面图样本（高饱和、暗色、柔粉、纯白可读性测试）
```

工程硬约束：
- 通过本地相对路径包依赖接入根目录 `MelismaKit` Package，**完全独立于根 `Package.swift` 的公开 `products`**，不会污染下游开发者的 Xcode 依赖列表。
- **公开 API 检验原则**：`Pages/` 下全部正常演示与接入代码**只调用公开 API**（禁止 `@testable import`），以此真实检验 API 的直观性与完备性；`Performance` 页所需的帧统计仅通过公开 `onFrame` 及隔离在 `Probes/` 内的诊断桥接采集。
- 旧的 `Sources/MelismaKitDemo/` 在 `MelismaPlayground` 稳定可用后移除，避免维护两套示例 App。

---

## 2. 界面视觉与跨平台导航规范

- **Apple 原生美学**：界面简洁、克制、层级分明，不堆砌杂乱调试控件；文案直白简洁（动宾短语），避免内部开发术语和冗余说明。
- **响应式容器布局**：
  - **macOS & iPadOS（Regular 宽度）**：`NavigationSplitView` 左侧 6 页边栏 + 中央主舞台 + 右侧可折叠 Inspector 调参抽屉（常用参数置顶展开，高级合成/性能默认折叠）。
  - **iOS（Compact 宽度）**：简洁底部导航切换页面 + 右上角 Inspector 按钮弹出可拖拽半屏 Sheet 调参（实时透视舞台变化）。
- **设备与视口尺寸模拟器（macOS / iPadOS 舞台工具栏）**：
  - 一键在主舞台内切换画布约束：`实际窗口`、`iPhone 紧凑竖屏 (390×844)`、`iPhone 大屏 (430×932)`、`iPad 分屏 (500×900)`、`桌面宽屏 (1200×760)`，无需切换真机即可实时检查响应式字号、边距、折行与焦点对齐。

---

## 3. 六个核心页面设计

### 3.1 `Lyrics` 页（歌词引擎与默认值验收核心页）

- **舞台区**：直接挂载公开的 `LyricsPlayer(controller:configuration:)`（可一键切换为原生 `LyricsView` 对比行为一致），叠加底部精简播放条（播放/暂停、进度拖条、倍速、手动回位按钮）与实时状态胶囊（显示当前 `LyricsPlaybackPhase` 与 `LyricsOutroVisibility`）。
- **内置样本选择器**（覆盖全部渲染与边界特性）：
  1. 逐字卡拉 OK 常规样本（中英混排）
  2. 逐行 LRC 样本 + 逐字/逐行混合样本
  3. 对唱分列 + 伴唱展开/收缩样本
  4. 长音节重音上浮与辉光样本
  5. 日文 Ruby 注音 + 多语翻译 + 罗马音样本
  6. RTL / Emoji / 超长连续英文词 / 组合字符压测样本
  7. 歌中长间奏样本（验证三点呼吸与间奏槽位切换）
  8. **尾奏三联样本**（1.0 专项验收）：
     - `长尾奏（45s）`：验证保留 2s → 0.8s 自然淡出 → 隐藏；
     - `短尾奏（5s）`：验证低于 `minimumDuration` 不误触发闪烁；
     - `未闭合末行（LRC 无显式结束时间）`：验证 `reliableLyricEndTime == nil` 绝不误触发隐藏。
- **尾奏快捷验收条**：当样本含尾奏或靠近末尾时，提供一键跳转按钮（`末句前 5s`、`末句结束点`、`淡出起点`、`尾奏中段`），以及动态修改 `mediaDuration` 滑块（验证事后补充媒体时长即时重算、不重载文档）。
- **实时调参抽屉**：按 8 组配置分页/分组，调整颜色、模糊、弹簧、尾奏参数时**不重载歌曲、不中断动画**；支持深色/浅色/流体背景三种舞台底衬切换，验证可读性。
- **候选默认值对比模式**：支持一键切换或分屏并排对比 `当前 1.0 默认`、`Muci 参考`、`MeloX 参考`、`AMLL 风格参考` 及用户保存的自定义预设，供维护者逐项拍板冻结默认参数。

### 3.2 `Background` 页（丝绸流体背景页）

- 全舞台挂载 `FluidBackdrop(controller:configuration:)`。
- **源输入切换**：内置 4 张代表性封面（高饱和霓虹、深色低对比、柔粉马卡龙、**纯白极端可读性校验**）+ 导入本地图片 + **自定义 `BackdropPalette` 4 色拾色器**，实时验收封面 ↔ 色板 ↔ 色板平滑 crossfade。
- **参数与能量面板**：实时调节 `BackdropConfiguration` 全部参数、一键恢复 `.standard`、切换 `pauseWhenIdle`（对比暂停舒展停帧 vs 轻柔慢流动）、4 频段音频能量手动推杆 + 模拟节拍开关 + 当前 GPU 活跃/休眠状态指示灯。

### 3.3 `Controls` 页（播控三件套页）

- 舞台居中展示 `TransportControls` 及单独的 `PlayPauseButton`、`SkipButton`。
- **压力与交互测试区**：
  - `ControlMetrics`（`.compact` / `.regular` / `.large` / 自定义尺寸与间距）；
  - 着色与平台安全混合模式切换、浅色/深色/流体背景叠底；
  - 一键「模拟高速连点（100 ms 反转）」与「模拟主线程瞬时 80 ms 负载」测试按钮，直观验证纯 Core Animation Render Server 零卡顿接续；
  - `Reduce Motion` 模拟开关与 VoiceOver 标签预览。

### 3.4 `Formats` 页（多格式解析、修复、清洗与导出实验室）

- 支持拖拽文件、系统文件选择器导入或直接粘贴任意 8 种格式文本，亦可加载内置脏数据样本（含制作人块、纯音乐占位词、双语同时间戳、LRC `[offset:]`、长间奏未闭合行）。
- **可视化四层管线面板**：
  - 显示自动探测的字节编码与 `LyricsFormat`；
  - 一键切换 `.raw` / `.standard` / `.playback` 预设，并支持单独勾选每项 `LyricsRepairOptions` / `LyricsCleanOptions`；
  - 支持挂载独立翻译/罗马音副轨测试容差合并；
  - 实时展示解析后的行/词树（高亮标记 `isOpen`、`isZeroDuration`、`isMalformed`）、`LyricsRepairReport`、`LyricsCleanReport` 与按严重度分级的 `LyricsDiagnostic`；
  - 一键导出为 `TTML` / `LRC` / `LRC-A2` 并展示有损导出诊断项；
  - **「在 Lyrics 页实时播放」按钮**：直接把内存中的 `LyricsDocument` 传入 `Lyrics` 页渲染，直观演示零 XML 往返。

### 3.5 `Now Playing` 页（完整播放页组合样板）

- 组合 `FluidBackdrop` + `LyricsPlayer`（经 `LyricsController`）+ `TransportControls` + 本地音频播放（支持导入本地 `.mp3` / `.m4a` / `.flac` / `.wav` + 歌词文件 + 封面图）。
- 完整演示三大真实交互联动：
  - `onOutroStateChange` 监听尾奏隐藏后在界面柔和呈现“纯音乐尾奏”或退居封面焦点；
  - iOS 紧凑屏下 `onUserScroll` 联动收起/展开底栏、`onLongPress` 弹出分享预览卡片；
  - 切歌时同步触发背景 crossfade、歌词原子安装与播控按钮零卡顿切换。

### 3.6 `Performance` 页（实时性能与休眠观测）

- 通过隔离的探针桥接实时展示：
  - 当前刷新率（Hz）、最近 120 帧渲染耗时曲线（均值 / P95 / P99）；
  - 字形缓存占用（MB / 预算占比）与缓存命中率；
  - 累计排版次数（验证改颜色/模糊/尾奏时不增长）；
  - `CADisplayLink`（歌词）与 `MTKView`（背景）当前处于 `Running` 还是 `Idle/Paused`；
  - **SwiftUI 父视图 `body` 重算计数器**：播放期间直观验证使用 `LyricsController` 与 `BackdropController` 时父视图计数保持静止。

---

## 4. 全局工具能力契约

| 能力 | 行为要求 |
|---|---|
| **一键恢复默认值** | 各模块独立重置回 `LyricsConfiguration()` / `BackdropConfiguration.standard` / `ControlConfiguration()` |
| **配置保存 / 导入 / 导出** | 支持命名保存至本地预设列表，并导出/导入可读 JSON 文件（用于团队间评审与验收存档） |
| **一键复制 Swift 代码** | 对比当前配置与默认实例，**仅输出与默认值有差异的属性行**，生成可直接粘贴编译的最小 Swift 代码片段（若完全等于默认值，直接输出 `LyricsConfiguration()`） |
| **本地媒体导入** | 支持同时导入本地音频、歌词文件与封面图，真实播放验收时钟同步、长尾奏与音频能量响应 |
