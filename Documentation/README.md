[简体中文](README.md) | [English](en/README.md)

# MelismaKit 文档索引

本索引汇总 MelismaKit 1.x 的公开文档，按入门、模块指南、播放集成与工程参考分类。目标支持平台为 macOS 15+、iOS 18+ 与 iPadOS 18+（Swift 6.1+ 工具链）。完整英文文档见 [English Documentation](en/README.md)。

## 入门

| 文档 | 内容 |
|---|---|
| [项目主页 (README)](../README.md) / [English](../README.en.md) | 工具包定位、效果预览、模块总览与最小示例 |
| [快速开始](GETTING_STARTED.md) / [English](en/GETTING_STARTED.md) | SwiftPM 与 Xcode 安装、按场景选模块、首个 SwiftUI 接入与常见排障 |

## 模块指南

| 模块 | 文档 | 内容 |
|---|---|---|
| `MelismaKit` | [歌词渲染指南](LYRICS.md) | `LyricsPlayer`、`LyricsView`、`LyricsController`、交互回调、上下文菜单、尾奏可见性与 `LyricsCueSheet` 时间表 |
| `MelismaKit` | [歌词配置参考](CONFIGURATION.md) | `LyricsConfiguration` 全量参数、macOS 与 iOS 默认值差异及常用配置组合 |
| `MelismaBackground` | [流动背景指南](BACKGROUND.md) | `MelismaBackdropView`、`FluidBackdropView`、调色参数、交叉淡入淡出与音频能量驱动 |
| `MelismaControls` | [播放控件指南](CONTROLS.md) | `TransportControls`、`PlayPauseButton`、`SkipButton`、尺寸规范、混合模式与触觉反馈 |
| `MelismaFormats` | [多格式处理指南](FORMATS.md) | 8 种格式解析、8 阶段处理管线、清洗修复选项、辅轨合并与导出有损诊断 |
| `MelismaModel` | [数据模型参考](MODEL.md) | `LyricsDocument`、`LyricGroup`、`LyricLine`、`LyricWord`、`LyricRange` 语义与元数据键 |
| `MelismaStage` | [单画布舞台指南](STAGE.md) | `MelismaStage`、`MelismaStageView`、背景帧步长、歌词区域布局、[iOS Plus Lighter 排查与迁移](STAGE.md#ios-上-plus-lighter-看起来不生效)、GPU 资源释放 |

## 集成与示例

| 文档 / 工程 | 内容 |
|---|---|
| [播放器时钟与交互集成](PLAYBACK_INTEGRATION.md) | 时钟外推与校准、倍速播放、Seek 级联动画、多视图控制器管理与音频分析桥接 |
| [MelismaPlayground 示例应用](../Examples/MelismaPlayground/README.md) / [English](../Examples/MelismaPlayground/README.en.md) | macOS / iOS / iPadOS 五页交互调参、Now Playing 演示、中英文本地化与性能 HUD |
| [ConsumerSmoke 契约工程](../Examples/ConsumerSmoke) | 独立包名的外部依赖示例，验证 6 个公开产物在 Swift 6 下的公开符号可用性与 `LyricsCueSheet` 调用 |

## 架构、性能与测试

| 文档 | 内容 |
|---|---|
| [内部架构](ARCHITECTURE.md) | 解码、时间轴、Core Text 排版、Metal 渲染管线、字形图集与模糊缓存设计 |
| [性能与基准](PERFORMANCE.md) | 离屏 GPU、窗口呈现耗时指标与本地回归测试方法 |
| [测试指南](TESTING.md) | macOS 与 iOS 统一验证入口、单元测试、确定性渲染探针、基准工具与像素一致性校验 |
| [API 稳定性与发布规范](API_STABILITY.md) | 公开 API 范围、SemVer、废弃流程、发布步骤与 Swift Package Index 收录条件 |
| [公开路线图](ROADMAP.md) / [English](en/ROADMAP.md) | 近期维护重点、中期探索方向与非目标范围（不含未确定的发布日期） |
| [贡献指南](../CONTRIBUTING.md) | 开发环境配置、首次贡献指引、代码审查清单、测试门禁、分支与提交约定、文档和许可证责任 |

## 版本与许可

| 文档 | 内容 |
|---|---|
| [变更记录](../CHANGELOG.md) / [English](en/CHANGELOG.md) | 各版本功能新增、修复与行为变更 |
| [许可证 (LICENSE)](../LICENSE) | GNU Affero General Public License v3.0 完整条款 |
| [版权与归属声明 (NOTICE)](../NOTICE) | AMLL 上游来源、修改说明与第三方声明 |
| [安全策略](../SECURITY.md) | 支持版本、私密漏洞报告与处理范围（中英双语） |
| [行为准则](../CODE_OF_CONDUCT.md) | 社区协作标准与举报方式（中英双语） |
