//
//  LivePhotoAssembler.swift
//  Lively
//
//  Turns a plain still + video file into a pair that Photos recognizes as a
//  single Live Photo. The trick is a shared UUID: the still carries it in its
//  MakerApple EXIF dictionary (key "17"), the video carries it as the
//  com.apple.quicktime.content.identifier asset-level metadata item plus a
//  timed still-image-time metadata track. Video and audio samples are copied
//  through untouched (passthrough), so assembly is fast and lossless.
//

import Foundation
import AVFoundation
import CoreMedia
import ImageIO

// MARK: - AssemblerError

/// Failures while writing the paired still or video.
enum AssemblerError: LocalizedError {
    /// The still image could not be read or rewritten with pairing metadata.
    case photoWriteFailed
    /// The video could not be remuxed with pairing metadata; the associated
    /// value is a short human-readable reason.
    case videoWriteFailed(String)

    var errorDescription: String? {
        switch self {
        case .photoWriteFailed:
            return String(localized: "Couldn't prepare the Live Photo still image.")
        case .videoWriteFailed(let reason):
            return String(localized: "Couldn't prepare the Live Photo video. \(reason)")
        }
    }
}

// MARK: - LivePhotoAssembler

/// Writes the metadata that links a still and a video into a Live Photo pair.
final class LivePhotoAssembler: Sendable {

    init() {}

    // MARK: - Pairing

    /// The caller supplies the timestamp of the actual rendered key frame.
    func makePair(photoURL: URL, videoURL: URL, marker: CMTime,
                  in directory: URL) async throws -> (photoURL: URL, videoURL: URL, identifier: String) {
        let identifier = UUID().uuidString

        let stillExtension = photoURL.pathExtension.lowercased() == "heic" ? "heic" : "jpg"
        let pairedPhotoURL = directory.appendingPathComponent("LivelyPair-\(identifier).\(stillExtension)")
        let pairedVideoURL = directory.appendingPathComponent("LivelyPair-\(identifier).mov")

        do {
            try writeStill(from: photoURL, identifier: identifier, to: pairedPhotoURL)
            try await writeVideo(from: videoURL, marker: marker, identifier: identifier, to: pairedVideoURL)
        } catch {
            try? FileManager.default.removeItem(at: pairedPhotoURL)
            try? FileManager.default.removeItem(at: pairedVideoURL)
            throw error
        }
        return (pairedPhotoURL, pairedVideoURL, identifier)
    }

    // MARK: - Still writing

    /// Copies the still image, injecting the content identifier into the
    /// MakerApple dictionary under key "17" — the marker Photos uses to match
    /// a still with its paired video.
    private func writeStill(from photoURL: URL,
                            identifier: String,
                            to outputURL: URL) throws {
        guard let source = CGImageSourceCreateWithURL(photoURL as CFURL, nil),
              CGImageSourceGetCount(source) > 0,
              let sourceType = CGImageSourceGetType(source) else {
            throw AssemblerError.photoWriteFailed
        }

        var properties: [CFString: Any] = [:]
        // Use the rendered still's orientation and dimensions. Never put source location
        // or an obsolete content identifier back into an edited frame.
        if let own = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
            properties = own
        }
        properties.removeValue(forKey: kCGImagePropertyGPSDictionary)
        var makerApple = properties[kCGImagePropertyMakerAppleDictionary] as? [String: Any] ?? [:]
        makerApple["17"] = identifier
        properties[kCGImagePropertyMakerAppleDictionary] = makerApple

        try? FileManager.default.removeItem(at: outputURL)
        guard let destination = CGImageDestinationCreateWithURL(outputURL as CFURL, sourceType, 1, nil) else {
            throw AssemblerError.photoWriteFailed
        }
        CGImageDestinationAddImageFromSource(destination, source, 0, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw AssemblerError.photoWriteFailed
        }
    }

    // MARK: - Video writing

    /// Remuxes the movie with (a) an asset-level content-identifier metadata
    /// item and (b) a timed metadata track carrying the still-image-time
    /// marker. Video and audio samples are copied through without re-encoding.
    private func writeVideo(from videoURL: URL, marker: CMTime,
                            identifier: String,
                            to outputURL: URL) async throws {
        let asset = AVURLAsset(url: videoURL)

        let duration: CMTime
        let videoTracks: [AVAssetTrack]
        let audioTracks: [AVAssetTrack]
        do {
            duration = try await asset.load(.duration)
            videoTracks = try await asset.loadTracks(withMediaType: .video)
            audioTracks = try await asset.loadTracks(withMediaType: .audio)
        } catch {
            throw AssemblerError.videoWriteFailed(String(localized: "The processed movie couldn't be read."))
        }
        guard let videoTrack = videoTracks.first else {
            throw AssemblerError.videoWriteFailed(String(localized: "The processed movie has no video track."))
        }

        try? FileManager.default.removeItem(at: outputURL)

        let reader: AVAssetReader
        let writer: AVAssetWriter
        do {
            reader = try AVAssetReader(asset: asset)
            writer = try AVAssetWriter(outputURL: outputURL, fileType: .mov)
        } catch {
            throw AssemblerError.videoWriteFailed(error.localizedDescription)
        }

        // Asset-level pairing identifier.
        writer.metadata = [Self.contentIdentifierItem(identifier)]

        // Video passthrough.
        let videoOutput = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: nil)
        videoOutput.alwaysCopiesSampleData = false
        guard reader.canAdd(videoOutput) else {
            throw AssemblerError.videoWriteFailed(String(localized: "The video track can't be read for copying."))
        }
        reader.add(videoOutput)

        let videoFormatHint = try? await videoTrack.load(.formatDescriptions).first
        let videoInput = AVAssetWriterInput(mediaType: .video,
                                            outputSettings: nil,
                                            sourceFormatHint: videoFormatHint ?? nil)
        videoInput.expectsMediaDataInRealTime = false
        if let transform = try? await videoTrack.load(.preferredTransform) {
            videoInput.transform = transform
        }
        guard writer.canAdd(videoInput) else {
            throw AssemblerError.videoWriteFailed(String(localized: "The video track can't be written."))
        }
        writer.add(videoInput)

        // Audio passthrough (optional).
        var audioPair: (output: AVAssetReaderTrackOutput, input: AVAssetWriterInput)?
        if let audioTrack = audioTracks.first {
            let audioOutput = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: nil)
            audioOutput.alwaysCopiesSampleData = false
            let audioFormatHint = try? await audioTrack.load(.formatDescriptions).first
            let audioInput = AVAssetWriterInput(mediaType: .audio,
                                               outputSettings: nil,
                                               sourceFormatHint: audioFormatHint ?? nil)
            audioInput.expectsMediaDataInRealTime = false
            guard reader.canAdd(audioOutput), writer.canAdd(audioInput) else {
                throw AssemblerError.videoWriteFailed(String(localized: "The edited audio could not be copied."))
            }
            reader.add(audioOutput)
            writer.add(audioInput)
            audioPair = (audioOutput, audioInput)
        }

        // Timed still-image-time metadata track.
        let adaptor = try Self.makeStillImageTimeAdaptor()
        guard writer.canAdd(adaptor.assetWriterInput) else {
            throw AssemblerError.videoWriteFailed(String(localized: "The pairing metadata track can't be written."))
        }
        writer.add(adaptor.assetWriterInput)

        // Start the transfer.
        guard reader.startReading() else {
            throw AssemblerError.videoWriteFailed(reader.error?.localizedDescription ?? String(localized: "Reading failed to start."))
        }
        guard writer.startWriting() else {
            reader.cancelReading()
            throw AssemblerError.videoWriteFailed(writer.error?.localizedDescription ?? String(localized: "Writing failed to start."))
        }
        writer.startSession(atSourceTime: .zero)

        let frame = CMTime(value: 1, timescale: 30)
        let at = CMTimeMaximum(.zero, CMTimeMinimum(marker, duration - CMTime(value: 1, timescale: 600)))
        let stillTimeRange = CMTimeRange(start: at, duration: CMTimeMinimum(frame, duration - at))
        let group = AVTimedMetadataGroup(items: [Self.stillImageTimeItem()], timeRange: stillTimeRange)
        guard adaptor.append(group) else {
            reader.cancelReading()
            writer.cancelWriting()
            throw AssemblerError.videoWriteFailed(writer.error?.localizedDescription ?? String(localized: "The pairing marker couldn't be written."))
        }
        adaptor.assetWriterInput.markAsFinished()

        // Copy media samples; both tracks drain concurrently so the reader
        // never has to buffer one whole track while the other is consumed.
        // Drain both streams fairly. A failed append must not leave the other
        // stream waiting forever for a readiness callback that will never fire.
        var streams = [(output: videoOutput, input: videoInput)]
        if let audioPair { streams.append(audioPair) }
        do {
            var lastWrite = ContinuousClock.now
            while !streams.isEmpty {
                try Task.checkCancellation()
                guard writer.status == .writing, reader.status != .failed else {
                    throw AssemblerError.videoWriteFailed(writer.error?.localizedDescription
                                                         ?? reader.error?.localizedDescription ?? String(localized: "Copy interrupted."))
                }
                var progressed = false
                for index in streams.indices.reversed() {
                    let stream = streams[index]
                    guard stream.input.isReadyForMoreMediaData else { continue }
                    progressed = true
                    if let sample = stream.output.copyNextSampleBuffer() {
                        guard stream.input.append(sample) else {
                            throw AssemblerError.videoWriteFailed(writer.error?.localizedDescription ?? String(localized: "Copy failed."))
                        }
                    } else {
                        stream.input.markAsFinished()
                        streams.remove(at: index)
                    }
                }
                if progressed { lastWrite = .now }
                else if ContinuousClock.now - lastWrite > .seconds(15) {
                    throw AssemblerError.videoWriteFailed(String(localized: "Movie writer stopped responding."))
                } else { try await Task.sleep(for: .milliseconds(3)) }
            }
        } catch {
            reader.cancelReading()
            writer.cancelWriting()
            throw error
        }
        if reader.status == .failed {
            writer.cancelWriting()
            throw AssemblerError.videoWriteFailed(reader.error?.localizedDescription ?? String(localized: "Reading the movie failed."))
        }

        await writer.finishWriting()
        guard writer.status == .completed else {
            throw AssemblerError.videoWriteFailed(writer.error?.localizedDescription ?? String(localized: "Finishing the movie failed."))
        }
    }

    // MARK: - Sample copying

    /// The asset-level identifier item that names this Live Photo pair.
    private static func contentIdentifierItem(_ identifier: String) -> AVMetadataItem {
        let item = AVMutableMetadataItem()
        item.keySpace = .quickTimeMetadata
        item.key = "com.apple.quicktime.content.identifier" as NSString
        item.identifier = AVMetadataIdentifier("mdta/com.apple.quicktime.content.identifier")
        item.dataType = kCMMetadataBaseDataType_UTF8 as String
        item.value = identifier as NSString
        return item
    }

    /// The timed marker Photos reads to find the still frame in the video.
    private static func stillImageTimeItem() -> AVMetadataItem {
        let item = AVMutableMetadataItem()
        item.keySpace = .quickTimeMetadata
        item.key = "com.apple.quicktime.still-image-time" as NSString
        item.identifier = AVMetadataIdentifier("mdta/com.apple.quicktime.still-image-time")
        item.dataType = kCMMetadataBaseDataType_SInt8 as String
        item.value = NSNumber(value: Int8(-1))
        return item
    }

    /// Builds the metadata writer input + adaptor whose format description is
    /// created from metadata specifications for the still-image-time key.
    private static func makeStillImageTimeAdaptor() throws -> AVAssetWriterInputMetadataAdaptor {
        let specification: [CFString: Any] = [
            kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier:
                "mdta/com.apple.quicktime.still-image-time",
            kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType:
                kCMMetadataBaseDataType_SInt8
        ]
        var formatDescription: CMMetadataFormatDescription?
        let status = CMMetadataFormatDescriptionCreateWithMetadataSpecifications(
            allocator: kCFAllocatorDefault,
            metadataType: kCMMetadataFormatType_Boxed,
            metadataSpecifications: [specification] as CFArray,
            formatDescriptionOut: &formatDescription
        )
        guard status == noErr, let formatDescription else {
            throw AssemblerError.videoWriteFailed(String(localized: "The pairing metadata format couldn't be created."))
        }
        let input = AVAssetWriterInput(mediaType: .metadata,
                                       outputSettings: nil,
                                       sourceFormatHint: formatDescription)
        input.expectsMediaDataInRealTime = false
        return AVAssetWriterInputMetadataAdaptor(assetWriterInput: input)
    }
}
