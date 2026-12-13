# Development notes

## Pairing and timing

Use the same fresh UUID in the still's Apple maker dictionary (key `17`) and the QuickTime asset metadata item `mdta/com.apple.quicktime.content.identifier`. The separate timed metadata item `mdta/com.apple.quicktime.still-image-time` has a signed 8-bit value of −1. Its presentation time locates the still.

The requested cover time can fall between samples. Decode from the exported MOV and use the actual sample time for the metadata group, including when a camera still supplies the pixels. Clamp the group's duration at the end of the movie. Keep the original file's orientation baked into the rendered pixels so Photos applies it only once.

The assembler remuxes video and optional audio with source format hints. It drains both tracks as their writer inputs become ready, checks cancellation and fails a stalled copy. Avoid a second video encode during pairing.

For Android, follow the [Motion Photo JPEG container specification](https://developer.android.com/media/platform/motion-photo-format). The writer includes the MP4 byte count and time in microseconds in an XMP directory. The reader also understands legacy MicroVideo offsets. It checks bounds and the MP4 header before copying the trailer in chunks. An ordinary JPEG, a compressed screenshot of a Motion Photo or a different vendor container may lack a usable movie.

## Automated checks

From the repository root on a Mac with full Xcode and Catalyst support, run `bash Tests/run.sh`. The script compiles the product sources with a separate test entry point, generates media under a temporary directory, and removes that directory on exit.

The suite covers source and output timing, grouped undo, a synthetic soundtrack, crop and color consistency, paired metadata, PhotoKit reconstruction and reimport, the second half of a longer MP4, GIF bounce, JPEG validation, Motion Photo round-trip, cancellation and retry. It never saves to the photo library.

For an unsigned iPhone build run

```sh
xcodebuild -project Lively.xcodeproj -scheme Lively -configuration Release \
  -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

## Manual checks on an iPhone

Use test media you can discard. The automated test exercises system media frameworks on a Mac. Hardware, permissions, the share sheet and Photos persistence need a signed application on a phone.

- [ ] Launch in English and Simplified Chinese. Check light and dark appearance, larger text, VoiceOver labels and Reduce Motion. Try the sample without granting Photos access.
- [ ] Import a camera Live Photo, an iCloud-backed item, a portrait movie with rotation metadata, a silent movie and a longer landscape clip. Cancel each picker once.
- [ ] Move to a later scene, trim, step the cover near both edges and toggle speeds. Check precise key time against elapsed playback. Restore the original camera still after cropping.
- [ ] Test presets, intensity, individual adjustments, press-to-compare, crop position and mirroring. Undo a drag, redo it, then edit after undo and check that redo clears.
- [ ] Mute and restore original audio. Check music trimming, start offset, fades, microphone denial, recording, an interruption and backgrounding.
- [ ] Press and hold the assembled preview. Save a copy, confirm it plays with sound in Photos and reopen it in Lively. Check that the source is unchanged. Deny add-only access and verify that file sharing still works.
- [ ] Cancel an export, retry, dismiss the share sheet and share again. Inspect MP4 duration, JPEG orientation and both GIF modes. Send a Motion Photo as a file to a compatible Android viewer.
- [ ] Close with unsaved edits, choose Keep Editing, then discard. Confirm the next session has a clean timeline and no audio from the previous edit.

## Compatibility

The app targets iPhone on iOS 17 and later. It uses the callback-based export API with a cancellation handler to retain that deployment target. Rendering may change color space and frame rate. HDR, depth data and other camera-specific metadata are not guaranteed to round-trip. Edits are session-local and closing the editor does not create a draft.
