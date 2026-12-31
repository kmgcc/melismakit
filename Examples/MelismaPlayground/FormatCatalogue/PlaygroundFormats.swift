import Foundation
import MelismaFormats

/// Data shared by the Playground menus, file pickers and their parser-backed tests.
/// The same two timing markers make it easy to see how different syntaxes express one line.
enum PlaygroundFormats {
    struct Sample {
        let format: LyricsInputFormat
        let content: String

        init(_ format: LyricsInputFormat, _ content: String) {
            self.format = format
            self.content = content
        }
    }

    static let samples: [Sample] = [
        .init(.init(.ttml), """
            <tt xmlns="http://www.w3.org/ns/ttml"><body><div>
              <p begin="1s" end="3s"><span begin="1s" end="2s">标</span><span begin="2s" end="3s">记</span></p>
            </div></body></tt>
            """),
        .init(.init(.lrc), "[00:01.00]标记\n[00:03.00]"),
        .init(.init(.lrcA2), "[00:01.000]<00:01.000>标<00:02.000>记<00:03.000>"),
        .init(.init(.yrc), "[1000,2000](1000,1000,0)标(2000,1000,0)记"),
        .init(.init(.qrc), "[1000,2000]标(1000,1000)记(2000,1000)"),
        .init(.init(.lys), "[4]标(1000,1000)记(2000,1000)"),
        .init(.init(.lyl), "[1000,3000]标记"),
        .init(.init(.lqe), """
            [Lyricify Quick Export]
            [version:1.0]
            [lyrics: format@Lyricify Syllable]
            [4]标(1000,1000)记(2000,1000)
            [translation: format@LRC, language@en]
            [00:01.000]Marker
            """),
        .init(.krc, "[1000,2000]<0,1000,0>标<1000,1000,0>记"),
        .init(.spl, "[00:01.000]标[00:02.000]记[00:03.000]\nMarker"),
        .init(.srt, "1\n00:00:01,000 --> 00:00:03,000\n标记"),
        .init(.webVTT, "WEBVTT\n\n00:01.000 --> 00:03.000\n标<00:02.000>记"),
    ]

    /// Shared entry point for the text editor and its parser-backed regression tests.
    static func importText(_ text: String, hint: LyricsInputFormat?, options: LyricsParseOptions) throws -> LyricsImportResult {
        try LyricsImporter(
            format: hint ?? options.format.map(LyricsInputFormat.init),
            ttmlProfile: options.ttmlProfile, maxInputBytes: options.maxInputBytes
        ).parse(text)
    }

    /// Use catalogue order for folder discovery; visit overlapping extensions only once.
    static let fileExtensions: [String] = {
        var seen = Set<String>()
        return LyricsInputFormat.allCases.flatMap(\.fileExtensions).filter { seen.insert($0).inserted }
    }()

    /// Honor specific file types, but never force a parser for a shared .lrc extension.
    /// In particular, a generic .lrc may contain plain LRC, LRC-A2 or a Salt Player export.
    static func fileHint(for url: URL) -> LyricsInputFormat? {
        switch url.pathExtension.lowercased() {
        case "alrc": .init(.lrcA2)
        case "spl": .spl
        case "krc": .krc
        default: nil
        }
    }

    /// Existing diagnostic cases are kept separate from the one-per-format syntax reference.
    static let processingSamples: [(title: String, format: LyricsInputFormat, content: String)] = [
        (
            "含制作人信息 + 偏移 + 双语 LRC",
            .init(.lrc),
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
            .init(.yrc),
            """
            {"t":0,"c":[{"tx":"作词: "},{"tx":"周明"}]}
            [1200,3600](1200,900,0)下班(2100,900,0)走出(3000,1800,0)写字楼
            [5000,3500](5000,1200,0)路口(6200,1100,0)红灯(7300,1200,0)刚变绿
            [8600,2400](8600,1200,0)(顺路(9800,1200,0)买瓶水)
            """
        ),
        (
            "QQ 音乐 QRC 逐字",
            .init(.qrc),
            """
            [ti:Pier Walk]
            [1000,3200]渡轮(1000,600)靠岸(1600,900)前鸣笛(2500,1700)
            [4500,3600]行人(4500,1200)排着队(5700,1000)走出闸口(6700,1400)
            """
        ),
        (
            "LRC-A2 扩展逐字",
            .init(.lrcA2),
            """
            [00:01.000]<00:01.000>Keys <00:01.800>in my coat <00:02.600>by the door<00:03.800>
            [00:04.200]<00:04.200>Alarm <00:05.300>set for seven <00:06.500>tomorrow<00:07.800>
            """
        ),
        (
            "纯音乐标识 LRC",
            .init(.lrc),
            """
            [00:00.00]纯音乐，请欣赏
            """
        ),
    ]
}
