---
title: "Camera Control"
slug: "camera-control"
source_url: "https://developer.apple.com/design/human-interface-guidelines/camera-control"
role: "article"
abstract: "The Camera Control provides direct access to your app’s camera experience."
platforms_mentioned: [iOS, iPadOS, macOS]
related: []
---

# Camera Control

The Camera Control provides direct access to your app’s camera experience.

![A stylized representation of the Camera Control.](https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/.claude/skills/apple-hig/images/inputs-camera-control-intro.png)

On iPhone 16 and iPhone 16 Pro models, the Camera Control quickly opens your app’s camera experience to capture moments as they happen. When a person lightly presses the Camera Control, the system displays an overlay that extends from the device bezel.

![A screenshot showing callouts to the Camera Control and overlay on iPhone in landscape orientation.](https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/.claude/skills/apple-hig/images/camera-control-button-callout.png)

The overlay allows people to quickly adjust controls. A person can view the available controls by lightly double-pressing the Camera Control. After selecting a control, they can slide their finger on the Camera Control to adjust a value to capture their content as they want.

![A partial screenshot of the Camera Control overlay displaying its controls.](https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/.claude/skills/apple-hig/images/camera-control-picker.png)

## Anatomy

The Camera Control offers two types of controls for adjusting values or changing between options:

- A *slider* provides a range of values to choose from, such as how much contrast to apply to the content.
- A *picker* offers discrete options, such as turning a grid on and off in the viewfinder.

![A partial screenshot of the Camera Control overlay displaying a slider control.](https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/.claude/skills/apple-hig/images/camera-control-slider-control.png)

![A partial screenshot of the Camera Control overlay displaying a picker control.](https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/.claude/skills/apple-hig/images/camera-control-picker-control.png)

In addition to custom controls that you create, the system provides a set of standard controls that you can optionally include in the overlay to allow someone to adjust their camera’s zoom and exposure.

![A partial screenshot of the Camera Control overlay displaying the system zoom factor control.](https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/.claude/skills/apple-hig/images/system-control-type-zoom-factor.png)

![A partial screenshot of the Camera Control overlay displaying the system exposure bias control.](https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/.claude/skills/apple-hig/images/system-control-type-exposure-bias.png)

## Best practices

**Use SF Symbols to represent control functionality.** The system doesn’t support custom symbols; instead, pick a symbol from SF Symbols that clearly denotes a control’s behavior. iOS offers thousands of symbols you can use to represent the controls your app shows in the overlay. Symbols for controls don’t represent their current state. To view available symbols, see the Camera & Photos section in the [SF Symbols app](https://developer.apple.com/sf-symbols/).

![A partial screenshot of the Camera Control overlay displaying a camera flash control that uses the bolt.fill symbol.](https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/.claude/skills/apple-hig/images/camera-control-picker-sf-symbols-flash.png)

![A partial screenshot of the Camera Control overlay displaying a camera filters control that uses the camera.filters symbol.](https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/.claude/skills/apple-hig/images/camera-control-picker-sf-symbols-filters.png)

**Keep names of controls short.** Control labels adhere to Dynamic Type sizes, and longer names may obfuscate the camera’s viewfinder.

**Include units or symbols with slider control values to provide context.** Providing descriptive information in the overlay, such as EV, %, or a custom string, helps people understand what the slider controls. For developer guidance, see [localizedValueFormat](https://developer.apple.com/documentation/AVFoundation/AVCaptureSlider/localizedValueFormat).

![A partial screenshot showing an example of the Camera Control overlay with a slider control displaying a value and context for the type of value.](https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/.claude/skills/apple-hig/images/system-control-with-label.png)

![A checkmark in a circle to indicate correct usage.](https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/.claude/skills/apple-hig/images/checkmark.png)

![A partial screenshot showing an example of the Camera Control overlay with a slider control displaying a value without information about what the value represents.](https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/.claude/skills/apple-hig/images/system-control-no-label.png)

![An X in a circle to indicate incorrect usage.](https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/.claude/skills/apple-hig/images/crossout.png)

**Define prominent values for a slider control.** Prominent values are ones people choose most frequently, or values that are evenly spaced, like the major increments of zoom factor. When a person slides on the Camera Control to adjust a slider control, the system more easily lands on prominent values you define. For developer guidance, see [prominentValues](https://developer.apple.com/documentation/AVFoundation/AVCaptureSlider/prominentValues-199dz).

**Make space for the overlay in the viewfinder.** The overlay and control labels occupy the screen area adjacent to the Camera Control in both portrait and landscape orientations. To avoid overlapping the interface elements of your camera capture experience, place your UI outside of the overlay areas. Maximize the height and width of the viewfinder and allow the overlay to appear and disappear over it.

![Partial screenshots showing the Camera Control overlay with its control's label in the viewport in portrait and landscape orientations on iPhone.](https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/.claude/skills/apple-hig/images/camera-control-portrait-landscape-orientation.png)

**Minimize distractions in the viewfinder.** When capturing a photo or video, people appreciate a large preview image with as few visual distractions as possible. Avoid duplicating controls, like sliders and toggles, in your UI and the overlay when the system displays the overlay.

![A partial screenshot showing an example of the Camera Control overlay with UI elements removed from the capture viewport.](https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/.claude/skills/apple-hig/images/camera-control-screen-ui-good-example.png)

![A checkmark in a circle to indicate correct usage.](https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/.claude/skills/apple-hig/images/checkmark.png)

![A partial screenshot showing an example of the Camera Control overlay with UI elements duplicated in the capture viewport.](https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/.claude/skills/apple-hig/images/camera-control-screen-ui-bad-example.png)

![An X in a circle to indicate incorrect usage.](https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/.claude/skills/apple-hig/images/crossout.png)

**Enable or disable controls depending on the camera mode.** For example, disable video controls when taking photos. The overlay supports multiple controls, but you can’t remove or add controls at runtime.

**Consider how to arrange your controls.** Order commonly used controls toward the middle to allow quick access, and include lesser used controls on either side. When a person lightly presses the Camera Control to open the overlay again, the system remembers the last control they used in your app.

**Allow people to use the Camera Control to launch your experience from anywhere.** Create a locked camera capture extension that lets people configure the Camera Control to launch your app’s camera experience from their locked device, the Home Screen, or from within other apps. For guidance, see [Camera experiences on a locked device](./controls.md).

## Platform considerations

*Not supported in iPadOS, macOS, watchOS, tvOS, or visionOS.*

## Resources

#### Related

[SF Symbols](./sf-symbols.md)

[Controls](./controls.md)

#### Developer documentation

[Enhancing your app experience with the Camera Control](https://developer.apple.com/documentation/AVFoundation/enhancing-your-app-experience-with-the-camera-control) — AVFoundation

[AVCaptureControl](https://developer.apple.com/documentation/AVFoundation/AVCaptureControl) — AVFoundation

[LockedCameraCapture](https://developer.apple.com/documentation/LockedCameraCapture)

## Change log

| Date | Changes |
| --- | --- |
| September 9, 2024 | New page. |
