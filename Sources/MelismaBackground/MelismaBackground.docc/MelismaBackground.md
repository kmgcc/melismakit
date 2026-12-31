# ``MelismaBackground``

Artwork-driven Metal fluid backdrop views and reusable render pass for Apple platforms.

## Overview

`MelismaBackground` renders flowing gradient backdrops derived from album artwork using Metal render passes, with smooth cover crossfades, perceptual color grading, optional 4-band audio reactivity, and automatic idle sleep. It has no dependency on `MelismaKit` or `MelismaModel`.

For screens showing both a fluid backdrop and synchronized lyrics, prefer `MelismaStage` to share a single `CAMetalLayer` and command buffer.

## Topics

### Views and Render Pass

- ``MelismaBackdropView``
- ``FluidBackdropView``
- ``BackdropRenderPass``

### Configuration and Audio Energy

- ``BackdropConfiguration``
- ``BackdropReduceMotionBehavior``
- ``BackdropAudioEnergy``
- ``BackdropAudioResponse``
