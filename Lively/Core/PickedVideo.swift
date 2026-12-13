// PickedVideo.swift
// Only copy the original. Editors can move the selection anywhere in the source.
import Foundation
import CoreTransferable
import UniformTypeIdentifiers

/// Transferable wrapper so a PhotosPickerItem can deliver a movie as a file
/// URL. The received file is copied to a unique temp location because the
/// system deletes its copy once the closure returns.
struct PickedVideo: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { video in
            SentTransferredFile(video.url)
        } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let destination = FileManager.default.temporaryDirectory
                .appendingPathComponent("LivelyImport-\(UUID().uuidString).\(ext)")
            try FileManager.default.copyItem(at: received.file, to: destination)
            return PickedVideo(url: destination)
        }
    }
}
