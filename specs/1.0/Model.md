# MelismaKit 1.0 Model Specification (`MelismaModel` & `MelismaTTML`)

> 状态：Draft（待审阅，基于已定稿的 `MASTER.md` 编写）  
> 上层基准：`specs/1.0/MASTER.md`  
> 适用范围：共享纯 `Foundation` 数据模型 `MelismaModel`、跨模块导出机制、媒体时间与未闭合行语义、元数据约定，以及内部共享 `MelismaTTML` 解码器边界。

---

## 1. 模块定位与依赖边界

本 Spec 定义整个 MelismaKit 1.0 歌词生态最底层的两个纯 `Foundation` target，是 `MelismaKit`（歌词渲染）与 `MelismaFormats`（多格式解析/修复/清洗/导出）共同遵守的**单一事实源（SSOT）**：

| Target | 是否为公开 Product | 依赖 | 职责 |
|---|---|---|---|
| `MelismaModel` | **是**（`.library(name: "MelismaModel", targets: ["MelismaModel"])`） | 仅 `Foundation` | 100% 格式无关的歌词值模型、时间范围、元数据键常量与基础计算属性 |
| `MelismaTTML` | **否**（内部共享 target） | 仅 `Foundation`、`MelismaModel` | 全局唯一的 TTML 解码实现（`TTMLDecoder`、`TTMLTimingProfile`、`TTMLDecodingError`），由 `MelismaKit` 与 `MelismaFormats` 共同复用并透出 |

硬边界约束：
- `MelismaModel` 内**不得出现任何 UI 框架 `import`**（AppKit / UIKit / SwiftUI / CoreText / QuartzCore），也不得出现任何 `TTML` / `LRC` / `YRC` / 宿主专属命名。
- `MelismaTTML` 仅承载 TTML XML 解码逻辑，**不承载** TTML 导出器（导出器归属 `MelismaFormats`），全局严禁维护第二份 TTML 解码器。
- `MelismaBackground` 与 `MelismaControls` **不依赖** `MelismaModel` 或 `MelismaTTML`。

---

## 2. 跨模块导出机制（正式 Swift 语法，零 `@_exported`）

依据 `MASTER.md` 2.2 节与 Swift 6.4.2 原型验证结论：

- 严禁使用 `@_exported import`。
- `MelismaKit` 与 `MelismaFormats` 各自维护一份 `ModelExports.swift`，使用正式的 `public import` + 显式 `public typealias` 导出全部共享公开符号：

```swift
// Sources/MelismaKit/ModelExports.swift
// Sources/MelismaFormats/ModelExports.swift（两份清单保持严格一致）

public import MelismaModel
public import MelismaTTML

public typealias LyricRange = MelismaModel.LyricRange
public typealias RubySyllable = MelismaModel.RubySyllable
public typealias LyricWord = MelismaModel.LyricWord
public typealias LyricTextLayer = MelismaModel.LyricTextLayer
public typealias LyricLine = MelismaModel.LyricLine
public typealias LyricGroup = MelismaModel.LyricGroup
public typealias LyricsTimingMode = MelismaModel.LyricsTimingMode
public typealias LyricsDocument = MelismaModel.LyricsDocument
public typealias LyricsMetadataKey = MelismaModel.LyricsMetadataKey

public typealias TTMLTimingProfile = MelismaTTML.TTMLTimingProfile
public typealias TTMLDecodingError = MelismaTTML.TTMLDecodingError
public typealias TTMLDecoder = MelismaTTML.TTMLDecoder
```

导出契约保证：
1. 仅 `import MelismaKit` 的宿主可直接构造 `LyricsDocument` 并调用 `TTMLDecoder`；
2. 仅 `import MelismaFormats` 的宿主可直接解析、编辑并导出 `LyricsDocument`；
3. 同时 `import MelismaKit` + `import MelismaFormats`（或再加 `import MelismaModel`）时，所有类型严格同一、无二义性、支持 `extension` 与枚举点语法；
4. 仅需纯数据结构的工具/CLI 可直接只引入 `MelismaModel`。

---

## 3. 时间语义与三层数据不变量

### 3.1 统一时间单位与区间语义

- **所有时间值均为媒体域秒（`Double`）**，合法值须满足 `isFinite && >= 0`。
- `LyricRange` 采用左闭右开语义 `[start, end)`：
  - `contains(_ time: Double)` 等价于 `start <= time && time < end`；
  - `duration` 为 `max(0, end - start)`；
  - 毫秒级源格式（LRC / YRC / QRC / LYS 等）统一按 `Double(ms) / 1000.0` 转换，IEEE 754 `Double` 精度远高于亚毫秒需求，避免多套整型/浮点时间单位并存。

### 3.2 未闭合原始行约定（`isOpen`）

不同歌词格式对行结束时间的表达存在本质差异：TTML / YRC / QRC 具备显式结束时间，而普通 LRC 往往只有行起始标签（如 `[00:12.00]歌词` 紧跟 `[00:40.00]下句`）。为保证 `MelismaFormats` 的保真解析与后续修复/渲染衔接清晰，约定如下：

- **`LyricRange.isOpen`**：定义为 `end <= start`（即 `duration == 0` 且 `start.isFinite`）。
- **解析阶段（`MelismaFormats` Parsers）**：
  - 源文件给出了显式结束时间（包括 TTML/YRC/QRC 的 `end`/`dur`、LRC 尾标签 `[00:12.00]词[00:15.00]` 或紧跟空时间戳 `[00:15.00]`）→ 直接写入真实 `LyricRange(start, end)`（`end > start`）。
  - 源文件未给出结束时间（无尾标签、无紧邻空时间戳的普通 LRC 行）→ 忠实记录 `LyricRange(start, start)`（`isOpen == true`），不捏造结束时间。
- **修复与清洗阶段（`MelismaFormats` Repair / Clean）**：
  - Repair 阶段识别 `isOpen == true` 的行，按下一行起始时间（或文档总时长）补齐结束时间；
  - Clean 阶段的长间奏估算截断**仅作用于未闭合行**，不误伤作者显式闭合的行。
- **渲染阶段（`MelismaKit`）**：
  - 渲染器永远不得反向修改调用方传入的 `LyricsDocument`。
  - 若调用方跳过 Repair 直接把含 `isOpen` 行的原始文档交给 `LyricsView`，渲染器在内部构建呈现时间线（`TimingPolicy`）时，仅在内部副本上将其结束时间临时推演至下一行开始，确保页面不会空白。

### 3.3 不可变源数据原则

- `LyricsDocument` 一经传入渲染器，渲染器内部的提前量（lead-in）、歌曲偏移（track offset）、短间隙桥接（short-gap bridge）与间奏槽位计算全部只在渲染器内部派生状态中运行。
- 点击跳转回传的时间始终以 `LyricsDocument` 源时间为基准计算。

---

## 4. `MelismaModel` 公开类型精确定义

所有模型类型统一遵循 `Equatable, Hashable, Codable, Sendable`，全部采用值类型设计，并补齐面向手动构造与非 TTML 宿主的默认参数。

### 4.1 `LyricRange`

```swift
public struct LyricRange: Equatable, Hashable, Codable, Sendable {
    public var start: Double
    public var end: Double

    public init(start: Double, end: Double)
    public init(_ start: Double, _ end: Double)

    /// 持续时长（秒），非负。
    public var duration: Double { max(0, end - start) }

    /// 是否为未闭合区间（`end <= start`），常用于表示原始 LRC 中未标注结束时间的行。
    public var isOpen: Bool { start.isFinite && end.isFinite && end <= start }

    /// 左闭右开包含判定：`start <= time && time < end`。
    public func contains(_ time: Double) -> Bool { start <= time && time < end }
}
```

### 4.2 `RubySyllable`

```swift
public struct RubySyllable: Equatable, Hashable, Codable, Sendable {
    public var text: String
    public var range: LyricRange

    public init(text: String, range: LyricRange)
}
```

### 4.3 `LyricWord`

```swift
public struct LyricWord: Equatable, Hashable, Codable, Sendable {
    public var id: String
    public var text: String
    public var range: LyricRange
    public var ruby: [RubySyllable]
    public var romanization: String
    public var isObscene: Bool
    public var emptyBeat: Int?

    public init(
        id: String = "",
        text: String,
        range: LyricRange,
        ruby: [RubySyllable] = [],
        romanization: String = "",
        isObscene: Bool = false,
        emptyBeat: Int? = nil
    )
}
```

### 4.4 `LyricTextLayer`

用于承载多语种翻译或罗马音副行（可同时支持整行文本与逐词时间音节）：

```swift
public struct LyricTextLayer: Equatable, Hashable, Codable, Sendable {
    public var language: String
    public var text: String
    public var words: [LyricWord]

    public init(
        language: String = "",
        text: String,
        words: [LyricWord] = []
    )
}
```

### 4.5 `LyricLine`

```swift
public struct LyricLine: Equatable, Hashable, Codable, Sendable {
    public var id: String
    public var range: LyricRange
    public var words: [LyricWord]
    public var translations: [LyricTextLayer]
    public var romanizations: [LyricTextLayer]
    public var isWordTimed: Bool
    public var isBackground: Bool
    public var isDuet: Bool
    public var agent: String
    public var language: String
    /// 可选歌曲段落标识（如 TTML `itunes:song-part`：Verse / Chorus）。
    public var songPart: String?
    /// 源文档顺序段落索引，用于区分同名重复段落。
    public var blockIndex: Int?

    /// 拼接全部词文本得到的完整行文本。
    public var text: String { words.map(\.text).joined() }

    /// 是否具备有效的独立逐字时间（至少 2 个非空白词存在 > 1 ms 时间差）。
    /// 将整行包在单个 timed span 中的转换产物返回 `false`，避免误入逐字卡拉 OK 路径。
    public var hasEffectiveWordTiming: Bool { ... }

    /// 完整逐词构造器。
    public init(
        id: String = "",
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

    /// 便利逐行构造器：直接用整行文本构造单 span 逐行歌词（`isWordTimed = false`）。
    public init(
        id: String = "",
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
```

### 4.6 `LyricGroup`

```swift
public struct LyricGroup: Equatable, Hashable, Codable, Sendable {
    public var main: LyricLine
    public var background: LyricLine?

    public var id: String { main.id }

    public init(main: LyricLine, background: LyricLine? = nil)
}
```

> 说明：`id` 允许为空字符串（便于快速手建），因此不强制让 `LyricGroup` 遵循 `Identifiable`，避免在 SwiftUI `ForEach` 中因空 `id` 造成身份冲突。

### 4.7 `LyricsTimingMode`

取代 0.5 版本的 `TTMLTimingMode`，解除对 TTML 命名的耦合：

```swift
public enum LyricsTimingMode: String, CaseIterable, Hashable, Codable, Sendable {
    case word = "Word"
    case line = "Line"
}
```

### 4.8 `LyricsDocument`

```swift
public struct LyricsDocument: Equatable, Hashable, Codable, Sendable {
    public var groups: [LyricGroup]
    public var title: String
    public var duration: Double
    public var timingMode: LyricsTimingMode
    public var metadata: [String: [String]]
    public var diagnostics: [String]

    /// 当 `duration` 为 `nil` 时自动取全部行中的最大有限结束时间（空文档为 `0`）。
    /// 当 `timingMode` 为 `nil` 时自动按是否存在有效逐字时间推导 `.word` 或 `.line`。
    public init(
        groups: [LyricGroup],
        title: String = "",
        duration: Double? = nil,
        timingMode: LyricsTimingMode? = nil,
        metadata: [String: [String]] = [:],
        diagnostics: [String] = []
    )

    public var isEmpty: Bool { groups.isEmpty }
    public var isWordTimed: Bool { ... }
    public var hasDuet: Bool { groups.contains { $0.main.isDuet } }
}
```

### 4.9 与 `0.5.x` 的差异清单（供 `MIGRATION.md` 使用）

| 0.5.x 符号 | 1.0.0 符号 | 变更原因 |
|---|---|---|
| `TTMLTimingMode` | `LyricsTimingMode` | 模型层通用化，不绑定 TTML |
| `LyricWord.obscene` | `LyricWord.isObscene` | 对齐 Swift API Guidelines 布尔命名 |
| `LyricWord.init(id:...)` / `LyricLine.init(id:...)` | `id: String = ""`，新增 `LyricLine(range:text:)` 便利构造器 | 降低非 TTML 与手建文档的样板代码 |
| `LyricsDocument.init(groups:title:duration:diagnostics:...)` | `title` / `duration` / `timingMode` / `metadata` / `diagnostics` 全部支持默认值与自动推导 | `LyricsDocument(groups: [...])` 一行即可构造 |
| 模型缺少 `Hashable` | 全部核心模型补齐 `Hashable` | 方便缓存键、集合去重与 SwiftUI 状态比较 |

---

## 5. 元数据与诊断约定

### 5.1 `metadata: [String: [String]]`

- 保留 `[String: [String]]` 多值字典结构：可无损保留 AMLL `amll:meta`（同名多键如多个 `artists`、平台 ID `ncmMusicId` / `qqMusicId` / `spotifyId` 等）、LRC 标签（`[ti:]`、`[ar:]`、`[al:]`、`[by:]`、`[offset:]`）以及任意未知扩展键。
- 提供轻量标准化键常量命名空间 `LyricsMetadataKey`，避免字符串硬编码拼错：

```swift
public enum LyricsMetadataKey {
    public static let title = "title"
    public static let artist = "artist"
    public static let album = "album"
    public static let by = "by"
    /// 源格式声明的时间偏移（原始文本，通常为毫秒整数，如 "-200"）。
    /// Parser 只记录不应用，是否生效由 `MelismaFormats` Repair 选项决定。
    public static let offset = "offset"
    public static let sourceFormat = "sourceFormat"
}
```

### 5.2 诊断边界

- `LyricsDocument.diagnostics: [String]` 仅记录**文档解析或构造期产生的轻量非致命提示**（例如某个属性被跳过或回退）。
- 格式清洗、修复与有损导出产生的结构化报告（如去除了哪些制作人行、是否为纯音乐占位、导出 LRC 丢失了哪些逐字/伴唱/Ruby 信息）归属 `MelismaFormats` 的专用报告类型，不塞入 `LyricsDocument`。

---

## 6. `MelismaTTML` 内部共享模块契约

`MelismaTTML` 承载全局唯一的 TTML 解码器（从原 `Sources/MelismaKit/TTMLDecoder.swift` 迁移整理），只依赖 `Foundation` 与 `MelismaModel`：

```swift
public enum TTMLTimingProfile: String, CaseIterable, Hashable, Codable, Sendable {
    /// AMLL 默认语义：所有 `begin` / `end` 均为媒体绝对时间。
    case amllAbsolute
    /// W3C TTML 标准父子相对时间（显式选择）。
    case w3cRelative
}

public enum TTMLDecodingError: Error, LocalizedError, Equatable, Sendable {
    case invalidXML(String)
    case unexpectedRoot(String)
    case externalEntitiesDisallowed
    case invalidTiming(String)
    case missingBody

    public var errorDescription: String? { ... }
}

public struct TTMLDecoder: Sendable {
    public let profile: TTMLTimingProfile

    public init(profile: TTMLTimingProfile = .amllAbsolute)

    public func decode(_ data: Data) throws -> LyricsDocument
    public func decode(_ string: String) throws -> LyricsDocument
    public func decodeAsync(_ data: Data) async throws -> LyricsDocument
}
```

核心行为契约：
- 安全边界：禁用外部实体解析，拒绝包含 `DOCTYPE` 的文档，防范 XXE / 实体膨胀。
- 命名空间兼容：支持标准 W3C TTML、iTunes 扩展、`music.apple.com/lyric-ttml-internal` 与 AMLL 命名空间；`.amllAbsolute` 模式下兼容无命名空间遗留 `<tt>` 根。
- 与 0.5 `TTMLDecoder` 行为 100% 保持一致：完整保留逐字 `span`、行级计时、对唱声部、伴唱、日文 Ruby、翻译、罗马音、`<br>` 换行、`itunes:song-part`、`blockIndex` 与 `amll:meta` 元数据；原有 `DecoderTests` 与 `DecoderRobustnessTests` 全部迁移并保持全绿。

---

## 7. 给下游并行模块 Spec 的对齐要求

本 Spec 审定后，下游各模块须严格遵守以下契约：

- **`Lyrics.md`（`MelismaKit`）**：
  - 通过 `ModelExports.swift` 透出全部 `MelismaModel` 与 `MelismaTTML` 类型；
  - `LyricsView.load(ttml:)` 与 `LyricsDocument` 输入复用 `MelismaTTML.TTMLDecoder`，不得自建第二套解析器；
  - 内部 `TimingPolicy` 需只读兼容 `LyricRange.isOpen` 行。
- **`Formats.md`（`MelismaFormats`）**：
  - 所有 8 种格式 Parser 直接产出 `MelismaModel.LyricsDocument`，不再定义私有中间歌词模型；
  - TTML 解析直接调用 `MelismaTTML.TTMLDecoder`，TTML 导出由 `MelismaFormats` 独占实现；
  - LRC 解析遵守第 3.2 节 `isOpen` 约定与第 5.1 节 `LyricsMetadataKey.offset` 约定。
- **`Controls.md`（`MelismaControls`）**：
  - 保持与 `MelismaModel` / `MelismaTTML` **零依赖**。

---

## 8. 单元测试与静态门禁

- **`MelismaModelTests`**：覆盖 `LyricRange`（含 `isOpen` / `contains` / 负值与非法浮点）、`LyricLine.hasEffectiveWordTiming`、便利构造器自动推导 `duration` 与 `timingMode`、`Codable` / `Hashable` 往返。
- **`MelismaTTMLTests`**：完整承接原 `DecoderTests` 与 `DecoderRobustnessTests`，补充 `decode(_ string:)` 与结构化 `TTMLDecodingError` 用例。
- **跨模块导出测试**：独立验证只引 `MelismaKit`、只引 `MelismaFormats`、同时引两者及同时引三者在 Swift 5 / Swift 6 模式下零警告编译通过且类型严格同一。
- **静态检查**：CI 脚本校验 `Sources/MelismaModel/` 与 `Sources/MelismaTTML/` 仅含 `import Foundation`，且仓库内仅存在唯一一份 `TTMLDecoder` 定义。
