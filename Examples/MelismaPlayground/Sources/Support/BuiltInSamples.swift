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
            var config = LyricsPipelineConfiguration.playback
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
            id: "all-in-one",
            title: "综合演示 · 港湾夜行",
            category: "综合",
            subtitle: "逐字扫亮、双人对唱、括号伴唱、重音辉光、日语振假名与罗马音、间奏与尾奏",
            format: .ttml,
            rawText: """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata" xmlns:tts="http://www.w3.org/ns/ttml#styling" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Word">
              <head>
                <metadata>
                  <ttm:title>Neon Harbor</ttm:title>
                  <ttm:agent xml:id="v1" type="person"/>
                  <ttm:agent xml:id="v2" type="person"/>
                </metadata>
              </head>
              <body dur="56s">
                <div>
                  <p begin="4.5s" end="9.5s" ttm:agent="v1"><span begin="4.5s" end="5.5s">Neon </span><span begin="5.5s" end="6.5s">lights </span><span begin="6.5s" end="7.8s">reflect </span><span begin="7.8s" end="8.5s">on </span><span begin="8.5s" end="9.5s">the bay</span><span ttm:role="x-translation" xml:lang="zh-Hans">码头的霓虹晃在水面上</span></p>
                  <p begin="9.8s" end="15.2s" ttm:agent="v2"><span begin="9.8s" end="11.0s">Drifting </span><span begin="11.0s" end="12.2s">slowly </span><span begin="12.2s" end="13.4s">through </span><span begin="13.4s" end="15.2s">the haze</span><span ttm:role="x-bg"><span begin="12.6s" end="13.8s">(through </span><span begin="13.8s" end="15.0s">the haze)</span></span><span ttm:role="x-translation" xml:lang="zh-Hans">渡轮慢吞吞地穿过雾气</span></p>
                  <p begin="15.6s" end="22.0s" ttm:agent="v1"><span begin="15.6s" end="16.6s">Hold </span><span begin="16.6s" end="17.5s">onto </span><span begin="17.5s" end="18.2s">this </span><span begin="18.2s" end="22.0s">glow</span><span ttm:role="x-bg"><span begin="18.6s" end="21.6s">(stay with me)</span></span><span ttm:role="x-translation" xml:lang="zh-Hans">别让这盏灯灭掉</span></p>
                  <p begin="22.5s" end="28.5s" ttm:agent="v2"><span tts:ruby="container" begin="22.5s" end="24.5s"><span tts:ruby="base">夜風</span><span tts:ruby="text" begin="22.5s" end="23.5s">よ</span><span tts:ruby="text" begin="23.5s" end="24.5s">かぜ</span></span><span begin="24.5s" end="25.2s">に </span><span begin="25.2s" end="26.8s">揺れる </span><span tts:ruby="container" begin="26.8s" end="28.5s"><span tts:ruby="base">星</span><span tts:ruby="text" begin="26.8s" end="28.5s">ほし</span></span><span ttm:role="x-roman" xml:lang="ja-Latn">yokaze ni yureru hoshi</span><span ttm:role="x-translation" xml:lang="zh-Hans">晚风吹过头顶的星星</span></p>
                  <p begin="35.5s" end="41.0s" ttm:agent="v1"><span begin="35.5s" end="36.6s">Every </span><span begin="36.6s" end="37.8s">shadow </span><span begin="37.8s" end="39.2s">fades </span><span begin="39.2s" end="41.0s">at dawn</span><span ttm:role="x-translation" xml:lang="zh-Hans">天快亮了，影子都退到身后</span></p>
                  <p begin="41.2s" end="46.5s" ttm:agent="v2"><span begin="41.2s" end="42.4s">Morning </span><span begin="42.4s" end="43.8s">wakes </span><span begin="43.8s" end="45.0s">the open </span><span begin="45.0s" end="46.5s">sky</span><span ttm:role="x-bg"><span begin="44.2s" end="46.4s">(open sky)</span></span><span ttm:role="x-translation" xml:lang="zh-Hans">早上的光铺满整片天空</span></p>
                </div>
              </body>
            </tt>
            """,
            defaultMediaDuration: 56,
            initialPreviewTime: 4.8,
            isOutroSample: false
        ),
        PlaygroundLyricSample(
            id: "bilingual-word",
            title: "逐字双语 · 晚风长街",
            category: "逐字",
            subtitle: "中英混排逐字扫亮、双语译文与自动折行",
            format: .ttml,
            rawText: """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Word">
              <body dur="34s">
                <div>
                  <p begin="1.0s" end="5.2s"><span begin="1.0s" end="1.8s">下班后</span><span begin="1.8s" end="2.5s">沿着</span><span begin="2.5s" end="3.6s">路灯</span><span begin="3.6s" end="5.2s">走回家</span><span ttm:role="x-translation" xml:lang="en">Walking home along the streetlamps after work</span></p>
                  <p begin="5.4s" end="9.8s"><span begin="5.4s" end="6.1s">City </span><span begin="6.1s" end="6.8s">lights </span><span begin="6.8s" end="7.9s">shimmer </span><span begin="7.9s" end="9.8s">through the rain</span><span ttm:role="x-translation" xml:lang="zh-Hans">橱窗的灯在雨里一闪一闪</span></p>
                  <p begin="10.2s" end="15.0s"><span begin="10.2s" end="11.0s">耳机里</span><span begin="11.0s" end="11.9s">还在放</span><span begin="11.9s" end="13.2s">那首</span><span begin="13.2s" end="15.0s">老歌</span><span ttm:role="x-translation" xml:lang="en">That old song is still playing in my headphones</span></p>
                  <p begin="15.3s" end="20.2s"><span begin="15.3s" end="16.1s">Hold </span><span begin="16.1s" end="17.0s">onto </span><span begin="17.0s" end="18.2s">this </span><span begin="18.2s" end="20.2s">amber glow</span><span ttm:role="x-translation" xml:lang="zh-Hans">守住这点橘黄色的光</span></p>
                  <p begin="20.6s" end="26.0s"><span begin="20.6s" end="21.6s">直到</span><span begin="21.6s" end="22.8s">整条街</span><span begin="22.8s" end="24.2s">只剩</span><span begin="24.2s" end="26.0s">脚步声</span><span ttm:role="x-translation" xml:lang="en">Until only footsteps remain on the street</span></p>
                  <p begin="26.5s" end="32.0s"><span begin="26.5s" end="27.8s">Every </span><span begin="27.8s" end="29.1s">note </span><span begin="29.1s" end="32.0s">remains</span><span ttm:role="x-translation" xml:lang="zh-Hans">每一个音都还听得清</span></p>
                </div>
              </body>
            </tt>
            """,
            defaultMediaDuration: 34,
            initialPreviewTime: 1.4,
            isOutroSample: false
        ),
        PlaygroundLyricSample(
            id: "duet-background",
            title: "对唱与伴唱 · 潮汐线",
            category: "多声部",
            subtitle: "双人左右分列对唱、重叠抢拍与括号伴唱和声",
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
                  <p begin="1.0s" end="5.5s" ttm:agent="v1"><span begin="1.0s" end="2.0s">Morning </span><span begin="2.0s" end="3.5s">breaks </span><span begin="3.5s" end="5.5s">across the bay</span><span ttm:role="x-bg"><span begin="3.2s" end="4.4s">(across </span><span begin="4.4s" end="5.5s">the bay)</span></span><span ttm:role="x-translation" xml:lang="zh-Hans">天刚亮，海湾那边泛白了</span></p>
                  <p begin="5.8s" end="10.2s" ttm:agent="v2"><span begin="5.8s" end="6.8s">I hear </span><span begin="6.8s" end="8.2s">your voice </span><span begin="8.2s" end="10.2s">from far away</span><span ttm:role="x-translation" xml:lang="zh-Hans">远远听见你在叫我</span></p>
                  <p begin="9.5s" end="15.0s" ttm:agent="v1"><span begin="9.5s" end="11.2s">Stay with </span><span begin="11.2s" end="13.0s">me until </span><span begin="13.0s" end="15.0s">the golden tide</span><span ttm:role="x-bg"><span begin="11.6s" end="13.2s">(stay </span><span begin="13.2s" end="14.8s">with me)</span></span><span ttm:role="x-translation" xml:lang="zh-Hans">留下来等涨潮吧</span></p>
                  <p begin="15.4s" end="20.5s" ttm:agent="v2"><span begin="15.4s" end="17.0s">Two shadows </span><span begin="17.0s" end="18.6s">walking </span><span begin="18.6s" end="20.5s">side by side</span><span ttm:role="x-translation" xml:lang="zh-Hans">两个影子并排走在沙地上</span></p>
                  <p begin="21.0s" end="26.5s" ttm:agent="v1"><span begin="21.0s" end="22.8s">Underneath </span><span begin="22.8s" end="24.5s">the open </span><span begin="24.5s" end="26.5s">sky</span><span ttm:role="x-translation" xml:lang="zh-Hans">头顶是整片干净的天</span></p>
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
            title: "重音与辉光 · 烟火",
            category: "特效",
            subtitle: "长持续音节触发重音缩放、上浮与辉光效果",
            format: .ttml,
            rawText: """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Word">
              <body dur="24s">
                <div>
                  <p begin="0.8s" end="6.5s"><span begin="0.8s" end="1.6s">Carry </span><span begin="1.6s" end="2.3s">the </span><span begin="2.3s" end="6.5s">glow</span><span ttm:role="x-translation" xml:lang="zh-Hans">把光带到前面去</span></p>
                  <p begin="6.8s" end="13.0s"><span begin="6.8s" end="7.6s">烟火</span><span begin="7.6s" end="8.5s">在</span><span begin="8.5s" end="13.0s">绽放</span><span ttm:role="x-translation" xml:lang="en">Fireworks bloom across the sky</span></p>
                  <p begin="13.4s" end="21.0s"><span begin="13.4s" end="14.4s">Shine </span><span begin="14.4s" end="16.2s">so </span><span begin="16.2s" end="21.0s">bright</span><span ttm:role="x-bg"><span begin="16.8s" end="20.6s">(so bright)</span></span><span ttm:role="x-translation" xml:lang="zh-Hans">亮得让人移不开眼</span></p>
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
            title: "日语注音 · 星降る夜",
            category: "多语言",
            subtitle: "Ruby 振假名、罗马音注音与中英双语译文",
            format: .ttml,
            rawText: """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata" xmlns:tts="http://www.w3.org/ns/ttml#styling" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Word">
              <body dur="22s">
                <div>
                  <p begin="1.0s" end="6.5s"><span tts:ruby="container" begin="1.0s" end="3.4s"><span tts:ruby="base">星空</span><span tts:ruby="text" begin="1.0s" end="2.2s">ほし</span><span tts:ruby="text" begin="2.2s" end="3.4s">ぞら</span></span><span begin="3.4s" end="4.2s">の</span><span tts:ruby="container" begin="4.2s" end="6.5s"><span tts:ruby="base">下</span><span tts:ruby="text" begin="4.2s" end="6.5s">した</span></span><span ttm:role="x-roman">hoshizora no shita</span><span ttm:role="x-translation" xml:lang="zh-Hans">在满天星星下面</span><span ttm:role="x-translation" xml:lang="en">Beneath the starry sky</span></p>
                  <p begin="7.0s" end="13.0s"><span tts:ruby="container" begin="7.0s" end="9.8s"><span tts:ruby="base">静</span><span tts:ruby="text" begin="7.0s" end="9.8s">しず</span></span><span begin="9.8s" end="11.0s">かな</span><span tts:ruby="container" begin="11.0s" end="13.0s"><span tts:ruby="base">風</span><span tts:ruby="text" begin="11.0s" end="13.0s">かぜ</span></span><span ttm:role="x-roman">shizuka na kaze</span><span ttm:role="x-translation" xml:lang="zh-Hans">风很安静地吹过</span><span ttm:role="x-translation" xml:lang="en">A gentle quiet wind</span></p>
                  <p begin="13.5s" end="20.0s"><span tts:ruby="container" begin="13.5s" end="16.5s"><span tts:ruby="base">明日</span><span tts:ruby="text" begin="13.5s" end="16.5s">あした</span></span><span begin="16.5s" end="17.6s">へ</span><span tts:ruby="container" begin="17.6s" end="20.0s"><span tts:ruby="base">歩</span><span tts:ruby="text" begin="17.6s" end="20.0s">ある</span></span><span ttm:role="x-roman">ashita e aruku</span><span ttm:role="x-translation" xml:lang="zh-Hans">往明天走去</span><span ttm:role="x-translation" xml:lang="en">Walking toward tomorrow</span></p>
                </div>
              </body>
            </tt>
            """,
            defaultMediaDuration: 22,
            initialPreviewTime: 1.8,
            isOutroSample: false
        ),
        PlaygroundLyricSample(
            id: "interlude-dots",
            title: "前奏与间奏 · 雨停之后",
            category: "节奏",
            subtitle: "5 秒前奏与 7 秒歌中长间奏，展示三点呼吸指示器",
            format: .ttml,
            rawText: """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Word">
              <body dur="30s">
                <div>
                  <p begin="5.5s" end="9.5s"><span begin="5.5s" end="6.8s">Raindrops </span><span begin="6.8s" end="8.0s">settle </span><span begin="8.0s" end="9.5s">on glass</span><span ttm:role="x-translation" xml:lang="zh-Hans">雨点还挂在玻璃窗上</span></p>
                  <p begin="9.8s" end="13.5s"><span begin="9.8s" end="11.2s">Morning </span><span begin="11.2s" end="12.4s">holds </span><span begin="12.4s" end="13.5s">its breath</span><span ttm:role="x-translation" xml:lang="zh-Hans">早上的空气有点凉</span></p>
                  <p begin="21.0s" end="25.0s"><span begin="21.0s" end="22.4s">Sunlight </span><span begin="22.4s" end="23.6s">spills </span><span begin="23.6s" end="25.0s">on wood</span><span ttm:role="x-translation" xml:lang="zh-Hans">太阳照到旧木地板上</span></p>
                  <p begin="25.3s" end="29.0s"><span begin="25.3s" end="27.0s">Waking </span><span begin="27.0s" end="29.0s">the quiet town</span><span ttm:role="x-translation" xml:lang="zh-Hans">整条街慢慢醒过来了</span></p>
                </div>
              </body>
            </tt>
            """,
            defaultMediaDuration: 30,
            initialPreviewTime: 1.5,
            isOutroSample: false
        ),
        PlaygroundLyricSample(
            id: "line-timed-lrc",
            title: "逐行 LRC · 秋日渡口",
            category: "格式",
            subtitle: "由 MelismaFormats 解析的逐行双语 LRC",
            format: .lrc,
            rawText: """
            [ti:Autumn Harbor]
            [ar:Studio Ensemble]
            [00:01.00]纸船顺着凉凉的河水漂远
            [00:01.00]Paper boats drift down the cool river
            [00:05.50]岸边的路灯把影子拉得很长
            [00:05.50]Streetlamps stretch our shadows along the shore
            [00:10.20]风吹过旧木桥发出吱呀声
            [00:10.20]Wind creaks across the old wooden bridge
            [00:15.00]我们在岸边听完最后半首歌
            [00:15.00]We listen to the last half-song by the shore
            [00:20.50]
            """,
            defaultMediaDuration: 24,
            initialPreviewTime: 1.5,
            isOutroSample: false
        ),
        PlaygroundLyricSample(
            id: "typography-layout",
            title: "多语混排 · 世界明信片",
            category: "排版",
            subtitle: "RTL 阿语、Emoji、组合音标与长单词在窄屏下的断行与对齐",
            format: .ttml,
            rawText: """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Word">
              <body dur="24s">
                <div>
                  <p begin="1.0s" end="6.0s"><span begin="1.0s" end="3.2s">أنوار المدينة </span><span begin="3.2s" end="6.0s">تلمع في الليل</span><span ttm:role="x-translation" xml:lang="zh-Hans">夜里的城市灯火亮成一片</span></p>
                  <p begin="6.5s" end="12.0s"><span begin="6.5s" end="8.5s">Un café </span><span begin="8.5s" end="10.2s">sous les étoiles </span><span begin="10.2s" end="12.0s">🌃✨🎶</span><span ttm:role="x-translation" xml:lang="zh-Hans">露天咖啡座就在星星底下</span></p>
                  <p begin="12.5s" end="21.0s"><span begin="12.5s" end="16.5s">Supercalifragilisticexpialidocious </span><span begin="16.5s" end="21.0s">melodies in the summer breeze</span><span ttm:role="x-translation" xml:lang="zh-Hans">夏风里哼着念不顺口的轻快调子</span></p>
                </div>
              </body>
            </tt>
            """,
            defaultMediaDuration: 24,
            initialPreviewTime: 1.5,
            isOutroSample: false
        ),
        PlaygroundLyricSample(
            id: "outro-long-45s",
            title: "长尾奏淡出 · 远航之后",
            category: "尾奏",
            subtitle: "末句 15s 结束、总长 35s（20s 尾奏），触发等待后上移淡出",
            format: .ttml,
            rawText: """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Word">
              <body dur="35s">
                <div>
                  <p begin="1.0s" end="5.0s"><span begin="1.0s" end="2.5s">灯塔</span><span begin="2.5s" end="5.0s">在海雾里慢慢灭了</span><span ttm:role="x-translation" xml:lang="en">The lighthouse fades into the sea mist</span></p>
                  <p begin="5.5s" end="10.0s"><span begin="5.5s" end="7.5s">船帆</span><span begin="7.5s" end="10.0s">收起最后一阵晚风</span><span ttm:role="x-translation" xml:lang="en">The sails gather the last of the evening wind</span></p>
                  <p begin="10.5s" end="15.0s"><span begin="10.5s" end="12.5s">海面</span><span begin="12.5s" end="15.0s">只剩下船尾的水声</span><span ttm:role="x-translation" xml:lang="en">Only the wake remains across the water</span></p>
                </div>
              </body>
            </tt>
            """,
            defaultMediaDuration: 35,
            initialPreviewTime: 10.8,
            isOutroSample: true
        ),
        PlaygroundLyricSample(
            id: "outro-short-5s",
            title: "短尾奏常驻 · 暮色小调",
            category: "尾奏",
            subtitle: "末句 15s 结束、总长 20s（5s 尾奏），保持歌词常驻不隐藏",
            format: .ttml,
            rawText: """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Word">
              <body dur="20s">
                <div>
                  <p begin="1.0s" end="5.0s"><span begin="1.0s" end="3.0s">太阳</span><span begin="3.0s" end="5.0s">落到对面的屋檐后面</span><span ttm:role="x-translation" xml:lang="en">Sunset sinks behind the opposite eaves</span></p>
                  <p begin="5.5s" end="10.0s"><span begin="5.5s" end="7.8s">吉他</span><span begin="7.8s" end="10.0s">弹完最后几下和弦</span><span ttm:role="x-translation" xml:lang="en">The guitar plays its final chords</span></p>
                  <p begin="10.5s" end="15.0s"><span begin="10.5s" end="12.8s">院子里的风</span><span begin="12.8s" end="15.0s">渐渐凉下来</span><span ttm:role="x-translation" xml:lang="en">The evening air cools down in the yard</span></p>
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
            title: "无尾时间戳 LRC · 晚风来信",
            category: "尾奏",
            subtitle: "LRC 末行无结束时间时，即便总长 45s 也保持显示",
            format: .lrc,
            rawText: """
            [ti:Letter in the Breeze]
            [00:01.00]信封里夹着一片干掉的银杏叶
            [00:06.00]纸上的字被风吹得有点潮
            [00:11.00]我们在站台等下一班车进站
            """,
            defaultMediaDuration: 45,
            initialPreviewTime: 11.2,
            isOutroSample: true
        ),
    ]

    /// Multi-format samples for the Formats lab page.
    static let dirtyFormatSamples: [(title: String, format: String, content: String)] = [
        (
            "含制作人信息 + 偏移 + 双语 LRC",
            "LRC",
            """
            [ti:Night Train]
            [ar:Harbor Band]
            [offset:250]
            [00:00.00]作词：林海
            [00:00.50]作曲：陈晨
            [00:01.00]编曲：Harbor Studio
            [00:03.00]列车穿过隧道尽头的亮光
            [00:03.00]The train passes through the light at tunnel's end
            [00:08.50]窗外掠过黑漆漆的山谷
            [00:08.50]Dark valleys rush past the window
            [00:12.00]天亮前还有一站
            [00:12.00]One more stop before dawn
            [00:15.00]
            """
        ),
        (
            "网易云 YRC 逐字 + 制作人信息",
            "YRC",
            """
            {"t":0,"c":[{"tx":"作词: "},{"tx":"林深"}]}
            [1200,3600](1200,900,0)夜色(2100,900,0)慢慢(3000,1800,0)落下来
            [5000,3500](5000,1200,0)路灯(6200,1100,0)点亮(7300,1200,0)整条街
            [8600,2400](8600,1200,0)(轻轻(9800,1200,0)和声)
            """
        ),
        (
            "QQ 音乐 QRC 逐字",
            "QRC",
            """
            [ti:Sea Breeze]
            [1000,3200]风(1000,600)吹过(1600,900)海面(2500,1700)
            [4500,3600]浪花(4500,1200)一排排(5700,1000)翻涌(6700,1400)
            """
        ),
        (
            "LRC-A2 扩展逐字",
            "LRC-A2",
            """
            [00:01.000]<00:01.000>Stars <00:01.800>align <00:02.600>tonight<00:03.800>
            [00:04.200]<00:04.200>Whispering <00:05.300>in the dark<00:06.500>
            """
        ),
        (
            "纯音乐标识 LRC",
            "LRC",
            """
            [00:00.00]纯音乐，请欣赏
            """
        ),
    ]
}
