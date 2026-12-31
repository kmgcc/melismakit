[English](CONFIGURATION.md) | [简体中文](../CONFIGURATION.md)

# Configuration Reference

`LyricsConfiguration` is a `Sendable`, `Codable` value type configuring typography, layout, appearance, motion, effects, content, behavior, and performance for `LyricsPlayer`, `MelismaStage`, and `LyricsView`. Instantiate a default value, customize the fields you need, and pass it to the view or assign it to `LyricsView.configuration`.

All durations are in seconds; layout sizes and radii are in points (pt). Optional fields left as `nil` resolve automatically from viewport or platform rules. Out-of-range or non-finite values (`NaN` / infinity) are clamped or reset to defaults before rendering. See the [Lyrics Guide](LYRICS.md) for integration and lifecycle details.

```swift
import MelismaKit

var config = LyricsConfiguration()
config.typography.fontWeight = .semibold
config.content.preferredTranslationLanguage = "en"
config.layout.focusPosition = 0.35
config.behavior.interaction.browseResumeDelay = 3
config.performance.fpsCap = 60
```

## 1. Typography (`typography`)

Type: `LyricsConfiguration.Typography`.

| Field | Type | Default | Range & Resolution Rules |
|---|---|---|---|
| `fontFamily` | `String?` | `nil` | Primary lyric font family; `nil`, empty string, or `"system-ui"` resolves to the system font (SF Pro) |
| `cjkFontFamily` | `String?` | `nil` | Primary CJK font family; `nil` delegates to the OS script fallback chain without hardcoded regional lists |
| `fontSize` | `Double?` | `nil` | Primary font size (pt), clamped to `10...160`. When `nil`: `30` for width `<= 500`, `36` for `500 < width < 900`, `44` for `>= 900` (invalid widths resolve as `760` -> `36`) |
| `fontWeight` | `LyricsFontWeight?` | `nil` | Primary font weight; `nil` resolves to `.bold` on iOS and `.semibold` on macOS |
| `secondaryFontFamily` | `String?` | `nil` | Font family for translations and romanizations; `nil` inherits primary |
| `secondaryFontSize` | `Double?` | `nil` | Secondary font size (pt), clamped to `8...120`; `nil` resolves to `max(8, primaryFontSize * 0.55)` |
| `secondaryFontWeight` | `LyricsFontWeight?` | `nil` | Secondary font weight; `nil` resolves to `.semibold` on iOS and `.regular` on macOS |
| `backgroundFontFamily` | `String?` | `nil` | Background vocal font family; `nil` inherits primary |
| `backgroundFontSize` | `Double?` | `nil` | Background vocal font size (pt), clamped to `8...120`; `nil` resolves to `max(10, primaryFontSize * 0.7)` |
| `backgroundFontWeight` | `LyricsFontWeight?` | `nil` | Background vocal weight; `nil` follows `resolvedFontWeight` |

`LyricsFontWeight` provides `.ultraLight` (100), `.thin` (200), `.light` (300), `.regular` (400), `.medium` (500), `.semibold` (600), `.bold` (700), `.heavy` (800), `.black` (900), and `.css(Double)` (clamped to `100...900`, non-finite falls back to `400`). Variable fonts apply the OpenType `wght` axis directly; static families pick the closest normal-width face.

`LyricsConfiguration` also exposes read-only computed helpers `resolvedFontWeight`, `resolvedSecondaryFontWeight`, and `resolvedBackgroundFontWeight`.

## 2. Layout (`layout`)

Type: `LyricsConfiguration.Layout`.

| Field | Type | Default | Range & Resolution Rules |
|---|---|---|---|
| `focusPosition` | `Double?` | `nil` | Relative vertical focus position in the viewport, clamped to `0...1`; `nil` resolves to `0.32` |
| `focusAnchor` | `LyricsFocusAnchor` | `.top` | Edge of the active row aligned to `focusPosition`: `.top`, `.center`, or `.bottom` |
| `focusOffset` | `Double` | `64.0` | Fixed vertical offset (pt) applied after focus/scroll geometry; positive values shift content upward; non-finite falls back to `64.0` |
| `horizontalPadding` | `Double?` | `nil` | Leading/trailing inset (pt), minimum `0`; `nil` resolves to `20.0` for width `<= 500`, else `max(10, primaryFontSize)` |
| `horizontalAlignment` | `LyricsHorizontalAlignment` | `.left` | Physical alignment of each wrapped row: `.left`, `.center`, or `.right`. Applies to main and backing vocals, translations, and romanization; ruby and timed syllables stay with their words. Does not change writing direction or timings. Duet documents keep both original singer lanes. |
| `lineWrapping` | `LyricsLineWrapping` | `.automatic` | `.automatic` uses natural wrapping at width `<= 500` pt and balanced wrapping on wider viewports; also `.natural` and `.balanced` |
| `hidesPassedLines` | `Bool` | `false` | Hides lines that have already finished during playback |
| `alwaysPostpositionsBackground` | `Bool` | `true` | Always renders background vocals below the main line |
| `interludeDotScale` | `Double` | `1.5` | Diameter multiplier for the three-dot interlude indicator, clamped to `0.2...3.0` |

## 3. Appearance (`appearance`)

Types: `LyricsConfiguration.Appearance`, `LyricsCompositing`, and `LyricsChannelBlend`.

| Field | Type | Default | Range & Resolution Rules |
|---|---|---|---|
| `palette` | `LyricsPalette?` | `nil` | Semantic ink palette; `nil` switches between `.dark` and `.light` by appearance. When hosted inside an external shared canvas (such as `MelismaStage`) with `surfaceBlendMode == .plusLighter`, defaults to `.dark` light ink even in light-mode windows to preserve additive visibility |
| `backdropColor` | `LyricsColor?` | `nil` | Explicit solid background inside the lyrics canvas; `nil` keeps it transparent |
| `contentOpacity` | `Double` | `0.8` | Overall lyrics opacity multiplier, clamped to `0...1` |
| `inactiveRowOpacity` | `Double` | `0.8` | Opacity multiplier for inactive rows during playback, clamped to `0...1`; held at `1` when `compositing.isOpaqueSurface` is `true` so ink alpha alone distinguishes focus |
| `compositing.renderPass` | `LyricsRenderPass` | `.all` | `.all` for full single-surface output; `.base` for base pass without emphasis glow; `.highlight` for highlight pass without interlude dots |
| `compositing.isOpaqueSurface` | `Bool` | `false` | Indicates lyrics sit on an opaque surface; disables row-level opacity attenuation in favor of palette ink alpha |
| `compositing.surfaceBlendMode` | `LyricsBlendMode` | `.plusLighter` | Surface-level blend mode. Maps to outer `.blendMode(...)` in SwiftUI `LyricsPlayer` and executes directly against backdrop pixels in `MelismaStage`. Standalone `LyricsView` cannot read views behind it. Falls back to `.normal` if any `channelBlend` entry is non-nil |
| `compositing.channelBlend.inactive` | `LyricsBlendMode?` | `nil` | Per-channel blend mode for inactive ink |
| `compositing.channelBlend.current` | `LyricsBlendMode?` | `nil` | Per-channel blend mode for active base ink |
| `compositing.channelBlend.highlight` | `LyricsBlendMode?` | `nil` | Per-channel blend mode for word-sweep highlight ink |

`LyricsBlendMode` supports 10 modes: `.normal`, `.plusLighter`, `.plusDarker`, `.screen`, `.overlay`, `.lighten`, `.darken`, `.multiply`, `.colorDodge`, and `.saturation`. Inside a Metal shared canvas, non-`.normal` modes require GPU framebuffer fetch; verify visual output on target hardware.

#### Blend Mode Recommendations

Choose `surfaceBlendMode` and ink polarity to match the brightness of your backdrop:

| Host Backdrop | Recommended `surfaceBlendMode` | Recommended `palette` / `isOpaqueSurface` | Notes |
|---|---|---|---|
| Dark dynamic artwork / vibrancy (default) | `.plusLighter` | `palette = nil` or `.dark`; `isOpaqueSurface = false` | Light ink picks up backdrop color and brightens naturally; `MelismaStage` automatically picks `.dark` ink when `palette == nil` |
| Light dynamic artwork / bright translucent surface | `.plusDarker` | `palette = .light`; `isOpaqueSurface = false` | Dark ink deepens over bright backdrops without washing out; must pair with dark ink since light ink vanishes under `.plusDarker` |
| Solid opaque card / standard window fill | `.normal` | `.dark` or `.light` matching surface; `isOpaqueSurface = true` | Disables row opacity fade and uses palette ink alpha alone to avoid muddy gray layering |

> `surfaceBlendMode` defaults to `.plusLighter` for the most common dark dynamic backdrop case; override explicitly for light or opaque surfaces using the table above.

##### Making Plus Lighter Work

Beyond setting `surfaceBlendMode`, the lyrics surface must be able to read backdrop pixels:

- **iOS / iPadOS**: Use `MelismaStage` to render backdrop and lyrics into the same canvas. Stacking two layers in a `ZStack` may look identical to `.normal` on physical devices.
- **Standalone `LyricsView`**: Cannot sample views behind it.
- **Hardware**: Full display-space blending requires A14, M1, or newer chips; simulators and older chips use an approximation.

##### Verifying Plus Lighter Visually

Confirm directly on a physical device:

1. Pick bright, saturated artwork (darker backgrounds minimize the difference; pure black is identical).
2. Toggle `.plusLighter` vs. `.normal` on the same frame with all other parameters unchanged.
3. Inspect unhighlighted translucent text: when active, text glows with backdrop color; when inactive, toggling produces no visible change.

Simulators, in-app screenshots, `snapshotImage()`, and layer property inspection cannot replace this visual check. See [Plus Lighter Looks Unchanged on iOS](STAGE.md#plus-lighter-looks-unchanged-on-ios) for test code and migration steps.

### `LyricsColor` and `LyricsPalette`

`LyricsColor` initializes from platform-agnostic RGBA components: `LyricsColor(_ red: Double, _ green: Double, _ blue: Double, alpha: Double = 1, displayP3: Bool = false)` with stored properties `red`, `green`, `blue`, `alpha`, and `usesDisplayP3`, plus static constants `.white`, `.black`, and `.clear`. Components clamp to `0...1` before rendering.

`LyricsPalette()` matches `LyricsPalette.dark`:

| Field | Type | `LyricsPalette.dark` | `LyricsPalette.light` | Description |
|---|---|---|---|---|
| `mainActive` | `LyricsColor` | `(1, 1, 1, 1.0)` | `(0.08, 0.09, 0.11, 0.96)` | Active main line ink |
| `mainInactive` | `LyricsColor` | `(1, 1, 1, 0.36)` | `(0.10, 0.11, 0.14, 0.38)` | Inactive main line ink |
| `lineTimingInactive` | `LyricsColor?` | `nil` | `nil` | Inactive main ink for line-timed lyrics; falls back to `mainInactive` |
| `secondary` | `LyricsColor` | `(1, 1, 1, 0.37)` | `(0.10, 0.11, 0.14, 0.38)` | Translation and romanization ink |
| `lineTimingSecondary` | `LyricsColor?` | `nil` | `nil` | Inactive secondary ink for line-timed lyrics; falls back to `secondary` |
| `backgroundActive` | `LyricsColor` | `(1, 1, 1, 0.74)` | `(0.10, 0.11, 0.14, 0.72)` | Active background vocal ink |
| `backgroundInactive` | `LyricsColor` | `(1, 1, 1, 0.38)` | `(0.10, 0.11, 0.14, 0.34)` | Inactive background vocal ink |
| `backgroundKaraoke` | `LyricsColor` | `(1, 1, 1, 0.86)` | `(0.08, 0.09, 0.11, 0.84)` | Word-sweep highlight ink for background vocals |
| `emphasisGlow` | `LyricsColor` | `(1, 1, 1, 1.0)` | `(0.08, 0.09, 0.11, 0.28)` | Long-syllable emphasis glow color |
| `footer` | `LyricsColor` | `(1, 1, 1, 0.34)` | `(0.10, 0.11, 0.14, 0.38)` | Footer text ink |
| `backgroundBaseOpacity` | `Double` | `0.36` | `0.34` | Background vocal base opacity (`0...1`) |
| `backgroundKaraokeOpacity` | `Double` | `0.52` | `0.52` | Background vocal sweep opacity (`0...1`) |

## 4. Motion (`motion`)

Type: `LyricsConfiguration.Motion`. System Reduce Motion automatically disables position springs, scaling, and emphasis lift.

| Field | Type | Default | Range & Resolution Rules |
|---|---|---|---|
| `isSpringEnabled` | `Bool` | `true` | Master toggle for position and scale springs |
| `springDuration` | `Double` | `0.50` | Perceptual position spring duration, clamped to `0.2...1.5 s` |
| `springBounce` | `Double` | `0.6` | Position spring bounce factor, clamped to `-0.25...3.25` |
| `dynamicSpringDuration` | `Bool` | `true` | Adapts spring duration, damping, and emphasis release to pauses and inter-line cadence |
| `customPositionSpring` | `SpringParameters?` | `nil` | Low-level physics override; when non-nil, bypasses `springDuration`, `springBounce`, and `dynamicSpringDuration` |
| `resizeSpring` | `SpringParameters` | `mass: 1, damping: 22, stiffness: 120, isSoft: true` | Reflow spring for viewport resize and secondary-row toggles |
| `clickStagger` | `Double` | `0.04` | Per-row stagger interval for `.cascade` seeks, clamped to `0...0.25 s` |
| `backgroundTransition` | `Double` | `0.35` | Base expand/collapse duration for background vocals, clamped to `0.05...1.5 s` |
| `focusesInterludeSlot` | `Bool` | `true` | Lifts the finished line out of the focus slot during mid-song interludes; when `false`, keeps the previous line still and pushes following lines down |
| `compactsInterludeSlot` | `Bool` | `true` | Active only when `focusesInterludeSlot` is `true`. Caps interlude height to a single plain main row and pulls following lines up; set `false` to preserve the previous group's full height |
| `exitFade` | `Double` | `0.15` | Highlight fade-out duration on line exit, clamped to `0...1.5 s` |
| `exitFadeDelay` | `Double` | `0.08` | Delay from line exit before highlight fade starts, clamped to `0...2.0 s` |
| `exitBlurDelay` | `Double` | `0.2` | Delay from line exit before depth-of-field blur returns, clamped to `0...2.0 s` |
| `outroExitDuration` | `Double` | `1.2` | Upward exit spring duration during long outros, clamped to `0.2...1.5 s` |
| `catchUpMinimum` | `Double` | `0.12` | Minimum catch-up duration for unfinished words on exit, clamped to `0.01...2.0 s` |
| `catchUpMaximum` | `Double` | `0.28` | Maximum exit catch-up duration, clamped to `catchUpMinimum...2.0 s` |
| `reduceMotionFadeDuration` | `Double` | `0.30` | Total row fade-out/fade-in time under Reduce Motion in seconds (`0...1.5`); set to `0` for an immediate change. |

### Interlude Layout

In MelismaPlayground, **Motion & Springs -> Interlude Layout** presents a three-segment capsule updating both flags together:

| Mode | `focusesInterludeSlot` | `compactsInterludeSlot` | Visual Effect |
|---|---|---|---|
| Push Down | `false` | ignored | Previous line stays put; dots push following lines down |
| Move Up | `true` | `false` | Previous line lifts up; following lines stay put |
| Compact (default) | `true` | `true` | Previous line lifts up; following lines move up to close excess gap |

Compact mode honors `layout.focusAnchor`, sizing the slot as one plain lyric row without translations, Ruby, or background vocals, and centers the dots between neighboring group bounds throughout transitions. Intro and outro interludes are unaffected.

Supported on macOS, iOS, and iPadOS; older JSON presets missing `compactsInterludeSlot` decode with the default `true`.

### `SpringParameters`

`SpringParameters(mass: Double = 1, damping: Double = 10, stiffness: Double = 100, isSoft: Bool = false)`. Setting `isSoft = true` enforces critical damping (`2 * sqrt(mass * stiffness)`).

- Built-in presets: `.position` (`mass: 0.9, damping: 15, stiffness: 90`), `.scale` (`mass: 2, damping: 25, stiffness: 100`), `.background` (`mass: 1, damping: 20, stiffness: 50`).
- Helpers: `SpringParameters.position(duration:bounce:)`, `SpringParameters.positionOverride(duration:bounce:referenceDuration:referenceBounce:)`, and `SpringParameters.nonBouncyPosition(from:)`.

## 5. Effects (`effects`)

Type: `LyricsConfiguration.Effects`.

| Field | Type | Default | Range & Resolution Rules |
|---|---|---|---|
| `highlightMode` | `LyricsHighlightMode` | `.smooth` | `.smooth` continuous sweep or `.discrete` word-by-word illumination (active when `forcesLineTiming == false`) |
| `wordFadeWidth` | `Double` | `1.0` | Sweep gradient feather width as a multiple of primary font size, clamped to `0.05...2.0` |
| `topEdgeFadeFraction` | `Double` | `0.08` | Top opacity fade height as a fraction of viewport height (`0...0.5`); `0` disables |
| `bottomEdgeFadeFraction` | `Double` | `0.14` | Bottom opacity fade height as a fraction of viewport height (`0...0.5`); `0` disables |
| `forcesLineTiming` | `Bool` | `false` | Forces line-level highlighting even on word-timed lyrics |
| `isBlurEnabled` | `Bool` | `true` | Master toggle for inactive-row depth-of-field blur |
| `blurRadius` | `Double` | `1.25` | Base blur radius (pt) for adjacent inactive rows, clamped to `0...40` |
| `blurRowStep` | `Double` | `1.25` | Additional blur radius (pt) per row away from focus, clamped to `0...8` |
| `maxBlurRadius` | `Double` | `4.5` | Maximum blur radius cap (pt) for distant rows, clamped to `blurRadius...64` |
| `blurTransition` | `Double` | `0.42` | Blur fade-in/out duration, clamped to `0...2.0 s` (`0` under Reduce Motion) |
| `bakesSettledBlur` | `Bool` | `true` | Reuses cached Metal blurred row textures when inputs are settled |
| `isInactiveRowScaleEnabled` | `Bool` | `true` | Slightly scales down inactive rows during playback (disabled under Reduce Motion) |
| `inactiveRowScale` | `Double` | `0.98` | Scale factor for inactive rows, clamped to `0.80...1.0` |
| `isEmphasisEnabled` | `Bool` | `true` | Long-syllable lift and scale emphasis (disabled under Reduce Motion) |
| `groupsEmphasisByWord` | `Bool` | `true` | Groups adjacent syllables by word when evaluating emphasis envelopes; disable to follow raw timed segments |
| `isGlowEnabled` | `Bool` | `true` | Long-syllable glow toggle (suppressed when `appearance.compositing.renderPass == .base`) |
| `glowRadiusScale` | `Double` | `1` | Glow spread multiplier, clamped to `0...3` |
| `glowExposure` | `Double` | `5` | Glow reconstruction exposure intensity, clamped to `0...6` |

## 6. Content (`content`)

Type: `LyricsConfiguration.Content`.

| Field | Type | Default | Range & Resolution Rules |
|---|---|---|---|
| `showsTranslation` | `Bool` | `true` | Show translation secondary line |
| `showsRomanization` | `Bool` | `true` | Show romanization / transliteration layer |
| `showsRuby` | `Bool` | `true` | Show Ruby annotations above base text |
| `preferredTranslationLanguage` | `String?` | `nil` | Preferred BCP-47 translation tag; `nil` matches `Locale.preferredLanguages` (exact then primary subtag) before falling back to the first layer |
| `preferredRomanizationLanguage` | `String?` | `nil` | Preferred romanization tag; `nil` selects the first romanization layer |
| `obscenityFilter` | `LyricsObscenityFilter` | `.disabled` | Masks words flagged `isObscene`: `.disabled`, `.full`, or `.partial` (keeps first and last character) |
| `obscenityMaskCharacter` | `String` | `"*"` | Replacement character used by `obscenityFilter` |
| `footerText` | `String?` | `nil` | Footer text rendered below the final lyric line; `nil` or whitespace-only hides the footer |

When built-in context menu toggles are enabled, observe `onRowVisibilityChange` and sync `LyricsRowVisibility` back to your host `configuration.content`.

## 7. Behavior (`behavior`)

Type: `LyricsConfiguration.Behavior`, grouped into `timing`, `interaction`, and `outro`.

### Timing (`behavior.timing`)

Type: `LyricsConfiguration.TimingBehavior`.

| Field | Type | Default | Range & Resolution Rules |
|---|---|---|---|
| `isLeadInEnabled` | `Bool` | `true` | Enables line lead-in preprocessing (`bridgeShortGap` remains active even when `false`) |
| `advanceStrategy` | `LyricsAdvanceStrategy` | `.adaptive` | `.adaptive` backward-scans to avoid introducing overlaps; `.conservative` applies forward lead-in |
| `trackOffset` | `Double` | `0` | Static per-track display offset (`-20...20 s`); positive delays lyrics, negative advances them |
| `highlightAdvance` | `Double` | `0` | Shifts continuous sweep phase only (`-2...2 s`); positive advances sampling relative to the built-in `-0.100 s` baseline |
| `seekOffset` | `Double` | `0` | Applied exclusively to `seekTime` emitted by tap and long-press events (`-20...20 s`) |
| `leadIn` | `Double` | `0.6` | Near-switch line lead-in (`0...2.0 s`) |
| `nearSwitchGap` | `Double` | `0.16` | Maximum inter-line gap treated as a near switch (`0...1.0 s`) |
| `bridgeShortGap` | `Double` | `1.0` | Maximum short inter-line gap bridged to avoid focus flicker (`0...3.5 s`) |
| `backgroundYieldsToNextLine` | `Bool` | `true` | Background vocals yield focus when the next line's visual cue arrives |
| `preservesCompletedParallelHighlight` | `Bool` | `true` | Keeps completed parallel foreground lines highlighted until the group finishes |
| `highlightAnticipation` | `Double` | `0.20` | Bounded lookahead across inter-word gaps (`0...0.5 s`) |

### Interaction (`behavior.interaction`)

Type: `LyricsConfiguration.InteractionBehavior`.

| Field | Type | Default | Range & Resolution Rules |
|---|---|---|---|
| `browseResumeDelay` | `Double?` | `4.0` | Seconds after manual scrolling stops before auto-follow resumes (`>= 0`); `nil` disables auto-resume |
| `pointerExitDelay` | `Double` | `0.1` | Delay on macOS after pointer exit before inactive blur returns (`0...5.0 s`) |
| `showsHoverBackground` | `Bool` | `false` | Draws a rounded hover capsule behind hovered rows on macOS |
| `showsTapHighlight` | `Bool?` | `nil` | Press highlight feedback; `nil` resolves to `true` on iOS and `false` on macOS |

### Outro (`behavior.outro`)

Type: `LyricsConfiguration.OutroBehavior`.

| Field | Type | Default | Range & Resolution Rules |
|---|---|---|---|
| `autoHide` | `Bool` | `true` | Automatically lifts and fades out lyrics during long instrumental outros |
| `minimumDuration` | `Double` | `8.0` | Minimum instrumental tail (`mediaDuration - reliableLyricEndTime`) required to trigger auto-hide (`>= 0 s`) |
| `hideDelay` | `Double` | `1.8` | Extra hold duration after the reliable final line end before exit begins (`>= 0 s`) |
| `fadeDuration` | `Double` | `0.8` | Exit opacity curve duration (`0.05...5.0 s`); capped at `min(0.25, fadeDuration)` under Reduce Motion |

## 8. Performance (`performance`)

Type: `LyricsConfiguration.Performance`.

| Field | Type | Default | Range & Resolution Rules |
|---|---|---|---|
| `cacheBudgetBytes` | `Int` | `6 * 1024 * 1024` (6 MB) | CPU glyph bitmap cache budget, clamped to `524_288...67_108_864` (512 KB to 64 MB) |
| `overscan` | `Double` | `100` | Extra preparation margin above and below the viewport (pt), clamped to `0...1200` |
| `renderScale` | `Double` | `1.0` | Rasterization multiplier relative to display scale (`0.35...1.0`); changing resets the glyph atlas |
| `fpsCap` | `Int` | `0` | Frame-rate cap (Hz); `0` follows native display refresh (including 120 Hz ProMotion); positive values clamp to `1...120` |
| `lowPowerMode` | `LyricsLowPowerBehavior` | `.automatic` | Runtime-only adjustments applied while the system is in Low Power Mode. Use `.disabled` for host-managed policies. |

`LyricsLowPowerBehavior` defaults to `isEnabled: true`, `disablesBlur: true`, `disablesGlow: true` and `fpsCap: 60`. A positive low-power cap is clamped to 1–120 Hz and never overrides a lower host cap. Set it to `nil` for no additional cap. Each effect can be opted out independently.

## Batched Updates and Incremental Invalidation

Assigning `LyricsView.configuration` diffs fields to minimize rebuild work:

- Changing only `behavior.timing.highlightAdvance` shifts sweep sampling without rebuilding the timeline or interrupting active springs.
- Other `behavior.timing` changes rebuild the timeline; `behavior.outro` changes recalculate outro eligibility only.
- Changing `typography`, `layout.horizontalPadding`, `layout.horizontalAlignment`, `layout.lineWrapping`, `effects.wordFadeWidth`, `effects.isEmphasisEnabled`, `effects.groupsEmphasisByWord`, `appearance.compositing.isOpaqueSurface`, or `content` flags (other than `footerText`) triggers incremental reflow; `typography` changes also clear text-layout caches.
- Changing `performance.renderScale` resets the Metal glyph atlas; other appearance or effect toggles apply on subsequent frames.

Batch multiple mutations into one local copy before assigning:

```swift
var compact = LyricsConfiguration()
compact.typography.fontSize = 24
compact.layout.horizontalPadding = 16
compact.content.showsRomanization = false
compact.effects.isGlowEnabled = false
compact.performance.fpsCap = 60
```

Source definitions:

- [LyricsConfiguration.swift](../../Sources/MelismaKit/Configuration/LyricsConfiguration.swift)
- [LyricsPalette.swift](../../Sources/MelismaKit/Configuration/LyricsPalette.swift)
- [Motion.swift](../../Sources/MelismaKit/Motion/Motion.swift)
