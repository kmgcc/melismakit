[简体中文](FORMATS.md) | [English](en/FORMATS.md)

# MelismaFormats

`MelismaFormats` 是纯 Swift 歌词解析、修复、清洗、副轨合并与导出模块，面向命令行转换工具、后台曲库导入服务和播放器。它将 TTML、LRC、LRC-A2、YRC、QRC、LYS、LYL、LQE、明文 KRC、SPL、SRT、WebVTT 统一解码为 `LyricsDocument`，并支持导出为 TTML、LRC 与 LRC-A2。

模块仅依赖 Foundation、`MelismaModel` 与内部 TTML 解码实现，不依赖 SwiftUI、AppKit、UIKit、Metal 或 AVFoundation。在 macOS 15+、iOS 18+ 与 iPadOS 18+ 上行为完全一致，无 GPU 环境也可独立运行。

## 安装与导入

在 `Package.swift` 中添加 `MelismaKit` 依赖，并将 `MelismaFormats` 链接到目标：

```swift
// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "LyricsTool",
    platforms: [.macOS(.v15), .iOS(.v18)],
    dependencies: [
        .package(url: "https://github.com/kmgcc/melismakit.git", from: "1.0.0"),
    ],
    targets: [
        .executableTarget(
            name: "LyricsTool",
            dependencies: [
                .product(name: "MelismaFormats", package: "melismakit"),
            ]
        ),
    ]
)
```

在代码文件中导入 `MelismaFormats` 即可访问全部模型类型与 TTML 解码类型，无需单独再链接或导入 `MelismaModel`：

```swift
import Foundation
import MelismaFormats
```

`MelismaFormats` 通过公开 `typealias` 重导出了 `MelismaModel` 的 10 个核心类型（`LyricsDocument`、`LyricGroup`、`LyricLine`、`LyricWord`、`RubySyllable`、`LyricTextLayer`、`LyricRange`、`LyricsTimingMode`、`LyricsDiagnostic`、`LyricsMetadataKey`），以及 `TTMLDecoder`、`TTMLDecoderOptions`、`TTMLTimingProfile` 与 `TTMLDecodingError`。

## 支持格式与字符编码检测

### 输入格式

使用 `LyricsImporter` 可以导入全部 12 种输入。它根据内容识别格式；SPL 和只有行时间的 KRC 需要提示。原有 `LyricsParser.parse`、`LyricsFormat` 与 `LyricsFormatDetector.detect(in:)` 仍按 1.x 原来的 8 种格式工作，已有的完整 `switch` 不必修改。

```swift
let imported = try LyricsImporter().parse(data) // 字节或字符串
let prepared = try LyricsPipeline(.standard).process(imported: imported)
let converted = try LyricsConverter().convert(imported: imported, to: .lrc)
```

`imported.format` 和后两者的 `inputFormat` 给出实际输入类型。新增格式没有对应的旧枚举值，因此旧属性 `detectedFormat` 为 `nil`，不会误报成 LRC。若需合并新格式副轨，请先导入，再通过 `.document(side.document)` 传给管线。格式提示类型是可扩展的 `LyricsInputFormat`：老格式写作 `.init(.ttml)`，新增格式直接写作 `.krc` 等。

| 格式 | 输入标识 | 典型语法 | 常见扩展名 | `supportsWordTiming` |
|---|---|---|---|---|
| TTML | `.ttml` | `<tt ...><body><div ...><p ...>`，支持 AMLL 绝对时间与 W3C 相对时间 | `.ttml`, `.xml` | `true` |
| LQE | `.lqe` | `[Lyricify Quick Export]` 或 `[lyrics: format@...]` 多段容器，含翻译/音译段 | `.lqe` | `true` |
| KRC | `.krc` | `[start,dur]<relativeStart,dur,flag>text`：行起点与词相对起点、时长均为毫秒 | `.krc` | `true` |
| SPL | `.spl`（显式） | 方括号、尖括号混合逐字时间、延迟首词、译文及结束标记 | `.spl`、`.lrc` | `true` |
| SubRip | `.srt` | 逐条字幕起止时间，多行正文保留换行 | `.srt` | `false` |
| WebVTT | `.webVTT` | `WEBVTT` 文件头、字幕条目及行内时间戳 | `.vtt` | `true` |
| YRC | `.yrc` | `[start,dur](wStart,wDur,0)text`（网易云逐字格式） | `.yrc` | `true` |
| QRC | `.qrc` | `[start,dur]text(wStart,wDur)`，支持 `<QrcInfos>` XML 包装 | `.qrc` | `true` |
| LYS | `.lys` | `[prop]text(wStart,wDur)`（Lyricify Syllable，含对唱/背景声部属性位） | `.lys` | `true` |
| LYL | `.lyl` | `[startMs,endMs]text`（Lyricify Lines） | `.lyl` | `false` |
| LRC-A2 | `.lrcA2` | `[mm:ss.xxx]<mm:ss.xxx>word<mm:ss.xxx>`（尖括号逐字增强 LRC） | `.lrc`, `.alrc` | `true` |
| LRC | `.lrc` | `[mm:ss.xx]line`、多时间戳复用 `[t1][t2]line`、行内方括号逐字 `[t1]w1[t2]w2[t3]` | `.lrc` | `false` |

说明：`.lrc` 的 `supportsWordTiming` 为 `false`，表示标准 LRC 语法本身不保证逐字语义；但 `LRCParser` 在遇到行内方括号逐字语法（如 `[00:10.00]Hel[00:10.30]lo[00:11.00]`）时仍会解析出带词级时间范围的 `LyricWord` 并将该行 `isWordTimed` 设为 `true`。

只有一段文字的行（如 `[00:03.00]Yeah[00:04.00]`）单看语法无法区分逐字与逐行，由整份文件决定：逐字行数不少于“一段多词”的行数时视为逐字歌词，这类行也标记 `isWordTimed = true`。没有明确结尾的行，以及与前面某行起点相同的行（通常是译文或音译）不标记。

需要手动检测格式或判断文本是否包含时间标签时，可直接调用 `LyricsFormatDetector`：

```swift
import MelismaFormats

let detected = LyricsFormatDetector.detectInputFormat(in: rawText)
let priority = LyricsFormatDetector.inputDetectionOrder
```

#### 文件导入边界

- **KRC**：直接导入明文或有权使用的文本导出。逐词标记可自动识别；若只有行时间，使用 `LyricsImporter(format: .krc)`，避免和 LYL 混淆。`language` 的 Base64 JSON 可恢复逐行翻译与逐词音译；无法确定行、词对应关系时保留原文并返回诊断。`krc1` 二进制容器会明确报错，不在线取词或解除保护。`offset` 保留给修复阶段处理，无需预先平移时间。
- **[SPL](https://moriafly.com/standards/spl.html)**：显式使用 `.spl`（Playground 导入 `.spl` 时自动选择）。普通 LRC 仍按原规则处理，不会因为相同时间戳就合并对唱。SPL 识别同起点或紧邻的无时间戳译文、独立结束标记及延迟首词；忽略合法的独立 `awlrc` 兼容字段。不指定结束时间时采用下一句起点，最后一句保持开放。
- **SRT / [WebVTT](https://www.w3.org/TR/webvtt1/)**：保留起止时间与换行，WebVTT 另保留段内递增时间戳。保留 WebVTT 正文中的空格行，解析 HTML 字符引用一次；不渲染样式、注释、区域和位置，也不把注音文本当作主歌词。只能导入，目标格式仍为 TTML、LRC 或 LRC-A2；检查 `exportResult.diagnostics` 了解目标格式的损失。
- 文件过大、单行或单条字幕过大、重复标记展开过多时会停止解析。可用 `try LyricsTextDecoder.decode(data, maximumBytes: limit)` 在编辑器里预览相同的文本和错误。无法读取、超出输入大小等通用错误仍为 `LyricsFormatError`；受保护的容器、结构错误和展开超限则为 `LyricsImportError`。
- **扩展名不等于方言**：按 [AMLL 格式清单](https://amll.dev/en/guides/lyric/quickstart)，Playground 将 `.alrc` 作为 LRC-A2 的文件名别名，不额外计算一种格式。未承诺完整兼容 ESLyric 或另行定义的历史 ALRC 方言。ID3 SYLT/USLT 属于音频标签，应先在宿主读取；帧单位不可直接当作毫秒。ASS/SSA、TRC/KSC 与仍在发展的 SXF 不在当前导入范围。

Playground 的输入选择器和示例覆盖 `LyricsInputFormat.allCases` 中的所有格式；该列表包含需要手动指定的格式，和自动识别优先级不同。

### 输出格式

`LyricsExportFormat` 支持 3 种导出格式：

| 输出格式 | `LyricsExportFormat` | 输出能力 |
|---|---|---|
| TTML | `.ttml` | AMLL 绝对时间 TTML，支持逐字、背景人声 `x-bg`、对唱 `ttm:agent`、翻译 `x-translation`、音译 `x-roman`、注音 `tts:ruby`、段落 `itunes:song-part`、词级 `amll:obscene` / `amll:empty-beat` 与元数据 |
| LRC | `.lrc` | 标准逐行 LRC，可选同时间戳双语输出与厘秒/毫秒精度，输出 `[ti:]/[ar:]/[al:]/[by:]/[offset:]/[tool:]` 头标签 |
| LRC-A2 | `.lrcA2` | 尖括号逐字增强 LRC，逐字行输出 `<mm:ss.xxx>word<mm:ss.xxx>`，逐行内容回退为普通 LRC 行 |

### 原始字节编码自动解码

`LyricsTextDecoder.decode(_ data: Data) -> String?` 负责将历史歌词文件的原始字节转为规范化的 UTF-8 Swift `String`。解码按以下顺序执行：

1. 检查字节顺序标记（BOM）：依次匹配 UTF-8 BOM（`EF BB BF`）、UTF-16 LE BOM（`FF FE`）、UTF-16 BE BOM（`FE FF`）。
2. 无 BOM 时依次尝试以下编码：UTF-8、GB18030（`GB_18030_2000`）、Big5、Shift_JIS、EUC-KR。
3. 移除所有 `U+FEFF`（包括行首与内嵌 BOM），并将 `\r\n` 与 `\r` 统一规范化为 `\n`。

若所有候选编码均无法解码该字节序列，`LyricsTextDecoder.decode(_:)` 返回 `nil`，`LyricsParser` 会据此抛出 `LyricsFormatError.unreadableEncoding`。

## 一步完成格式转换

仅需将歌词文本或原始文件字节转换为目标格式时，使用 `LyricsConverter`。它在内部组合 `LyricsPipeline` 与 `LyricsExporter`，不会引入第二套解析或序列化逻辑。

### 最小同步转换

```swift
import Foundation
import MelismaFormats

let yrcText = """
[1000,2500](1000,1000,0)Hello (2000,1500,0)world
"""

let result = try LyricsConverter.convert(yrcText, to: .ttml)
print("检测格式: \(result.detectedFormat?.rawValue ?? "unknown")")
print("是否无损: \(result.isLossless)")
print(result.text)
```

直接读取磁盘字节并保留自动编码检测时，传入 `Data`：

```swift
let fileData = try Data(contentsOf: fileURL)
let result = try LyricsConverter.convert(fileData, to: .lrcA2)
```

### 为什么默认配置是 `.standard`

`LyricsConverter` 的默认管线配置是 `LyricsPipelineConfiguration.standard`，与播放器管线 `LyricsPipeline` 的默认配置（`.playback`）不同：

- `.standard` 执行确定性的结构与时间修复（应用 `[offset:]`、处理异常时间、修复行内重叠、补全中间开放行结束时间、清理首尾空白并按时间排序、挂载独立背景行），但**不删除**作词作曲制作人员行、片头 `歌名 - 歌手` 行或纯音乐占位行，也不截断长间奏。格式转换工具默认应当保留原文行。
- 需要零修改的原始解析结果时，传入 `configuration: .raw`。
- 需要面向播放器展示的清洗（折叠双语、剥离制作人员信息、清除纯音乐占位、截断开放行长间奏）时，显式传入 `configuration: .playback`。

### 异步转换、自定义选项与附带副轨

在后台线程执行转换并响应 Swift 结构化并发取消，使用 `convertAsync`；附带翻译或音译文件时，通过 `sideTracks` 传入：

```swift
import Foundation
import MelismaFormats

func convertToFormattedTTML(
    primaryData: Data,
    translationText: String
) async throws -> LyricsConversionResult {
    var exportOptions = LyricsExportOptions()
    exportOptions.prettyPrintXML = true
    exportOptions.defaultTranslationLanguage = "zh-Hans"

    let translationTrack = LyricsSideTrackInput(
        source: .text(translationText),
        mergeOptions: LyricsTrackMergeOptions(role: .translation, language: "zh-Hans")
    )

    return try await LyricsConverter.convertAsync(
        primaryData,
        to: .ttml,
        sideTracks: [translationTrack],
        configuration: .standard,
        exportOptions: exportOptions
    )
}
```

也可以实例化 `LyricsConverter(configuration:exportOptions:)` 后反复调用实例方法 `convert(_:to:sideTracks:)` 或 `convertAsync(_:to:sideTracks:)` 复用配置。

### `LyricsConversionResult` 字段

| 属性 | 类型 | 说明 |
|---|---|---|
| `text` | `String` | 序列化后的目标格式文本（转发自 `exportResult.text`） |
| `format` | `LyricsExportFormat` | 目标输出格式 |
| `detectedFormat` | `LyricsFormat?` | 解析阶段识别出的输入格式 |
| `document` | `LyricsDocument` | 管线处理完成、导出前的中间文档 |
| `diagnostics` | `[LyricsExportDiagnostic]` | 导出阶段产生的有损转换或自动闭合诊断列表 |
| `isLossless` | `Bool` | `diagnostics.isEmpty` 的简写，表示导出未触发任何有损诊断 |
| `content` | `LyricsContent` | 歌词、纯音乐占位或空结果，保存 `text` 前应先检查 |
| `pipelineResult` | `LyricsPipelineResult` | 完整管线输出，含 `repairReport`、`cleanReport`、`mergeReports`、`skippedSideTracks` |
| `exportResult` | `LyricsExportResult` | 完整导出输出 |

## 播放器完整管线处理

播放器需要结构化文档 `LyricsDocument`（供引擎同步或 UI 渲染）以及各阶段的审计报告时，使用 `LyricsPipeline`。它按固定的 8 阶段因果顺序编排解析、修复、清洗与副轨合并：

1. **解析主轨与全部副轨**：通过 `LyricsParser` 解析输入文本/字节及 `sideTracks`。副轨无法解析时略去该轨并记入 `skippedSideTracks`，主歌词照常处理；只有主轨解析失败才抛出错误。
2. **修复阶段 A**：应用 `[offset:]`、钳位非有限或负值时间、清理首尾空白并转移词首空格、按起始时间稳定排序。此阶段刻意保留开放行标记（`range.isOpen == true`），供后续间奏截断判断。
3. **清洗阶段 A**：同时间戳译文与音译折叠、制作人员/版权/片头标题行剥离、纯音乐占位检测与清除、多说话人对唱前缀推断。
4. **间奏截断与修复阶段 B**：对仍处于 `isOpen` 状态的逐行歌词执行长间奏截断；随后闭合剩余开放行与开放词、裁剪时间重叠、扩展闭合行边界覆盖可见词、将独立背景人声行挂载到前一行 `LyricGroup.background`。
5. **清洗阶段 B**：行内括号背景人声拆分与整行圆括号对唱推断。
6. **副轨合并**：通过 `LyricsTrackMerger` 将翻译与音译文档按 5 级容差打分 1 对 1 挂载到主文档。
7. **清洗阶段 C**：跨行圆括号合并为背景人声。放在副轨合并之后，使两行译文仍能按各自时间戳匹配。
8. **文档指标收敛**：校验 `mediaDuration` 合法性；当文档非空且 `recomputeDocumentMetrics == true` 时，将 `declaredTimingMode` 同步为 `effectiveTimingMode`，同时保留 `sourceID`。

### 预设对比

`LyricsPipeline` 默认使用 `.playback`。三种 `LyricsPipelineConfiguration` 预设的组合如下：

| 预设 | `parse` | `repair` | `clean` | 适用场景 |
|---|---|---|---|---|
| `.raw` | 默认 `LyricsParseOptions()` | `.none` | `.none` | 原始无损解析、单元测试、编辑器导入 |
| `.standard` | 默认 `LyricsParseOptions()` | `.standard` | `.none` | 格式转换、曲库入库、需保留制作人员信息 |
| `.playback` | 默认 `LyricsParseOptions()` | `.standard` | `.playback` | 播放器实时显示与时间同步 |

### 播放器典型用法与结构化并发取消

```swift
import Foundation
import MelismaFormats

func loadLyricsForPlayer(
    primaryData: Data,
    translationData: Data?,
    romanizationText: String?,
    trackTitle: String?,
    trackArtist: String?
) async throws -> LyricsPipelineResult {
    var config = LyricsPipelineConfiguration.playback
    config.clean.trackTitleHint = trackTitle
    config.clean.trackArtistHint = trackArtist
    config.clean.pairedBilingualTranslationLanguage = "zh-Hans"

    var sideTracks: [LyricsSideTrackInput] = []
    if let translationData {
        sideTracks.append(
            LyricsSideTrackInput(
                source: .data(translationData),
                mergeOptions: LyricsTrackMergeOptions(role: .translation, language: "zh-Hans")
            )
        )
    }
    if let romanizationText {
        sideTracks.append(
            LyricsSideTrackInput(
                source: .text(romanizationText),
                mergeOptions: LyricsTrackMergeOptions(role: .romanization, language: "ja-Latn")
            )
        )
    }

    let pipeline = LyricsPipeline(config)
    return try await pipeline.processAsync(primaryData, sideTracks: sideTracks)
}
```

`processAsync`、`parseAsync`、`convertAsync` 与 `TTMLDecoder.decodeAsync` 均通过 `async let` 在调用方执行器之外执行 CPU 解析工作，并在进入、退出及各阶段循环内检查 `Task.checkCancellation()`。外部 `Task` 被取消时，调用方会收到 `CancellationError`。

如果已有内存中的 `LyricsDocument`，可调用同步方法 `pipeline.process(document, sideTracks: ...)` 直接执行第 2 至第 8 阶段（结果的 `detectedFormat` 为 `nil`）。

### 读取结果：`content` 与 `skippedSideTracks`

用 `result.content` 取得歌词。它把三种结果放进一个枚举，编译器会要求处理每一种，不会把纯音乐占位或空文档当成歌词：

```swift
switch result.content {
case .lyrics(let document):
    show(document)
case .instrumentalPlaceholder:
    showInstrumental()
case .empty:
    showNoLyrics()
}

for skipped in result.skippedSideTracks {
    print("第 \(skipped.index) 条副轨（\(skipped.role.rawValue)）未使用：\(skipped.error.localizedDescription)")
}
```

`result.document` 与 `result.cleanReport.isInstrumentalPlaceholder` 仍然可用。`mergeReports` 与传入的 `sideTracks` 一一对应，被略去的副轨对应一份全为 0 的报告。

### 解析阶段选项与独立调用

需要绕过管线仅执行原始解析时，直接实例化 `LyricsParser()`：

```swift
let parser = LyricsParser()
let options = LyricsParseOptions(
    format: nil,               // nil 时自动检测
    ttmlProfile: .absolute,
    maxInputBytes: 10 * 1024 * 1024
)
let parsed: LyricsParseResult = try parser.parse(rawData, options: options)
```

`LyricsParser` 提供 `parse(_ text:)`、`parse(_ data:)`、`parseDocument(_ text:)`、`parseDocument(_ data:)`、`parseAsync(_ text:)` 与 `parseAsync(_ data:)`。

仅需解析 TTML 且要自定义 XML 最大嵌套深度时，可直接使用重导出的 `TTMLDecoder`：

```swift
let decoder = TTMLDecoder(
    options: TTMLDecoderOptions(
        profile: .w3cRelative,
        maximumInputBytes: 5 * 1024 * 1024,
        maximumElementDepth: 48
    )
)
let document = try decoder.decode(ttmlData)
```

### 修复阶段行为与报告

`LyricsRepairer` 对文档执行确定性、幂等的结构与时间修复，返回 `(document: LyricsDocument, report: LyricsRepairReport)`：

- **应用 `[offset:]`**：读取 `document.metadata[LyricsMetadataKey.offset]`（单位毫秒，正值使歌词提前），平移所有主行、背景行、词、注音与逐字副层时间（负值钳位到 `0`），并移除该 metadata 键以保证重复调用幂等。若上游已预偏移时间戳，将 `applyOffsetMetadata` 设为 `false`。
- **处理异常时间**：负值与非有限时间钳位到 `0`，倒置区间修正为零时长。晚于 100 小时的时间视为损坏（如 `[9000000000000000:00.00]`）：起点损坏的行会被丢弃并计入 `droppedImplausibleLineCount`，结尾损坏的行按没有结尾处理。所有行都损坏时保留原文。
- **闭合开放行**：对 `range.isOpen == true` 的行，优先闭合到下一条非背景主行的起点；末行若存在 `document.mediaDuration` 则闭合到曲目时长，否则使用 `fallbackLastLineDuration`（默认 `nil`，即保持末行开放）。逐字行没有结尾的末词按文本长度估算：每个音节或中日韩字符 0.35 秒，不短于 `fallbackLastWordDuration`、不超过 3 秒，也不越过下一主行起点。所有由修复器补全结束时间的行都会标记 `isEndEstimated = true`，避免 `LyricsDocument.reliableLyricEndTime` 将估算值误判为真实结束点。
- **修复重叠**：默认裁剪两类重叠，即同一行内相邻可见词的重叠，以及估算结尾（`isEndEstimated`）越过同一声部（相同 `agent` 与 `isDuet`）下一主行起点的部分。
  - 格式自带的词尾默认保留，即使它延续到下一行。YRC、QRC、LYS、LRC-A2 等格式明确写出每个词唱多久，这种重叠通常是延长音。
  - 需要各行互不重叠时，设置 `clipAuthoredTails = true`，会在同一声部下一主行起点处截断这些词尾。不同歌手交替进入不被视为重叠。
- **空白规范化与背景挂载**：移除首尾空白词，将词首水平空格并入前词末尾以保持拼接文本不变，丢弃空行；将独立的 `isBackground == true` 组挂载到紧邻前一个主组的 `background` 上。

### 清洗阶段行为与报告

`LyricsCleaner` 执行语义清洗与启发式角色推断，所有删行操作均记录在 `LyricsCleanReport.removedLines`（每条为 `LyricsRemovedLineRecord`，含 `originalIndex`、`startTime`、`text` 与 `reason: LyricsLineRemovalReason`）：

- **同时间戳折叠（`foldPairedBilingualLines`）**：将 LRC 中共享精确毫秒时间戳的行合并为主行与附加层。
  - 两行合并为主行 + `translations`。为避免误伤普通多声部歌词，仅在全部满足以下条件时触发：成组时间戳至少 2 组且占全部去重时间戳的 50% 以上；组内各行均无背景行、对唱标记、说话人前缀、已存在译文或逐字译文。
  - 三行识别为原文、音译、译文（后两行顺序不限，整份文件须一致），合并为主行 + `romanizations` + `translations`，音译可以是逐字的。除上述条件外，还要求至少 2 组的原文为中文、日文或韩文，并综合这些组判断：其中一列读起来像罗马音而另一列明显不像，音节数与原文相称，且随原文变化（反复的“la la la”不算）。
  - 三行组合无法确认，或任一时间戳达到 4 行时，整份文件保持原样。
- **制作人员与版权行剥离（`stripCreditLines`）**：结合 `document.metadata` 及外部传入的 `trackTitleHint` / `trackArtistHint`，识别片头 `歌名 - 歌手`（原因 `.introTitleHeader`）、前部连续制作人员块（前 25 行内）、正文版权/平台水印与末尾连续制作人员块（最多回扫 10 行，原因 `.creditLine`）。
  - 声部标签（`主唱：…`、`歌手甲：…`、`和声：…`、`Chorus: …` 等）位于歌词之间时保留；与其他制作人员行相连，或位于片头、片尾时仍会移除。`和声编写`、`人声录制` 等制作分工不受影响。
  - 平台声明一并移除，原因同为 `.creditLine`：AI 生成或翻译说明（`本歌词由…AI生成`）、免责说明（`歌词仅供参考`）、推广语（`10亿现金激励，千亿流量扶持！`）、来源声明（`本歌曲来自〖网易音乐人〗`）与联系邮箱（`合作：name＠example.com`）。来源声明须以 `本歌曲`、`该作品` 一类称呼开头，且来源是音乐平台或整体括在 `〖〗`、`【】` 内；含“来自”的普通歌词不受影响。单独一行 `仅供参考` 也可能是歌词，按声部标签的位置规则处理。
  - 用 `creditRules` 增减关键词与声明，见 [`LyricsCreditRules`](#lyricscreditrules)。
- **纯音乐占位检测（`detectInstrumentalPlaceholder` / `dropInstrumentalPlaceholder`）**：当文档仅含 1–2 行非空文本且匹配内置占位文本（如“纯音乐，请欣赏”、“Instrumental”）时，设置 `report.isInstrumentalPlaceholder = true`，`content` 随之为 `.instrumentalPlaceholder`；开启 `dropInstrumentalPlaceholder` 时清空 `document.groups`（不抛出错误），并将移除记录标为 `.instrumentalPlaceholder`。
- **长间奏截断（`truncateLongInterludes`）**：仅作用于开放的逐行歌词（`range.isOpen && !isWordTimed && !isBackground`），不修改原文已闭合的行。按中日韩字符数或词数估算演唱时长（范围 2.5–8.0 秒）；当距离下一主行起点超过“估算时长 + `interludeThreshold`”时，截断结束时间并标记 `isEndEstimated = true`。
- **启发式角色推断（默认全部关闭）**：
  - `inferSpeakerDuet`：检测全文档中至少 2 个不同的非制作人员说话人前缀（如 `男：`/`女：`/`合：`），映射到 `v1`/`v2` 与 `isDuet`，删除独立标签行（原因 `.standaloneSpeakerLabel`）。若文档已有 `agent` 或 `isDuet` 标记，则不覆盖。
  - `inferBracketBackground`：将行内圆括号片段拆分到 `LyricGroup.background`，并同步尝试拆分已有译文末尾的括号内容。忽略单个汉字或非人声提示（如“间奏”、“Solo”）。
    - 同时处理左右括号分处相邻两行的情况（如 `(Ooh, ooh` 与 `ooh, ooh)`）：去掉括号，将两行合并为一条背景行，保留逐字时间，并按语言拼接译文与音译。每个 `LyricGroup` 只有一个背景位置，因此合并为一条而不是两条。
    - 背景行挂到左括号前的同行文本；左括号位于行首时挂到前一主行。没有前一主行，或其背景位置已被占用时，成为独立的 `isBackground` 组。
    - 仅在两行声部相同、各自只含半个括号且右括号位于行尾时触发。两行之间，或与前一主行之间静默超过 4 秒时保留原文，避免主行在间奏中一直高亮。
    - 单独调用 `LyricsCleaner.clean` 后再用 `LyricsTrackMerger` 合并译文时，跨行括号已经合并，第二行译文可能错配；此时应先合并副轨，或直接使用 `LyricsPipeline`。
  - `inferBracketDuet`：将整行由圆括号包裹且未标注 `agent` 的非背景行标为 `isDuet = true`、`agent = "v2"`。

### 副轨合并机制

`LyricsTrackMerger` 将翻译或音译文档 1 对 1 挂载到主文档。合并前会先应用副轨自身的 `[offset:]`（可关闭），并跳过 `//` 开头注释行与制作人员行。

匹配按 5 级确定性打分（分数越低优先级越高，同分按主文档行序号升序），每个主组最多匹配一次：

1. **精确命中**：`|t_side - t_main| <= exactTolerance`（默认 `0.02` s），得分 `distance`。
2. **常规提前**：`0 < t_main - t_side <= earlyTolerance`（默认 `0.8` s），得分 `10 + lead`。
3. **行窗口内**：`t_side` 落在 `[t_main, nextMainStart)` 且 `distance <= max(fallbackTolerance, insideLineTolerance)`（`insideLineTolerance` 默认 `2.5` s），得分 `20 + distance`。
4. **双向兜底**：`distance <= fallbackTolerance`（默认 `1.2` s），得分 `30 + distance`。
5. **长提前兜底**：`earlyTolerance < t_main - t_side <= extendedEarlyTolerance`（默认 `8.0` s），用于匹配间奏后大幅提前的翻译，得分 `70 + lead`。

当 `role == .translation`、开启 `splitTrailingBackgroundParentheses`（默认 `true`）且匹配到的主组存在 `background` 时，译文末尾的圆括号子句会自动拆分到 `background.translations`。若副轨行本身具备有效逐字时间，合并后会保留为 `.timed([LyricWord])` 层。

## 导出与有损转换诊断

使用 `LyricsExporter` 将内存中的 `LyricsDocument` 序列化为 `.ttml`、`.lrc` 或 `.lrcA2`：

```swift
import MelismaFormats

let exporter = LyricsExporter()
var options = LyricsExportOptions()
options.lrcTimestampPrecision = .centiseconds
options.lrcBilingualMode = .sameTimestamp

let exported = try exporter.export(document, as: .lrc, options: options)
if !exported.isLossless {
    for diag in exported.diagnostics {
        print("[\(diag.kind.rawValue)] 影响 \(diag.affectedCount) 项: \(diag.message)")
    }
}
```

`LyricsExportResult.isLossless` 为 `true` 表示本次导出未触发任何支持检测的有损或自动改写诊断（不代表输入与输出字节完全一致）。

### 全部 11 种 `LyricsExportLossKind`

| 枚举值 | 触发格式 | 触发条件与含义 |
|---|---|---|
| `.wordTiming` | LRC, LRC-A2 | LRC 丢失所有逐字时间戳；LRC-A2 在存在词间空隙/重叠、末词早于行尾或时间戳无法在指定精度下精确表达时触发 |
| `.lineEndTime` | LRC, LRC-A2 | 显式行结束时间或超过 0.05 秒的间奏间隔无法被 LRC/LRC-A2 表示 |
| `.backgroundVocals` | LRC, LRC-A2 | 存在背景人声（`group.background != nil` 或 `main.isBackground == true`） |
| `.duetAlignment` | LRC, LRC-A2 | 存在对唱标记（`main.isDuet == true`） |
| `.rubyAnnotations` | LRC, LRC-A2 | 存在词级注音（`!word.ruby.isEmpty`） |
| `.translations` | TTML, LRC, LRC-A2 | 译文被选项关闭；LRC/LRC-A2 丢失背景译文、译文语言标签或逐字译文时间；TTML 内联逐字译文含开放/非法时间或词级附加属性 |
| `.romanizations` | TTML, LRC, LRC-A2 | LRC/LRC-A2 无法独立编码音译层；TTML 中关闭了音译或逐字音译含不可表达的属性/时间 |
| `.songStructure` | LRC, LRC-A2 | 存在歌曲结构段落标签（`main.songPart` 非空） |
| `.wordAttributes` | TTML, LRC, LRC-A2 | LRC/LRC-A2 丢失 `isObscene`、`emptyBeat`、`word.romanization`；TTML 词级 `<span>` 无法承载 `word.romanization`（TTML 音译通过 `x-roman` 副层表达） |
| `.metadata` | TTML, LRC, LRC-A2 | 关闭了 `includeMetadata`；或 LRC/LRC-A2 存在超出 `[ti:]/[ar:]/[al:]/[by:]/[offset:]/[tool:]` 的扩展元数据键 |
| `.openLineAutoClosed` | TTML | 导出 TTML 时发现存在开放行（`range.end == nil` 或非有限），导出器在内部临时副本上自动补全了 `end` 时间戳 |

### 为什么 LRC 转 TTML 会报告 `.openLineAutoClosed`

标准 LRC 行没有原生结束时间戳，解析后所有行的 `range.end` 均为 `nil`（`range.isOpen == true`）。即使使用 `LyricsConverter` 的默认 `.standard` 配置：

1. `LyricsRepairer` 会将前面各行闭合到下一行的起点，但当 `document.mediaDuration == nil` 且 `fallbackLastLineDuration == nil`（默认）时，**最后一行会刻意保持开放**以保留原始语义。
2. TTML 规范要求每个非空 `<p>` 都必须有有限的 `end` 或 `dur`。因此 `TTMLExporter` 在不修改调用方原文档的前提下，会对内部副本上的开放行自动补全结束时间（优先下一主行起点，其次 `mediaDuration`，最后按文本长度估算 2.5–8.0 秒），并记录 `.openLineAutoClosed`。

因此，LRC 转 TTML 后看到 `isLossless == false` 且仅包含 `kind == .openLineAutoClosed` 属于预期行为。若在导出前为文档设置真实的 `document.mediaDuration` 并在修复阶段闭合末行，可消除该诊断。

## 配置与错误参考

### `LyricsParseOptions`

| 属性 | 类型 | 默认值 | 说明 |
|---|---|---|---|
| `format` | `LyricsFormat?` | `nil` | 指定源格式；`nil` 时按内容自动识别 |
| `ttmlProfile` | `TTMLTimingProfile` | `.absolute` | 透传给 `TTMLDecoder` 的时间语义（`.absolute` 或 `.w3cRelative`） |
| `maxInputBytes` | `Int` | `10 * 1024 * 1024`（10 MB） | 最大允许输入字节数，初始化时钳位 `>= 1`（TTML 内部钳位 `>= 1024`） |

### `TTMLDecoderOptions`

| 属性 | 类型 | 默认值 | 说明 |
|---|---|---|---|
| `profile` | `TTMLTimingProfile` | `.absolute` | `.absolute` 为媒体绝对时钟；`.w3cRelative` 为 W3C 父节点相对时钟 |
| `maximumInputBytes` | `Int` | `10 * 1024 * 1024`（10 MB） | 最大 XML 输入字节数，钳位 `>= 1024` |
| `maximumElementDepth` | `Int` | `64` | 最大 XML 嵌套层级，钳位 `>= 8` |

### `LyricsRepairOptions`

| 属性 | 类型 | `.standard` 默认值 | `.none` | 说明 |
|---|---|---|---|---|
| `applyOffsetMetadata` | `Bool` | `true` | `false` | 应用并消费 `metadata["offset"]`（毫秒，正值提前） |
| `sanitizeTimingBounds` | `Bool` | `true` | `false` | 钳位负值/非有限时间、处理晚于 100 小时的损坏时间、修正倒置区间、扩展闭合行覆盖可见词 |
| `fixOverlaps` | `Bool` | `true` | `false` | 裁剪行内相邻词重叠，以及越过同声部下一行的估算结尾；下一个词的起点不晚于当前词时，当前词保留原时长 |
| `clipAuthoredTails` | `Bool` | `false` | `false` | 开启 `fixOverlaps` 时，连同格式自带、延续到同声部下一行的词尾一起裁剪 |
| `closeOpenLines` | `Bool` | `true` | `false` | 闭合开放行与逐字行内的开放词，闭合行标记 `isEndEstimated = true` |
| `fallbackLastLineDuration` | `Double?` | `nil` | `nil` | `mediaDuration == nil` 时开放末行的兜底时长（秒）；`nil` 保持末行开放 |
| `fallbackLastWordDuration` | `Double` | `0.5` | `0.5` | 逐字行开放末词的最短时长（秒），钳位 `>= 0.1`；较长的词按音节估算 |
| `normalizeWhitespace` | `Bool` | `true` | `false` | 清理首尾空白、转移词首空格、丢弃空行 |
| `attachBackgroundLines` | `Bool` | `true` | `false` | 将独立背景人声行挂载到前一行 `background` |
| `sortChronologically` | `Bool` | `true` | `false` | 按 `main.range.start` 稳定升序排序 |
| `recomputeDocumentMetrics` | `Bool` | `true` | `false` | 校验 `mediaDuration` 并将 `declaredTimingMode` 同步为 `effectiveTimingMode` |

### `LyricsCleanOptions`

| 属性 | 类型 | `.playback` 默认值 | `.none` | 说明 |
|---|---|---|---|---|
| `foldPairedBilingualLines` | `Bool` | `true` | `false` | 折叠同时间戳的译文，以及原文、音译、译文三行组合 |
| `pairedBilingualTranslationLanguage` | `String` | `""` | `""` | 折叠后译文层的语言标签 |
| `stripCreditLines` | `Bool` | `true` | `false` | 剥离制作人员、版权水印、平台声明与片头标题行 |
| `creditRules` | `LyricsCreditRules` | `.standard` | `.standard` | 增减 `stripCreditLines` 使用的关键词与声明 |
| `trackTitleHint` | `String?` | `nil` | `nil` | 外部曲目标题提示，与 `metadata["title"]` 联合判定片头行 |
| `trackArtistHint` | `String?` | `nil` | `nil` | 外部艺人提示，与 `metadata["artist"]` 联合判定片头行 |
| `detectInstrumentalPlaceholder` | `Bool` | `true` | `false` | 检测纯音乐占位歌词并标记 `isInstrumentalPlaceholder` |
| `dropInstrumentalPlaceholder` | `Bool` | `true` | `false` | 检测到纯音乐占位时清空 `document.groups` |
| `truncateLongInterludes` | `Bool` | `true` | `false` | 截断开放逐行歌词在长间奏前的结束时间 |
| `interludeThreshold` | `Double` | `4.0` | `4.0` | 触发间奏截断的额外静默阈值（秒），钳位 `>= 1.0` |
| `inferSpeakerDuet` | `Bool` | `false` | `false` | 从多说话人前缀推断对唱（需 >= 2 个不同说话人） |
| `inferBracketBackground` | `Bool` | `false` | `false` | 将行内或跨相邻两行的圆括号子句转为 `background` |
| `inferBracketDuet` | `Bool` | `false` | `false` | 将整行圆括号标记为 `isDuet = true` |

### `LyricsCreditRules`

仅在 `stripCreditLines` 开启时生效。关键词与短语忽略大小写、全半角、空格和标点。

| 属性 | 类型 | 默认值 | 说明 |
|---|---|---|---|
| `additionalKeywords` | `[String]` | `[]` | 额外的制作人员标签。`编舞` 会移除 `编舞：某某`、`编舞指导：某某` 与单独一行 `编舞`，在歌曲任何位置都生效；单字关键词须与整个标签相同 |
| `excludedKeywords` | `[String]` | `[]` | 停用的内置关键词。排除 `和声` 后保留 `和声：啦啦啦`，`和声编写：某某` 仍会移除；`@`、`Studio` 等水印关键词同样可以排除 |
| `removePlatformNotices` | `Bool` | `true` | 是否移除内置识别的平台声明 |
| `additionalNoticePhrases` | `[String]` | `[]` | 额外的声明文字，包含任一短语的行会被移除 |
| `additionalNoticePatterns` | `[String]` | `[]` | 额外的声明规则，为不区分大小写的 ICU 正则表达式；无效的表达式会被忽略 |

```swift
var config = LyricsPipelineConfiguration.playback
config.clean.creditRules.additionalKeywords = ["编舞"]
config.clean.creditRules.excludedKeywords = ["和声"]
config.clean.creditRules.additionalNoticePhrases = ["欢迎加入歌友会"]
config.clean.creditRules.additionalNoticePatterns = [#"QQ群\s*\d+"#]
```

### `LyricsTrackMergeOptions`

| 属性 | 类型 | 默认值 | 说明 |
|---|---|---|---|
| `role` | `LyricsTrackRole` | 必填 | `.translation` 或 `.romanization` |
| `language` | `String` | `""` | 合并后层的语言标签 |
| `applyOffsetMetadata` | `Bool` | `true` | 合并前先应用副轨自身的 `[offset:]` |
| `stripCreditLines` | `Bool` | `true` | 过滤副轨中的制作人员、版权行与平台声明 |
| `creditRules` | `LyricsCreditRules` | `.standard` | 副轨使用的关键词与声明；通过 `LyricsPipeline` 合并时，`.standard` 会沿用清洗选项中的 `creditRules` |
| `ignoreCommentLines` | `Bool` | `true` | 跳过 `//` 开头的翻译注释行 |
| `exactTolerance` | `Double` | `0.02` | 第 1 级精确匹配容差（秒），钳位 `>= 0` |
| `earlyTolerance` | `Double` | `0.8` | 第 2 级常规提前容差（秒），钳位 `>= 0` |
| `insideLineTolerance` | `Double` | `2.5` | 第 3 级行窗口内最大距离（秒），钳位 `>= 0` |
| `fallbackTolerance` | `Double` | `1.2` | 第 4 级双向兜底容差（秒），钳位 `>= 0` |
| `extendedEarlyTolerance` | `Double` | `8.0` | 第 5 级间奏后大提前容差（秒），钳位 `>= 0` |
| `splitTrailingBackgroundParentheses` | `Bool` | `true` | 主组含 `background` 时拆分译文末尾括号到背景译文 |

### `LyricsExportOptions`

| 属性 | 类型 | 默认值 | 说明 |
|---|---|---|---|
| `defaultTranslationLanguage` | `String` | `""` | 译文层 `language` 为空时的回退语言标签（TTML 中为空则省略 `xml:lang`） |
| `includeMetadata` | `Bool` | `true` | 是否导出元数据标签 |
| `includeTranslations` | `Bool` | `true` | 是否导出翻译层 |
| `includeRomanizations` | `Bool` | `true` | 是否导出音译层 |
| `prettyPrintXML` | `Bool` | `false` | TTML 是否输出缩进与换行（默认单行紧凑输出） |
| `lrcBilingualMode` | `LRCBilingualExportMode` | `.sameTimestamp` | LRC/LRC-A2 译文模式：`.sameTimestamp` 或 `.omitTranslations` |
| `lrcTimestampPrecision` | `LRCTimestampPrecision` | `.milliseconds` | LRC/LRC-A2 时间精度：`.milliseconds`（3 位）或 `.centiseconds`（2 位） |

### 错误类型

#### `LyricsFormatError`

| 枚举值 | 触发条件 | 处理建议 |
|---|---|---|
| `.emptyInput` | 输入字节为空或文本仅含空白 | 跳过解析或提示无歌词 |
| `.inputTooLarge(byteCount:limit:)` | 输入超过 `maxInputBytes` | 拒绝超大异常文件，或在可信来源下调高 `maxInputBytes` |
| `.unreadableEncoding` | UTF-8/UTF-16/GB18030/Big5/Shift_JIS/EUC-KR 均无法解码 | 检查文件是否为二进制损坏数据或加密载荷 |
| `.missingTimeline` | 文本不含任何可识别的时间标签（纯文本歌词） | 按无时间轴静态歌词展示，不进入同步管线 |
| `.unrecognizedFormat` | 文本包含时间标签，但不符合 8 种已知格式 | 检查输入格式或通过 `LyricsParseOptions.format` 显式指定 |
| `.emptyLyrics` | 非 TTML 格式解析后无任何有效歌词行 | 视为无可用歌词（注：TTML 允许空 `<body>` 文档） |
| `.ttmlDecoding(TTMLDecodingError)` | TTML XML 或时间解析失败 | 检查底层 `TTMLDecodingError` |
| `.unsupportedExportFormat(LyricsFormat)` | 请求不支持的导出目标 | 仅支持 `LyricsExportFormat` 中的 `.ttml`、`.lrc`、`.lrcA2` |

#### `TTMLDecodingError`

| 枚举值 | 触发条件 |
|---|---|
| `.inputTooLarge(byteCount:limit:)` | XML 字节数超过 `maximumInputBytes` |
| `.nestingTooDeep(limit:)` | XML 元素嵌套超过 `maximumElementDepth` |
| `.externalEntitiesDisallowed` | 包含 `<!DOCTYPE` 或外部/内部实体声明（安全防护，禁止 XXE） |
| `.invalidXML(String)` | XML 语法错误或标签未闭合 |
| `.unexpectedRoot(String)` | 根元素不是标准 TTML 命名空间下的 `<tt>`（`.w3cRelative` 下同时禁止无命名空间时间节点） |
| `.missingBody` | 缺少 `<body>` 元素 |
| `.invalidTiming(String)` | 时间格式非法、不支持非 `media` 的 `timeBase`、`end < begin`（AMLL 下超过 50 ms 倒置）或非空行缺少 `end`/`dur` |

## 平台差异与常见问题

`MelismaFormats` 仅使用 Foundation 与 CoreFoundation 编码转换表，在 macOS、iOS 与 iPadOS 上无平台 API 差异，也不需要任何图形或音频框架权限。

### 纯音乐文件没有抛出错误，但 `groups` 为空

在 `.playback` 配置下，`LyricsCleaner` 检测到纯音乐占位行（如“纯音乐，请欣赏”）且 `dropInstrumentalPlaceholder == true` 时，会清空 `document.groups` 并设置 `result.cleanReport.isInstrumentalPlaceholder = true`，不会抛出 `.emptyLyrics`。读取 `result.content` 即可区分：占位歌词为 `.instrumentalPlaceholder`，清洗后没有剩余歌词为 `.empty`。

### 译文或音译没有出现在结果中

检查 `result.skippedSideTracks`。副轨没有时间轴、编码无法识别或格式未知时会被略去，其中的 `error` 说明原因。

### 转换后歌词整体提前或延后了几百毫秒

检查源 LRC 是否包含 `[offset:...]` 标签。默认 `.standard` 与 `.playback` 都会应用 `[offset:]` 并移除该键。如果上游服务已经提前按 `[offset:]` 平移过时间戳却仍保留了原标签，再次应用会导致双重偏移；此时将 `repair.applyOffsetMetadata` 设为 `false`。

### 同时间戳的译文或音译没有折叠

成组的行须至少有 2 组，并占全部去重时间戳的 50%。三行组合还要求原文为中文、日文或韩文，且音译能与译文明确区分；俄文等其他文字的转写、只有个别行带三行的文件不会折叠。此类文件应拆分为独立 `LyricsSideTrackInput` 合并。

### W3C 标准 TTML 解析后时间戳全错

默认 `ttmlProfile` 为 `.absolute`（每个元素的 `begin`/`end` 视为媒体绝对时间）。如果来源是按 W3C TTML 规范编写、子元素时间相对于父级 `<div>`/`<p>` 偏移的字幕文件，需显式设置 `parse.ttmlProfile = .w3cRelative`。

### 含 `<!DOCTYPE>` 的 XML 抛出 `.externalEntitiesDisallowed`

`TTMLDecoder` 禁用外部实体解析并主动拦截 `<!DOCTYPE` 声明以防止 XML 实体注入。规范的 AMLL 与 Apple Music TTML 歌词文件不需要 `DOCTYPE`；导入第三方带 `DOCTYPE` 的旧文件前需在调用方预先剥离声明头。
