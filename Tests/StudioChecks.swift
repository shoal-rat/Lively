// Standalone integration checks. No simulator, photo library, microphone or third-party fixtures.
import AVFoundation
import ImageIO
import Photos
import UIKit

@main
struct StudioChecks {
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static func check(_ condition: Bool, _ message: String) throws {
        if !condition { throw Failure(message: message) }
    }

    static func close(_ value: Double, _ expected: Double, tolerance: Double = 0.0001) throws {
        try check(abs(value - expected) < tolerance, "Expected \(expected), got \(value)")
    }

    static func timing() throws {
        var edit = EditState.initial(duration: 12, originalMarker: nil)
        try close(edit.playbackDuration, 3)
        edit.moveClip(to: 11, duration: 12)
        try close(edit.trim?.start ?? -1, 9)
        try close(edit.cover, 10.5)
        edit.centerClip(length: 5, duration: 12)
        edit.speed = 0.5
        try close(edit.playbackDuration, 10)
        try close(edit.sourceTime(at: edit.outputTime(at: 9.5)), 9.5)
        try close(edit.window(for: .live).start, 5.5)
        try close(edit.window(for: .motion).start, 4)
        try close(edit.window(for: .gif).duration, 6)
        try close(edit.window(for: .movie).duration, 10)
        edit.cover = 80
        edit.normalize(duration: 12)
        try check(edit.cover < 12 && edit.window(for: .live).marker < 3, "Key at end is out of bounds")
        let small = EditState.initial(duration: 0.3, originalMarker: nil)
        try close(small.window(for: .live).duration, 0.3)
        var camera = EditState.initial(duration: 3, originalMarker: 2.4)
        try check(camera.keepOriginalStill, "Camera key was lost")
        camera.trim?.end = 1.4
        camera.normalize(duration: 3)
        try check(!camera.keepOriginalStill && camera.cover < 1.4, "Trim left the old camera still active")
        var state = EditHistory()
        state.group(true, current: small)
        state.record(camera)
        state.group(false, current: edit)
        try check(state.undo(edit) == small && !state.canUndo, "Drag should undo as a single edit")
        try check(state.redo(small) == edit, "Redo did not restore the last edit")
        _ = state.undo(edit)
        state.record(small)
        try check(!state.canRedo, "New edit must discard the previous redo branch")
        print("PASS  Trim, speed, output windows, camera key and edit history")
    }

    static func tone(at url: URL) throws -> Soundtrack {
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 48_000)!
        buffer.frameLength = buffer.frameCapacity
        for i in 0..<Int(buffer.frameLength) {
            buffer.floatChannelData![0][i] = Float(0.1 * sin(2 * Double.pi * 440 * Double(i) / 48_000))
        }
        for _ in 0..<6 { try file.write(from: buffer) }
        var track = Soundtrack(url: url, title: "Test", duration: 6, source: .importedFile)
        track.startOffset = 0.25
        track.fadeIn = 0.2
        track.fadeOut = 0.25
        return track
    }

    static func video(_ url: URL, seconds: Double) async throws {
        let asset = AVURLAsset(url: url)
        try close(try await asset.load(.duration).seconds, seconds, tolerance: 0.055)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let audio = try await asset.loadTracks(withMediaType: .audio)
        try check(tracks.count == 1 && audio.count == 1, "Expected one video and one mixed audio track")
        let size = try await tracks[0].load(.naturalSize)
        try check(size == CGSize(width: 720, height: 720), "Incorrect square crop \(size)")
        try close(Double(try await tracks[0].load(.nominalFrameRate)), 30, tolerance: 0.1)
    }

    static func imageSource(_ url: URL) throws -> CGImageSource {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            throw Failure(message: "Invalid image \(url.lastPathComponent)")
        }
        return source
    }

    /// Compare coarse colors after decoding so JPEG and video quantization are tolerated.
    static func compare(_ frame: CGImage, with poster: CGImage) throws {
        func pixels(_ image: CGImage) -> [UInt8] {
            var bytes = [UInt8](repeating: 0, count: 32 * 32 * 4)
            bytes.withUnsafeMutableBytes { storage in
                let ctx = CGContext(data: storage.baseAddress, width: 32, height: 32,
                                    bitsPerComponent: 8, bytesPerRow: 32 * 4,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
                ctx.interpolationQuality = .high
                ctx.draw(image, in: CGRect(x: 0, y: 0, width: 32, height: 32))
            }
            return bytes
        }
        let difference = zip(pixels(frame), pixels(poster)).reduce(0) { total, pair in
            total + abs(Int(pair.0) - Int(pair.1))
        }
        let mean = Double(difference) / (32 * 32 * 3)
        try check(mean < 7, "Export differs from the paused preview by \(mean) levels")
    }

    static func media(in root: URL) async throws {
        let input = try await ClipSource.prepare(.sample, in: root)
        try close(input.duration, 3, tolerance: 0.01)
        try check(!input.hasAudio && input.size.width == 720, "Unexpected sample")
        let exporter = LivePhotoExporter()
        var edit = input.initial
        edit.speed = 0.5
        edit.cover = 0.36
        edit.filter = .coastal
        edit.framing = Framing(aspect: .square, position: 0.7, mirrored: true)
        edit.audio.soundtrack = try tone(at: root.appendingPathComponent("tone.caf"))
        edit.normalize(duration: input.duration)
        let poster = try await input.poster(at: edit.cover, edit: edit, original: false)
        guard let reference = poster.cgImage else { throw Failure(message: "Missing poster") }
        for kind in OutputKind.allCases {
            let folder = root.appendingPathComponent(kind.rawValue)
            let result = try await exporter.render(pair: input.pair, edit: edit, kind: kind, bounce: true, in: folder)
            switch (kind, result) {
            case (.live, .pair(let pair)):
                try await video(pair.videoURL, seconds: 3)
                let asset = AVURLAsset(url: pair.videoURL)
                let marker = try await ClipSource.originalTime(in: asset)
                try close(marker ?? -1, 0.72, tolerance: 0.035)
                let source = try imageSource(pair.photoURL)
                guard let still = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                    throw Failure(message: "Unreadable Live Photo still")
                }
                try compare(still, with: reference)
                let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
                let maker = properties?[kCGImagePropertyMakerAppleDictionary] as? [String: Any]
                let identifier = maker?["17"] as? String
                let keys = try await asset.load(.metadata)
                let key = keys.first { $0.identifier == .quickTimeMetadataContentIdentifier }
                let match = try await key?.load(.stringValue)
                try check(identifier != nil && identifier == match, "Still and MOV identifiers differ")
                let live = try await exporter.requestLivePhoto(pair)
                let resources = PHAssetResource.assetResources(for: live)
                try check(resources.count == 2, "PhotoKit did not recognize both resources")
                let recovery = folder.appendingPathComponent("reopen")
                try FileManager.default.createDirectory(at: recovery, withIntermediateDirectories: true)
                let native = try await ClipSource.prepare(.live(live), in: recovery)
                try check(native.initial.keepOriginalStill, "Live Photo lost its still")
                try close(native.initial.cover, 0.72, tolerance: 0.035)
                let output = try await exporter.render(pair: native.pair, edit: native.initial, kind: .still,
                                                       in: recovery.appendingPathComponent("cover"))
                guard case .file(let saved) = output, let cg = UIImage(contentsOfFile: saved.path)?.cgImage else {
                    throw Failure(message: "Native camera still failed to render")
                }
                try compare(cg, with: reference)
                print("PASS  PhotoKit recognition, IDs, key time, paired reimport and camera still")
            case (.movie, .file(let url)):
                try await video(url, seconds: 6)
                let reopened = try await ClipSource.prepare(.file(url), in: folder)
                try check(reopened.hasAudio, "Lost original audio on video import")
                try close(reopened.initial.playbackDuration, 3)
                try close(reopened.duration, 6, tolerance: 0.055)
                var later = reopened.initial
                later.moveClip(to: 2.8, duration: reopened.duration)
                later.cover = 5.2
                later.speed = 1.5
                let other = try await exporter.render(pair: reopened.pair, edit: later, kind: .live,
                                                      in: folder.appendingPathComponent("later"))
                guard case .pair(let fromMovie) = other else { throw Failure(message: "Missing second Live Photo") }
                try await video(fromMovie.videoURL, seconds: 2)
                let key = try await ClipSource.originalTime(in: AVURLAsset(url: fromMovie.videoURL))
                try close(key ?? -1, 1.6, tolerance: 0.035)
                print("PASS  MP4 with sound, reimport, later selection, speed and new Live Photo")
            case (.still, .file(let url)):
                let source = try imageSource(url)
                let frame = CGImageSourceCreateImageAtIndex(source, 0, nil)
                try check(frame?.width == 720 && frame?.height == 720, "Still dimensions differ from video")
                if let frame { try compare(frame, with: reference) }
                do {
                    _ = try MotionPhoto.extract(url, to: root.appendingPathComponent("invalid.mp4"))
                    throw Failure(message: "Ordinary JPEG accepted as a Motion Photo")
                } catch is ExportError {}
                print("PASS  Key photo and rejection of an ordinary JPEG")
            case (.gif, .file(let url)):
                let source = try imageSource(url)
                try check(CGImageSourceGetCount(source) == 142, "Bounce must not repeat its endpoints")
                print("PASS  Bounce GIF frame count")
            case (.motion, .file(let url)):
                let clip = try await ClipSource.prepare(.file(url), in: folder)
                try close(clip.initial.cover, 0.72, tolerance: 0.035)
                try close(clip.initial.playbackDuration, 6, tolerance: 0.055)
                try await video(clip.pair.videoURL, seconds: 6)
                print("PASS  Motion Photo round trip with presentation timestamp")
            default:
                throw Failure(message: "Unexpected output for \(kind)")
            }
        }
    }

    @MainActor static func session() async throws {
        let model = EditorViewModel()
        await model.open(.sample, autoplay: false)
        defer { model.reset() }
        try check(model.hasSource && !model.isPlaying, "Could not open a paused edit")
        model.setCover(0.42)
        model.undo()
        try close(model.editState.cover, 1.5, tolerance: 0.01)
        model.redo()
        try close(model.editState.cover, 0.42)
        model.render(.gif)
        try await Task.sleep(for: .milliseconds(50))
        model.cancelRender()
        model.render(.still)
        for _ in 0..<300 where model.exportPhase.isBusy { try await Task.sleep(for: .milliseconds(50)) }
        guard let file = model.shareURL, file.pathExtension == "jpg" else {
            throw Failure(message: "Cancelled export replaced the next request")
        }
        model.clearShare()
        try check(!FileManager.default.fileExists(atPath: file.path), "Shared file was not removed")
        print("PASS  Editor, undo/redo, export cancellation, retry and cleanup")
    }

    @MainActor static func main() async {
        do {
            try timing()
            try await media(in: URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true))
            try await session()
        } catch {
            print("FAIL  \(error.localizedDescription)")
            exit(1)
        }
    }
}
