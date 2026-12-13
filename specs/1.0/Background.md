# MelismaKit 1.0 Background Specification (`MelismaBackground`)

> 状态：Draft（基于 `MASTER.md` 及本地已归档基线 `362c19a` 编写）  
> 上层基准：`specs/1.0/MASTER.md`  
> 适用范围：原生 Metal 丝绸流体背景模块 `MelismaBackground` 1.0 的产品范围、1.0 统一命名 API、自定义色板输入设计、零父视图重绘音频能量控制器、3-Pass Metal 管线与自动休眠契约、以及增量改造与验收标准。

---

## 1. 模块定位与产品边界

| 属性 | 约定 |
|---|---|
| Public Product | `.library(name: "MelismaBackground", targets: ["MelismaBackground"])` |
| 支持平台 | macOS 15+、iOS 18+ / iPadOS 18+ |
| 系统框架依赖 | `Foundation`、`CoreGraphics`、`Metal`、`MetalKit`、`MetalPerformanceShaders`、`QuartzCore`、`simd`，以及 macOS `AppKit` / iOS `UIKit`、`SwiftUI`（`#if canImport(SwiftUI)`） |
| 包内依赖 | **无**（不依赖 `MelismaKit`、`MelismaModel`、`MelismaFormats`、`MelismaControls`） |
| 第三方依赖 | **零依赖** |

产品边界决策（已锁定）：
- **1.0 专注打磨已实现的原生 Metal 丝绸流体背景（Fluid Backdrop）**。
- **不实现 AMLL Mesh Gradient，也不将其列为 1.1 或未来既定路线图**；不为假想的多背景引擎提前构造协议抽象层。
- 在当前已通过 20/20 测试且视觉参数已调优固化的本地基线（`362c19a`）之上，1.0 重点完成：
  1. 统一 1.0 全家桶公开命名；
  2. 补齐**自定义色板输入（`BackdropPalette` / `BackdropSource`）**与色板↔封面平滑 crossfade；
  3. 增加可选的零父视图重绘控制器 **`BackdropController`**（解决高频音频能量推送引发 SwiftUI 父视图刷新的问题）；
  4. 完善非法参数钳制、DocC 注释与实机能耗/帧率验收。

---

## 2. 1.0 公开 API 契约（统一命名体系）

严格对齐 `MASTER.md` 2.5 节：去冗余 `Melisma` 前缀，SwiftUI 视图短名无 `View` 后缀，AppKit/UIKit 视图统一 `*View` 后缀，配置统一 `*Configuration` 后缀。

### 2.1 类型总览与本地基线命名对照

| 本地基线（`362c19a`） | 1.0 正式命名 | 说明 |
|---|---|---|
| `FluidBackdropView` | `FluidBackdropView` | AppKit / UIKit 原生视图（保留） |
| `MelismaBackdropView` | **`FluidBackdrop`** | SwiftUI 声明式视图（去冗余前缀与 `View` 后缀） |
| `BackdropAudioEnergy` | **`AudioEnergy`** | 四频段归一化音频能量（简短自然） |
| `BackdropConfiguration` | `BackdropConfiguration` | 视觉分级、流动、帧率与休眠配置（保留） |
| *(新增)* | **`BackdropColor`** / **`BackdropPalette`** / **`BackdropSource`** | 自定义色板与统一背景源输入 |
| *(新增)* | **`BackdropController`** | SwiftUI 零父视图重绘音频能量与切歌控制器 |

### 2.2 音频能量、颜色、色板与背景源

```swift
/// 四频段归一化音频能量（`0...1`，非法与越界值内部自动钳制）。
public struct AudioEnergy: Equatable, Hashable, Sendable {
    public var bass: Float
    public var lowMid: Float
    public var midHigh: Float
    public var presence: Float

    public static let zero = AudioEnergy()

    public init(bass: Float = 0, lowMid: Float = 0, midHigh: Float = 0, presence: Float = 0)
    /// 单标量响度便利构造器（按频段自然衰减分布）。
    public init(level: Float)
}

/// sRGB RGBA 颜色值（分量 `0...1`）。
public struct BackdropColor: Equatable, Hashable, Codable, Sendable {
    public var red: Float
    public var green: Float
    public var blue: Float
    public var alpha: Float

    public init(_ red: Float, _ green: Float, _ blue: Float, alpha: Float = 1)
}

/// 自定义多色调色板（2–4 个关键色调，内部合成平滑 256×256 色场喂入同一套 3-Pass 丝绸管线）。
public struct BackdropPalette: Equatable, Hashable, Codable, Sendable {
    public var primary: BackdropColor
    public var secondary: BackdropColor
    public var accent: BackdropColor
    public var deep: BackdropColor

    public init(
        primary: BackdropColor,
        secondary: BackdropColor,
        accent: BackdropColor? = nil,
        deep: BackdropColor? = nil
    )

    /// 供无封面场景或演示开箱使用的内置静谧深蓝灰默认色板。
    public static let midnight: Self
}

/// 统一背景视觉源：支持专辑封面、自定义色板或回退默认底色，任意两者切换均支持平滑 crossfade。
public enum BackdropSource: Equatable, Sendable {
    case none
    case artwork(CGImage)
    case palette(BackdropPalette)
}
```

### 2.3 配置结构体（`BackdropConfiguration`）

沿用已由维护者视觉调优并固化通过的 `.standard` 默认参数，全部字段具备明确单位与安全钳制范围：

```swift
public struct BackdropConfiguration: Equatable, Hashable, Sendable {
    /// Rec.709 感知饱和度倍率，钳制 `0...4.0`（默认 `1.80`）。
    public var saturation: Float
    /// 饱和前基础压暗比例，钳制 `0...0.95`（默认 `0.30`）。
    public var dimAmount: Float
    /// 暗部柔和雾感提亮，钳制 `0...0.5`（默认 `0.08`）。
    public var shadowLift: Float
    /// 整体亮度倍率，钳制 `0.1...2.0`（默认 `1.00`）。
    public var brightness: Float
    /// 四分之一分辨率高斯模糊半径倍率，钳制 `0.25...2.0`（默认 `0.75`）。
    public var blurScale: Float
    /// 丝绸捏合波虚实边缘强度，钳制 `0...1.0`（防止网格自交，默认 `1.00`）。
    public var foldIntensity: Float
    /// 轨道旋转与丝绸呼吸速度倍率，钳制 `0...4.0`（默认 `1.00`）。
    public var flowSpeed: Float
    /// 三级音频包络径向呼吸响应强度，钳制 `0...2.0`（默认 `0.85`）。
    public var audioReactivity: Float
    /// 切歌封面 / 色板切换 crossfade 时长（秒），钳制 `0...5.0`（默认 `0.8`）。
    public var crossfadeDuration: Double
    /// 偏好 Metal 渲染帧率（Hz），钳制 `1...120`（默认 `60`）。
    public var preferredFramesPerSecond: Int
    /// 为 `true` 时，暂停且过渡/能量收敛后自动舒展并停帧休眠；为 `false` 时暂停后保持轻柔慢速流动。
    public var pauseWhenIdle: Bool
    /// 全分辨率输出三角 PDF 抖动强度，钳制 `0...2.0`（默认 `1.0`）。
    public var ditherStrength: Float

    public static let standard = BackdropConfiguration()

    public init(
        saturation: Float = 1.80,
        dimAmount: Float = 0.30,
        shadowLift: Float = 0.08,
        brightness: Float = 1.00,
        blurScale: Float = 0.75,
        foldIntensity: Float = 1.00,
        flowSpeed: Float = 1.00,
        audioReactivity: Float = 0.85,
        crossfadeDuration: Double = 0.8,
        preferredFramesPerSecond: Int = 60,
        pauseWhenIdle: Bool = true,
        ditherStrength: Float = 1.0
    )
}
```

### 2.4 AppKit / UIKit 原生视图：`FluidBackdropView`

```swift
@MainActor
public final class FluidBackdropView: MelismaPlatformView { // NSView (macOS) / UIView (iOS)
    public var source: BackdropSource
    public var configuration: BackdropConfiguration
    public var audioEnergy: AudioEnergy
    public var isPlaying: Bool

    /// 兼容封面快捷读写属性（映射到 `source`）。
    public var artwork: CGImage? { get set }

    public func setSource(_ source: BackdropSource, animated: Bool = true)
    public func setArtwork(_ image: CGImage?, animated: Bool = true)
    public func setPalette(_ palette: BackdropPalette, animated: Bool = true)
    #if os(macOS)
    public func setArtwork(_ image: NSImage?, animated: Bool = true)
    #elseif os(iOS)
    public func setArtwork(_ image: UIImage?, animated: Bool = true)
    #endif

    /// 确定性离屏快照渲染（输出 sRGB `CGImage`），用于测试与静态导出。
    public func renderSnapshot(size: CGSize) -> CGImage?
    /// 主动暂停渲染并释放全部 GPU 纹理与管线资源。
    public func releaseRenderingResources()
}
```

### 2.5 声明式 SwiftUI 视图与零重绘控制器：`FluidBackdrop` + `BackdropController`

```swift
/// 零父视图重绘的背景控制器：适合高频推送 `AudioEnergy`（30–60 Hz）的播放器，
/// 更新音频能量或切歌过渡时直达底层 `FluidBackdropView`，不触发 SwiftUI 父视图树重绘。
@MainActor
public final class BackdropController {
    public private(set) var source: BackdropSource
    public private(set) var isPlaying: Bool

    public init(source: BackdropSource = .none, isPlaying: Bool = true)
    public func setSource(_ source: BackdropSource, animated: Bool = true)
    public func setArtwork(_ image: CGImage?, animated: Bool = true)
    public func setPalette(_ palette: BackdropPalette, animated: Bool = true)
    public func setPlaying(_ isPlaying: Bool)
    public func updateAudioEnergy(_ energy: AudioEnergy)
    public func releaseRenderingResources()
}

/// 声明式 SwiftUI 丝绸流体背景。
@MainActor
public struct FluidBackdrop: View {
    /// 入口 A（极简声明式）：直接传封面、`BackdropSource` 或 `BackdropPalette`。
    public init(
        source: BackdropSource = .none,
        configuration: BackdropConfiguration = .standard,
        audioEnergy: AudioEnergy = .zero,
        isPlaying: Bool = true
    )
    public init(
        artwork: CGImage?,
        configuration: BackdropConfiguration = .standard,
        audioEnergy: AudioEnergy = .zero,
        isPlaying: Bool = true
    )
    public init(
        palette: BackdropPalette,
        configuration: BackdropConfiguration = .standard,
        audioEnergy: AudioEnergy = .zero,
        isPlaying: Bool = true
    )
    #if os(macOS)
    public init(artwork: NSImage?, configuration: BackdropConfiguration = .standard, audioEnergy: AudioEnergy = .zero, isPlaying: Bool = true)
    #elseif os(iOS)
    public init(artwork: UIImage?, configuration: BackdropConfiguration = .standard, audioEnergy: AudioEnergy = .zero, isPlaying: Bool = true)
    #endif

    /// 入口 B（零父视图重绘，推荐高频音频律动场景）。
    public init(
        controller: BackdropController,
        configuration: BackdropConfiguration = .standard
    )
}
```

---

## 3. 渲染管线、自定义色板合成与休眠契约

### 3.1 3-Pass Metal 丝绸流体管线（复用并保留既有验证成果）

1. **Pass 0（源纹理准备 & Crossfade）**：
   - 封面源：下采样为 `256×256` sRGB `.rgba8Unorm` 纹理；
   - **自定义色板源（1.0 新增）**：在 CPU 一次性光栅化（或轻量 Metal pass）将 `BackdropPalette` 的 4 个关键色合成为平滑双线性/径向渐变 `256×256` 源纹理，直接复用 Pass 0b 的 `artwork_blend_fragment`，实现**封面 ↔ 色板 ↔ 色板**全组合无跳变 crossfade；
   - `.none` 源：回退静谧深石板底色纹理。
2. **Pass 1（1/4 分辨率旋转合成 + MPS 宽模糊）**：
   - `.rgba16Float` 扩展有符号色域渲染 3 实例偏心旋转图层，再经缓存的 `MPSImageGaussianBlur`（边界 `.zero` 归一化，避免黑边污染）零每帧分配完成模糊。
3. **Pass 2（全分辨率 64×64 解析丝绸网格）**：
   - 6 套全画幅非自交保面积长弯弧丝绸构图，呼吸波谷或暂停恢复时零跳变自动轮换；
   - 扩展色域色彩分级、色相隔离暖红防荧光滚降、近白封面可读性上限（保障白色歌词可读）与全分辨率三角 PDF 抖动消色带。

### 3.2 音频响应与低功耗休眠契约

组件只接收四频段能量，不读取音频文件，也不改变播放时钟。优先用 `audioEnergyProvider` 在每帧获取能量。回调运行在主线程，只做缓存查询，解码和 FFT 放在后台。也可以直接传入 `audioEnergy`。

| 宿主能获得的数据 | 同步方法 |
| --- | --- |
| 本地文件 | 后台分段分析，绘制时按播放位置查表。Playground 在 44.1/48 kHz 下用 2048 点 Hann 窗，每 512 帧记录一次窗中心对应的能量。 |
| 流式播放，能读取即将播放的 PCM | 只分析已解码的短缓冲。用窗口中心的媒体时间戳保存能量，按预计出声位置查询。切歌、跳转或直播时间戳中断时清空过期结果。 |
| 只能获取当前 PCM 或实时频谱 | 直接提供最新能量，避免再叠加长平滑。无法提前获知的鼓点会有残余延迟。 |
| 没有 PCM 或能量数据 | 传入零能量，保留背景自然流动。 |

可预读时，宿主可以从当前可听位置向前查约 20 ms 的能量（媒体时间增量为 0.020 秒乘以播放倍速），再按实际设备校准。若时钟已包含输出补偿，避免重复补偿。无需默认延迟音频；严格同步且无法预读时，宿主可选择缓冲音频，并让歌词、视频和进度共用补偿后的时钟。

- **三级音乐包络**采用 25 ms 输入滤波、分频段峰值保持（低频默认 0.40 s、低中频 0.9 s、中高频 2.5 s、临场感 0.9 s），再以 8 ms 起、120 ms 落跟随，并应用五次 Smootherstep。时间常数不代表固定输出延迟。
- **暂停与休眠**：
  - `pauseWhenIdle == true`：`isPlaying = false` 时经约 1 秒柔和舒展至开阔雾感洗色，待 `motionVelocity`、音频包络与 crossfade 全部低于 `settleThreshold` 且提交最终静帧后，自动设 `mtkView.isPaused = true` 实现零 GPU 唤醒；
  - `pauseWhenIdle == false`：暂停后保持温和慢速流动，由宿主通过配置自由决定；
  - **离窗 / 隐藏 / 后台**：`viewDidMoveToWindow` / `didMoveToWindow` / 视图隐藏 / 场景进入后台时立即暂停 `MTKView` 并清除时间戳；`dismantle` 调用 `releaseRenderingResources()` 释放全部纹理。

---

## 4. 验证与验收标准

- **保留并迁入全部 20 项既有 `MelismaBackgroundTests`**（ABI 布局、网格单调性、音频包络、休眠唤醒、跨淡混合、浅色/纯白/过饱和/空封面可读性、离屏快照）。
- **新增 1.0 测试**：
  - `BackdropPalette` 渲染产出显著色域分布且纯亮色板仍满足歌词可读性上限；
  - `artwork ↔ palette` 与 `palette A ↔ palette B` 平滑 crossfade；
  - `BackdropController` 绑定/解绑、`updateAudioEnergy` 不失效 SwiftUI 视图树、切源与释放资源；
  - `pauseWhenIdle == false` 暂停继续流动 vs `true` 最终停帧的确定性状态机测试；
  - 全量配置非法值（`NaN` / 负数 / 超上限）安全钳制测试。
- **静态门禁**：零包内跨模块依赖，公开 API 零 `Melisma*` 前缀泄漏。
