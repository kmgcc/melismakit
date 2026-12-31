# ``MelismaControls``

Vector media transport controls with Core Animation spring choreography for macOS 15+, iOS 18+, and iPadOS 18+.

## Overview

`MelismaControls` provides a morphing play/pause button, three-arrow relay skip buttons, and a combined transport bar built with Core Graphics and Core Animation `CAShapeLayer`. It requires neither Metal nor any other MelismaKit module, and adapts automatically to Reduce Motion and platform sizing.

## Topics

### SwiftUI Views

- ``TransportControls``
- ``PlayPauseButton``
- ``SkipButton``

### AppKit and UIKit Views

- ``TransportControlsView``
- ``PlayPauseButtonView``
- ``SkipButtonView``
- ``ControlPlatformView``

### Configuration and Feedback

- ``ControlConfiguration``
- ``ControlMetrics``
- ``ControlStyle``
- ``ControlColor``
- ``ControlBlendMode``
- ``ControlHapticFeedback``
- ``ControlMotionConfiguration``
- ``ControlSpringParameters``
- ``ControlReduceMotionBehavior``
- ``ControlAccessibilityLabels``
- ``ControlFeedbackEvent``
- ``SkipDirection``
