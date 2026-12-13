// LivePhotoExporter.swift
// Each request renders an immutable edit. Intermediates are confined to its own directory.
import Foundation
import AVFoundation
import Photos
import UIKit
import ImageIO
import UniformTypeIdentifiers

enum ExportError: LocalizedError {
    case photoLibraryDenied
    case exportFailed(String)
    case livePhotoAssemblyFailed

    var errorDescription: String? {
        switch self {
        case .photoLibraryDenied: return String(localized: "Allow Lively to add photos in Settings, then try saving again.")
        case .exportFailed(let reason): return reason
        case .livePhotoAssemblyFailed: return String(localized: "Photos could not open this pair. Try another clip.")
        }
    }
}

/// A preview can be saved using the exact same bytes.
struct RenderedPair: Sendable {
    let photoURL: URL
    let videoURL: URL
}

/// Separate the shared file from the paired resources that Photos expects.
enum RenderedOutput: Sendable {
    case pair(RenderedPair)
    case file(URL)
}

final class LivePhotoExporter: Sendable {
    typealias Progress = @Sendable (Double) -> Void

    /// Encode the finished movie once. All derived formats use its translated timeline.
    func render(pair: LivePhotoAssetPair, edit: EditState, kind: OutputKind, bounce: Bool = false,
                in directory: URL, progress: Progress? = nil) async throws -> RenderedOutput {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let visual = VisualState(from: edit)
        let bundle = try await CompositionBuilder().makeBundle(pair: pair, editState: edit,
                                                               visualBox: VisualStateBox(visual))
        try Task.checkCancellation()
        let window = edit.window(for: kind)
        if kind == .gif {
            let gif = directory.appendingPathComponent("Lively.gif")
            try await writeGIF(bundle: bundle, window: window, bounce: bounce, to: gif, progress: progress)
            return .file(gif)
        }
        let cameraStill = edit.keepOriginalStill ? pair.photoURL : nil
        if kind == .still {
            let still = directory.appendingPathComponent("Lively.jpg")
            if let cameraStill {
                try FilterEngine.shared.renderFilteredStill(photoURL: cameraStill, visual: visual,
                                                           framing: edit.framing, to: still)
            } else {
                let frame = try await Self.frame(in: bundle.composition, composition: bundle.videoComposition,
                                                 seconds: window.marker)
                try Self.jpeg(frame.image).write(to: still)
            }
            return .file(still)
        }
        let live = kind == .live
        let movie = directory.appendingPathComponent(live ? "Lively.mov" : "Lively.mp4")
        defer { if kind != .movie { try? FileManager.default.removeItem(at: movie) } }
        try await exportMovie(bundle: bundle, window: window, url: movie, live: live, progress: progress)
        try Task.checkCancellation()
        if kind == .movie { return .file(movie) }

        let frame = try await Self.frame(in: AVURLAsset(url: movie), seconds: window.marker)
        progress?(0.90)
        if kind == .motion {
            let jpeg = directory.appendingPathComponent("Lively.MP.jpg")
            try MotionPhoto.write(cover: Self.jpeg(frame.image), movie: movie, seconds: frame.actualTime.seconds, to: jpeg)
            return .file(jpeg)
        }
        let ext = cameraStill?.pathExtension.lowercased() == "heic" ? "heic" : "jpg"
        let still = directory.appendingPathComponent("Cover.\(ext)")
        defer { try? FileManager.default.removeItem(at: still) }
        if let cameraStill {
            try FilterEngine.shared.renderFilteredStill(photoURL: cameraStill, visual: visual,
                                                       framing: edit.framing, to: still)
        } else {
            try Self.jpeg(frame.image).write(to: still)
        }
        try Task.checkCancellation()
        let result = try await LivePhotoAssembler().makePair(photoURL: still, videoURL: movie,
                                                            marker: frame.actualTime, in: directory)
        progress?(1)
        return .pair(RenderedPair(photoURL: result.photoURL, videoURL: result.videoURL))
    }

    /// The generator reports the exact sample it returned, including variable-rate input.
    static func frame(in asset: AVAsset, composition: AVVideoComposition? = nil,
                      seconds: Double, maximum: CGFloat? = nil) async throws -> (image: CGImage, actualTime: CMTime) {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = composition == nil
        generator.videoComposition = composition
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        if let maximum { generator.maximumSize = CGSize(width: maximum, height: maximum) }
        let t = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        do { return try await generator.image(at: t) }
        catch {
            try Task.checkCancellation()
            generator.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 10)
            generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 10)
            return try await generator.image(at: t)
        }
    }

    private static func jpeg(_ image: CGImage) throws -> Data {
        guard let data = UIImage(cgImage: image).jpegData(compressionQuality: 0.95) else {
            throw ExportError.exportFailed(String(localized: "Could not encode the cover."))
        }
        return data
    }

    /// Keep a running cancellation handler from startup through the last encoder callback.
    private func exportMovie(bundle: CompositionBundle, window: ClipWindow, url: URL,
                             live: Bool, progress: Progress?) async throws {
        guard let session = AVAssetExportSession(asset: bundle.composition, presetName: AVAssetExportPresetHighestQuality) else {
            throw ExportError.exportFailed(String(localized: "Cannot prepare the video encoder."))
        }
        session.outputURL = url
        session.outputFileType = live ? .mov : .mp4
        session.videoComposition = bundle.videoComposition
        session.audioMix = bundle.audioMix
        session.audioTimePitchAlgorithm = .timeDomain
        session.timeRange = CMTimeRange(start: CMTime(seconds: window.start, preferredTimescale: 600),
                                        duration: CMTime(seconds: window.duration, preferredTimescale: 600))
        session.shouldOptimizeForNetworkUse = true
        let ticker = Task {
            while !Task.isCancelled {
                progress?(Double(session.progress) * 0.86)
                try? await Task.sleep(for: .milliseconds(150))
            }
        }
        defer { ticker.cancel() }
        try Task.checkCancellation()
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                session.exportAsynchronously { continuation.resume() }
                if Task.isCancelled { session.cancelExport() }
            }
        } onCancel: { session.cancelExport() }
        try Task.checkCancellation()
        guard session.status == .completed else {
            throw ExportError.exportFailed(session.error?.localizedDescription ?? String(localized: "The movie could not be written."))
        }
    }

    /// Cumulative centisecond quantisation prevents cumulative GIF timing drift.
    /// The reverse pass skips both endpoints and decodes on demand to bound memory.
    private func writeGIF(bundle: CompositionBundle, window: ClipWindow, bounce: Bool,
                          to url: URL, progress: Progress?) async throws {
        let count = max(2, Int((window.duration * 12).rounded()))
        let order = Array(0..<count) + (bounce ? Array((1..<(count - 1)).reversed()) : [])
        guard let writer = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString,
                                                           order.count, nil) else {
            throw ExportError.exportFailed(String(localized: "Cannot prepare GIF."))
        }
        CGImageDestinationSetProperties(writer, [kCGImagePropertyGIFDictionary:
            [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        let generator = AVAssetImageGenerator(asset: bundle.composition)
        generator.maximumSize = CGSize(width: 480, height: 480)
        generator.videoComposition = bundle.videoComposition
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let step = window.duration / Double(count)
        for (i, index) in order.enumerated() {
            try Task.checkCancellation()
            let t = CMTime(seconds: window.start + Double(index) * step, preferredTimescale: 600)
            let image = try await generator.image(at: t).image
            let cs = (Double(i + 1) * step * 100).rounded() - (Double(i) * step * 100).rounded()
            CGImageDestinationAddImage(writer, image, [kCGImagePropertyGIFDictionary:
                [kCGImagePropertyGIFDelayTime: cs / 100, kCGImagePropertyGIFUnclampedDelayTime: cs / 100]] as CFDictionary)
            progress?(Double(i + 1) / Double(order.count))
        }
        guard CGImageDestinationFinalize(writer) else { throw ExportError.exportFailed(String(localized: "Could not finish the GIF.")) }
    }

    // MARK: - PhotoKit

    func requestLivePhoto(_ pair: RenderedPair) async throws -> PHLivePhoto {
        let image = UIImage(contentsOfFile: pair.photoURL.path)
        return try await withCheckedThrowingContinuation { continuation in
            _ = PHLivePhoto.request(withResourceFileURLs: [pair.photoURL, pair.videoURL],
                                    placeholderImage: image, targetSize: CGSize(width: 1080, height: 1440),
                                    contentMode: .aspectFit) { photo, info in
                guard info[PHLivePhotoInfoIsDegradedKey] as? Bool != true else { return }
                if let photo { continuation.resume(returning: photo) }
                else { continuation.resume(throwing: ExportError.livePhotoAssemblyFailed) }
            }
        }
    }

    func saveToPhotoLibrary(_ pair: RenderedPair) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw ExportError.photoLibraryDenied }
        try Task.checkCancellation()
        try await PHPhotoLibrary.shared().performChanges {
            let creation = PHAssetCreationRequest.forAsset()
            creation.addResource(with: .photo, fileURL: pair.photoURL, options: nil)
            creation.addResource(with: .pairedVideo, fileURL: pair.videoURL, options: nil)
        }
    }
}
