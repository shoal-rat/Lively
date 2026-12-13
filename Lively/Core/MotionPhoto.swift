// MotionPhoto.swift
// JPEG Motion Photo 1.0, https://developer.android.com/media/platform/motion-photo-format
import Foundation

/// A standard JPEG with an XMP directory and an MP4 immediately after the image.
enum MotionPhoto {
    static let signature = Data("http://ns.adobe.com/xap/1.0/\0".utf8)

    static func write(cover: Data, movie: URL, seconds: Double, to target: URL) throws {
        guard cover.starts(with: [0xff, 0xd8]), cover.count > 6 else { throw ExportError.exportFailed(String(localized: "Invalid JPEG.")) }
        let length = try movie.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard length > 0 else { throw ExportError.exportFailed(String(localized: "Missing video.")) }
        let xmp = """
        <x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
        <rdf:Description rdf:about="" xmlns:Camera="http://ns.google.com/photos/1.0/camera/"
        xmlns:Container="http://ns.google.com/photos/1.0/container/" xmlns:Item="http://ns.google.com/photos/1.0/container/item/"
        Camera:MotionPhoto="1" Camera:MotionPhotoVersion="1" Camera:MotionPhotoPresentationTimestampUs="\(Int((seconds * 1e6).rounded()))">
        <Container:Directory><rdf:Seq>
        <rdf:li rdf:parseType="Resource"><Container:Item Item:Mime="image/jpeg" Item:Semantic="Primary"/></rdf:li>
        <rdf:li rdf:parseType="Resource"><Container:Item Item:Mime="video/mp4" Item:Semantic="MotionPhoto" Item:Length="\(length)"/></rdf:li>
        </rdf:Seq></Container:Directory></rdf:Description></rdf:RDF></x:xmpmeta>
        """
        let data = signature + Data(xmp.utf8)
        let n = data.count + 2
        let offset = cover[3] == 0xe0 ? 4 + Int(cover[4]) * 256 + Int(cover[5]) : 2
        guard offset < cover.count else { throw ExportError.exportFailed(String(localized: "Invalid cover header.")) }
        var jpeg = Data(cover.prefix(offset))
        jpeg.append(contentsOf: [0xff, 0xe1, UInt8(n >> 8), UInt8(n & 255)])
        jpeg.append(data)
        jpeg.append(cover.dropFirst(offset))
        try jpeg.write(to: target)
        try copy(movie, offset: 0, to: target)
    }

    /// Reject ordinary stills, truncated trailers and invalid offsets before creating a movie.
    static func extract(_ url: URL, to movie: URL) throws -> Double? {
        let invalid = ExportError.exportFailed(String(localized: "Choose an original Motion Photo JPEG with its video still attached."))
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let size = try file.seekToEnd()
        try file.seek(toOffset: 0)
        let data = try file.read(upToCount: 1_048_576) ?? Data()
        guard data.starts(with: [0xff, 0xd8]) else { throw invalid }
        var offset = 2
        while offset + 4 < data.count && data[offset] == 255 {
            let tag = data[offset + 1]
            let n = Int(data[offset + 2]) * 256 + Int(data[offset + 3])
            if n < 2 || tag == 0xda || tag == 0xd9 || offset + 2 + n > data.count { break }
            let start = offset + 4
            offset += n + 2
            guard tag == 0xe1, data[start..<offset].starts(with: signature) else { continue }
            let xmp = String(decoding: data[(start + signature.count)..<offset], as: UTF8.self)
            func value(_ key: String, in text: String) -> Int64? {
                let pattern = ":" + key + #"\s*=\s*['"](-?\d+)['"]"#
                guard let regex = try? NSRegularExpression(pattern: pattern),
                      let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                      let range = Range(match.range(at: 1), in: text) else { return nil }
                return Int64(text[range])
            }
            let item = xmp.split(separator: "<").first { $0.contains(":Semantic") && $0.contains("MotionPhoto") }
            let len = value("Length", in: String(item ?? "")) ?? value("MicroVideoOffset", in: xmp)
            guard let len, len >= 16, UInt64(len) < size - UInt64(offset) else { continue }
            let videoOffset = size - UInt64(len)
            try file.seek(toOffset: videoOffset + 4)
            guard try file.read(upToCount: 4) == Data("ftyp".utf8) else { throw invalid }
            try Data().write(to: movie)
            try copy(url, offset: videoOffset, to: movie)
            let us = value("MotionPhotoPresentationTimestampUs", in: xmp)
                ?? value("MicroVideoPresentationTimestampUs", in: xmp)
            return us.flatMap { $0 >= 0 ? Double($0) / 1e6 : nil }
        }
        throw invalid
    }

    /// Bound memory use for files selected from iCloud Drive.
    private static func copy(_ source: URL, offset: UInt64, to target: URL) throws {
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        let out = try FileHandle(forWritingTo: target)
        defer { try? out.close() }
        try input.seek(toOffset: offset)
        try out.seekToEnd()
        while let block = try input.read(upToCount: 512 * 1024), !block.isEmpty {
            try Task.checkCancellation()
            try out.write(contentsOf: block)
        }
    }
}
