[English](PERFORMANCE.md) | [简体中文](../PERFORMANCE.md)

# Performance and Benchmarks

## Metal Measurements (1.0+)

Standard `--scale ... --json` CPU benchmarks instantiate an unattached view and measure main-thread layout and scene snapshot assembly only. Use Release `--gpu` to measure Metal command buffer execution, and `--present` on macOS to inspect real windowed presentation. Both output JSON and accept either the built-in synthetic corpus or a local `--song` folder containing `lyrics.ttml` and optional `cover.jpg`.

```sh
swift build -c release --product MelismaKitBench
.build/release/MelismaKitBench --gpu --scene stage --seconds 5
.build/release/MelismaKitBench --present --seconds 10
swift run -c release MelismaKitParity transition
```

- Offscreen GPU tests use 2x textures (dimensions in points), stepping at 1/120 s after 60 warmup frames and waiting for GPU completion per commit. Available scenes: `plain` (no blur), `blur` (default lyrics), `uncached` (settled-blur reuse off), `noGlow`, and `stage` (lyrics + fluid backdrop). Use `--start` to offset into the song.
- `gpuMS` spans command buffer start-to-end (including encoded backdrop); `cpuMS` measures main-thread snapshot building; `encodeMS` measures command encoding and submission. Row blur cache peak tracks retained cross-frame textures only, not total process VRAM.
- Windowed `--present` runs at native display refresh with pointer hover disabled, dropping the first second and counting intervals exceeding 1.5x the nominal display period from `presentedTime`. Keep the window visible throughout.

### Apple M3 Reference Sample

Measured on macOS 27.2.1 over 600 offscreen frames with a local word-timed Japanese track + translation (not included in the repository due to copyright; omit `--song` to reproduce on the bundled synthetic corpus or supply your own local `--song` directory) and fluid backdrop at `backdropFrameStride = 2` (milliseconds):

| Target Pixels | Scene | GPU P50 Before -> After | GPU P95 Before -> After | Frames > 8.33 ms Before -> After |
|---|---|---:|---:|---:|
| 1520x1440 | Default lyrics | 3.90 -> 1.64 | 8.05 -> 3.72 | 23 -> 0 |
| 1520x1440 | Stage (with backdrop) | 4.39 -> 2.08 | 9.21 -> 3.18 | 43 -> 1 |
| 2880x1800 | Default lyrics | 5.55 -> 2.16 | 8.11 -> 3.51 | 21 -> 0 |
| 2880x1800 | Stage (with backdrop) | 6.44 -> 2.49 | 9.72 -> 4.77 | 86 -> 2 |

Peak retained blur pools were 16.3 and 23.0 MiB respectively. A 10-second 60 Hz windowed presentation check presented 600 frames; 120 Hz hardware must be verified directly on ProMotion devices.

## Historical CPU Baseline (v0.5.2)

Sections 1–3 below record the **legacy CPU path** from v0.5.2 (Apple M3, macOS 27.2.1, Swift 6.4.2, Release, `760x720`, 120 fps for 10 s, `n = 1200`) and do **not** represent 1.0 Metal GPU timings. Always compare candidates against a baseline re-run on the same machine, OS, song, and viewport.

### 1. Load Timings (ms)

| Corpus Mode | Lines | decode | install | first frame | decode + install |
|---|---:|---:|---:|---:|---:|
| Synthetic `word` | 120 | 10.0 | 25.6 | 0.9 | 35.6 |
| Synthetic `word` | 400 | 28.1 | 28.1 | 1.0 | 56.2 |
| `ruby` | 120 | 11.3 | 41.9 | 5.9 | 53.2 |
| `line` | 120 | 3.2 | 29.3 | 0.9 | 32.4 |
| `longWord` | 120 | 5.2 | 34.6 | 6.7 | 39.8 |

### 2. Steady-State Frame Timings (ms, 120 fps, n = 1200)

| Corpus Mode | p50 | p95 | p99 | max | >8.33 ms | >16.67 ms | Peak Cache |
|---|---:|---:|---:|---:|---:|---:|---:|
| 120 `word` | 0.091 | 0.392 | 0.677 | 1.578 | 0 | 0 | 5980 KB |
| 400 `word` | 0.259 | 0.938 | 1.694 | 2.317 | 0 | 0 | 5980 KB |
| 120 `ruby` | 0.084 | 0.288 | 0.737 | 1.561 | 0 | 0 | 3888 KB |
| 120 `line` | 0.083 | 0.385 | 0.649 | 1.198 | 0 | 0 | 6002 KB |
| 120 `longWord` | 0.196 | 4.284 | 6.665 | 33.246 | 2 | 1 | 1449 KB |

## 3. Metal Rendering Strategy (1.0+)

- Per-row blur processes only cropped glyph bounds plus filter margin aligned to pixels, downsampling to 1/2 or 1/4 resolution when target-pixel Gaussian sigma exceeds 5 or 20.
- `effects.bakesSettledBlur` caches stable blurred rows (pool cap 48 MiB, freed on the next render when blur is disabled) and invalidates whenever glyphs, colors, transforms, atlas generation, blur radius, or content opacity change.
- Glyph masks pack into single-channel `.r8Unorm` atlas pages; emphasis glow uses local multi-scale filtering. Verify framebuffer-fetch blending and adaptive glow on physical Apple GPU family 7+ devices rather than the iOS Simulator.

## 4. Local Reproduction Commands

```sh
# Release CPU baselines
swift run -c release MelismaKitBench --scale 120 --mode word
swift run -c release MelismaKitBench --scale 400 --mode word
swift run -c release MelismaKitBench --scale 120 --mode ruby
swift run -c release MelismaKitBench --scale 120 --mode line
swift run -c release MelismaKitBench --scale 120 --mode longWord

# Machine-readable JSON
swift run -c release MelismaKitBench --scale 120 --json

# Probe load timing & offscreen capture
swift run -c release MelismaKitProbe --scale 120 --load-timing /tmp/probe 10 760 720

# Verify synthetic corpus checksums
swift run --quiet MelismaKitBench --verify-fixtures
```

After updating the synthetic corpus generator, regenerate `Fixtures/` and `Fixtures/SHA256SUMS.txt` with `MelismaKitBench --emit-fixtures`.

## 5. Benchmark Gate (`script/bench_gate.py`)

`bash script/verify.sh release` and the `Release candidate` CI job validate `MelismaKitBench --scale 120 --json` against loose order-of-magnitude guardrails (`installMS <= 4000 ms`, `frameP50 <= 50 ms`, `frameP99 <= 100 ms`, `frameMax <= 600 ms`, `>8.33 ms <= 900`, `>16.67 ms <= 300`). These guardrails catch catastrophic CPU regressions only and never replace physical-device `--gpu`, `--present`, or [hardware release acceptance](TESTING.md#hardware).

## 6. Tuning Recommendations

- **Large documents**: Decode off-thread with `TTMLDecoder().decodeAsync(_:)` before installing on `@MainActor`.
- **Low-power / persistent fullscreen**: Combine `performance.renderScale` (e.g., `0.75`), `performance.fpsCap` (e.g., `60`), and optional blur/glow toggles.
- **Oversized views behind clip masks**: Set `LyricsView.visibleCanvasRect` to shrink drawable memory to the visible rect ([Visible Canvas](LYRICS.md#visible-canvas)).
- **Compact 8-bit drawables (default)**: `LyricsView.prefersCompactDrawable` defaults to `true`, cutting drawable IOSurface memory roughly in half ([Compact Drawable](LYRICS.md#compact-drawable)). On Apple M3 (macOS 27.3, 60 Hz, 893 × 1463.5 pt @2x, visible height 1043.5 pt, 3 drawables via `vmmap -interleaved`):

  | Configuration | Drawable (px) | IOSurface |
  |---|---|---:|
  | `prefersCompactDrawable = false` | 1786 x 2927, 16-bit | 120.9 MB |
  | `visibleCanvasRect` only (16-bit) | 1786 x 2087, 16-bit | 86.7 MB |
  | Default (`prefersCompactDrawable = true`) | 1786 x 2927, 8-bit | 60.9 MB |
  | Default + `visibleCanvasRect` | 1786 x 2087, 8-bit | 43.8 MB |
  | After `releaseRenderingResources()` | 1 x 1 | 0 MB |

- **Background / offscreen views**: Disable `automaticDisplayUpdates` while occluded and call `pruneTransientCaches()` on backgrounding or memory pressure. Use `script/summarize_profile.py` to summarize Xcode Instruments exports.

## 7. Backdrop Audio Latency and Compensation

When driving `MelismaBackground` with live 4-band audio energy (`BackdropAudioEnergy`), total latency consists of host analysis windowing (10–12 ms for a 1024-point Hann window), tap buffer cadence (10–21 ms for 512–1024 frames @ 48 kHz), main-thread delivery (1–2 frames if using SwiftUI `@State`), `FluidBackdropState`'s internal envelope (25 ms low-pass, leaky peak-hold with 0.40 s bass decay, 8 ms attack / 120 ms release, quintic smootherstep), and display presentation (1–2 frames).

- **Minimize host latency**: Use a 512-frame tap (~94 Hz @ 48 kHz) and supply energy through `audioEnergyProvider` (reading a lock-protected latest value box right before each frame) instead of updating `@State` or `audioEnergy` per callback.
- **Compensate audio output latency**: Tapping `mainMixerNode` captures samples *before* speaker/Bluetooth output latency (10–30 ms built-in speakers, 150–300 ms Bluetooth). Delay the energy feed by `AVAudioSession.sharedInstance().outputLatency` (iOS) or `AVAudioEngine.outputNode.presentationLatency` + device output latency (macOS) to keep visuals aligned with audible beats.
