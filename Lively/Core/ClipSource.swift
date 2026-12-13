// ClipSource.swift
// Resolve inputs into session-local files. No photos-library read permission is required.
import AVFoundation
import Photos
import UIKit
import UniformTypeIdentifiers

/// The picker types stay separate so a native Live Photo keeps its high-resolution still.
enum ClipInput {
    case live(PHLivePhoto)
    case video(PickedVideo)
    case file(URL)
    case sample
}

/// Metadata is read before replacing the current session. A bad input leaves no partial player.
struct ClipSource {
    let pair: LivePhotoAssetPair
    let duration: Double
    let hasAudio: Bool
    let size: CGSize
    let initial: EditState
    let thumbnail: UIImage
    let name: String

    static func prepare(_ input: ClipInput, in directory: URL) async throws -> Self {
        var marker: Double?
        var motion = false
        let pair: LivePhotoAssetPair
        let name: String
        switch input {
        case .live(let photo):
            pair = try await LivePhotoLoader().extractPair(from: photo, into: directory)
            name = "Live Photo"
        case .video(let transfer):
            let picked = transfer.url
            defer { try? FileManager.default.removeItem(at: picked) }
            let url = directory.appendingPathComponent("Video.\(picked.pathExtension)")
            try FileManager.default.moveItem(at: picked, to: url)
            pair = LivePhotoAssetPair(photoURL: nil, videoURL: url)
            name = "Video"
        case .file(let picked):
            let scoped = picked.startAccessingSecurityScopedResource()
            defer { if scoped { picked.stopAccessingSecurityScopedResource() } }
            let ext = picked.pathExtension.lowercased()
            if ["jpg","jpeg"].contains(ext) {
                let url = directory.appendingPathComponent("Motion.mp4")
                motion = true
                marker = try MotionPhoto.extract(picked, to: url)
                pair = LivePhotoAssetPair(photoURL: nil, videoURL: url)
                name = "Motion Photo"
            } else {
                let url = directory.appendingPathComponent("Movie.\(ext)")
                try FileManager.default.copyItem(at: picked, to: url)
                pair = LivePhotoAssetPair(photoURL: nil, videoURL: url)
                name = "Video"
            }
        case .sample:
            let url = directory.appendingPathComponent("Sundown.mp4")
            try await Harbor.makeMovie(at: url)
            pair = LivePhotoAssetPair(photoURL: nil, videoURL: url)
            name = "Sundown"
        }
        try Task.checkCancellation()
        let asset = AVURLAsset(url: pair.videoURL)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw CompositionError.noVideoTrack
        }
        // Some phone recordings end with a tail of audio. The key must land on video.
        let movieDuration = try await asset.load(.duration).seconds
        let videoEnd = try await track.load(.timeRange).end.seconds
        let duration = min(movieDuration, videoEnd)
        guard duration.isFinite, duration >= 0.3 else {
            throw ExportError.exportFailed(String(localized: "Choose a video at least 0.3 seconds long."))
        }
        let natural = try await track.load(.naturalSize)
        let transform = try await track.load(.preferredTransform)
        let size = CGRect(origin: .zero, size: natural).applying(transform).size
        let audio = try await asset.loadTracks(withMediaType: .audio)
        var original: Double?
        if pair.photoURL != nil {
            original = (try? await originalTime(in: asset)) ?? duration/2
        }
        var state = EditState.initial(duration: duration, originalMarker: original)
        if motion {
            state.trim = TrimSettings(end: duration)
            state.cover = marker ?? duration / 2
            state.normalize(duration: duration)
        }
        let still: UIImage
        if let photo = pair.photoURL,
           let image = await FilterEngine.shared.decodedStill(from: photo, maxDimension: 1440) {
            still = image
        } else {
            let frame = try await LivePhotoExporter.frame(in: asset, seconds: state.cover, maximum: 1440)
            still = UIImage(cgImage: frame.image)
        }
        return Self(pair: pair, duration: duration, hasAudio: !audio.isEmpty, size: size,
                    initial: state, thumbnail: still, name: name)
    }

    /// The original camera frame is not necessarily halfway through the movie.
    static func originalTime(in asset: AVAsset) async throws -> Double? {
        for track in try await asset.loadTracks(withMediaType: .metadata) {
            let reader = try AVAssetReader(asset: asset)
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
            guard reader.canAdd(output) else { continue }
            reader.add(output)
            let adaptor = AVAssetReaderOutputMetadataAdaptor(assetReaderTrackOutput: output)
            guard reader.startReading() else { continue }
            defer { reader.cancelReading() }
            while let group = adaptor.nextTimedMetadataGroup() {
                try Task.checkCancellation()
                if group.items.contains(where: { $0.identifier?.rawValue == "mdta/com.apple.quicktime.still-image-time" }),
                   group.timeRange.start.seconds.isFinite {
                    return group.timeRange.start.seconds
                }
            }
        }
        return nil
    }

    /// Filmstrip frames cover the entire source, even outside the initial selection.
    func strip() async -> [UIImage] {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: pair.videoURL))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 180, height: 180)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.15, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = generator.requestedTimeToleranceBefore
        var result: [UIImage] = []
        for i in 0..<10 {
            guard !Task.isCancelled else { break }
            let time = CMTime(seconds: duration * (Double(i) + 0.5) / 10, preferredTimescale: 600)
            if let frame = try? await generator.image(at: time).image { result.append(UIImage(cgImage: frame)) }
        }
        return result
    }

    /// Render a paused frame without requiring the AVPlayer to be running.
    func poster(at seconds: Double, edit: EditState, original: Bool) async throws -> UIImage {
        let raw: CIImage
        if edit.keepOriginalStill, abs(seconds - edit.cover) < 0.001, let still = CIImage(image: thumbnail) {
            raw = still
        } else {
            let frame = try await LivePhotoExporter.frame(in: AVURLAsset(url: pair.videoURL),
                                                         seconds: seconds, maximum: 1440)
            raw = CIImage(cgImage: frame.image)
        }
        try Task.checkCancellation()
        let engine = FilterEngine.shared
        let framed = engine.frame(raw, using: edit.framing)
        let styled = original ? framed : engine.apply(VisualState(from: edit), to: framed)
        guard let image = engine.ciContext.createCGImage(styled, from: styled.extent) else {
            throw AssemblerError.photoWriteFailed
        }
        return UIImage(cgImage: image)
    }
}
