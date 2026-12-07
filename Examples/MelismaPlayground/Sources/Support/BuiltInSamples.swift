import CoreGraphics
import Foundation
import MelismaFormats
import MelismaKit

/// Representative artwork presets for visual contrast and readability validation.
enum PlaygroundArtworkPreset: String, CaseIterable, Identifiable {
    case sunsetNeon = "高饱和霓虹"
    case midnightIndigo = "深色低对比"
    case pastelBlush = "柔粉马卡龙"
    case pureWhite = "纯白可读性"

    var id: String { rawValue }

    func makeImage(size: Int = 256) -> CGImage? {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        var pixels = [UInt8](repeating: 0, count: size * size * 4)

        for y in 0..<size {
            let fy = Double(y) / Double(max(1, size - 1))
            for x in 0..<size {
                let fx = Double(x) / Double(max(1, size - 1))
                let (r, g, b): (Double, Double, Double)
                switch self {
                case .sunsetNeon:
                    let glow = exp(-((fx - 0.32) * (fx - 0.32) + (fy - 0.35) * (fy - 0.35)) * 4.5)
                    let cyan = exp(-((fx - 0.78) * (fx - 0.78) + (fy - 0.72) * (fy - 0.72)) * 4.0)
                    r = min(1, 0.14 + 0.85 * glow + 0.28 * (1 - fy))
                    g = min(1, 0.08 + 0.35 * glow + 0.65 * cyan)
                    b = min(1, 0.24 + 0.55 * fy + 0.70 * cyan)
                case .midnightIndigo:
                    let band = 0.5 + 0.5 * sin((fx * 2.4 + fy * 1.6) * .pi)
                    r = 0.05 + 0.11 * band
                    g = 0.07 + 0.13 * (1 - fy)
                    b = 0.16 + 0.24 * band
                case .pastelBlush:
                    r = 0.90 + 0.08 * (1 - fx)
                    g = 0.66 + 0.18 * fy
                    b = 0.74 + 0.18 * fx
                case .pureWhite:
                    let subtle = 0.96 + 0.03 * (1 - fy)
                    r = subtle
                    g = subtle
                    b = min(1, subtle + 0.01)
                }
                let offset = (y * size + x) * 4
                pixels[offset] = UInt8(min(255, max(0, Int((r * 255).rounded()))))
                pixels[offset + 1] = UInt8(min(255, max(0, Int((g * 255).rounded()))))
                pixels[offset + 2] = UInt8(min(255, max(0, Int((b * 255).rounded()))))
                pixels[offset + 3] = 255
            }
        }

        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(
            width: size,
            height: size,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: size * 4,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }
}

/// Built-in curated lyric samples covering every 1.0 rendering and outro edge case.
struct PlaygroundLyricSample: Identifiable, Hashable {
    let id: String
    let title: String
    let category: String
    let subtitle: String
    let format: LyricsFormat
    let rawText: String
    let defaultMediaDuration: Double?
    let initialPreviewTime: Double
    let isOutroSample: Bool

    func makeDocument() -> LyricsDocument {
        let parseOptions = LyricsParseOptions(format: format)
        if format == .ttml {
            if let parsed = try? LyricsParser().parse(rawText, options: parseOptions) {
                var doc = parsed.document
                if doc.mediaDuration == nil, let defaultMediaDuration {
                    doc.mediaDuration = defaultMediaDuration
                }
                return doc
            }
        } else if let parsed = try? LyricsParser().parse(rawText, options: parseOptions) {
            if id == "outro-unclosed-lrc" {
                // Keep the final line strictly open (`end == nil`) to verify safe non-triggering.
                return parsed.document
            }
            var config = LyricsPipelineConfiguration.standard
            config.parse = parseOptions
            if let processed = try? LyricsPipeline(config).process(rawText) {
                var doc = processed.document
                if doc.mediaDuration == nil, let defaultMediaDuration {
                    doc.mediaDuration = defaultMediaDuration
                }
                return doc
            }
            return parsed.document
        }
        return LyricsDocument(groups: [
            LyricGroup(main: LyricLine(range: LyricRange(0, 5), text: title))
        ])
    }

    static let all: [PlaygroundLyricSample] = [
        PlaygroundLyricSample(
            id: "bilingual-word",
            title: "逐字双语 · 夜色微光",
            category: "常用",
            subtitle: "中英混排逐字扫亮 + 翻译副行 + 自然折行",
            format: .ttml,
            rawText: """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Word">
              <body dur="34s">
                <div>
                  <p begin="1.0s" end="5.2s"><span begin="1.0s" end="1.8s">晚风</span><span begin="1.8s" end="2.5s">轻轻</span><span begin="2.5s" end="3.6s">掠过</span><span begin="3.6s" end="5.2s">寂静的长街</span><span ttm:role="x-translation" xml:lang="en">Evening breeze brushes softly across the quiet street</span></p>
                  <p begin="5.4s" end="9.8s"><span begin="5.4s" end="6.1s">City </span><span begin="6.1s" end="6.8s">lights </span><span begin="6.8s" end="7.9s">shimmer </span><span begin="7.9s" end="9.8s">through the rain</span><span ttm:role="x-translation" xml:lang="zh-Hans">城市霓虹在细雨里微微闪烁</span></p>
                  <p begin="10.2s" end="15.0s"><span begin="10.2s" end="11.0s">我们</span><span begin="11.0s" end="11.9s">听见</span><span begin="11.9s" end="13.2s">远方</span><span begin="13.2s" end="15.0s">缓慢的回响</span><span ttm:role="x-translation" xml:lang="en">We hear a slow echo drifting from afar</span></p>
                  <p begin="15.3s" end="20.2s"><span begin="15.3s" end="16.1s">Hold </span><span begin="16.1s" end="17.0s">onto </span><span begin="17.0s" end="18.2s">this </span><span begin="18.2s" end="20.2s">amber glow</span><span ttm:role="x-translation" xml:lang="zh-Hans">留住这一缕琥珀色的微光</span></p>
                  <p begin="20.6s" end="26.0s"><span begin="20.6s" end="21.6s">直到</span><span begin="21.6s" end="22.8s">黎明</span><span begin="22.8s" end="24.2s">温柔</span><span begin="24.2s" end="26.0s">降临</span><span ttm:role="x-translation" xml:lang="en">Until morning arrives in silence</span></p>
                  <p begin="26.5s" end="32.0s"><span begin="26.5s" end="27.8s">Every </span><span begin="27.8s" end="29.1s">note </span><span begin="29.1s" end="32.0s">remains</span><span ttm:role="x-translation" xml:lang="zh-Hans">每一个音符都依然清晰</span></p>
                </div>
              </body>
            </tt>
            """,
            defaultMediaDuration: 34,
            initialPreviewTime: 1.4,
            isOutroSample: false
        ),
        PlaygroundLyricSample(
            id: "line-timed-lrc",
            title: "逐行 LRC · 常规民谣",
            category: "常用",
            subtitle: "由 MelismaFormats 实时解析的纯逐行 LRC",
            format: .lrc,
            rawText: """
            [ti:Autumn Harbor]
            [ar:Studio Ensemble]
            [00:01.00]纸船顺着微凉的河面慢慢漂远
            [00:01.00]Paper boats drift down the cool river
            [00:05.50]岸边路灯把影子拉得很长很长
            [00:05.50]Streetlamps stretch our shadows along the shore
            [00:10.20]风穿过旧木桥发出轻轻的叹息
            [00:10.20]Wind sighs gently across the old wooden bridge
            [00:15.00]我们在秋夜里听完最后一段旋律
            [00:15.00]We listen to the final refrain in the autumn night
            [00:20.50]
            """,
            defaultMediaDuration: 24,
            initialPreviewTime: 1.5,
            isOutroSample: false
        ),
        PlaygroundLyricSample(
            id: "duet-background",
            title: "对唱 + 伴唱 · Sunrise Duet",
            category: "多声部",
            subtitle: "左右分列对唱 + 伴唱展开/收缩与叠加",
            format: .ttml,
            rawText: """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Word">
              <head>
                <metadata>
                  <ttm:agent xml:id="v1" type="person"/>
                  <ttm:agent xml:id="v2" type="person"/>
                </metadata>
              </head>
              <body dur="28s">
                <div>
                  <p begin="1.0s" end="5.5s" ttm:agent="v1"><span begin="1.0s" end="2.0s">Morning </span><span begin="2.0s" end="3.5s">breaks </span><span begin="3.5s" end="5.5s">across the bay</span><span ttm:role="x-bg"><span begin="3.2s" end="4.4s">(across </span><span begin="4.4s" end="5.5s">the bay)</span></span></p>
                  <p begin="5.8s" end="10.2s" ttm:agent="v2"><span begin="5.8s" end="6.8s">I hear </span><span begin="6.8s" end="8.2s">your voice </span><span begin="8.2s" end="10.2s">from far away</span><span ttm:role="x-translation" xml:lang="zh-Hans">听见你的声音从远方传来</span></p>
                  <p begin="9.5s" end="15.0s" ttm:agent="v1"><span begin="9.5s" end="11.2s">Stay with </span><span begin="11.2s" end="13.0s">me until </span><span begin="13.0s" end="15.0s">the golden tide</span><span ttm:role="x-bg"><span begin="11.6s" end="13.2s">(stay </span><span begin="13.2s" end="14.8s">with me)</span></span></p>
                  <p begin="15.4s" end="20.5s" ttm:agent="v2"><span begin="15.4s" end="17.0s">Two shadows </span><span begin="17.0s" end="18.6s">walking </span><span begin="18.6s" end="20.5s">side by side</span></p>
                  <p begin="21.0s" end="26.5s" ttm:agent="v1"><span begin="21.0s" end="22.8s">Underneath </span><span begin="22.8s" end="24.5s">the open </span><span begin="24.5s" end="26.5s">sky</span></p>
                </div>
              </body>
            </tt>
            """,
            defaultMediaDuration: 28,
            initialPreviewTime: 1.6,
            isOutroSample: false
        ),
        PlaygroundLyricSample(
            id: "emphasis-glow",
            title: "重音上浮与辉光 · Glow Showcase",
            category: "特效",
            subtitle: "长持续音节触发重音缩放、柔和上浮与辉光",
            format: .ttml,
            rawText: """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Word">
              <body dur="24s">
                <div>
                  <p begin="0.8s" end="6.5s"><span begin="0.8s" end="1.6s">Carry </span><span begin="1.6s" end="2.3s">the </span><span begin="2.3s" end="6.5s">glow</span><span ttm:role="x-translation" xml:lang="zh-Hans">让光芒延续下去</span></p>
                  <p begin="6.8s" end="13.0s"><span begin="6.8s" end="7.6s">星海</span><span begin="7.6s" end="8.5s">在</span><span begin="8.5s" end="13.0s">绽放</span><span ttm:role="x-translation" xml:lang="en">A sea of stars blooms overhead</span></p>
                  <p begin="13.4s" end="21.0s"><span begin="13.4s" end="14.4s">Shine </span><span begin="14.4s" end="16.2s">so </span><span begin="16.2s" end="21.0s">bright</span><span ttm:role="x-bg"><span begin="16.8s" end="20.6s">(so bright)</span></span></p>
                </div>
              </body>
            </tt>
            """,
            defaultMediaDuration: 24,
            initialPreviewTime: 2.8,
            isOutroSample: false
        ),
        PlaygroundLyricSample(
            id: "ruby-romanization",
            title: "日文 Ruby + 罗马音 + 多语翻译",
            category: "多语言",
            subtitle: "振假名、逐字罗马音与多语言译文自动匹配",
            format: .ttml,
            rawText: """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata" xmlns:tts="http://www.w3.org/ns/ttml#styling" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Word">
              <body dur="22s">
                <div>
                  <p begin="1.0s" end="6.5s"><span tts:ruby="container" begin="1.0s" end="3.4s"><span tts:ruby="base">星空</span><span tts:ruby="text" begin="1.0s" end="2.2s">ほし</span><span tts:ruby="text" begin="2.2s" end="3.4s">ぞら</span></span><span begin="3.4s" end="4.2s">の</span><span tts:ruby="container" begin="4.2s" end="6.5s"><span tts:ruby="base">下</span><span tts:ruby="text" begin="4.2s" end="6.5s">した</span></span><span ttm:role="x-roman">hoshizora no shita</span><span ttm:role="x-translation" xml:lang="zh-Hans">在漫天星空之下</span><span ttm:role="x-translation" xml:lang="en">Beneath the starry sky</span></p>
                  <p begin="7.0s" end="13.0s"><span tts:ruby="container" begin="7.0s" end="9.8s"><span tts:ruby="base">静</span><span tts:ruby="text" begin="7.0s" end="9.8s">しず</span></span><span begin="9.8s" end="11.0s">かな</span><span tts:ruby="container" begin="11.0s" end="13.0s"><span tts:ruby="base">風</span><span tts:ruby="text" begin="11.0s" end="13.0s">かぜ</span></span><span ttm:role="x-roman">shizuka na kaze</span><span ttm:role="x-translation" xml:lang="zh-Hans">静谧的微风拂过</span><span ttm:role="x-translation" xml:lang="en">A gentle quiet wind</span></p>
                  <p begin="13.5s" end="20.0s"><span tts:ruby="container" begin="13.5s" end="16.5s"><span tts:ruby="base">明日</span><span tts:ruby="text" begin="13.5s" end="16.5s">あした</span></span><span begin="16.5s" end="17.6s">へ</span><span tts:ruby="container" begin="17.6s" end="20.0s"><span tts:ruby="base">歩</span><span tts:ruby="text" begin="17.6s" end="20.0s">ある</span></span><span ttm:role="x-roman">ashita e aruku</span><span ttm:role="x-translation" xml:lang="zh-Hans">走向崭新的明天</span><span ttm:role="x-translation" xml:lang="en">Walking toward tomorrow</span></p>
                </div>
              </body>
            </tt>
            """,
            defaultMediaDuration: 22,
            initialPreviewTime: 1.8,
            isOutroSample: false
        ),
        PlaygroundLyricSample(
            id: "stress-rtl-emoji",
            title: "压测 · RTL / Emoji / 超长词",
            category: "边界",
            subtitle: "阿拉伯语、ZWJ Emoji、组合音标与超长英文断行",
            format: .ttml,
            rawText: """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Word">
              <body dur="24s">
                <div>
                  <p begin="1.0s" end="6.0s"><span begin="1.0s" end="3.2s">أنوار المدينة </span><span begin="3.2s" end="6.0s">تلمع في الليل</span></p>
                  <p begin="6.5s" end="12.0s"><span begin="6.5s" end="8.5s">Cafe\u{301} </span><span begin="8.5s" end="10.2s">🌃✨🎶 </span><span begin="10.2s" end="12.0s">👩\u{200D}🎤</span></p>
                  <p begin="12.5s" end="21.0s"><span begin="12.5s" end="16.5s">Supercalifragilisticexpialidocious </span><span begin="16.5s" end="21.0s">echoes across the narrow viewport</span></p>
                </div>
              </body>
            </tt>
            """,
            defaultMediaDuration: 24,
            initialPreviewTime: 1.5,
            isOutroSample: false
        ),
        PlaygroundLyricSample(
            id: "interlude-dots",
            title: "歌中长间奏 · 三点呼吸槽位",
            category: "节奏",
            subtitle: "前奏 5s + 歌中 7s 间奏，验收 focusesInterludeSlot 与三点呼吸",
            format: .ttml,
            rawText: """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Word">
              <body dur="30s">
                <div>
                  <p begin="5.5s" end="9.5s"><span begin="5.5s" end="6.8s">First </span><span begin="6.8s" end="8.0s">verse </span><span begin="8.0s" end="9.5s">begins</span></p>
                  <p begin="9.8s" end="13.5s"><span begin="9.8s" end="11.2s">Leading </span><span begin="11.2s" end="12.4s">into </span><span begin="12.4s" end="13.5s">silence</span></p>
                  <p begin="21.0s" end="25.0s"><span begin="21.0s" end="22.4s">Back </span><span begin="22.4s" end="23.6s">from </span><span begin="23.6s" end="25.0s">interlude</span></p>
                  <p begin="25.3s" end="29.0s"><span begin="25.3s" end="27.0s">Final </span><span begin="27.0s" end="29.0s">chorus</span></p>
                </div>
              </body>
            </tt>
            """,
            defaultMediaDuration: 30,
            initialPreviewTime: 1.5,
            isOutroSample: false
        ),
        PlaygroundLyricSample(
            id: "outro-long-45s",
            title: "尾奏验收 · 长尾奏 (45s)",
            category: "尾奏专项",
            subtitle: "末句 15s 结束、媒体总长 60s（45s 尾奏）：等待 2s → 0.8s 淡出 → 隐藏",
            format: .ttml,
            rawText: """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Word">
              <body dur="60s">
                <div>
                  <p begin="1.0s" end="5.0s"><span begin="1.0s" end="2.5s">旋律</span><span begin="2.5s" end="5.0s">缓缓走向尾声</span><span ttm:role="x-translation" xml:lang="en">The melody drifts gently toward its close</span></p>
                  <p begin="5.5s" end="10.0s"><span begin="5.5s" end="7.5s">余音</span><span begin="7.5s" end="10.0s">在空旷大厅回荡</span><span ttm:role="x-translation" xml:lang="en">Overtones linger across the open hall</span></p>
                  <p begin="10.5s" end="15.0s"><span begin="10.5s" end="12.5s">只剩</span><span begin="12.5s" end="15.0s">漫长纯音乐尾奏</span><span ttm:role="x-translation" xml:lang="en">Leaving a 45-second instrumental outro</span></p>
                </div>
              </body>
            </tt>
            """,
            defaultMediaDuration: 60,
            initialPreviewTime: 10.8,
            isOutroSample: true
        ),
        PlaygroundLyricSample(
            id: "outro-short-5s",
            title: "尾奏验收 · 短尾奏 (5s)",
            category: "尾奏专项",
            subtitle: "末句 15s 结束、媒体总长 20s（5s < 10s 阈值）：绝不触发淡出隐藏",
            format: .ttml,
            rawText: """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Word">
              <body dur="20s">
                <div>
                  <p begin="1.0s" end="5.0s"><span begin="1.0s" end="3.0s">短暂的</span><span begin="3.0s" end="5.0s">收束前奏</span></p>
                  <p begin="5.5s" end="10.0s"><span begin="5.5s" end="7.8s">最后</span><span begin="7.8s" end="10.0s">一段副歌</span></p>
                  <p begin="10.5s" end="15.0s"><span begin="10.5s" end="12.8s">只有五秒</span><span begin="12.8s" end="15.0s">短尾奏保持显示</span></p>
                </div>
              </body>
            </tt>
            """,
            defaultMediaDuration: 20,
            initialPreviewTime: 10.8,
            isOutroSample: true
        ),
        PlaygroundLyricSample(
            id: "outro-unclosed-lrc",
            title: "尾奏验收 · 未闭合末行 LRC",
            category: "尾奏专项",
            subtitle: "末行 end == nil（reliableLyricEndTime == nil）：即便总长 60s 也绝不误隐藏",
            format: .lrc,
            rawText: """
            [ti:Unclosed Final Line]
            [00:01.00]普通 LRC 歌词往往没有末行结束时间戳
            [00:06.00]此时 reliableLyricEndTime 为 nil
            [00:11.00]即使总时长设为 60 秒，也绝不会误触发长尾奏隐藏
            """,
            defaultMediaDuration: 60,
            initialPreviewTime: 11.2,
            isOutroSample: true
        ),
    ]

    /// Dirty multi-format samples for the Formats lab page.
    static let dirtyFormatSamples: [(title: String, format: String, content: String)] = [
        (
            "含制作人块 + 偏移 + 同时间戳双语 LRC",
            "LRC",
            """
            [ti:Night Train]
            [ar:Harbor Band]
            [offset:250]
            [00:00.00]作词：林海
            [00:00.50]作曲：陈晨
            [00:01.00]编曲：Studio X
            [00:03.00]列车穿过隧道尽头的星光
            [00:03.00]The train passes through starlight at tunnel's end
            [00:08.50]窗外掠过沉睡的山谷
            [00:08.50]Sleeping valleys rush past the window
            [00:15.00]
            """
        ),
        (
            "网易云 YRC 逐字 + JSON 制作人",
            "YRC",
            """
            {"t":0,"c":[{"tx":"作词: "},{"tx":"示例作者"}]}
            [1200,3600](1200,900,0)夜色(2100,900,0)温柔(3000,1800,0)落下
            [5000,3500](5000,1200,0)星光(6200,1100,0)点亮(7300,1200,0)长街
            [8600,2400](8600,1200,0)(轻轻(9800,1200,0)和声)
            """
        ),
        (
            "QQ 音乐 QRC 逐字",
            "QRC",
            """
            [ti:QRC Sample]
            [1000,3200]风(1000,600)吹过(1600,900)海面(2500,1700)
            [4500,3600]浪花(4500,1200)轻轻(5700,1000)翻涌(6700,1400)
            """
        ),
        (
            "LRC-A2 扩展逐字",
            "LRC-A2",
            """
            [00:01.000]<00:01.000>Hello <00:01.800>world <00:02.600>tonight<00:03.800>
            [00:04.200]<00:04.200>MelismaKit <00:05.300>formats<00:06.500>
            """
        ),
        (
            "纯音乐占位词 LRC",
            "LRC",
            """
            [00:00.00]纯音乐，请欣赏
            """
        ),
    ]
}
