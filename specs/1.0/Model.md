# MelismaKit 1.0 Model Specification (`MelismaModel` & `MelismaTTML`)

> 状态：Approved Draft v2（已完整吸收 Model 审阅意见，作为 `Lyrics.md` 与 `Formats.md` 的唯一数据契约基准）  
> 上层基准：`specs/1.0/MASTER.md`  
> 适用范围：纯 `Foundation` 共享歌词数据模型 `MelismaModel`、跨模块导出机制、三态时间范围、媒体时长与歌词时间分离、运行时身份标识、逐行/逐字与多声部语义、单一文本事实源副行、结构化诊断，以及内部共享 `MelismaTTML` 解码器安全与取消契约。

---

## 1. 模块定位与依赖边界

本 Spec 定义 MelismaKit 1.0 歌词生态最底层的两个纯 `Foundation` target，是 `MelismaKit`（歌词渲染）与 `MelismaFormats`（多格式解析 / 修复 / 清洗 / 合并 / 导出）共同遵守的**单一事实源（SSOT）**：

| Target | 是否为公开 Product | 依赖 | 职责 |
|---|---|---|---|
| `MelismaModel` | **是**（`.library(name: "MelismaModel", targets: ["MelismaModel"])`） | 仅 `Foundation` | 100% 格式无关的歌词值模型、三态时间范围、元数据键常量与结构化诊断类型 |
| `MelismaTTML` | **否**（内部共享 target） | 仅 `Foundation`、`MelismaModel` | 全局唯一的 TTML 解码实现（`TTMLDecoder`、`TTMLTimingProfile`、`TTMLDecodingError`、`TTMLDecoderOptions`），由 `MelismaKit` 与 `MelismaFormats` 共同复用并透出 |

硬边界约束：
- `MelismaModel` 内**严禁引入任何 UI / 渲染框架**（AppKit / UIKit / SwiftUI / CoreText / QuartzCore），不得出现 `TTML` / `LRC` / `YRC` / `LDDC` 或宿主专属命名。
- 允许 `MelismaFormats` 内部在解析阶段使用必要的临时数据结构，但**严禁建立第二套通用公开歌词模型**。
- `MelismaTTML` 仅负责 TTML 解码（TTML 导出归属 `MelismaFormats`），仓库内严禁维护第二份 TTML 解码器。
- `MelismaBackground` 与 `MelismaControls` 不依赖 `MelismaModel` 或 `MelismaTTML`。

---

## 2. 跨模块导出机制（正式 Swift 语法，零 `@_exported`）

依据 Swift 6.4.2 最小原型实测结果，**严禁使用 `@_exported import`**。`MelismaKit` 与 `MelismaFormats` 各自维护一份严格一致的 `ModelExports.swift`，以正式 `public import` + 显式 `public typealias` 透出全部公开模型与 TTML 解码符号：

```swift
// Sources/MelismaKit/ModelExports.swift
// Sources/MelismaFormats/ModelExports.swift

public import MelismaModel
public import MelismaTTML

public typealias LyricRange = MelismaModel.LyricRange
public typealias RubySyllable = MelismaModel.RubySyllable
public typealias LyricWord = MelismaModel.LyricWord
public typealias LyricTextLayer = MelismaModel.LyricTextLayer
public typealias LyricLine = MelismaModel.LyricLine
public typealias LyricGroup = MelismaModel.LyricGroup
public typealias LyricsTimingMode = MelismaModel.LyricsTimingMode
public typealias LyricsDiagnostic = MelismaModel.LyricsDiagnostic
public typealias LyricsMetadataKey = MelismaModel.LyricsMetadataKey
public typealias LyricsDocument = MelismaModel.LyricsDocument

public typealias TTMLTimingProfile = MelismaTTML.TTMLTimingProfile
public typealias TTMLDecoderOptions = MelismaTTML.TTMLDecoderOptions
public typealias TTMLDecodingError = MelismaTTML.TTMLDecodingError
public typealias TTMLDecoder = MelismaTTML.TTMLDecoder
```

四种接入方式（仅 `MelismaKit`、仅 `MelismaFormats`、两者同时、三者同时含 `MelismaModel`）均须由跨模块编译测试持续守护，确保 0 error / 0 warning、类型严格同一、支持 `extension` 与点语法。

---

## 3. 时间语义、三态区间与时长分离

### 3.1 统一时间单位与异常数值策略

- 所有公开时间均采用**媒体域秒（`Double`）**，常规合法时间须满足 `isFinite && >= 0`。
- **数据层与管线层的分层防线**：
  1. **Model 层（保真可检验）**：`LyricRange`、`LyricsDocument` 构造器保留原始值（不静默丢弃），同时提供明确的校验属性（`isValid`、`isMalformed`），方便编辑器或诊断工具定位脏数据。
  2. **Decoder 层（严格拒绝或结构化记录）**：`TTMLDecoder` 拒绝非有限数、负时间或 `end < start` 的非法 XML 时间，抛出 `TTMLDecodingError.invalidTiming`。
  3. **Repair 层（`MelismaFormats`）**：将 `NaN` / `±Infinity` / 负值 / 倒挂区间规范化为合法非负区间并记入修复报告。
  4. **Renderer 层（`MelismaKit` 最后防线）**：渲染器入口（`TimingPolicy`）把公开的 `LyricRange` 一次性转换为内部闭合、有限、非负结构体 `ResolvedRange(start: Double, end: Double)`；高频帧循环只读写 `ResolvedRange`，**绝不让 `NaN`、`Infinity` 或可选解包进入 `CALayer` / `Spring` 求解路径**。

### 3.2 三态时间范围：`LyricRange`（`end: Double?`）

使用 `end: Double?` 精确区分三种不可混淆的语义，彻底取代 `end <= start` 判定：

| 形态 | `start` / `end` 特征 | 语义 | 判定属性 |
|---|---|---|---|
| **未闭合（结束时间未知）** | `start.isFinite && start >= 0`，`end == nil` | 源歌词未提供结束时间（如普通 LRC `[00:12.00]歌词` 后无尾标签/空行） | `isOpen == true`、`isClosed == false`、`isMalformed == false`、`duration == nil` |
| **显式零时长** | `start.isFinite && start >= 0`，`end == start` | 源歌词明确声明了零时长（如 `[00:12.00]x[00:12.00]` 或零宽标点词） | `isOpen == false`、`isClosed == true`、`isZeroDuration == true`、`duration == 0` |
| **正常闭合区间** | `start.isFinite && start >= 0`，`end > start && end.isFinite` | 具备可靠起止时间 | `isClosed == true`、`isValid == true`、`duration == end - start` |
| **非法 / 倒挂时间** | `!start.isFinite` 或 `start < 0` 或 `end` 非有限 或 `end < start` | 源文件存在错误时间戳 | `isMalformed == true`、`isValid == false` |

```swift
public struct LyricRange: Equatable, Hashable, Codable, Sendable {
    public var start: Double
    public var end: Double?

    public init(start: Double, end: Double? = nil)
    public init(_ start: Double, _ end: Double? = nil)

    /// 未提供结束时间（`end == nil`）且 `start` 合法。
    public var isOpen: Bool {
        start.isFinite && start >= 0 && end == nil
    }

    /// 具备合法闭合区间（`end != nil && end >= start` 且均有限非负）。
    public var isClosed: Bool {
        guard start.isFinite, start >= 0, let end, end.isFinite else { return false }
        return end >= start
    }

    /// 显式声明了零时长（`end == start`）。
    public var isZeroDuration: Bool {
        guard start.isFinite, start >= 0, let end, end.isFinite else { return false }
        return end == start
    }

    /// 存在非有限数、负值或 `end < start` 倒挂。
    public var isMalformed: Bool {
        if !start.isFinite || start < 0 { return true }
        if let end { return !end.isFinite || end < start }
        return false
    }

    public var isValid: Bool { !isMalformed }

    /// 合法闭合区间返回 `end - start`；未闭合或非法返回 `nil`。
    public var duration: Double? {
        guard isClosed, let end else { return nil }
        return end - start
    }

    /// 仅对闭合区间按左闭右开 `[start, end)` 判定；未闭合或非法返回 `false`。
    public func contains(_ time: Double) -> Bool {
        guard isClosed, let end, time.isFinite else { return false }
        return start <= time && time < end
    }
}
```

#### 普通 LRC 最后一行无结束时间且 `mediaDuration == nil` 的处理策略

1. **Parse 层（`MelismaFormats`）**：忠实保持最后一行 `range = LyricRange(start: t, end: nil)`（`isOpen == true`），不捏造结束时间。
2. **Repair 层（`MelismaFormats`）**：
   - 若 `mediaDuration` 已知且 `> lastStart`：可按选项补齐最后一行结束时间（或受 Clean 长间奏截断策略约束）；
   - 若 `mediaDuration == nil`：Repair **保留最后一行 `end = nil`**（默认不捏造固定 5 秒伪结束时间，避免把估算值误当成作者显式结束时间），仅在调用方显式指定 `fallbackLastLineDuration: Double?` 时才写入闭合值（并记录 `LyricsRepairReport` 提示）。
3. **Renderer 层（`MelismaKit` `TimingPolicy`）**：
   - 当最后一行进入渲染器仍为 `end == nil` 时，内部呈现时间线将其临时闭合为 `ResolvedRange(start: t, end: mediaDuration ?? .greatestFiniteMagnitude)`（或按视觉需要仅用于高亮保持，**绝不反向写入 `LyricsDocument`**）；
   - 同时标记该文档**不具备可靠的歌词结束时间**（`resolvedLyricEndTime == nil`），因此**绝不触发长时间纯音乐尾奏自动隐藏**。

### 3.3 区分媒体总时长、最后已知时间与可靠歌词结束时间

彻底移除 0.5 时代语义混淆的 `LyricsDocument.duration: Double`，明确区分三个概念：

| 属性 / 概念 | 类型与归属 | 语义 | 用途 |
|---|---|---|---|
| **`mediaDuration`** | `LyricsDocument.mediaDuration: Double?`（存储属性，且支持宿主事后通过渲染器动态更新） | 真实音频/媒体总时长（秒）；解析阶段若源文件未提供则为 `nil` | 长尾奏判断基线、外部进度参考；宿主拿到音频总时长后可直接调用 `setMediaDuration(_:)`，**无需重载歌词文档** |
| **`lastKnownLyricTime`** | `LyricsDocument.lastKnownLyricTime: Double?`（计算属性） | 全文档所有有效行与词（含主行、对唱、伴唱）中的最大合法有限时间点（取 `end ?? start`） | 粗略覆盖范围参考、UI 调试显示；**不可直接当作可靠歌词结束时间** |
| **`reliableLyricEndTime`** | `LyricsDocument.reliableLyricEndTime: Double?`（计算属性） | 仅当文档非空、且所有处于尾部竞争的最后有效声部（含主行、对唱、伴唱）均拥有**合法闭合结束时间**（`isClosed`）时，返回其中的最大结束时间；若尾部存在未闭合行（`isOpen`）或有效歌词为空，返回 `nil` | **长尾奏自动隐藏的唯一可靠判定依据**；一旦返回 `nil`，尾奏自动隐藏安全跳过 |
| **呈现时间线范围** | `MelismaKit` 内部 `TimingPolicy` 私有派生 | 经过提前量、补偿、短间隙桥接和未闭合行推演后的内部 `ResolvedRange` 序列 | 仅用于滚动、高亮与间奏动画，绝不反向污染 `LyricsDocument` |

> 关键规则：若最后一句主行在 `210.0s` 结束，但其附属伴唱（或更晚结束的并列声部）在 `216.0s` 结束，则 `reliableLyricEndTime == 216.0`，确保伴唱未唱完前绝不会提前触发尾奏隐藏。

---

## 4. 歌词身份标识策略（源 ID vs 运行时稳定身份）

清晰分离**源文档 ID**与**渲染器运行时身份**：

1. **Model 层只保存源文档 ID（允许缺失）**：
   - `LyricLine.sourceID: String? = nil`（如 TTML 的 `itunes:key="L12"` / `xml:id`）；
   - `LyricWord.sourceID: String? = nil`；
   - `LyricGroup.sourceID: String? { main.sourceID }`；
   - 源格式无 ID（如 LRC / YRC / QRC 或手动构造）时保持 `nil`，**绝不在解析时随机生成 `UUID`**。
2. **渲染器内部生成确定性稳定运行时身份（`LyricRuntimeID`）**：
   - 仅在 `MelismaKit` 内部（`install(document:)` 时一次性计算，不暴露复杂身份管理框架）为每个 `Group` / `Line` / `Word` 分配唯一 `UInt64` 稳定键：
     - **有非空 `sourceID`**：`FNV-1a(roleTag, sourceID, occurrenceIndex)`；
     - **无 `sourceID`**：`FNV-1a(roleTag, groupIndex, roundedStartMs, text, occurrenceIndex)`；
     - 同一文档中若出现完全相同的行（如重复副歌且无 `sourceID`），通过 `groupIndex` / `occurrenceIndex` 消歧，严格保证全文档唯一。
   - **稳定性保证**：
     - 重复解析相同歌词文件 → 产生完全一致的运行时身份；
     - 普通配置变更（字号、字体、颜色、模糊、弹簧、换行、窗口缩放）与重新排版 → **完全不重建身份、不重置正在进行的动画**；
     - 对外事件回调（`LyricsLineTapEvent`、`LyricsLongPressEvent`、`LyricsMenuContext`）统一提供 `groupIndex: Int`、`sourceID: String?` 与 `group: LyricGroup`，宿主按需按索引或源 ID 关联。

---

## 5. 逐行与逐字计时语义（支持单文档混排）

清晰解耦三层概念：

| 层级 | 属性 | 语义 |
|---|---|---|
| 1. **源文档声明模式** | `LyricsDocument.declaredTimingMode: LyricsTimingMode?` | 源文档显式声明的整体计时模式（如 TTML `<body itunes:timing="Word">` / `"Line"`）；LRC 等无文档级声明的格式为 `nil` |
| 2. **单行实际计时信息** | `LyricLine.isWordTimed: Bool`（声明意图）<br>`LyricLine.hasEffectiveWordTiming: Bool`（实际特征） | `isWordTimed` 表示源格式该行包含词级标注；`hasEffectiveWordTiming` 表示该行至少有 2 个非空白词具备 > 1 ms 的不同有效起止时间 |
| 3. **文档派生摘要** | `LyricsDocument.effectiveTimingMode: LyricsTimingMode` | 任一行（含伴唱）满足 `hasEffectiveWordTiming` 则为 `.word`，否则为 `.line`（注：即使文档整体为 `.word`，其中某些行依然可以是纯逐行） |
| 4. **渲染器最终呈现方式** | `MelismaKit` 内部 `LineRenderStrategy`（非 Model 字段） | 逐行独立决策，**天然支持同一文档中逐字行与逐行行混排**：<br>• `hasEffectiveWordTiming == true`（且未强制 `lineTimingOnly`）→ 逐字卡拉 OK 扫亮；<br>• 声明 `isWordTimed == true` 且整行仅 1 个多字 timed span → 渲染器按自身策略选择视觉拟逐字或行级扫亮，**绝不改写 `LyricLine.words` 源数据**；<br>• 其余行 → 逐行呈现路径 |

---

## 6. 翻译、罗马音单一文本事实源与多声部结论

### 6.1 `LyricTextLayer` 单一文本事实源

取消 0.5 版本中 `text: String` 与 `words: [LyricWord]` 并存存储可能导致的双份数据不一致，改为枚举单一事实源 + 零心智负担的便利构造与只读属性：

```swift
public struct LyricTextLayer: Equatable, Hashable, Codable, Sendable {
    public enum Content: Equatable, Hashable, Codable, Sendable {
        /// 整行纯文本（普通 LRC/TTML 整行翻译或整行罗马音）。
        case plain(String)
        /// 逐词计时文本（如带时间戳的日文罗马音或逐词翻译）。
        case timed([LyricWord])
    }

    public var language: String
    public var content: Content

    /// 完整文本：`.plain` 直接返回原串，`.timed` 由 `words` 拼接派生。
    public var text: String {
        switch content {
        case .plain(let value): value
        case .timed(let words): words.map(\.text).joined()
        }
    }

    /// 逐词列表：`.timed` 返回词数组，`.plain` 返回空数组。
    public var words: [LyricWord] {
        switch content {
        case .plain: []
        case .timed(let words): words
        }
    }

    public var isWordTimed: Bool {
        if case .timed(let words) = content { return !words.isEmpty }
        return false
    }

    /// 整行便利构造器（最常用）。
    public init(language: String = "", text: String) {
        self.language = language
        self.content = .plain(text)
    }

    /// 逐词计时构造器。
    public init(language: String = "", words: [LyricWord]) {
        self.language = language
        self.content = .timed(words)
    }
}
```

### 6.2 对唱、伴唱与多声部调查结论

经实查以下真实样本与生态规范：
- 仓库全部 15 份 TTML Fixtures（含 `complex.ttml`、`chorus-background.ttml`、`duet-ruby.ttml`、`background.ttml`）：每个 `<p>` 最多 1 个 `x-bg` 伴唱；
- AMLL 上游 `packages/core/src/interfaces.ts`：明文规定每个非背景主行下方最多 1 个 `isBG` 伴唱行；
- MeloX `MelismaDocument.swift`：每行仅含单个可选 `backgroundVocal`；
- YRC / QRC / LYS / LYL / LQE：结构上均为行级单伴唱或括号行内单伴唱。

**结论**：保持 **`LyricGroup(main: LyricLine, background: LyricLine? = nil)`** 的简洁设计，不引入 `backgrounds: [LyricLine]` 带来的排版与展开动画复杂度。当极少数非标准 TTML 在单个 `<p>` 内出现 ≥ 2 个 `x-bg` 时，首个挂入 `LyricGroup.background`，其余提升为紧随其后的独立 `LyricGroup` 并写入一条 `.warning` 级结构化诊断（`code: "ttml.extraBackgroundPromoted"`），保证零歌词文本丢失。

三项声部属性语义边界明确如下：
- `agent: String`：源文档声部标识符（如 `"v1"`、`"v2"`、`"group"`），仅表达演唱者身份，默认 `""`。
- `isDuet: Bool`：视觉分列侧（`false` 主导侧 / `true` 对唱副侧），由解析器按 `agent` 角色与交替规则推导，宿主也可手动设置。
- `isBackground: Bool`：是否伴唱人声（次级字号与折叠/展开表现）；`LyricGroup.background` 的 `isDuet` 默认跟随 `main.isDuet` 同侧对齐。

---

## 7. `MelismaModel` 完整公开类型清单

所有类型统一遵循 `Equatable, Hashable, Codable, Sendable`。

### 7.1 `RubySyllable`、`LyricWord`、`LyricLine`、`LyricGroup`、`LyricsTimingMode`

```swift
public struct RubySyllable: Equatable, Hashable, Codable, Sendable {
    public var text: String
    public var range: LyricRange
    public init(text: String, range: LyricRange)
}

public struct LyricWord: Equatable, Hashable, Codable, Sendable {
    public var sourceID: String?
    public var text: String
    public var range: LyricRange
    public var ruby: [RubySyllable]
    public var romanization: String
    public var isObscene: Bool
    public var emptyBeat: Int?

    public init(
        sourceID: String? = nil,
        text: String,
        range: LyricRange,
        ruby: [RubySyllable] = [],
        romanization: String = "",
        isObscene: Bool = false,
        emptyBeat: Int? = nil
    )
}

public struct LyricLine: Equatable, Hashable, Codable, Sendable {
    public var sourceID: String?
    public var range: LyricRange
    public var words: [LyricWord]
    public var translations: [LyricTextLayer]
    public var romanizations: [LyricTextLayer]
    public var isWordTimed: Bool
    public var isBackground: Bool
    public var isDuet: Bool
    public var agent: String
    public var language: String
    public var songPart: String?
    public var blockIndex: Int?

    public var text: String { words.map(\.text).joined() }
    public var hasEffectiveWordTiming: Bool { ... }

    /// 完整逐词构造器。
    public init(
        sourceID: String? = nil,
        range: LyricRange,
        words: [LyricWord],
        translations: [LyricTextLayer] = [],
        romanizations: [LyricTextLayer] = [],
        isWordTimed: Bool = false,
        isBackground: Bool = false,
        isDuet: Bool = false,
        agent: String = "",
        language: String = "",
        songPart: String? = nil,
        blockIndex: Int? = nil
    )

    /// 便利逐行构造器（自动构造单 span 词，`isWordTimed = false`）。
    public init(
        sourceID: String? = nil,
        range: LyricRange,
        text: String,
        translations: [LyricTextLayer] = [],
        romanizations: [LyricTextLayer] = [],
        isBackground: Bool = false,
        isDuet: Bool = false,
        agent: String = "",
        language: String = "",
        songPart: String? = nil,
        blockIndex: Int? = nil
    )
}

public struct LyricGroup: Equatable, Hashable, Codable, Sendable {
    public var main: LyricLine
    public var background: LyricLine?
    public var sourceID: String? { main.sourceID }
    public init(main: LyricLine, background: LyricLine? = nil)
}

public enum LyricsTimingMode: String, CaseIterable, Hashable, Codable, Sendable {
    case word = "Word"
    case line = "Line"
}
```

### 7.2 `LyricsDiagnostic`（轻量结构化解析诊断）

取代 0.5 版本的 `[String]`，便于程序化过滤与 Playground 分级展示：

```swift
public struct LyricsDiagnostic: Equatable, Hashable, Codable, Sendable {
    public enum Severity: String, CaseIterable, Hashable, Codable, Sendable {
        case info
        case warning
    }

    public var severity: Severity
    /// 稳定机器可读诊断码（如 `"ttml.extraBackgroundPromoted"`、`"ttml.unsupportedStyleIgnored"`）。
    public var code: String
    public var message: String
    /// 若可定位到具体行分组，提供对应索引。
    public var groupIndex: Int?

    public init(
        severity: Severity,
        code: String,
        message: String,
        groupIndex: Int? = nil
    )
}
```

### 7.3 `LyricsDocument`

```swift
public struct LyricsDocument: Equatable, Hashable, Codable, Sendable {
    public var groups: [LyricGroup]
    /// 显式文档标题（未提供时为 `nil`，绝不填充 `"TTML Lyrics"` 等占位标题）。
    public var title: String?
    /// 真实媒体总时长（秒）；源文件未声明时为 `nil`，可由宿主在播放层动态补充。
    public var mediaDuration: Double?
    /// 源文档显式声明的计时模式；未声明时为 `nil`。
    public var declaredTimingMode: LyricsTimingMode?
    /// 完整保留的源元数据（标准化键 + 全部未知扩展键）。
    public var metadata: [String: [String]]
    public var diagnostics: [LyricsDiagnostic]

    public init(
        groups: [LyricGroup],
        title: String? = nil,
        mediaDuration: Double? = nil,
        declaredTimingMode: LyricsTimingMode? = nil,
        metadata: [String: [String]] = [:],
        diagnostics: [LyricsDiagnostic] = []
    )

    public var isEmpty: Bool { groups.isEmpty }
    public var effectiveTimingMode: LyricsTimingMode { isWordTimed ? .word : .line }
    public var isWordTimed: Bool {
        groups.contains {
            $0.main.hasEffectiveWordTiming || $0.background?.hasEffectiveWordTiming == true
        }
    }
    public var hasDuet: Bool { groups.contains { $0.main.isDuet } }

    /// 文档中所有有效行与词的最大已知有限时间点（取 `end ?? start`）；空或全非法返回 `nil`。
    public var lastKnownLyricTime: Double? { ... }

    /// 仅当最后有效声部（含主行、对唱、伴唱）全部具备合法闭合结束时间时返回其最大结束时间；
    /// 若尾部存在未闭合行（`isOpen`）或文档无有效歌词，返回 `nil`。
    public var reliableLyricEndTime: Double? { ... }

    /// 统一解析标题：显式 `title` 优先；若为 `nil` 或纯空白，回退至 `metadata[LyricsMetadataKey.title]` 首项，再回退至 `metadata["musicName"]` 首项。
    public var resolvedTitle: String? { ... }
}
```

> **高频性能红线**：`LyricsDocument` 保留 `Hashable` / `Equatable` 供文档级缓存与单元测试使用，但**严禁在高频播放更新（如 60/120 Hz 帧循环或 SwiftUI `updateView` 每次时间同步）中对整份 `LyricsDocument` 做全量哈希或全量深度比较**。SwiftUI 与渲染器的文档变更检测详见 `Lyrics.md`（通过 `LyricsController` 或身份/引用快速路径隔离）。

---

## 8. 元数据映射、冲突处理与 `[offset:]` 契约

### 8.1 标准化键与未知键保留

```swift
public enum LyricsMetadataKey {
    public static let title = "title"
    public static let artist = "artist"
    public static let album = "album"
    public static let by = "by"
    public static let offset = "offset"
    public static let sourceFormat = "sourceFormat"
}
```

- **映射与保留规则**：
  - 源格式已知标准头标签同时映射到标准化键（如 LRC `[ti:]` → `title`、`[ar:]` → `artist`、`[al:]` → `album`、`[by:]` → `by`、`[offset:]` → `offset`；TTML `<ttm:title>` / `amll:meta key="musicName"` → `title` 并保留原 `musicName` 键）。
  - 所有未知元数据键（如 `ncmMusicId`、`qqMusicId`、`spotifyId`、`isrc`、`ttmlAuthorGithub`、自定义 `[tool:]` 等）**按原键名完整保留在 `metadata` 中**，不丢弃、不改写大小写。
- **`title` 冲突解决规则**：
  - `LyricsDocument.title` 是显式字段；当 `title` 非空且与 `metadata[LyricsMetadataKey.title]` 不同时，**以 `LyricsDocument.title` 为准**（通过 `resolvedTitle` 统一读取），同时保留 `metadata` 中的原始记录不覆盖，方便无损导出与审计。

### 8.2 `[offset:]` 方向、去重与与渲染偏移的区别

- **符号方向（行业 LRC 统一约定）**：`[offset:±ms]` 单位为毫秒整数。
  - **正值（如 `+500`）**：歌词整体**提前** 0.5 s 显示（每个有效时间戳执行 `max(0, t - 0.5)`）；
  - **负值（如 `-500`）**：歌词整体**延后** 0.5 s 显示（每个有效时间戳执行 `t + 0.5`）。
- **防重复应用**：Parser 解析阶段只把原始字符串写入 `metadata[LyricsMetadataKey.offset]`，绝不修改时间戳；`MelismaFormats` 的 Repair 阶段若开启 `applyOffsetMetadata`，在应用偏移后**移除已消费的 `offset` 键**并在 `LyricsRepairReport` 中记录实际应用的秒数，保证二次运行幂等。
- **与渲染时间补偿的边界**：
  - `[offset:]` 是**源歌词文档自带的静态对齐标签**，属于数据修复层；
  - `LyricsConfiguration.behavior.timing.trackOffset` / `visualAdvance` / `seekOffset` 是**播放器运行时的动态用户校正与视觉提前量**，属于渲染呈现层，两者正交、绝不互相覆盖。

---

## 9. `MelismaTTML` 内部共享解码器契约

`MelismaTTML` 作为全局唯一 TTML 解码实现（仅依赖 `Foundation` + `MelismaModel`）：

```swift
public enum TTMLTimingProfile: String, CaseIterable, Hashable, Codable, Sendable {
    /// AMLL 默认语义：所有 `begin` / `end` 均为媒体绝对时间。
    case amllAbsolute
    /// W3C TTML 标准父子相对时间（显式 opt-in）。
    case w3cRelative
}

public struct TTMLDecoderOptions: Equatable, Hashable, Sendable {
    public var profile: TTMLTimingProfile
    /// 允许的最大输入字节数（默认 10 MB），防止超大恶意文档耗尽内存。
    public var maximumInputBytes: Int
    /// 允许的最大 XML 嵌套深度（默认 64 层），防止深层嵌套栈/解析滥用。
    public var maximumElementDepth: Int

    public init(
        profile: TTMLTimingProfile = .amllAbsolute,
        maximumInputBytes: Int = 10 * 1024 * 1024,
        maximumElementDepth: Int = 64
    )
}

public enum TTMLDecodingError: Error, LocalizedError, Equatable, Sendable {
    case inputTooLarge(byteCount: Int, limit: Int)
    case nestingTooDeep(limit: Int)
    case externalEntitiesDisallowed
    case invalidXML(String)
    case unexpectedRoot(String)
    case missingBody
    case invalidTiming(String)

    public var errorDescription: String? { ... }
}

public struct TTMLDecoder: Sendable {
    public let options: TTMLDecoderOptions

    public init(options: TTMLDecoderOptions = TTMLDecoderOptions())
    public init(profile: TTMLTimingProfile)

    public func decode(_ data: Data) throws -> LyricsDocument
    public func decode(_ string: String) throws -> LyricsDocument
    public func decodeAsync(_ data: Data) async throws -> LyricsDocument
}
```

### 9.1 异步解码、取消与安全契约

- **执行线程与取消**：`decodeAsync(_:)` 在非主线程协作任务中执行 XML 解析；在 `XMLParserDelegate` 节点回调与文档构建循环中定期检查 `Task.isCancelled`，一旦取消立即调用 `parser.abortParsing()` 并抛出 `CancellationError`（不包装为 `TTMLDecodingError`），确保快速切歌时旧任务及时终止、不占用后台 CPU。
- **安全边界**：
  - 入口先校验 `data.count <= options.maximumInputBytes`，超限直接抛 `.inputTooLarge`；
  - `parser.shouldResolveExternalEntities = false`，遇到 `DOCTYPE` 或外部实体声明立即中止并抛 `.externalEntitiesDisallowed`；
  - 解析器维护当前嵌套深度，超过 `options.maximumElementDepth` 立即中止并抛 `.nestingTooDeep`。
- **TTML `mediaDuration` 推导**：仅当 `<body dur="...">` 或 `<body end="...">` 提供了明确的有限媒体结束时间时写入 `LyricsDocument.mediaDuration`；否则保持 `mediaDuration = nil`（不把最后一句歌词结束时间伪装成 `mediaDuration`）。
- **兼容性策略**：对所有正常受支持的 AMLL / Apple Music / W3C 相对时间 TTML 文档保持完全兼容；允许在有充分单元测试依据的前提下，对 0.5 时代存在的解析边界错误与安全隐患进行修复与加固。

---

## 10. 与 `0.5.x` 的模型变更对照表

| 0.5.x | 1.0.0 | 说明 |
|---|---|---|
| `LyricRange.end: Double` | `LyricRange.end: Double?` | 精确区分未闭合（`nil`）、显式零时长（`== start`）与倒挂非法（`< start`） |
| `LyricsDocument.duration: Double` | `mediaDuration: Double?` + `lastKnownLyricTime: Double?` + `reliableLyricEndTime: Double?` | 区分真实媒体时长与歌词时间，奠定长尾奏隐藏基础 |
| `LyricLine.id: String` / `LyricWord.id: String` | `sourceID: String? = nil` + 渲染器内部稳定运行时 ID | 区分源文件 ID 与运行时唯一身份 |
| `TTMLTimingMode` / `LyricsDocument.timingMode` | `LyricsTimingMode` / `declaredTimingMode: LyricsTimingMode?` + `effectiveTimingMode` | 去 TTML 耦合，支持单文档逐行/逐字混排 |
| `LyricTextLayer(language:text:words:)` | `LyricTextLayer.Content`（`.plain` / `.timed`）单一事实源 + 便利构造器 | 根除 `text` 与 `words` 不一致 |
| `LyricWord.obscene` | `LyricWord.isObscene` | 对齐 Swift 布尔命名规范 |
| `LyricsDocument.title: String`（默认 `"TTML Lyrics"`） | `title: String? = nil` + `resolvedTitle: String?` | 去除硬编码占位标题 |
| `LyricsDocument.diagnostics: [String]` | `diagnostics: [LyricsDiagnostic]` | 结构化严重度、诊断码与行定位 |
| `LyricsError.invalidTTML(String)` | `TTMLDecodingError`（含安全与语法细分类别） | 更清晰的错误处理与安全边界 |

---

## 11. 验证与静态门禁

- **`MelismaModelTests`**：
  - `LyricRange` 三态全覆盖（未闭合、显式零时长、正常闭合、负值、`NaN`、`Infinity`、`end < start`）；
  - `mediaDuration` / `lastKnownLyricTime` / `reliableLyricEndTime`（含末行含更晚伴唱、末行未闭合、空文档）；
  - `LyricTextLayer` `.plain` 与 `.timed` 一致性、`Codable` / `Hashable` 往返；
  - `LyricLine` 便利构造器与 `hasEffectiveWordTiming` 单 span 判定；
  - `resolvedTitle` 与元数据冲突优先级。
- **`MelismaTTMLTests`**：
  - 迁移并扩展现有 `DecoderTests` 与 `DecoderRobustnessTests`；
  - 新增安全边界用例（超大小输入、超深嵌套、`DOCTYPE`/XXE、`NaN`/倒挂时间）；
  - 新增 `decodeAsync` 取消响应测试与 `<body dur>` → `mediaDuration` 推导测试。
- **跨模块导出测试**：验证仅 `MelismaKit`、仅 `MelismaFormats`、两者同时、三者同时在 Swift 5 / Swift 6 下零警告编译通过。
- **静态检查**：校验 `Sources/MelismaModel/` 与 `Sources/MelismaTTML/` 仅含 `import Foundation`，且全局仅存在唯一 `TTMLDecoder` 实现。
