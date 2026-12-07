# MelismaKit 1.0 Formats Specification (`MelismaFormats`)

> 状态：Draft（待审阅，基于已定稿的 `MASTER.md` 与 `Model.md` 编写）  
> 上层基准：`specs/1.0/MASTER.md`、`specs/1.0/Model.md`  
> 适用范围：多格式歌词自动识别、字节解码、8 种格式原生解析、四层可组合处理管线（Parsers → Repair → Clean/Infer → Merge & Export）、有损转换诊断报告、零 XML 往返集成、存量代码迁移审查及单元测试矩阵。

---

## 1. 模块定位、依赖与导出边界

`MelismaFormats` 是 MelismaKit 1.0 面向所有 Apple 平台（macOS 15+ / iOS 18+ / iPadOS 18+）的**纯 `Foundation` 多格式歌词处理库**，服务播放器、歌词编辑器、导入工具与命令行批处理程序。

### 1.1 依赖边界（硬约束）

| 维度 | 约束 |
|---|---|
| 公开 Product | `.library(name: "MelismaFormats", targets: ["MelismaFormats"])` |
| 依赖目标 | 仅依赖 `Foundation`、`MelismaModel` 与内部共享 `MelismaTTML` |
| 严禁依赖 | 严禁 `import` 任何 UI / 渲染 / 音频框架（AppKit / UIKit / SwiftUI / CoreText / QuartzCore / Metal / AVFoundation），且**不依赖** `MelismaKit`、`MelismaBackground`、`MelismaControls` |
| 宿主无关性 | 公开符号、错误文案、规则名称与源码中**不得出现任何宿主或上游服务前缀**（如 `LDDC`、`Muci`、`KMGCCC`、`MeloX`） |
| 单一数据模型 | 全部 8 种格式解析器直接产出 `MelismaModel.LyricsDocument`，**不设任何私有中间歌词模型**（废弃旧的 `ParsedLyrics` 与独立 `LyricSegment`） |
| 单一 TTML 解码器 | TTML 解析直接复用唯一的 `MelismaTTML.TTMLDecoder`，**严禁在 `MelismaFormats` 内另写第二份 TTML 解码实现** |
| 导出归属 | TTML / LRC / LRC-A2 序列化导出全部归属 `MelismaFormats`（`MelismaTTML` 仅承载解码） |

### 1.2 跨模块导出（`ModelExports.swift`）

严格遵循 `MASTER.md` 2.2 节与 `Model.md` 第 2 节，**严禁使用 `@_exported import`**。`Sources/MelismaFormats/ModelExports.swift` 与 `Sources/MelismaKit/ModelExports.swift` 保持严格一致：

```swift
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

### 1.3 目标源码目录结构

```text
Sources/MelismaFormats/
├── ModelExports.swift
├── LyricsFormat.swift              # LyricsFormat / LyricsFormatError
├── Detection/
│   ├── LyricsTextDecoder.swift     # BOM + 多编码文本解码与换行规范化
│   └── LyricsFormatDetector.swift  # 基于内容的格式嗅探与时间标签判定
├── Parsers/
│   ├── LyricsParser.swift          # 统一解析入口、Options、Result
│   ├── ParsingSupport.swift        # 预编译 Sendable 正则与时间解析原语
│   ├── LRCParser.swift             # 标准逐行 / 多时间戳 / 方括号逐词 LRC
│   ├── LRCA2Parser.swift           # 增强 LRC（<time> 逐词标签）
│   ├── YRCParser.swift             # 网易云逐字 YRC
│   ├── QRCParser.swift             # QQ 音乐逐字 QRC（含 <QrcInfos> 解包）
│   └── LyricifyParsers.swift       # LYS / LYL / LQE 家族
├── Repair/
│   └── LyricsRepairer.swift        # LyricsRepairOptions / Report / Repairer
├── Clean/
│   ├── LyricsCleaner.swift         # LyricsCleanOptions / Report / Cleaner
│   ├── BilingualLineFolder.swift   # 同时间戳双语行折叠
│   ├── CreditLineRules.swift       # 统一制作人/版权/水印行过滤规则
│   ├── InstrumentalDetector.swift  # 纯音乐占位歌词检测
│   └── RoleInference.swift         # 多歌手前缀与括号声部/伴唱推断
├── Merge/
│   └── LyricsTrackMerger.swift     # 独立翻译/罗马音副轨容差匹配合并
├── Export/
│   ├── LyricsExporter.swift        # 统一导出入口、Options、有损诊断报告
│   ├── TTMLExporter.swift          # AMLL 绝对时间 TTML 序列化
│   ├── LRCExporter.swift           # 标准逐行 LRC 序列化
│   └── LRCA2Exporter.swift         # 增强逐词 LRC-A2 序列化
└── Pipeline/
    └── LyricsPipeline.swift        # 编排入口与 .raw / .standard / .playback 预设
```

---

## 2. 总体数据流与零 XML 往返架构

所有格式处理均围绕唯一的 `MelismaModel.LyricsDocument` 运作。当 `MelismaFormats` 与 `MelismaKit` 在同一进程中组合使用时，解析与处理后的 `LyricsDocument` 直接送入 `LyricsPlayer` / `LyricsView`，彻底消除“先拼装 TTML XML 字符串，再交由渲染器用 `XMLParser` 二次解析”的性能与内存浪费；仅在宿主需要持久化存盘、缓存或文件导出时，才按需调用 `LyricsExporter`。

```mermaid
flowchart LR
    Raw["原始文本 / Data<br/>(TTML / LRC / LRC-A2 / YRC / QRC / LYS / LYL / LQE)"]
    Detect["LyricsTextDecoder<br/>+ LyricsFormatDetector"]
    Parse["Layer 1: LyricsParser<br/>(TTML 复用 MelismaTTML.TTMLDecoder)"]
    Doc["MelismaModel.LyricsDocument<br/>(唯一共享值类型)"]
    RepairClean["Layer 2 & 3: LyricsPipeline<br/>Repair ⇄ Clean/Infer ⇄ TrackMerge"]
    Render["MelismaKit<br/>LyricsPlayer / LyricsView"]
    Export["Layer 4: LyricsExporter<br/>(TTML / LRC / LRC-A2 + 有损诊断)"]
    Persist["持久化 / 文件导出"]

    Raw --> Detect --> Parse --> Doc --> RepairClean
    RepairClean -->|"内存直通（零 XML 往返）"| Render
    RepairClean -.->|"仅在存库 / 导出时按需序列化"| Export --> Persist
    Persist -.->|"再次载入 TTML"| Parse
```

---

## 3. 格式定义、编码解码与内容嗅探

### 3.1 `LyricsFormat` 与 `LyricsFormatError`

```swift
public enum LyricsFormat: String, CaseIterable, Hashable, Codable, Sendable {
    case ttml
    /// 标准逐行 LRC，以及方括号内联逐词 LRC（`[t1]词[t2]词[t3]`）。
    case lrc
    /// 增强型逐词 LRC（尖括号 `<mm:ss.xxx>` 词标签）。
    case lrcA2
    /// 逐字 YRC（`[start,dur](wStart,wDur,0)text`）。
    case yrc
    /// 逐字 QRC（`[start,dur]text(wStart,wDur)`，含 `<QrcInfos>` 容器）。
    case qrc
    /// Lyricify Syllable（`[prop]text(wStart,wDur)`）。
    case lys
    /// Lyricify Lines（`[start,end]text`）。
    case lyl
    /// Lyricify Quick Export 多分节容器。
    case lqe

    /// 常见文件扩展名（仅作提示，内容探测永远不依赖扩展名）。
    public var fileExtensions: [String] { ... }

    /// 该格式语法上是否支持逐字时间轴。
    public var supportsWordTiming: Bool { ... }
}

public enum LyricsFormatError: Error, LocalizedError, Equatable, Sendable {
    case emptyInput
    case unreadableEncoding
    case missingTimeline
    case unrecognizedFormat
    case emptyLyrics
    case ttmlDecoding(TTMLDecodingError)
    case unsupportedExportFormat(LyricsFormat)

    public var errorDescription: String? { ... }
}
```

> **设计红线**：`LyricsFormatError` **不包含**纯音乐占位词错误。纯音乐占位词属于内容语义判定，由 Clean 层的 `LyricsCleanReport.isInstrumentalPlaceholder` 报告，宿主可按需清空或保留，不得强制以抛错中断通用库调用。

### 3.2 `LyricsTextDecoder`（字节解码）

针对常见遗留桌面歌词工具生成的非 UTF-8 歌词文件，提供无副作用解码器：

```swift
public enum LyricsTextDecoder {
    /// 探测编码并将换行统一规范化为 `\n`，去除首部 BOM（`U+FEFF`）。
    /// 无法按已知编码解码时返回 `nil`。
    public static func decode(_ data: Data) -> String?
}
```

解码优先级（确定性顺序）：
1. **BOM 优先**：`EF BB BF`（UTF-8）→ `FF FE`（UTF-16 LE）→ `FE FF`（UTF-16 BE）。
2. **无 BOM 回退**：UTF-8 → GB18030 → Big5 → Shift_JIS。
3. **文本规整**：剥离 `U+FEFF`，将 `\r\n` 与 `\r` 统一转为 `\n`。

### 3.3 `LyricsFormatDetector`（基于内容的自动嗅探）

文件扩展名不可靠（LRC 与 LRC-A2 共用 `.lrc`，内嵌音频标签无扩展名），探测始终基于文本内容：

```swift
public enum LyricsFormatDetector {
    /// 按确定性优先级返回识别到的歌词格式；无法匹配时返回 `nil`。
    public static func detect(in text: String) -> LyricsFormat?

    /// 文本中是否包含任意已知形式的时间标签，用于区分“纯无时间轴文本”与“未知带时间轴格式”。
    public static func containsTimeTags(_ text: String) -> Bool
}
```

固定探测优先级与重叠消歧理由：
`[.ttml, .lqe, .yrc, .qrc, .lys, .lyl, .lrcA2, .lrc]`
1. `.ttml`：使用**单遍 UTF-8 标签扫描**识别 `<tt>` / `<prefix:tt>`（避免在大文档上执行多次正则造成主线程卡顿）。
2. `.lqe`：容器内嵌 LYS / LRC 分节，必须在 LYS / LRC 前判定（识别 `[Lyricify Quick Export]` 或 `[lyrics: format@...]`）。
3. `.yrc`：含 `[start,dur](wStart,wDur,0)` 三元词标签，必须在 QRC / LYL 前判定。
4. `.qrc`：含 `LyricContent=` 或 `[start,dur]... (wStart,wDur)` 二元词标签，必须在 LYL 前判定。
5. `.lys`：行首 `[0-8]` 单数字属性标签 + `(start,dur)`。
6. `.lyl`：`[type:LyricifyLines]` 或纯 `[start,end]` 行（无词标签）。
7. `.lrcA2`：行首 `[mm:ss...]` 且同行含 `<mm:ss...>` 尖括号词标签，必须在 LRC 前判定。
8. `.lrc`：行首 `[mm:ss...]`（含标准逐行、多时间戳与方括号内联逐词）。

---

## 4. 四层管线公开 API 契约

### 4.1 Layer 1：格式解析（`LyricsParser`）

解析层坚持**忠实还原原则**：完整保留源时间戳、元数据与原始行结构，不删除内容、不应用 `[offset:]`、不执行启发式清洗。

```swift
public struct LyricsParseOptions: Equatable, Hashable, Sendable {
    /// 显式指定源格式；为 `nil` 时自动内容嗅探。
    public var format: LyricsFormat?
    /// TTML 解析所用的时间语义配置，直接透传给 `MelismaTTML.TTMLDecoder`。
    public var ttmlProfile: TTMLTimingProfile

    public init(
        format: LyricsFormat? = nil,
        ttmlProfile: TTMLTimingProfile = .amllAbsolute
    )
}

public struct LyricsParseResult: Equatable, Hashable, Sendable {
    public var document: LyricsDocument
    public var detectedFormat: LyricsFormat

    public init(document: LyricsDocument, detectedFormat: LyricsFormat)
}

public struct LyricsParser: Sendable {
    public init()

    public func parse(_ text: String, options: LyricsParseOptions = .init()) throws -> LyricsParseResult
    public func parse(_ data: Data, options: LyricsParseOptions = .init()) throws -> LyricsParseResult
    public func parseDocument(_ text: String, options: LyricsParseOptions = .init()) throws -> LyricsDocument
    public func parseDocument(_ data: Data, options: LyricsParseOptions = .init()) throws -> LyricsDocument

    /// 脱离调用方执行器异步解析，适合在 UI 主线程直接触发。
    public func parseAsync(_ data: Data, options: LyricsParseOptions = .init()) async throws -> LyricsParseResult
    public func parseAsync(_ text: String, options: LyricsParseOptions = .init()) async throws -> LyricsParseResult
}
```

#### 8 种格式直接映射至 `MelismaModel.LyricsDocument` 的精确规则

| 格式 | 解析与映射规则 | `isOpen` / 元数据 / 声部约定 |
|---|---|---|
| **TTML** | 直接调用 `MelismaTTML.TTMLDecoder(profile: options.ttmlProfile).decode(...)`；捕获 `TTMLDecodingError` 包装为 `LyricsFormatError.ttmlDecoding`。 | 100% 沿用 `Model.md` 第 9 节契约；若 `metadata[LyricsMetadataKey.sourceFormat]` 为空则补写入 `["ttml"]`。 |
| **LRC**（含方括号逐词） | 1. 识别头标签：`[ti:]` → `LyricsMetadataKey.title`、`[ar:]` → `LyricsMetadataKey.artist`、`[al:]` → `LyricsMetadataKey.album`、`[by:]` → `LyricsMetadataKey.by`、`[offset:]` → `LyricsMetadataKey.offset`、`[tool:]` → `"tool"`。<br>2. **多时间戳复用展开**：`[00:10.00][00:30.00]副歌` 展开为两条独立 `LyricLine`。<br>3. **逐行 LRC**：整行构造单 `LyricWord`（`isWordTimed = false`）。若行末存在显式空尾标签 `[00:12.00]词[00:15.00]` 或紧跟空时间戳行 `[00:15.00]`，则写入闭合区间 `LyricRange(start: 12.0, end: 15.0)`；否则严格遵守 `Model.md` 3.2 节写入未闭合区间 `LyricRange(start: 12.0, end: nil)`（`isOpen == true`）。<br>4. **方括号逐词 LRC**（如 `[00:10.00]Hel[00:10.30]lo [00:10.50]world[00:11.00]`）：同行含 >= 2 个非空词段时设 `isWordTimed = true`；每词结束时间取下一词开始时间，末词若有显式空尾标签则闭合（显式零时长 `[t]x[t]` 记 `LyricRange(t, t)`），否则末词记 `LyricRange(start: wordStart, end: nil)`；保留词前后原有空格（确保英文拼接不粘连）。<br>5. 时间戳支持 `mm:ss`、`mm:ss.xx`、`mm:ss.xxx`、`mm:ss,xxx` 与 `hh:mm:ss.xxx`。 | • `[offset:]` **仅写入 `metadata`**，绝不在解析期改写任何时间戳。<br>• 不删除制作人行、不拆分双语、不做角色推断。<br>• 明确区分未闭合（`end == nil`）与显式零时长（`end == start`）。 |
| **LRC-A2** | 解析 `[mm:ss.xxx]<mm:ss.xxx>word <mm:ss.xxx>word<mm:ss.xxx>`；每个文本片段取前一个 `<time>`（缺省为行首 `[time]`）至后一个 `<time>`；空白间隔保留为独立空白词（与 `TTMLDecoder` 一致）；不含 `<time>` 的行回退为单词未闭合行（`LyricRange(start: t, end: nil)`，`isOpen == true`）。 | 头标签（含 `[offset:]`）写入 `metadata`，不应用偏移。 |
| **YRC** | 跳过行首非 `[start,dur]` 行（如 JSON 元数据行）；解析 `[startMs,durMs](wStartMs,wDurMs,0)text` 为毫秒转秒的 `LyricWord`（`isWordTimed = true`）；显式闭合区间 `LyricRange(start, start + dur)`。 | 按 AMLL 格式约定：整行被圆括号 `(...)` / `（...）` 包裹时剥离外层括号并标记 `isBackground = true`；保留为独立 `LyricGroup(main:)`，挂靠合并交由 Repair 层处理。 |
| **QRC** | 自动解包 `<QrcInfos>...<Lyric_1 LyricContent="..."/>` XML 容器并反转义 XML 实体（含 `&quot;`、`&apos;`、`&lt;`、`&gt;`、`&amp;`、`&#10;`、`&#13;` 及通用数字字符引用）；解析 `[startMs,durMs]text(wStartMs,wDurMs)`；同时提取内含的 `[ti:]/[ar:]/[al:]/[by:]/[offset:]` 头标签。 | 整行圆括号标记 `isBackground = true`（规则同 YRC）；保留独立 `LyricGroup`，不提前合并。 |
| **LYS** | 解析 `[prop]text(wStartMs,wDurMs)`：`prop` 越界回退为 `0`；`prop % 3 == 2` 标记 `isDuet = true` 且 `agent = "v2"`（否则 `"v1"`）；`prop` 为 `6...8` 明确标记 `isBackground = true` 并剥离存在的首尾括号（兼容导出器漏写右括号）；`prop` 为 `0...2` 检查整行圆括号标记 `isBackground`；`prop` 为 `3...5` 为主唱行。 | 显式闭合区间取首词 `start` 至末词 `end`；不提前合并背景行。 |
| **LYL** | 忽略 `[type:LyricifyLines]` 等头行；解析 `[startMs,endMs]text` 为显式闭合的逐行 `LyricLine`（`isWordTimed = false`）。 | 整行圆括号标记 `isBackground = true`（规则同 YRC）。 |
| **LQE** | 解析 `[lyrics: ...]`、`[translation: ...]`、`[pronunciation: ...]` 分节；`lyrics` 节按格式声明交由 `LYSParser`（若声明为 LRC 则回退 `LRCParser`）；`translation` 与 `pronunciation` 节按 LRC 时间行解析并提取分节头中的 `language@...` 标签，优先精确毫秒匹配挂到主行，未精确命中时按 20 ms 容差回退。 | 多分节合并在单文档内完成，输出完整含 `translations` / `romanizations` 的 `LyricsDocument`。 |

> **零私有中间模型保证**：上述 8 个解析器均直接构造 `LyricWord` / `LyricLine` / `LyricGroup` / `LyricsDocument`（秒制 `Double`），不经由 `ParsedLyrics` 或 XML 字符串过渡。所有解析器在结果中统一写入 `metadata[LyricsMetadataKey.sourceFormat] = [format.rawValue]`（若尚无该键）。

---

### 4.2 Layer 2：确定性修复与结构规范化（`LyricsRepairer`）

Repair 层负责**确定性、不删除有效歌词内容**的时间轴与结构修复，确保任何来源的 `LyricsDocument` 均可安全输入渲染器或导出器。

```swift
public struct LyricsRepairOptions: Equatable, Hashable, Sendable {
    /// 是否应用 `document.metadata[LyricsMetadataKey.offset]`（毫秒；正值使歌词提前）。
    /// 对已在服务端预偏移的上游源（如部分在线逐词 LRC），调用方显式置 `false`。
    public var applyOffsetMetadata: Bool
    /// 修正非有限数与负时间（钳位至 `0`）、倒挂区间（`end < start`），并扩展行区间以覆盖全部非空词。
    public var sanitizeTimingBounds: Bool
    /// 裁切相邻词时间重叠，以及逐词行末词越过下一行起始时间的重叠。
    public var fixOverlaps: Bool
    /// 闭合未闭合区间（`line.range.isOpen == true`，即 `end == nil` 的行与逐词行中未闭合的末词）。
    /// 对存在下一行的未闭合行闭合至下一行起始时间；对最后一行仅在已知 `mediaDuration` 或显式配置 `fallbackLastLineDuration` 时闭合，
    /// 否则保持 `end == nil`，防止伪造结束时间误触发长尾奏自动隐藏。
    public var closeOpenLines: Bool
    /// 可选：当末行 `end == nil` 且 `document.mediaDuration == nil` 时的兜底时长（秒）；默认 `nil`（保持未闭合以保真）。
    public var fallbackLastLineDuration: Double?
    /// 逐词行末词 `end == nil` 时的兜底时长（秒，有效范围 `>= 0.1`，非法值自动钳位）。
    public var fallbackLastWordDuration: Double
    /// 清理首尾纯空白词、将词首前导空格转移至前一词尾部、剔除不含可见文本的空行。
    public var normalizeWhitespace: Bool
    /// 将独立的 `isBackground == true` 分组挂靠至前一个非背景主行的 `LyricGroup.background`。
    public var attachBackgroundLines: Bool
    /// 按 `main.range.start` 稳定升序排序（同起始时间保持原始顺序）。
    public var sortChronologically: Bool
    /// 规范化文档级 `declaredTimingMode` 并在保留 `sourceID` 前提下校验结构完整性（不伪造 `mediaDuration`，不改写已有 `sourceID`）。
    public var recomputeDocumentMetrics: Bool

    public static let none: LyricsRepairOptions
    public static let standard: LyricsRepairOptions
}

public struct LyricsRepairReport: Equatable, Hashable, Sendable {
    /// 实际应用的时间偏移（秒，正值代表整体提前；未应用时为 `0`）。
    public var appliedOffsetSeconds: Double
    public var closedOpenLineCount: Int
    public var fixedOverlapCount: Int
    public var clampedTimingCount: Int
    public var attachedBackgroundCount: Int
    public var droppedEmptyLineCount: Int
}

public struct LyricsRepairer: Sendable {
    public init()

    public func repair(
        _ document: LyricsDocument,
        options: LyricsRepairOptions = .standard
    ) -> (document: LyricsDocument, report: LyricsRepairReport)
}
```

核心边界契约：
- **防重复应用 `[offset:]`**：当 `applyOffsetMetadata == true` 且成功应用偏移后，Repairer 在输出文档的 `metadata` 中移除已消费的 `LyricsMetadataKey.offset`（并将实际应用的秒数记录在 `LyricsRepairReport.appliedOffsetSeconds`），保证同一份文档二次经过 `repair()` 具有**幂等性**。
- **逐词行内零时长标点保护**：依托 `Model.md` 的三态区间语义，`closeOpenLines` 仅作用于 `end == nil`（`isOpen == true`）的未闭合行及逐词行末词；绝不篡改显式零时长标点词（`end == start`，`isZeroDuration == true`，如 `[00:36.710]?[00:36.710]`）；若最后一行无结束时间且 `mediaDuration == nil`、`fallbackLastLineDuration == nil`，则忠实保留末行 `end == nil`，防止伪造结束时间导致渲染器误判长时间尾奏。
- **背景行挂靠规则**：顺序遍历 `groups`，当某分组满足 `main.isBackground == true && background == nil` 且前一分组满足 `!prev.main.isBackground && prev.background == nil` 时，合并至 `prev.background` 并同步扩展外层覆盖范围；若前一行已有伴唱或无前一行，则保留为独立分组，不丢弃数据。

---

### 4.3 Layer 3：语义清洗与启发式推断（`LyricsCleaner`）

Clean / Infer 层封装全部带有内容删除或主观启发式语义的处理步骤。**每项规则均可独立开关**，操作完全基于 `MelismaModel.LyricsDocument`（不再绑定 LRC 或正则修改 XML），所有改动均如实记录在 `LyricsCleanReport` 中。

```swift
public struct LyricsCleanOptions: Equatable, Hashable, Sendable {
    /// 将同时间戳成对出现的双语行（如 `[00:12.00]Hello` + `[00:12.00]你好`）折叠为原文 + 译文层。
    /// 仅当不存在三行同时间戳且成对时间戳占比 >= 50%（至少 2 对）时触发，避免误伤普通合唱同时间戳行。
    public var foldPairedBilingualLines: Bool
    /// 折叠出的译文层语言标签（默认 `""` 保持语言中性，不硬编码中文标签）。
    public var pairedBilingualTranslationLanguage: String

    /// 去除制作人 / 词曲编录混 / 版权声明 / 平台水印及开场「歌名 - 歌手」信息行。
    public var stripCreditLines: Bool
    /// 可选外部曲目标题提示（优先与 `document.metadata[LyricsMetadataKey.title]` 共同用于识别开场标题行）。
    public var trackTitleHint: String?
    /// 可选外部艺人提示（与 `document.metadata[LyricsMetadataKey.artist]` 共同用于识别开场标题行）。
    public var trackArtistHint: String?

    /// 是否检测「纯音乐，请欣赏 / 纯音乐，敬请欣赏」等纯音乐占位歌词。
    public var detectInstrumentalPlaceholder: Bool
    /// 当检测到纯音乐占位歌词时，是否清空 `document.groups`（不抛错，同时置 `report.isInstrumentalPlaceholder = true`）。
    public var dropInstrumentalPlaceholder: Bool

    /// 对未闭合的逐行歌词（`isOpen == true && !isWordTimed`），在长间奏前按字数/词数估算演唱时长并截断行尾，
    /// 避免整段间奏被拉成单行而吞掉渲染器的间奏指示动画。
    public var truncateLongInterludes: Bool
    /// 触发间奏截断的最小多余间隙阈值（秒，默认 `4.0`，有效范围 `>= 1.0`）。
    public var interludeThreshold: Double

    /// 启发式推断多歌手前缀对唱（如 `男：/女：/合：`、`Jay：/aMEI：`）；全曲至少出现 2 个不同非制作人说话人时才触发。
    public var inferSpeakerDuet: Bool
    /// 启发式将行内圆括号片段 `(...)` / `（...）` 拆分为 `LyricGroup.background`（并同步拆分译文末尾括号）。
    public var inferBracketBackground: Bool
    /// 启发式将整行圆括号 `(...)` / `（...）` 标记为对唱行 `isDuet = true`（自动排除单汉字与非人声注释及日文书名/引号）。
    public var inferBracketDuet: Bool

    public static let none: LyricsCleanOptions
    public static let playback: LyricsCleanOptions
}

public enum LyricsLineRemovalReason: String, CaseIterable, Hashable, Codable, Sendable {
    case creditLine
    case introTitleHeader
    case instrumentalPlaceholder
    case standaloneSpeakerLabel
}

public struct LyricsRemovedLineRecord: Equatable, Hashable, Codable, Sendable {
    public var originalIndex: Int
    public var startTime: Double
    public var text: String
    public var reason: LyricsLineRemovalReason
}

public struct LyricsCleanReport: Equatable, Hashable, Codable, Sendable {
    public var isInstrumentalPlaceholder: Bool
    public var foldedBilingualLineCount: Int
    public var removedLines: [LyricsRemovedLineRecord]
    public var truncatedInterludeLineCount: Int
    public var inferredDuetLineCount: Int
    public var inferredBackgroundLineCount: Int
}

public struct LyricsCleaner: Sendable {
    public init()

    public func clean(
        _ document: LyricsDocument,
        options: LyricsCleanOptions = .playback
    ) -> (document: LyricsDocument, report: LyricsCleanReport)
}
```

#### 核心清洗与推断规则（合并自实战验证规则并去除误伤）

1. **制作人 / 版权 / 平台水印行清洗（`CreditLineRules`）**：
   - 统一整合原 `LRCConverterService` 词表与原 `sanitizeTTML` 词表（中英双语词曲编录混、乐器演奏、厂牌、版权、大模型翻译声明、平台授权与水印），直接作用于 `LyricLine.text`（对 LRC / YRC / QRC / TTML 全格式生效，彻底取代正则改 XML）。
   - **分层阈值策略**：
     - 片头连续制作人块（最多延伸至前 25 行，前 10 行启用严格规则，含短纯符号行与紧凑字段前缀如 `LyricsBy:`）；
     - 正文区域仅启用保守规则（明确版权/平台水印、明确的 `字段名：内容` 结构），防止误删含 `*` 遮蔽词或连字符拟声词（如 `Noo-nah-nah`、`*` 逐字词段）的真实歌词；
     - 曲末尾部连续制作人块（最多扫描末 10 行）支持对称清理；
     - 开场 `标题 - 歌手` 行（前 3 行）：优先精确匹配 `trackTitleHint` / `trackArtistHint` 与 `metadata[title/artist]`；无元数据时仅在前 2 行启用严格启发式（长度上限、禁止句末标点与常见英文动词），避免把抒情句或连字符拟声词误判为片头标题。
2. **纯音乐占位检测（`InstrumentalDetector`）**：
   - 归一化去除空白与标点后，仅当剩余有效行数为 `1...2` 行且整篇文本命中占位模式（如 `纯音乐请欣赏`、`纯音乐敬请欣赏`、`纯音乐`、`此歌曲为没有填词的纯音乐请您欣赏` 等）时置 `isInstrumentalPlaceholder = true`。
   - **安全护栏**：绝不因为普通长歌词中某一句出现“纯音乐”而误判整首歌。
3. **长间奏估算截断（仅限 `isOpen == true`）**：
   - 仅检查 `line.range.isOpen && !line.isWordTimed` 且存在下一行的行。
   - 沿用已验证的估算公式：多词文本按 `词数 * 0.45s`，单块文本（如 CJK）按 `字符数 * 0.35s`，`estimated = clamp(syllableEstimate + 1.2, 2.5...8.0)`；当 `nextStart - start > estimated + interludeThreshold` 时，将 `line.range.end`（及唯一词的 `range.end`）设为 `start + estimated`（闭合该行）。
   - 作者显式闭合的行（`isOpen == false`，例如 `[01:19.44]词[01:40.85]` 或 TTML `<p begin="..." end="...">`）**永远不被截断**。
4. **多歌手对唱与括号角色推断（`RoleInference`）**：
   - 多歌手前缀：全曲必须存在 `>= 2` 个不同且通过护栏校验的说话人标签（自动排除所有制作人字段名及“他说：/她问：”类中文叙述动词结尾）；独立说话人行（如 `[00:10.00]Jay：`）被移除并记录为 `.standaloneSpeakerLabel`，行内前缀被剥离；合唱标签（`合 / 合唱 / 齐唱 / all / both / chorus / together`）重置回主唱声部 `v1`。
   - 括号推断：整行圆括号 → `isDuet = true`（不处理日文引号 `「...」` 与 `(间奏)/(Interlude)/(Solo)` 类非人声注释）；行内圆括号 → 拆分至 `LyricGroup.background`（自动保留如 `青色(涩)的誓言` 中的单 CJK 字符注音/异体字与非人声注释）。

---

### 4.4 Layer 4A：多轨容差合并（`LyricsTrackMerger`）

将独立传入的翻译或罗马音歌词（无论来自在线双轨接口还是本地第二份 `.lrc` 文件）合并进任意格式的主 `LyricsDocument`，统一替代旧版两套割裂逻辑（`ParsedLyrics.attach` 的精确毫秒匹配与 `LRCConverterService.matchTranslationsToLines` 的容差匹配）。

```swift
public enum LyricsTrackRole: String, CaseIterable, Hashable, Codable, Sendable {
    case translation
    case romanization
}

public struct LyricsTrackMergeOptions: Equatable, Hashable, Sendable {
    public var role: LyricsTrackRole
    /// 副轨语言标签（默认 `""` 保持语言中性）。
    public var language: String
    /// 合并前是否应用副轨自身的 `[offset:]` 元数据（默认 `true`）。
    public var applyOffsetMetadata: Bool
    /// 合并前是否过滤副轨中的制作人/版权声明行（默认 `true`）。
    public var stripCreditLines: Bool
    /// 是否忽略 `//` 开头注释行（常见于翻译 LRC，默认 `true`）。
    public var ignoreCommentLines: Bool
    /// 精确命中阈值（秒，默认 `0.02`）。
    public var exactTolerance: Double
    /// 常规提前容差（秒，默认 `0.8`）。
    public var earlyTolerance: Double
    /// 落在主行窗口内的最大距离容差（秒，默认 `2.5`）。
    public var insideLineTolerance: Double
    /// 双向兜底容差（秒，默认 `1.2`）。
    public var fallbackTolerance: Double
    /// 扩展提前容差（秒，默认 `8.0`，用于处理整体偏早的间奏后译文）。
    public var extendedEarlyTolerance: Double
    /// 当目标主行已存在 `background` 时，是否将译文末尾括号内容同步拆给 `background` 译文层（默认 `true`）。
    public var splitTrailingBackgroundParentheses: Bool

    public init(role: LyricsTrackRole, language: String = "", ...)
}

public struct LyricsTrackMergeReport: Equatable, Hashable, Sendable {
    public var matchedCount: Int
    public var unmatchedSourceCount: Int
    public var skippedCommentOrCreditCount: Int
}

public struct LyricsTrackMerger: Sendable {
    public init()

    public func merge(
        _ sideTrack: LyricsDocument,
        into primary: LyricsDocument,
        options: LyricsTrackMergeOptions
    ) -> (document: LyricsDocument, report: LyricsTrackMergeReport)
}
```

5 档评分匹配契约（确定性 1 对 1 贪心分配，平局按行索引升序）：
1. 精确命中：`|t_side - t_main| <= exactTolerance`（分数 `distance`）
2. 常规提前：`0 < t_main - t_side <= earlyTolerance`（分数 `10 + lead`）
3. 行窗口内：`t_side ∈ [t_main, nextMainStart)` 且 `distance <= max(fallbackTolerance, insideLineTolerance)`（分数 `20 + distance`）
4. 双向兜底：`distance <= fallbackTolerance`（分数 `30 + distance`）
5. 扩展提前：`earlyTolerance < t_main - t_side <= extendedEarlyTolerance`（分数 `70 + lead`）

---

### 4.5 管线编排与三档预设（`LyricsPipeline`）

#### 为什么需要统一编排（解决 `isOpen` 生命周期约束）

在 `Model.md` 3.2 节的 `isOpen` 约定下，某些 Clean 步骤与 Repair 步骤存在严格的因果顺序：
- **先折叠双语 & 去制作人 & 去独立说话人行，再闭合 `isOpen` 行**：否则同时间戳双语行会被当成 0 秒间隔邻行，被删掉的制作人行或 `Jay：` 头行会截断前一行结束时间；
- **长间奏截断必须在通用闭合（`closeOpenLines`）之前作用于 `isOpen` 行**：一旦 `closeOpenLines` 先把 `isOpen` 行拉到下一行起始，`isOpen` 语义即消失，无法区分“原始未闭合行”和“作者显式闭合行”；
- **副轨翻译合并在清洗与括号伴唱推断之后执行**：保证被剔除的片头制作人行不会引起翻译错位，且译文末尾括号能精准配对到已拆出的 `background`。

`LyricsPipeline` 封装这一唯一权威执行序列，同时保持 `LyricsRepairer`、`LyricsCleaner`、`LyricsTrackMerger` 均可独立调用：

```mermaid
flowchart TD
    S1["1. Parse 主轨（及可选副轨）→ LyricsDocument<br/>保留 isOpen 与 metadata[offset]"]
    S2["2. Repair A：applyOffsetMetadata → sanitizeTimingBounds → normalizeWhitespace → sortChronologically<br/>（保持 isOpen 标记不变）"]
    S3["3. Clean A：foldPairedBilingualLines → stripCreditLines → detect/dropInstrumentalPlaceholder → inferSpeakerDuet"]
    S4["4. 闭合与重叠修复：先对 isOpen 行执行 truncateLongInterludes（若开启），再执行 closeOpenLines → fixOverlaps → attachBackgroundLines"]
    S5["5. Clean B：inferBracketBackground → inferBracketDuet"]
    S6["6. Merge：按容差评分合并可选副轨（同步拆分背景译文）"]
    S7["7. Finalize：recomputeDocumentMetrics（校验 mediaDuration / declaredTimingMode，保留 sourceID）"]

    S1 --> S2 --> S3 --> S4 --> S5 --> S6 --> S7
```

> **单独调用约定**：若调用方跳过 `LyricsPipeline` 而手动组合 `LyricsCleaner` 与 `LyricsRepairer`，应对原始未闭合文档先调用 `LyricsCleaner.clean`（让长间奏截断识别 `isOpen` 行），再调用 `LyricsRepairer.repair` 闭合其余未闭合行。

#### 公开 API 与预设矩阵

```swift
public struct LyricsSideTrackInput: Equatable, Hashable, Sendable {
    public enum Source: Equatable, Hashable, Sendable {
        case text(String, parseOptions: LyricsParseOptions = .init())
        case data(Data, parseOptions: LyricsParseOptions = .init())
        case document(LyricsDocument)
    }

    public var source: Source
    public var mergeOptions: LyricsTrackMergeOptions

    public init(source: Source, mergeOptions: LyricsTrackMergeOptions)
}

public struct LyricsPipelineConfiguration: Equatable, Hashable, Sendable {
    public var parse: LyricsParseOptions
    public var repair: LyricsRepairOptions
    public var clean: LyricsCleanOptions

    public static let raw: LyricsPipelineConfiguration
    public static let standard: LyricsPipelineConfiguration
    public static let playback: LyricsPipelineConfiguration
}

public struct LyricsPipelineResult: Equatable, Hashable, Sendable {
    public var document: LyricsDocument
    public var detectedFormat: LyricsFormat?
    public var repairReport: LyricsRepairReport
    public var cleanReport: LyricsCleanReport
    public var mergeReports: [LyricsTrackMergeReport]
}

public struct LyricsPipeline: Sendable {
    public let configuration: LyricsPipelineConfiguration

    public init(_ configuration: LyricsPipelineConfiguration = .playback)

    public func process(_ text: String, sideTracks: [LyricsSideTrackInput] = []) throws -> LyricsPipelineResult
    public func process(_ data: Data, sideTracks: [LyricsSideTrackInput] = []) throws -> LyricsPipelineResult
    /// 对已在内存中的 `LyricsDocument`（如存库 TTML 解码产物）直接执行修复、清洗与合并。
    public func process(_ document: LyricsDocument, sideTracks: [LyricsSideTrackInput] = []) throws -> LyricsPipelineResult

    public func processAsync(_ data: Data, sideTracks: [LyricsSideTrackInput] = []) async throws -> LyricsPipelineResult
    public func processAsync(_ text: String, sideTracks: [LyricsSideTrackInput] = []) async throws -> LyricsPipelineResult
}
```

#### 三档预设对照表

| 能力项 | `.raw`（编辑器 / 无损审查） | `.standard`（仅结构修复） | `.playback`（播放器推荐） |
|---|---|---|---|
| `repair.applyOffsetMetadata` | `false` | `true` | `true`（预偏移上游可改 `false`） |
| `repair.sanitizeTimingBounds` / `fixOverlaps` / `closeOpenLines` / `normalizeWhitespace` / `attachBackgroundLines` / `sortChronologically` / `recomputeDocumentMetrics` | 全部 `false` | 全部 `true` | 全部 `true` |
| `clean.foldPairedBilingualLines` | `false` | `false` | `true` |
| `clean.stripCreditLines` | `false` | `false` | `true` |
| `clean.detectInstrumentalPlaceholder` | `false` | `false` | `true` |
| `clean.dropInstrumentalPlaceholder` | `false` | `false` | `true` |
| `clean.truncateLongInterludes` | `false` | `false` | `true` |
| `clean.inferSpeakerDuet` | `false` | `false` | `false`（按需开启） |
| `clean.inferBracketBackground` | `false` | `false` | `false`（按需开启） |
| `clean.inferBracketDuet` | `false` | `false` | `false`（按需开启） |

---

### 4.6 Layer 4B：导出与有损诊断报告（`LyricsExporter`）

1.0 优先交付 **TTML / LRC / LRC-A2** 三种导出格式。所有导出均返回结构化诊断报告；**仅当文档中实际存在目标格式无法表达的特性时才产出对应有损诊断**（无空报、无误报）。

```swift
public enum LyricsExportFormat: String, CaseIterable, Hashable, Codable, Sendable {
    case ttml
    case lrc
    case lrcA2
}

public enum LRCBilingualExportMode: String, CaseIterable, Hashable, Codable, Sendable {
    /// 以相同行时间戳紧随原文输出译文行。
    case sameTimestamp
    /// 仅导出主歌词，不输出译文行。
    case omitTranslations
}

public enum LRCTimestampPrecision: String, CaseIterable, Hashable, Codable, Sendable {
    /// `[mm:ss.xx]`（两位百分秒，传统播放器兼容度最高）。
    case centiseconds
    /// `[mm:ss.xxx]`（三位毫秒，精度最高）。
    case milliseconds
}

public struct LyricsExportOptions: Equatable, Hashable, Sendable {
    /// 译文层缺少 `language` 时写入的回退语言标签（默认 `""`，为空时 TTML 省略 `xml:lang` 属性）。
    public var defaultTranslationLanguage: String
    /// 是否输出元数据（TTML 的 `amll:meta` / `ttm:title`；LRC / LRC-A2 的 `[ti:]/[ar:]/[al:]/[by:]/[offset:]`）。
    public var includeMetadata: Bool
    public var includeTranslations: Bool
    public var includeRomanizations: Bool
    /// TTML 是否输出缩进换行（默认 `false` 紧凑单行，适合存库与缓存；调试/导出文件可置 `true`）。
    public var prettyPrintXML: Bool
    public var lrcBilingualMode: LRCBilingualExportMode
    public var lrcTimestampPrecision: LRCTimestampPrecision

    public init(
        defaultTranslationLanguage: String = "",
        includeMetadata: Bool = true,
        includeTranslations: Bool = true,
        includeRomanizations: Bool = true,
        prettyPrintXML: Bool = false,
        lrcBilingualMode: LRCBilingualExportMode = .sameTimestamp,
        lrcTimestampPrecision: LRCTimestampPrecision = .milliseconds
    )
}

public enum LyricsExportLossKind: String, CaseIterable, Hashable, Codable, Sendable {
    case wordTiming
    case lineEndTime
    case backgroundVocals
    case duetAlignment
    case rubyAnnotations
    case translations
    case romanizations
    case songStructure
    case wordAttributes
    case metadata
    case openLineAutoClosed
}

public struct LyricsExportDiagnostic: Equatable, Hashable, Codable, Sendable {
    public var kind: LyricsExportLossKind
    /// 受影响的行数、词数或元数据键数。
    public var affectedCount: Int
    public var message: String
}

public struct LyricsExportResult: Equatable, Hashable, Sendable {
    public var text: String
    public var format: LyricsExportFormat
    public var diagnostics: [LyricsExportDiagnostic]

    public var isLossless: Bool { diagnostics.isEmpty }
}

public struct LyricsExporter: Sendable {
    public init()

    public func export(
        _ document: LyricsDocument,
        as format: LyricsExportFormat,
        options: LyricsExportOptions = .init()
    ) throws -> LyricsExportResult
}
```

#### 三种导出格式的行为与有损诊断契约

1. **TTML 导出（`TTMLExporter`）**：
   - 输出标准 AMLL 绝对时间 TTML 配置文件（声明 `xmlns`、`xmlns:ttm`、`xmlns:amll`、`xmlns:itunes`，含 Ruby 时补充 `xmlns:tts="http://www.w3.org/ns/ttml#styling"`）。
   - `<head><metadata>`：声明所用到的 `ttm:agent`（至少包含 `v1` `person`，存在对唱时声明 `v2` `other`，并还原 `metadata` 中其他自定义声部与 `amll:meta`）。
   - `<body>`：按 `blockIndex` / `songPart` 分组生成 `<div>`（携带 `itunes:song-part`），每组 `LyricGroup` 生成一个 `<p begin="..." end="..." ttm:agent="..." itunes:key="L...">`；逐字行写 `<span begin="..." end="...">`（纯空白词作为文本节点输出，`\n` 输出 `<br/>`，保留 `tts:ruby`、`amll:obscene`、`amll:empty-beat`）；逐行歌词直接写行文本或按 `itunes:timing="Line"` 输出；伴唱写 `<span ttm:role="x-bg">`，翻译/罗马音写 `x-translation` / `x-roman`（当 `layer.language` 或 `defaultTranslationLanguage` 非空时才写 `xml:lang`）。
   - **未闭合行处理**：若导出对象中仍存在 `isOpen == true` 的行，导出前在临时副本上闭合为合法非负区间，并附加 `.openLineAutoClosed` 诊断，确保生成的 TTML 100% 通过 `MelismaTTML.TTMLDecoder` 往返解码。
   - 完整 XML 转义（`&` `<` `>` `"` `'`）。
2. **LRC 导出（`LRCExporter`）**：
   - 输出标准 `[ti:]` / `[ar:]` / `[al:]` / `[by:]` / `[offset:]`（若开启 `includeMetadata`），主体按 `[mm:ss.xxx]文本` 输出；同时间戳译文按 `lrcBilingualMode` 紧随输出。
   - **按需生成结构化有损诊断**：逐项扫描文档，仅当实际丢失时记录：`.wordTiming`（存在有效逐字行）、`.lineEndTime`（存在显式闭合行尾或非连续间奏间隙）、`.backgroundVocals`（存在伴唱）、`.duetAlignment`（存在对唱）、`.rubyAnnotations`（存在 Ruby）、`.translations`（译文被省略或多语种语言标签丢失）、`.romanizations`（存在罗马音）、`.songStructure`（存在 `songPart`）、`.wordAttributes`（存在 `isObscene`/`emptyBeat`/词级罗马音）、`.metadata`（存在非 LRC 标准元数据键）。
3. **LRC-A2 导出（`LRCA2Exporter`）**：
   - 逐字行输出 `[mm:ss.xxx]<mm:ss.xxx>Word <mm:ss.xxx>Word<mm:ss.xxx>`，保留逐字时间轴与显式词尾；逐行歌词输出 `[mm:ss.xxx]文本`；同时间戳译文按 `lrcBilingualMode` 输出。
   - 相比 LRC 不报 `.wordTiming` 丢失，但对其余实际存在却无法表达的特性（伴唱、对唱、Ruby、罗马音、段落、敏感词/空拍、扩展元数据）逐项产出准确诊断。

---

## 5. 典型集成示例（宿主零 XML 往返）

### 5.1 第三方 App 直接播本地多格式歌词（零 XML）

```swift
import MelismaFormats
import MelismaKit

let result = try LyricsPipeline(.playback).process(rawData)
if !result.cleanReport.isInstrumentalPlaceholder {
    lyricsView.install(document: result.document, time: currentTime, playing: isPlaying)
}
```

### 5.2 带双轨与持久化存储的播放器（一次解析，渲染直通 + 存库导出）

```swift
import MelismaFormats
import MelismaKit

var config = LyricsPipelineConfiguration.playback
config.repair.applyOffsetMetadata = false // 上游已预应用 offset 时关闭
config.clean.trackTitleHint = track.title
config.clean.trackArtistHint = track.artist

let sideTrack = LyricsSideTrackInput(
    source: .text(translationLRC),
    mergeOptions: .init(role: .translation, language: "zh-Hans", applyOffsetMetadata: false)
)

let result = try LyricsPipeline(config).process(originalLRC, sideTracks: [sideTrack])
guard !result.cleanReport.isInstrumentalPlaceholder, !result.document.isEmpty else { return }

// 1. 立即送入渲染器（零 XML 序列化/反序列化）
controller.load(document: result.document)

// 2. 按需导出 TTML 存入资料库
let exported = try LyricsExporter().export(result.document, as: .ttml)
saveTTMLToLibrary(exported.text)
```

### 5.3 对已有存库 TTML 做清洗（彻底淘汰正则改 XML）

```swift
let decoded = try TTMLDecoder().decode(storedTTML)
var config = LyricsPipelineConfiguration.playback
config.clean.trackTitleHint = track.title
config.clean.trackArtistHint = track.artist
let cleaned = try LyricsPipeline(config).process(decoded)
let updatedTTML = try LyricsExporter().export(cleaned.document, as: .ttml).text
```

---

## 6. 存量代码迁移前置审查表

正式编码迁移前，对 Muci 现有歌词格式处理代码逐项完成来源、许可证、宿主依赖、边界缺陷与测试覆盖审查：

| 存量组件（逻辑模块） | 来源 | 许可证兼容性 | 宿主隐式依赖与改造项 | 边界情况与已知缺陷 | 现有测试覆盖与缺口 |
|---|---|---|---|---|---|
| **格式嗅探与正则原语**<br>（`LyricsSourceFormat` / `LyricsParsingSupport`） | Muci 原创（参考 AMLL 格式特征） | 原创，完全兼容 `AGPL-3.0-only` | 依赖宿主 `LyricsFormatSupport.looksLikeTTML`；须将无正则的单遍 UTF-8 `<tt>` 标签扫描器迁入 `LyricsFormatDetector`。 | • `LyricsPattern` 使用 `try!` 编译静态常量正则，需保持仅用于编译期常量模式。<br>• 需确保 `<tt:tt>` 命名空间前缀与大小写混排 `<TT>` 均被识别。 | `LocalLyricsFormatTests` 覆盖 8 种格式探测与 `<tt>` 前缀/大小写用例；缺少空输入与含时间标签但未知格式的细分边界。 |
| **多编码文本解码器**<br>（`LyricsTextDecoder`） | Muci 原创 | 原创，完全兼容 `AGPL-3.0-only` | 无宿主依赖，纯 `Foundation`。 | • 使用 `CFStringConvertEncodingToNSStringEncoding`，跨 macOS / iOS 均可用，需验证 iOS Simulator 编译与 GB18030/Big5/Shift_JIS 行为。<br>• 需处理纯 BOM 空文件与混合 `\r\n` / `\r`。 | `LocalLyricsFormatTests` 覆盖 UTF-8 BOM、UTF-16 LE、GB18030；缺少 UTF-16 BE、Big5、Shift_JIS 与无效字节序列用例。 |
| **多格式解析器组**<br>（`LRCA2` / `YRC` / `QRC` / `LYS` / `LYL` / `LQE`） | 移植自 AMLL `packages/lyric`（`formats/*.ts`） | AMLL 为 `AGPL-3.0-only`，与 MelismaKit `AGPL-3.0-only` **完全兼容**；实施迁移时须在仓库 `NOTICE` 中补录 `packages/lyric` 引用与修改声明。 | 依赖私有 `ParsedLyrics`（毫秒 `Int`），须重构为直接输出 `MelismaModel.LyricsDocument`（秒 `Double`）。 | • `QRC` XML 反转义当前仅替换 6 个固定实体，应补齐常见十进制/十六进制数字字符引用（如 `&#39;`）。<br>• `QRC` 内部可能带 `[ti:]/[offset:]` 头标签，应提取到 `document.metadata`。<br>• `LQE` 分节头中的 `language@...` 之前未透传至 `LyricTextLayer.language`，迁移时须补齐。<br>• `LYS` 属性 `6...8` 允许漏写闭合括号，须保留此容错。 | `LocalLyricsFormatTests` 覆盖 YRC、QRC（纯文本+XML）、LYS（属性 4/5/8）、LQE、LRC-A2；**`LYL` 仅覆盖探测、缺少解析用例**；缺少 LRC-A2 无词标签行回退与异常数字容错用例。 |
| **同时间戳双语拆分器**<br>（`LRCTranslationSplitter`） | Muci 原创 | 原创，完全兼容 `AGPL-3.0-only` | 目前在文本层拆出两份 LRC 字符串再重复解析；迁移时升级为模型层 `BilingualLineFolder`，直接操作 `LyricsDocument.groups`。 | • 须严格保留防误伤门槛：无 3 行及以上同时间戳、成对数量 >= 2 且占比 >= 50%。<br>• 需验证逐词 LRC-A2 与普通逐行 LRC 双语成对场景。 | `LocalLyricsFormatTests` 覆盖成对拆分与偶发同时间戳不误拆；升级为模型层后须补充对 LYL/TTML 重复时间戳行与译文语言中性用例。 |
| **原生 LRC 转换与清洗服务**<br>（`LRCConverterService` / `TTMLConverter`） | Muci 原创（替代旧脚本的 Swift 实现） | 原创，完全兼容 `AGPL-3.0-only` | 1. 含 `LDDC` 硬编码文案、`"zh-CN"` 硬编码语言、`NSLocalizedString` 本地化 key。<br>2. 为单例 `actor`，且强耦合解析+清洗+合并+XML 拼接。<br>3. 须彻底拆解到 `LRCParser` + `LyricsRepairer` + `LyricsCleaner` + `LyricsTrackMerger`，移除单例与 `actor` 包装（全部纯值 `Sendable` 结构）。 | • **性能隐患**：原实现在 `parseLRCMetadata`、`parseTimeToSeconds`、`containsInfoKeyword`、`matchesInfoFieldLine`、`parseLRCLine`、`parseTranslationLRC` 等热路径循环内**逐行重复创建 `NSRegularExpression`**，迁移时必须全部提取为 `static let` 预编译正则。<br>• 原实现有两份近乎重复的 XML 拼装函数，迁出后统一由 `TTMLExporter` 承担。<br>• `[offset:]` 符号约定：正值提前（`t - offset`），需明确文档与测试。<br>• 需完整保留已验证回归护栏：含 `*` 逐字词段不被误删、连字符拟声词不被误判标题、片头 credit 不触发对唱、单汉字括号与日文引号不误判伴唱/对唱。 | `LRCConverterServiceRegressionTests`（6 个独立回归用例）+ `LocalLyricsFormatTests`（片头清洗、括号推断、说话人推断 3 组用例）；**缺少纯音乐占位拦截、多时间戳展开、显式空尾标签、负时间钳位、重叠裁切等专项测试**。 |
| **TTML 写入与正则清洗**<br>（`TTMLLyricsWriter` / `LyricsFormatSupport.sanitizeTTML`） | Muci 原创 | 原创，完全兼容 `AGPL-3.0-only` | `TTMLLyricsWriter` 依赖 `ParsedLyrics` 且硬编码 `"zh-CN"`；`sanitizeTTML` 直接用正则删改 XML 字符串。 | • 合并 `sanitizeTTML` 的独有词表（如 `填词`、`谱曲`、`民谣吉他`、`卡宏鼓`、`厂牌`、`经纪人`、`插画`、`（原唱` 及曲末 10 行尾部制作人块）进入统一 `CreditLineRules`，淘汰正则改 XML。<br>• `TTMLExporter` 须补齐 Ruby、段落 `songPart`、`amll:meta`、`isObscene`/`emptyBeat` 输出与 `TTMLDecoder` 往返一致性。 | `LocalLyricsFormatTests` 覆盖基础 TTML 输出（翻译/伴唱/对唱）；**`sanitizeTTML` 目前零单元测试**，TTML 全特性往返与 LRC/LRC-A2 导出均为新增测试面。 |
| **明确不迁移的宿主业务代码** | Muci 业务层 | — | `LocalLyricsImporter`（安全作用域文件选择与同名侧车优先级）、`LyricsEditorInput`（编辑框 UI 校验）、`LyricsSearchHelper`、`MusicAppLyricsCache`、`LDDCClient` 等全部保留在宿主仓库，改为调用 `MelismaFormats` 公开 API。 | — | — |

---

## 7. `MelismaFormatsTests` 单元测试矩阵与静态门禁

### 7.1 单元测试矩阵

| 测试套件 | 核心覆盖用例 |
|---|---|
| **`TextDecodingAndDetectionTests`** | • UTF-8（含/无 BOM）、UTF-16 LE/BE、GB18030、Big5、Shift_JIS、`\r\n`/`\r` 规范化、非法字节返回 `nil`。<br>• 全部 8 种格式嗅探及重叠优先级（LQE > LYS > LRC、YRC > QRC > LYL、LRC-A2 > LRC、`<tt:tt>` 前缀与大小写）。<br>• 纯无时间轴文本（`.missingTimeline`）、未知带时间标签文本（`.unrecognizedFormat`）、空白输入（`.emptyInput`）。 |
| **`ParsersFidelityTests`** | • **TTML**：复用 `MelismaTTML.TTMLDecoder` 透传 `.amllAbsolute` 与 `.w3cRelative`，错误包装为 `.ttmlDecoding`。<br>• **LRC**：头标签提取到 `metadata`、`[offset:]` 仅记录不应用、多时间戳展开、无尾标签行保持 `isOpen == true`、有空尾标签/紧邻空时间戳行闭合为 `isOpen == false`、方括号逐词 LRC 词切分与词间空格保留、中间零时长标点词保留。<br>• **LRC-A2**：`<time>` 逐词与空白词保留、无词标签行回退为 `isOpen == true`。<br>• **YRC**：跳过 JSON 制作人行、词时间与整行括号 `isBackground = true`（`.raw` 下保留独立分组）。<br>• **QRC**：纯文本与 `<QrcInfos>` 容器解包、XML 实体与数字引用反转义、头标签提取。<br>• **LYS / LYL / LQE**：LYS `0...8` 全部属性位（含漏闭合右括号）、LYL 显式起止与伴唱、LQE 三分节含 `language@...` 标签。 |
| **`RepairTests`** | • `applyOffsetMetadata` 正负偏移计算、负值钳位至 `0`、消费 `offset` 键保证二次执行幂等。<br>• 非有限数/负值/倒挂区间（`isMalformed`）修复与行区间包络扩展。<br>• 相邻词重叠与末词越过下一行裁切。<br>• `closeOpenLines` 闭合未闭合行（`end == nil`）且默认在 `mediaDuration == nil` 时保留末行 `end == nil`（仅显式提供 `fallbackLastLineDuration` 时闭合），绝不篡改显式零时长标点词（`end == start`）。<br>• 词首前导空格迁移至前一词尾部、空白行剔除。<br>• 独立 `isBackground` 分组挂靠到前一主行（含连续两个背景行时第二行保持独立）。<br>• 稳定时间排序与 `mediaDuration` / `declaredTimingMode` / `sourceID` 保真校验。 |
| **`CleanAndInferTests`** | • 同时间戳双语折叠：常规双语成对折叠、偶发同时间戳不误拆、3 行同时间戳不误拆、中性默认语言标签。<br>• 制作人/版权/水印清洗：片头 25 行延伸块、曲末 10 行尾部块、中英双语字段与紧凑前缀、`歌名 - 歌手`（元数据匹配 + 无元数据启发式）、**防误伤回归**（含 `*` 逐字词段、连字符拟声词 `Noo-nah-nah`、含句末标点或动词的真实歌词、TTML 解码后直接清洗）。<br>• 纯音乐占位检测：1~2 行命中并置 `isInstrumentalPlaceholder = true`、`dropInstrumentalPlaceholder` 控制清空 vs 保留（均不抛错）、长歌词正文出现“纯音乐”不误判。<br>• 长间奏截断：仅截断 `isOpen == true` 且超阈值的行；正常相邻行平滑衔接；作者显式闭合的长行（`isOpen == false`）绝不被截断。<br>• 角色推断：多歌手独立头行与行内前缀（`Jay：`、`aMEI：`、`合：`、`GuestA/B`）、单一说话人不误触发、制作人字段（即使关闭 `stripCreditLines`）与“他说：”类动词不误触发；括号行内伴唱与整行对唱、单 CJK 汉字与 `(间奏)` 及 `「...」` 护栏。 |
| **`TrackMergerTests`** | • 5 档容差评分匹配（精确 / 提前 / 行窗口内 / 兜底 / 扩展提前 8s）。<br>• `//` 注释行与副轨制作人行跳过、副轨自身 `[offset:]` 独立应用。<br>• 伴唱译文末尾括号自动拆分至 `background.translations`。<br>• 跨格式合并：YRC 主轨 + LRC 翻译轨 + LRC 罗马音轨。 |
| **`PipelineAndPresetsTests`** | • `.raw` / `.standard` / `.playback` 三档预设行为矩阵对照。<br>• 权威执行序验证：片头清洗 + 双语折叠 + 长间奏截断 + 闭合 + 括号推断 + 副轨合并联合场景无错位、不吞间奏。<br>• 对已在内存的 `LyricsDocument` 执行 `process(_ document:)`。<br>• 零 XML 往返验证：解析并处理产出的 `LyricsDocument` 与 `MelismaModel` 类型完全一致。 |
| **`ExporterAndDiagnosticsTests`** | • **TTML 往返**：包含逐字、逐行、伴唱、对唱、多语翻译、罗马音、Ruby、`songPart`/`blockIndex`、`amll:meta`、`isObscene`/`emptyBeat`、`<br/>` 换行的文档，导出 TTML 后经 `MelismaTTML.TTMLDecoder` 重新解码保持语义等价；紧凑模式与 `prettyPrintXML` 均合法；未闭合行导出自动闭合且上报 `.openLineAutoClosed`。<br>• **LRC 导出**：`centiseconds` / `milliseconds` 精度、`sameTimestamp` / `omitTranslations`、元数据头、**精确有损诊断**（纯逐行无扩展特性文档 `isLossless == true`；含逐字/伴唱/对唱/Ruby 的文档准确列出对应 `LyricsExportLossKind` 与 `affectedCount`）。<br>• **LRC-A2 导出**：逐字 `<time>` 输出重新经 `LRCA2Parser` 解析往返一致，不误报 `.wordTiming` 丢失。 |
| **`CrossModuleExportTests`** | • 独立校验仅 `import MelismaFormats` 可直接命名并构造 `LyricsDocument` / `LyricRange` / `TTMLDecoder`；与 `MelismaKit`、`MelismaModel` 同时导入时类型严格同一、Swift 5 与 Swift 6 模式下零警告。 |

### 7.2 自动化静态架构门禁（纳入 `Validation.md` / CI）

1. **纯 `Foundation` 门禁**：`Sources/MelismaFormats/` 内禁止出现 `import AppKit`、`import UIKit`、`import SwiftUI`、`import CoreText`、`import QuartzCore`、`import Metal`、`import AVFoundation` 或 `import MelismaKit`。
2. **禁止 `@_exported`**：`Sources/MelismaFormats/` 内禁止出现 `@_exported`。
3. **单一 `TTMLDecoder`**：全仓库仅 `Sources/MelismaTTML/` 存在 `struct TTMLDecoder` 定义。
4. **零宿主污染**：`Sources/MelismaFormats/` 与测试代码外公开 API 中禁止出现 `LDDC`、`KMGCCC`、`Muci`、`MeloX`、`zh-CN` / `zh-Hans` 硬编码默认值。
5. **跨平台构建**：macOS 与 iOS Simulator 均须 0 warning 全量通过 `MelismaFormatsTests`。
