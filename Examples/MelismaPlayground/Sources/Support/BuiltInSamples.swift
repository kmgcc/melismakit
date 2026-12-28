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

    var localizedTitle: String {
        switch self {
        case .sunsetNeon: return String(localized: "高饱和霓虹")
        case .midnightIndigo: return String(localized: "深色低对比")
        case .pastelBlush: return String(localized: "柔粉马卡龙")
        case .pureWhite: return String(localized: "纯白可读性")
        }
    }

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

    var localizedTitle: String { String(localized: String.LocalizationValue(title)) }
    var localizedCategory: String { String(localized: String.LocalizationValue(category)) }
    var localizedSubtitle: String { String(localized: String.LocalizationValue(subtitle)) }

    /// Normal everyday song matching the current system language (Chinese vs. English).
    static var defaultSample: PlaygroundLyricSample {
        let prefersChinese = Locale.preferredLanguages.first?.hasPrefix("zh") == true
        let targetID = prefersChinese ? "default-zh" : "default-en"
        return all.first { $0.id == targetID } ?? all[0]
    }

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
            id: "default-zh",
            title: "便利店关门前",
            category: "逐字",
            subtitle: "中文逐字歌词与英文译文",
            format: .ttml,
            rawText: """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Word">
              <body dur="40s">
                <div>
                  <p begin="1.0s" end="5.2s"><span begin="1.0s" end="1.9s">十一点半</span><span begin="1.9s" end="2.8s">才走出</span><span begin="2.8s" end="5.2s">地铁站</span><span ttm:role="x-translation" xml:lang="en">Stepped out of the subway at eleven-thirty</span></p>
                  <p begin="5.6s" end="10.2s"><span begin="5.6s" end="6.6s">转角那家</span><span begin="6.6s" end="7.8s">便利店</span><span begin="7.8s" end="10.2s">还亮着灯</span><span ttm:role="x-translation" xml:lang="en">The corner store is still open down the block</span></p>
                  <p begin="10.6s" end="15.4s"><span begin="10.6s" end="11.7s">拿了瓶冰茶</span><span begin="11.7s" end="13.2s">顺手带块</span><span begin="13.2s" end="15.4s">三明治</span><span ttm:role="x-translation" xml:lang="en">Grabbed a cold tea and a sandwich on the way</span></p>
                  <p begin="15.8s" end="20.6s"><span begin="15.8s" end="17.0s">收银员问我</span><span begin="17.0s" end="18.5s">今天怎么</span><span begin="18.5s" end="20.6s">这么晚</span><span ttm:role="x-translation" xml:lang="en">The clerk asked why I got off so late tonight</span></p>
                  <p begin="21.0s" end="25.8s"><span begin="21.0s" end="22.4s">拎着袋子</span><span begin="22.4s" end="23.9s">拐进熟悉的</span><span begin="23.9s" end="25.8s">小巷</span><span ttm:role="x-translation" xml:lang="en">Carried the bag around the corner to my street</span></p>
                  <p begin="26.2s" end="31.2s"><span begin="26.2s" end="27.6s">电梯停在七楼</span><span begin="27.6s" end="29.4s">刚好没人</span><span begin="29.4s" end="31.2s">在等</span><span ttm:role="x-translation" xml:lang="en">The elevator waited empty on the seventh floor</span></p>
                  <p begin="31.6s" end="37.0s"><span begin="31.6s" end="33.1s">把钥匙搁在</span><span begin="33.1s" end="34.9s">玄关的</span><span begin="34.9s" end="37.0s">小盘子里</span><span ttm:role="x-translation" xml:lang="en">Dropped my keys in the dish beside the door</span></p>
                </div>
              </body>
            </tt>
            """,
            defaultMediaDuration: 40,
            initialPreviewTime: 1.6,
            isOutroSample: false
        ),
        PlaygroundLyricSample(
            id: "default-en",
            title: "Late Bus Home",
            category: "英语",
            subtitle: "英文逐字歌词示例",
            format: .ttml,
            rawText: """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Word">
              <body dur="38s">
                <div>
                  <p begin="1.0s" end="5.2s"><span begin="1.0s" end="1.8s">Missed </span><span begin="1.8s" end="2.8s">the nine-fifteen </span><span begin="2.8s" end="3.8s">by half </span><span begin="3.8s" end="5.2s">a block</span></p>
                  <p begin="5.6s" end="10.0s"><span begin="5.6s" end="6.5s">Left </span><span begin="6.5s" end="7.6s">my umbrella </span><span begin="7.6s" end="8.8s">on the office </span><span begin="8.8s" end="10.0s">chair</span></p>
                  <p begin="10.4s" end="14.8s"><span begin="10.4s" end="11.4s">Found </span><span begin="11.4s" end="12.5s">two quarters </span><span begin="12.5s" end="13.6s">in my coat </span><span begin="13.6s" end="14.8s">pocket</span></p>
                  <p begin="15.2s" end="19.8s"><span begin="15.2s" end="16.4s">Counting </span><span begin="16.4s" end="17.5s">the stops </span><span begin="17.5s" end="18.6s">until we hit </span><span begin="18.6s" end="19.8s">the bridge</span></p>
                  <p begin="20.2s" end="24.8s"><span begin="20.2s" end="21.4s">Driver </span><span begin="21.4s" end="22.6s">turns the radio </span><span begin="22.6s" end="23.8s">down at </span><span begin="23.8s" end="24.8s">Fourth</span></p>
                  <p begin="25.2s" end="30.0s"><span begin="25.2s" end="26.4s">Porch light's </span><span begin="26.4s" end="27.6s">still on </span><span begin="27.6s" end="28.8s">behind the cedar </span><span begin="28.8s" end="30.0s">hedge</span></p>
                  <p begin="30.4s" end="35.6s"><span begin="30.4s" end="31.7s">Keys </span><span begin="31.7s" end="32.9s">in my left hand, </span><span begin="32.9s" end="34.2s">groceries </span><span begin="34.2s" end="35.6s">in my right</span></p>
                </div>
              </body>
            </tt>
            """,
            defaultMediaDuration: 38,
            initialPreviewTime: 1.6,
            isOutroSample: false
        ),
        PlaygroundLyricSample(
            id: "duet-background",
            title: "对唱与伴唱 · Kitchen Radio",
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
                  <p begin="1.0s" end="5.5s" ttm:agent="v1"><span begin="1.0s" end="2.1s">Coffee's </span><span begin="2.1s" end="3.5s">almost ready </span><span begin="3.5s" end="5.5s">on the stove</span><span ttm:role="x-bg"><span begin="3.3s" end="4.4s">(on </span><span begin="4.4s" end="5.5s">the stove)</span></span></p>
                  <p begin="5.8s" end="10.2s" ttm:agent="v2"><span begin="5.8s" end="7.0s">Give me </span><span begin="7.0s" end="8.5s">two more minutes </span><span begin="8.5s" end="10.2s">with my shoes</span></p>
                  <p begin="9.5s" end="15.0s" ttm:agent="v1"><span begin="9.5s" end="11.1s">You left </span><span begin="11.1s" end="12.8s">your jacket </span><span begin="12.8s" end="15.0s">on the kitchen chair</span><span ttm:role="x-bg"><span begin="11.8s" end="13.3s">(kitchen </span><span begin="13.3s" end="14.8s">chair)</span></span></p>
                  <p begin="15.4s" end="20.5s" ttm:agent="v2"><span begin="15.4s" end="17.0s">Check the counter </span><span begin="17.0s" end="18.6s">for the spare </span><span begin="18.6s" end="20.5s">car keys</span></p>
                  <p begin="21.0s" end="26.5s" ttm:agent="v1"><span begin="21.0s" end="22.8s">Lock the back door </span><span begin="22.8s" end="24.5s">when you head </span><span begin="24.5s" end="26.5s">outside</span></p>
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
            title: "重音与辉光 · Soundcheck",
            category: "特效",
            subtitle: "长持续音节触发重音缩放、上浮与辉光效果",
            format: .ttml,
            rawText: """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Word">
              <body dur="24s">
                <div>
                  <p begin="0.8s" end="6.5s"><span begin="0.8s" end="1.6s">Turn </span><span begin="1.6s" end="2.4s">the amp up </span><span begin="2.4s" end="6.5s">more</span></p>
                  <p begin="6.8s" end="13.0s"><span begin="6.8s" end="7.9s">Hold that chord </span><span begin="7.9s" end="9.2s">until the room goes </span><span begin="9.2s" end="13.0s">quiet</span></p>
                  <p begin="13.4s" end="21.0s"><span begin="13.4s" end="14.6s">Count it in </span><span begin="14.6s" end="16.2s">and take it from </span><span begin="16.2s" end="21.0s">the top</span><span ttm:role="x-bg"><span begin="16.8s" end="20.6s">(from the top)</span></span></p>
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
            title: "日语注音 · 踏切の前",
            category: "多语言",
            subtitle: "Ruby 振假名、罗马音注音与中英双语译文",
            format: .ttml,
            rawText: """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata" xmlns:tts="http://www.w3.org/ns/ttml#styling" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Word">
              <body dur="22s">
                <div>
                  <p begin="1.0s" end="6.5s"><span tts:ruby="container" begin="1.0s" end="3.4s"><span tts:ruby="base">踏切</span><span tts:ruby="text" begin="1.0s" end="2.2s">ふみ</span><span tts:ruby="text" begin="2.2s" end="3.4s">きり</span></span><span begin="3.4s" end="4.2s">の</span><span tts:ruby="container" begin="4.2s" end="6.5s"><span tts:ruby="base">前</span><span tts:ruby="text" begin="4.2s" end="6.5s">まえ</span></span><span ttm:role="x-roman">fumikiri no mae</span><span ttm:role="x-translation" xml:lang="zh-Hans">在铁道口前面停下脚步</span><span ttm:role="x-translation" xml:lang="en">Stopped in front of the railway crossing</span></p>
                  <p begin="7.0s" end="13.0s"><span tts:ruby="container" begin="7.0s" end="9.8s"><span tts:ruby="base">最終</span><span tts:ruby="text" begin="7.0s" end="9.8s">さいしゅう</span></span><span tts:ruby="container" begin="9.8s" end="13.0s"><span tts:ruby="base">電車</span><span tts:ruby="text" begin="9.8s" end="13.0s">でんしゃ</span></span><span ttm:role="x-roman">saishuu densha</span><span ttm:role="x-translation" xml:lang="zh-Hans">末班电车从眼前开过去</span><span ttm:role="x-translation" xml:lang="en">The last train rolls right past</span></p>
                  <p begin="13.5s" end="20.0s"><span tts:ruby="container" begin="13.5s" end="16.5s"><span tts:ruby="base">袋</span><span tts:ruby="text" begin="13.5s" end="16.5s">ふくろ</span></span><span begin="16.5s" end="17.6s">を</span><span tts:ruby="container" begin="17.6s" end="20.0s"><span tts:ruby="base">持</span><span tts:ruby="text" begin="17.6s" end="20.0s">も</span></span><span begin="19.0s" end="20.0s">ち替えた</span><span ttm:role="x-roman">fukuro wo mochikaeta</span><span ttm:role="x-translation" xml:lang="zh-Hans">把便利店袋子换到另一只手</span><span ttm:role="x-translation" xml:lang="en">Switched the store bag to my other hand</span></p>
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
            title: "前奏与间奏 · Sunday Morning",
            category: "节奏",
            subtitle: "5 秒前奏与 7 秒歌中长间奏，展示三点呼吸指示器",
            format: .ttml,
            rawText: """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Word">
              <body dur="30s">
                <div>
                  <p begin="5.5s" end="9.5s"><span begin="5.5s" end="6.8s">Kettle </span><span begin="6.8s" end="8.0s">clicks off </span><span begin="8.0s" end="9.5s">on the counter</span></p>
                  <p begin="9.8s" end="13.5s"><span begin="9.8s" end="11.2s">Toast </span><span begin="11.2s" end="12.4s">pops up </span><span begin="12.4s" end="13.5s">for breakfast</span></p>
                  <p begin="21.0s" end="25.0s"><span begin="21.0s" end="22.4s">Neighbor </span><span begin="22.4s" end="23.6s">starts mowing </span><span begin="23.6s" end="25.0s">next door</span></p>
                  <p begin="25.3s" end="29.0s"><span begin="25.3s" end="27.0s">I pour a second cup </span><span begin="27.0s" end="29.0s">and open the blinds</span></p>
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
            title: "逐行 LRC · 老车站",
            category: "格式",
            subtitle: "由 MelismaFormats 解析的逐行双语 LRC",
            format: .lrc,
            rawText: """
            [ti:Old Station]
            [ar:Platform Four]
            [00:01.00]绿皮车晚点了十五分钟
            [00:01.00]The local train is fifteen minutes late
            [00:05.50]候车室的长椅坐着有点凉
            [00:05.50]The bench in the waiting hall feels cold
            [00:10.20]广播里念着下一趟检票口
            [00:10.20]The speaker calls the next boarding gate
            [00:15.00]我把背包往腿上挪了挪
            [00:15.00]I shift my backpack closer on my knees
            [00:20.50]
            """,
            defaultMediaDuration: 24,
            initialPreviewTime: 1.5,
            isOutroSample: false
        ),
        PlaygroundLyricSample(
            id: "typography-layout",
            title: "多语混排 · 明信片",
            category: "排版",
            subtitle: "RTL 阿语、重音符号与长单词在窄屏下的断行与对齐",
            format: .ttml,
            rawText: """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Word">
              <body dur="24s">
                <div>
                  <p begin="1.0s" end="6.0s"><span begin="1.0s" end="3.2s">القهوة جاهزة </span><span begin="3.2s" end="6.0s">على الطاولة</span><span ttm:role="x-translation" xml:lang="en">Coffee is ready on the table</span></p>
                  <p begin="6.5s" end="12.0s"><span begin="6.5s" end="8.5s">Un billet </span><span begin="8.5s" end="10.2s">de train </span><span begin="10.2s" end="12.0s">pour Lyon</span><span ttm:role="x-translation" xml:lang="en">A train ticket to Lyon</span></p>
                  <p begin="12.5s" end="21.0s"><span begin="12.5s" end="16.5s">Supercalifragilisticexpialidocious </span><span begin="16.5s" end="21.0s">chorus on the old cassette</span></p>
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
            title: "长尾奏淡出 · 末班渡轮",
            category: "尾奏",
            subtitle: "末句 15s 结束、总长 35s（20s 尾奏），触发等待后上移淡出",
            format: .ttml,
            rawText: """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Word">
              <body dur="35s">
                <div>
                  <p begin="1.0s" end="5.0s"><span begin="1.0s" end="2.5s">渡轮靠岸前</span><span begin="2.5s" end="5.0s">拉响了两声汽笛</span><span ttm:role="x-translation" xml:lang="en">The ferry blows its horn twice before docking</span></p>
                  <p begin="5.5s" end="10.0s"><span begin="5.5s" end="7.5s">甲板上的塑料椅</span><span begin="7.5s" end="10.0s">叠在栏杆边</span><span ttm:role="x-translation" xml:lang="en">Plastic chairs are stacked along the railing</span></p>
                  <p begin="10.5s" end="15.0s"><span begin="10.5s" end="12.5s">船员解开缆绳</span><span begin="12.5s" end="15.0s">示意我们下船</span><span ttm:role="x-translation" xml:lang="en">The deckhand unties the rope and waves us off</span></p>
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
            title: "短尾奏常驻 · 阳台收衣",
            category: "尾奏",
            subtitle: "末句 15s 结束、总长 20s（5s 尾奏），保持歌词常驻不隐藏",
            format: .ttml,
            rawText: """
            <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Word">
              <body dur="20s">
                <div>
                  <p begin="1.0s" end="5.0s"><span begin="1.0s" end="3.0s">外头刚起风</span><span begin="3.0s" end="5.0s">就把阳台窗关上</span><span ttm:role="x-translation" xml:lang="en">Closed the balcony window as the wind picked up</span></p>
                  <p begin="5.5s" end="10.0s"><span begin="5.5s" end="7.8s">晾干的衬衫</span><span begin="7.8s" end="10.0s">一件件叠进篮子</span><span ttm:role="x-translation" xml:lang="en">Folded the dry shirts one by one into the basket</span></p>
                  <p begin="10.5s" end="15.0s"><span begin="10.5s" end="12.8s">屋里的小台灯</span><span begin="12.8s" end="15.0s">刚好够看书</span><span ttm:role="x-translation" xml:lang="en">The desk lamp inside is just bright enough to read</span></p>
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
            title: "无尾时间戳 LRC · 站台等车",
            category: "尾奏",
            subtitle: "LRC 末行无结束时间时，即便总长 45s 也保持显示",
            format: .lrc,
            rawText: """
            [ti:Platform Wait]
            [00:01.00]口袋里翻出一张上周的电影票
            [00:06.00]站牌下的路灯闪了两下又亮了
            [00:11.00]远处开过来一班写着回场的公交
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
            [ti:Late Train]
            [ar:Platform Four]
            [offset:250]
            [00:00.00]作词：周明
            [00:00.50]作曲：陈晨
            [00:01.00]编曲：Platform Studio
            [00:03.00]车厢里的空调开得有点低
            [00:03.00]The AC inside the train car is set a bit too cold
            [00:08.50]窗外刚过完城郊的高架桥
            [00:08.50]We just passed the overpass outside the city
            [00:12.00]离终点站还有两站路
            [00:12.00]Two more stops until the end of the line
            [00:15.00]
            """
        ),
        (
            "网易云 YRC 逐字 + 制作人信息",
            "YRC",
            """
            {"t":0,"c":[{"tx":"作词: "},{"tx":"周明"}]}
            [1200,3600](1200,900,0)下班(2100,900,0)走出(3000,1800,0)写字楼
            [5000,3500](5000,1200,0)路口(6200,1100,0)红灯(7300,1200,0)刚变绿
            [8600,2400](8600,1200,0)(顺路(9800,1200,0)买瓶水)
            """
        ),
        (
            "QQ 音乐 QRC 逐字",
            "QRC",
            """
            [ti:Pier Walk]
            [1000,3200]渡轮(1000,600)靠岸(1600,900)前鸣笛(2500,1700)
            [4500,3600]行人(4500,1200)排着队(5700,1000)走出闸口(6700,1400)
            """
        ),
        (
            "LRC-A2 扩展逐字",
            "LRC-A2",
            """
            [00:01.000]<00:01.000>Keys <00:01.800>in my coat <00:02.600>by the door<00:03.800>
            [00:04.200]<00:04.200>Alarm <00:05.300>set for seven <00:06.500>tomorrow<00:07.800>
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
