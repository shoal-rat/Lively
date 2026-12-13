**English** · [简体中文](README.zh-CN.md)

# Lively for iPhone

Turn a video into a Live Photo or edit an existing one. Choose a cover, frame the shot, and preview the paired motion before saving a new copy to Photos.

**iOS 17+** · SwiftUI · English and Simplified Chinese · No third-party dependencies

<p align="center">
  <img src="docs/screenshots/en-home.png" width="31%" alt="Open a video, a Live Photo, or the Sundown sample">
  <img src="docs/screenshots/en-editor.png" width="31%" alt="Trim the filmstrip and choose the key photo">
  <img src="docs/screenshots/en-looks.png" width="31%" alt="Adjust the Coastal look in dark mode">
</p>

*SwiftUI layout previews with the built-in Sundown sample. Scroll areas, menus and sliders are represented for offscreen rendering. [See the export panel](docs/screenshots/en-export.png).*

This repository contains the native iPhone app. The [web editor](https://weikezhang.cn/lively/) has its own [source in the website repository](https://github.com/shoal-rat/shoal-rat.github.io/tree/main/lively).

## Make a Live Photo

1. Tap **Open video** or **Try sample**. The first three seconds are selected initially. Tap outside the highlighted strip to move the selection elsewhere in a longer video.
2. Drag the handles to trim. Scrub the player and tap the photo button to set the cover, then use the frame buttons to fine-tune it. Tap the diamond to return to the cover.
3. Scroll the **Clip** panel to change speed from 0.5× to 2×. Choose a crop, reposition it, or flip the picture. Hold the comparison button for the original color.
4. Tap **Preview Live** and press and hold the image. Choose **Export → Live Photo → Save Live Photo** to add it to Photos.

The editor also includes 12 looks including Original, eight adjustments, original sound controls, music or a recorded voiceover, waveform trimming, fades and undo/redo. **More → Restore cover** recovers the initial key photo, including the camera still when available.

## Export choices

| Format | Result |
| --- | --- |
| Live Photo | A paired still and MOV, up to 3 seconds around the cover, saved to Photos |
| Video | An MP4 of the full edited selection, including the audio mix |
| GIF | A silent loop using up to 6 seconds of footage, with optional bounce |
| Key photo | An edited JPEG of the cover |
| Motion Photo | A JPEG with an embedded MP4 of up to 6 seconds for compatible Android viewers |

Limits apply after speed changes. The export panel shows the actual range. **Open from Files** accepts videos and supported Motion Photo JPEGs with the original MP4 attached. Send Motion Photos as files to avoid losing the video to image compression. Playback support varies by viewer.

## Privacy and setup

Editing happens on the device. The system picker supplies only your selection and may download it from iCloud. Lively asks for add-only Photos access when saving a Live Photo and microphone permission when recording. Closing the edit discards its temporary files and unsaved changes.

Open `Lively.xcodeproj` in Xcode 16 or later. Select the Lively scheme and an iPhone running iOS 17 or later. Choose your signing team for a physical device. No package installation is required.

Run `bash Tests/run.sh` on a Mac with Xcode and Mac Catalyst support to exercise the media pipeline with generated fixtures. The check uses neither the photo library nor the microphone. See the [architecture](docs/ARCHITECTURE.md), [device checklist](docs/DEVELOPMENT_NOTES.md) and [changelog](CHANGELOG.md).

[Contributing](CONTRIBUTING.md) · [MIT license](LICENSE)
