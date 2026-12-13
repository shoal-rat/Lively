# Lively architecture

The Xcode project uses a synchronized source folder. The app lives under `Lively/`. The standalone test entry point stays in `Tests/`, outside the application target.

## One editing session

`LivelyApp` creates a main-actor, observable `EditorViewModel`. The root switches from `HomeView` to `EditorView` once an input and its initial composition are ready.

| Input | Session files and initial selection |
| --- | --- |
| Video in Photos | `PickedVideo` copies the transfer while its URL is valid. The app keeps the entire source and selects up to three seconds. |
| Live Photo | `LivePhotoLoader` copies matching photo and paired video resources. `ClipSource` reads the timed key and falls back to the midpoint if needed. |
| Files | A security-scoped video is copied. A supported Motion Photo JPEG yields a local MP4 and an optional presentation timestamp. |
| Sundown | `Harbor` draws a three-second, silent 720 × 960 sample on demand. The home card uses the same drawing routine. |

A session owns a unique temporary directory for the original resources, audio, renders and previews. File imports never edit the selected URL. Audio kept for undo stays in that directory until the session closes.

## Time and edits

`EditState` is a value. `ClipTiming.swift` defines the conversions between time in the input, time on the edited timeline and time inside one output.

- Trim bounds and the key are in source seconds. The filmstrip spans the original file.
- Playback seconds equal `(source time - trim start) / speed`. Playback positions, audio offsets and fades refer to this edited timeline.
- `window(for:)` clamps an output around the key and shifts it inward at the edges. Its marker is relative to that window. Changing output type leaves the edit intact.
- For a three-second selection at half speed, the movie runs for six seconds. A cover 2.4 seconds into the selection lands at 4.8 seconds on the timeline and 1.8 seconds into a Live Photo covering the last three seconds.
- A native camera still stays active until the user picks a different frame or the selected range excludes it. Restore Cover brings back the original key, moving the selection if needed.

The editor normalizes a change before recording it. `EditHistory` keeps up to 60 previous states and coalesces one slider drag into one undo. Selecting a tool or moving the playback cursor leaves history untouched.

## Preview updates

| Edit | Work performed |
| --- | --- |
| Filter or adjustment | Update a lock-protected `VisualStateBox` read by the frame handler. |
| Volume, mute or fade | Replace the current item's audio mix. |
| Trim, speed, crop, mirror, soundtrack or its placement | Cancel any pending rebuild and create a fresh composition after a short debounce. |
| Key photo | Seek and update the poster. A key change by itself does not rebuild the timeline. |

`CompositionBuilder` inserts video and overlapping source audio, retimes both, then adds a soundtrack in playback seconds. It fixes video output at 30 fps. `FilterEngine` crops, mirrors, applies adjustments and blends a preset over that result. The paused view uses a decoded frame or the high-resolution still's preview. Holding Compare keeps framing while bypassing color processing.

The model releases the previous player's observers when it installs an item. On backgrounding, it pauses playback and finishes an active voiceover.

## Output and lifetime

`LivePhotoExporter` takes an immutable state and an isolated render folder. It reuses the composition and filter code without observing subsequent edits.

- A Live Photo uses one encoded MOV. The still comes from the source camera photo if retained, otherwise from a decoded frame of that MOV. The assembler adds matching identifiers and a timed metadata track while copying compressed media samples.
- The MP4 uses the entire selection. The Motion Photo writer embeds a limited MP4 in a JPEG and sets its XMP presentation timestamp using the returned sample time.
- The JPEG path renders the key alone. The GIF writer samples the composition at about 12 fps, bounds the longest edge to 480 pixels and skips repeated endpoints on the reverse pass.

A job ID filters delayed completions after cancellation. Rendering may be cancelled until a Photos save starts. Preview and Save share the same cached pair until an edit invalidates it. The system share sheet keeps the file alive until dismissal. Closing a session cancels its tasks, detaches the player and clears session files.

See [development notes](DEVELOPMENT_NOTES.md) for metadata details and device testing.
