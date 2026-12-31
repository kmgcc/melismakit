[简体中文](MODEL.md) | [English](en/MODEL.md)

# MelismaModel

`MelismaModel` 是格式无关的歌词核心数据模型模块，面向需要传递、缓存、索引或跨模块共享歌词数据的 Swift 工程。所有核心类型均为严格遵循 `Sendable`、`Codable`、`Equatable`、`Hashable` 的值类型，仅依赖 Foundation，不依赖 XML 解析器、UI 框架、Metal 或 AVFoundation。

## 何时单独链接 MelismaModel

`MelismaKit` 与 `MelismaFormats` 均已通过公开 `typealias` 重导出 `MelismaModel` 的全部类型。仅在以下场景需要单独依赖 `MelismaModel`：

- 曲库数据层、同步服务或 XPC/Widget 扩展仅需读写、缓存或传递 `LyricsDocument`，不涉及解析或渲染。
- 自定义歌词抓取器或私有格式解析器需要直接产出与 `MelismaKit`、`MelismaFormats` 兼容的文档结构。
- 多模块工程希望将领域模型与解析、渲染实现解耦，降低底层依赖的编译开销。

## 安装与导入

在 `Package.swift` 中仅声明对 `MelismaModel` 产物的依赖：

```swift
// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "LibraryModel",
    platforms: [.macOS(.v15), .iOS(.v18)],
    dependencies: [
        .package(url: "https://github.com/kmgcc/melismakit.git", from: "1.0.0"),
    ],
    targets: [
        .target(
            name: "LibraryModel",
            dependencies: [
                .product(name: "MelismaModel", package: "melismakit"),
            ]
        ),
    ]
)
```

导入模块：

```swift
import Foundation
import MelismaModel
```

## 数据模型层级

歌词文档按固定四层值类型树组织：

```text
LyricsDocument
 ├─ title / mediaDuration / declaredTimingMode / metadata / diagnostics
 └─ groups: [LyricGroup]
     ├─ main: LyricLine
     │   ├─ range: LyricRange
     │   ├─ words: [LyricWord]
     │   │   ├─ range: LyricRange
     │   │   └─ ruby: [RubySyllable]
     │   ├─ translations: [LyricTextLayer]   // .plain(String) 或 .timed([LyricWord])
     │   └─ romanizations: [LyricTextLayer]
     └─ background: LyricLine?               // 最多一条伴唱/和声行
```

### 手动构造 LyricsDocument

以下示例构造了一份包含逐字主唱、伴唱和声、日语注音与双语译文的文档：

```swift
import MelismaModel

let mainWords: [LyricWord] = [
    LyricWord(
        text: "星",
        range: LyricRange(12.0, 12.6),
        ruby: [RubySyllable(text: "ほし", range: LyricRange(12.0, 12.6))]
    ),
    LyricWord(text: "が", range: LyricRange(12.6, 12.9)),
    LyricWord(text: "降る", range: LyricRange(12.9, 13.8)),
]

let mainLine = LyricLine(
    range: LyricRange(12.0, 13.8),
    words: mainWords,
    translations: [LyricTextLayer(language: "zh-Hans", text: "繁星坠落")],
    romanizations: [LyricTextLayer(language: "ja-Latn", text: "hoshi ga furu")],
    isWordTimed: true,
    agent: "v1",
    language: "ja",
    songPart: "Verse",
    blockIndex: 1
)

let backgroundLine = LyricLine(
    range: LyricRange(13.2, 14.1),
    text: "la la",
    isBackground: true,
    agent: "v1",
    language: "en"
)

let document = LyricsDocument(
    groups: [LyricGroup(main: mainLine, background: backgroundLine)],
    title: "Starfall",
    mediaDuration: 215.0,
    declaredTimingMode: .word,
    metadata: [
        LyricsMetadataKey.title: ["Starfall"],
        LyricsMetadataKey.artist: ["Sample Artist"],
    ]
)
```

构造纯逐行歌词时，可使用 `LyricLine` 的文本便捷构造器 `LyricLine(range:text:...)`，它会自动将非空文本包装为单个 `LyricWord` 并将 `isWordTimed` 设为 `false`。

## 核心类型与属性参考

### `LyricsDocument`

整首曲目的格式无关歌词文档。

| 成员 | 类型 | 默认值 / 说明 |
|---|---|---|
| `groups` | `[LyricGroup]` | 必填；按显示顺序排列的歌词行组 |
| `title` | `String?` | `nil`；源文档或调用方显式提供的曲目标题 |
| `mediaDuration` | `Double?` | `nil`；已知的真实媒体时长（秒），未知时保持 `nil` |
| `declaredTimingMode` | `LyricsTimingMode?` | `nil`；源文档显式声明的计时模式（如 TTML `itunes:timing`） |
| `metadata` | `[String: [String]]` | `[:]`；保留的标准键与扩展元数据键值对 |
| `diagnostics` | `[LyricsDiagnostic]` | `[]`；解码或处理阶段产生的非致命结构化诊断 |
| `isEmpty`（计算） | `Bool` | `groups.isEmpty` |
| `isWordTimed`（计算） | `Bool` | 任意主行或背景行满足 `hasEffectiveWordTiming == true` 时返回 `true` |
| `effectiveTimingMode`（计算） | `LyricsTimingMode` | 依据实际有效逐字时间推导：`isWordTimed ? .word : .line` |
| `hasDuet`（计算） | `Bool` | 是否存在任意 `group.main.isDuet == true` |
| `resolvedTitle`（计算） | `String?` | 依次回退取非空白值：`title` -> `metadata["title"].first` -> `metadata["musicName"].first` |
| `lastKnownLyricTime`（计算） | `Double?` | 遍历所有主行、背景行及词的合法区间，取 `end ?? start` 的最大值 |
| `reliableLyricEndTime`（计算） | `Double?` | 最后一个可见人声行（含对唱与背景）的可靠作者标注结束时间，语义见下文专题 |

### `LyricGroup`

一条前景主唱行及其最多一条伴唱背景行。

| 成员 | 类型 | 默认值 / 说明 |
|---|---|---|
| `main` | `LyricLine` | 必填；前景歌词行 |
| `background` | `LyricLine?` | `nil`；可选的伴唱/和声行 |
| `sourceID`（计算） | `String?` | 转发 `main.sourceID` |

### `LyricLine`

单条人声歌词行（前景、对唱或背景人声）。

| 成员 | 类型 | 默认值 / 说明 |
|---|---|---|
| `sourceID` | `String?` | `nil`；源文档保留的标识符（如 `xml:id` 或 `itunes:key`），**不保证唯一或非空** |
| `range` | `LyricRange` | 必填；该行时间区间（秒） |
| `words` | `[LyricWord]` | 必填；组成该行的词/音节序列 |
| `translations` | `[LyricTextLayer]` | `[]`；翻译文本层，支持多语言 |
| `romanizations` | `[LyricTextLayer]` | `[]`；音译/罗马音文本层 |
| `isWordTimed` | `Bool` | `false`；源格式是否为该行声明了逐字时间 |
| `isBackground` | `Bool` | `false`；是否为背景伴唱行 |
| `isDuet` | `Bool` | `false`；是否为对唱第二声部（通常在 UI 中右对齐） |
| `agent` | `String` | `""`；演唱者代理标识（如 `"v1"`、`"v2"`） |
| `language` | `String` | `""`；BCP 47 语言标签（如 `"ja"`、`"en"`） |
| `songPart` | `String?` | `nil`；歌曲段落名（如 `"Verse"`、`"Chorus"`） |
| `blockIndex` | `Int?` | `nil`；源文档中的段落块序号，用于区分重复段落 |
| `isEndEstimated` | `Bool` | `false`；`range.end` 是否由修复/清洗推算而非原作者标注 |
| `text`（计算） | `String` | `words.map(\.text).joined()` |
| `hasReliableEnd`（计算） | `Bool` | `range.isClosed && !isEndEstimated` |
| `hasEffectiveWordTiming`（计算） | `Bool` | 至少包含 2 个非空白且时间合法的词，且其 `start` 或 `end` 差异大于 `0.001` 秒（1 ms） |

### `LyricWord` 与 `RubySyllable`

`LyricWord` 表示歌词行内带时间戳的词或音节片段，`RubySyllable` 表示附着在词上的注音音节（如日语假名）。

| 类型 | 成员 | 类型 | 默认值 / 说明 |
|---|---|---|---|
| `LyricWord` | `sourceID` | `String?` | `nil`；源文档词级标识符 |
| `LyricWord` | `text` | `String` | 必填；词文本（可包含末尾空格或换行符 `"\n"`） |
| `LyricWord` | `range` | `LyricRange` | 必填；词时间区间（秒） |
| `LyricWord` | `ruby` | `[RubySyllable]` | `[]`；词级注音音节列表 |
| `LyricWord` | `romanization` | `String` | `""`；单语词级罗马音字符串 |
| `LyricWord` | `isObscene` | `Bool` | `false`；源文档标注的敏感词标记（如 `amll:obscene="true"`） |
| `LyricWord` | `emptyBeat` | `Int?` | `nil`；空拍数提示（如 `amll:empty-beat`） |
| `RubySyllable` | `text` | `String` | 必填；注音文本 |
| `RubySyllable` | `range` | `LyricRange` | 必填；注音时间区间（秒） |

### `LyricRange`

媒体域时间区间，单位为秒（`Double`）。通过 `end: Double?` 显式区分四种状态，避免用 `0` 或哨兵值混淆“未提供结束时间”与“零时长”。

| 状态 | 判定条件 | 属性表现 |
|---|---|---|
| 开放区间（Open） | `start.isFinite && start >= 0 && end == nil` | `isOpen == true`，`isValid == true`，`isClosed == false`，`duration == nil` |
| 零时长区间（Zero-duration） | `isClosed && end == start` | `isClosed == true`，`isZeroDuration == true`，`duration == 0.0` |
| 闭合区间（Closed） | `start.isFinite && start >= 0 && end != nil && end!.isFinite && end! >= start` | `isClosed == true`，`isValid == true`，`duration == end! - start` |
| 非法区间（Malformed） | `start` 或 `end` 为 `NaN`/`±Infinity`，或 `start < 0`，或 `end < start` | `isMalformed == true`，`isValid == false`，`duration == nil` |

`LyricRange` 提供两个构造器：`LyricRange(start:end:)` 与无标签形式 `LyricRange(_:_:)`（`end` 默认 `nil`）。成员判断方法 `contains(_ time: Double) -> Bool` 使用左闭右开语义 `[start, end)`；开放区间、非法区间或非有限 `time` 均返回 `false`。

### `LyricTextLayer`

附加在 `LyricLine` 上的翻译或音译层，使用单一事实源枚举 `Content` 防止纯文本与逐字词数组失步。

| 成员 | 类型 | 说明 |
|---|---|---|
| `language` | `String` | 语言标签，默认 `""` |
| `content` | `LyricTextLayer.Content` | `.plain(String)` 或 `.timed([LyricWord])` |
| `text`（计算） | `String` | `.plain` 返回原字符串；`.timed` 返回 `words.map(\.text).joined()` |
| `words`（计算） | `[LyricWord]` | `.plain` 返回 `[]`；`.timed` 返回词数组 |
| `isWordTimed`（计算） | `Bool` | 仅在 `.timed(words)` 且 `!words.isEmpty` 时为 `true` |

提供三个构造器：`init(language:content:)`、`init(language:text:)`（生成 `.plain`）与 `init(language:words:)`（生成 `.timed`）。

### `LyricsTimingMode`、`LyricsDiagnostic` 与 `LyricsMetadataKey`

- **`LyricsTimingMode`**（`String`, `CaseIterable`, `Hashable`, `Codable`, `Sendable`）：
  - `.word`（rawValue `"Word"`）
  - `.line`（rawValue `"Line"`）
- **`LyricsDiagnostic`**（`Equatable`, `Hashable`, `Codable`, `Sendable`）：
  - `severity: LyricsDiagnostic.Severity`（`.info` 或 `.warning`）
  - `code: String`（稳定机器可读代码，例如 `"ttml.extraBackgroundPromoted"`）
  - `message: String`
  - `groupIndex: Int?`（默认 `nil`，关联的 `groups` 下标）
- **`LyricsMetadataKey`**（命名空间枚举，静态字符串常量）：
  - `title = "title"`、`artist = "artist"`、`album = "album"`、`by = "by"`、`offset = "offset"`（源文档声明的偏移量原始字符串，通常为带符号毫秒，正值使歌词提前）、`sourceFormat = "sourceFormat"`。

## 关键语义辨析

### `sourceID` 不能用作 SwiftUI 唯一标识

`LyricLine.sourceID`、`LyricWord.sourceID` 与 `LyricGroup.sourceID` 仅用于保留源文档的原始标识（如 TTML 的 `xml:id` 或 `itunes:key`），方便回写或诊断定位。它存在两种常见非唯一情况：

- LRC、YRC、QRC、LYS、LYL 等纯文本格式不含行 ID，解析后所有 `sourceID` 均为 `nil`。
- 合并或手工编辑过的 TTML 可能出现重复的 `itunes:key`。

在 SwiftUI `ForEach` 或 Diffable Data Source 中，使用 `groups.indices`（或组合键 `(documentVersion, groupIndex)`）作为唯一标识，不要使用 `group.sourceID ?? ""`。

### 时长、开放区间与可靠尾奏判定

以下五个属性共同刻画文档时间边界，各自职责明确，不可混用：

- **`mediaDuration`**：真实音频文件或 TTML `<body>` 声明的总时长。LRC 等格式不会提供该值，解析器保持其为 `nil`，不应把最后一行歌词时间塞进 `mediaDuration`。
- **`isOpen`**：行或词未提供结束时间（`end == nil`）。标准 LRC 解析后默认处于开放状态。
- **`isEndEstimated`**：当修复器闭合开放行，或清洗器在长间奏前截断逐行歌词时，会将该行标记为 `isEndEstimated = true`。此时 `range.isClosed` 为 `true`，但 `hasReliableEnd` 为 `false`。
- **`lastKnownLyricTime`**：文档内所有合法时间点的最大上界（对每个合法区间取 `end ?? start`）。可用于进度条上限或粗略范围估计，但不区分作者真实结束时间与估算值。
- **`reliableLyricEndTime`**：仅在确认“文档最后一条可见人声具有作者标注的真实结束时间”时返回该秒数。若文档无可见人声行，或者存在任意一条可见人声行（含对唱与背景）的锚点达到或超过当前最大可靠结束时间（容差 `0.001` 秒）且其自身为开放、非法或估算结束（`isEndEstimated == true`），`reliableLyricEndTime` 返回 `nil`。播放器应依据此属性判断是否允许展示长尾奏动画，避免在未闭合 LRC 末行后误触发尾奏指示器。

### `declaredTimingMode` 与 `effectiveTimingMode`

- `declaredTimingMode` 记录源文档显式声明的模式（例如 TTML 根节点上的 `itunes:timing="Word"`），未声明时为 `nil`。部分源文档虽声明为 `"Word"`，但实际所有词共享同一时间区间。
- `effectiveTimingMode` 忽略声明，直接检查每条主行与背景行的 `hasEffectiveWordTiming`（是否至少有 2 个非空白可见词的起止时间差大于 1 ms）。
- UI 渲染分支（是否启用逐字扫光高亮）应以 `document.effectiveTimingMode` 和单行的 `line.hasEffectiveWordTiming` 为准，而非仅凭 `declaredTimingMode`。

## Codable 持久化与缓存版本化

`LyricsDocument` 及其所有子类型均由编译器合成标准 `Codable` 实现，可直接通过 `JSONEncoder` / `JSONDecoder` 读写。在曲库持久化中建议遵循以下实践：

1. **原始歌词文本作为唯一长期数据源**：磁盘或数据库长期保存原始 `.ttml` / `.lrc` / `.yrc` 原文（连同副轨原文）。不要把 `LyricsDocument` JSON 当作唯一不可逆存档，否则修复规则或清洗策略升级后无法重跑管线。
2. **缓存 JSON 必须显式加版本号与配置指纹**：将 `LyricsDocument` 包装在带 `schemaVersion` 与管线参数哈希的信封结构中。读取时版本号或参数不匹配即视为缓存未命中并重新解析。
3. **只序列化静态文档，不序列化运行时帧快照**：`MelismaModel` 的 `LyricsDocument` 描述静态时间轴，可以缓存；而播放器运行时的帧状态（如 `MelismaKit` 中的 `LyricsFrame`）与当前播放时钟、物理弹簧状态及布局视口绑定，属于瞬时内存快照，不应落盘。

```swift
import Foundation
import MelismaModel

struct CachedLyricsEnvelope: Codable, Sendable {
    static let currentSchemaVersion = 1

    var schemaVersion: Int
    var pipelineSignature: String
    var document: LyricsDocument
}

func saveLyricsCache(_ document: LyricsDocument, signature: String, to url: URL) throws {
    let envelope = CachedLyricsEnvelope(
        schemaVersion: CachedLyricsEnvelope.currentSchemaVersion,
        pipelineSignature: signature,
        document: document
    )
    let data = try JSONEncoder().encode(envelope)
    try data.write(to: url, options: .atomic)
}

func loadLyricsCache(from url: URL, expectedSignature: String) -> LyricsDocument? {
    guard let data = try? Data(contentsOf: url),
          let envelope = try? JSONDecoder().decode(CachedLyricsEnvelope.self, from: data),
          envelope.schemaVersion == CachedLyricsEnvelope.currentSchemaVersion,
          envelope.pipelineSignature == expectedSignature else {
        return nil
    }
    return envelope.document
}
```

## 常见误区与排查

### `JSONEncoder().encode(document)` 抛出无效浮点错误

`LyricRange` 允许在内存中暂时承载非法时间（`NaN` 或 `±Infinity`，对应 `isMalformed == true`），而 Foundation 的 `JSONEncoder` 默认拒绝序列化非有限浮点数。持久化前应先经过修复阶段清理时间边界（`sanitizeTimingBounds`），或手动校验所有区间满足 `range.isValid`。

### `LyricRange.contains(_:)` 对开放行始终返回 `false`

`LyricRange.contains(_:)` 仅对合法闭合区间 `[start, end)` 返回 `true`；若 `end == nil`（`isOpen == true`）或 `end == start`（`isZeroDuration == true`），该方法固定返回 `false`。匹配开放 LRC 行时，应先闭合行区间或按下一行起点计算生效窗口。

### `document.isWordTimed` 为 `false`，但行上设置了 `isWordTimed = true`

`LyricsDocument.isWordTimed` 检查的是 `hasEffectiveWordTiming`，而非 `LyricLine.isWordTimed` 布尔标志。如果手动构造的 `LyricLine` 只有 1 个 `LyricWord`，或所有词的 `start` 与 `end` 差值都在 1 ms 以内，`hasEffectiveWordTiming` 返回 `false`，文档的 `effectiveTimingMode` 会降级为 `.line`。

### `reliableLyricEndTime` 返回 `nil` 导致尾奏逻辑不触发

检查最后一条可见人声行的 `range.end` 与 `isEndEstimated`。只要最后一条可见行处于开放状态（`end == nil`）或由修复/清洗补全结束时间（`isEndEstimated == true`），`reliableLyricEndTime` 都会返回 `nil`。这是刻意设计，用于防止对无作者结束时间的 LRC 误判长尾奏；如需强制计算最后时间戳，请改读 `lastKnownLyricTime`。
