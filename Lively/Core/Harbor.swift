// Harbor.swift
// Original procedural artwork shared by the welcome card and the editable sample.
import CoreGraphics
import AVFoundation
import Foundation

/// Draw in a top-left coordinate system. Every periodic term meets at the loop point.
enum Harbor {
    static func paint(_ context: CGContext, size: CGSize, phase: Double) {
        let c = context
        let cycle = 2 * Double.pi * phase
        func color(_ rgb: Int, _ alpha: Double = 1) -> CGColor {
            CGColor(red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255,
                    blue: Double(rgb & 255) / 255, alpha: alpha)
        }
        func wash(_ colors: [Int], from a: Double, to b: Double) {
            let stops = colors.map { color($0) } as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: stops, locations: nil) {
                c.drawLinearGradient(gradient, start: CGPoint(x: 0, y: a), end: CGPoint(x: 0, y: b), options: [])
            }
        }
        func shape(_ rgb: Int, _ points: [(Double,Double)]) {
            c.beginPath()
            for (i,p) in points.enumerated() {
                if i == 0 { c.move(to: CGPoint(x: p.0, y: p.1)) }
                else { c.addLine(to: CGPoint(x: p.0, y: p.1)) }
            }
            c.closePath()
            c.setFillColor(color(rgb))
            c.fillPath()
        }
        c.saveGState()
        defer { c.restoreGState() }
        // The middle band survives the wide home crop.
        let scale = max(size.width / 720, size.height / 960)
        c.translateBy(x: (size.width - 720 * scale) / 2, y: (size.height - 960 * scale) / 2)
        c.scaleBy(x: scale, y: scale)
        wash([0x3D436A, 0xAA7395, 0xFA9273, 0xFFD49D], from: 0, to: 510)
        for i in 0..<18 {
            let t = Double(i)
            c.setFillColor(color(0xFFDEB5, 0.18))
            c.fillEllipse(in: CGRect(x: 310 + 320 * sin(t*37) + 35 * sin(cycle+t),
                                     y: 210 + 122 * sin(t*5.1), width: 65 + t * 9, height: 2 + t/6))
        }
        let sun = CGRect(x: 425, y: 306 + 5 * sin(cycle), width: 132, height: 132)
        c.setFillColor(color(0xFFE7AF, 0.17))
        c.fillEllipse(in: sun.insetBy(dx: -18, dy: -18))
        c.setFillColor(color(0xFFF2C5))
        c.fillEllipse(in: sun)
        shape(0xAE7281, [(0,370),(65,317),(144,395),(236,356),(310,389),(351,372),(464,448),(563,393),(615,407),(720,342),(720,526),(0,526)])
        shape(0x765276, [(0,391),(130,358),(209,419),(236,410),(374,481),(502,450),(627,389),(660,401),(720,367),(720,512),(0,512)])
        shape(0x423958, [(0,395),(41,413),(81,405),(164,451),(255,473),(310,505),(482,486),(588,462),(720,399),(720,517),(0,517)])
        shape(0x252A40, [(0,443),(124,463),(224,510),(499,509),(585,488),(720,450),(720,521),(0,521)])
        wash([0xFFA478,0xC87077,0x664A6B,0x30324F,0x141E36], from: 510, to: 960)
        for i in 0..<205 {
            let t = Double(i)
            let y = 514 + Double((i * 47) % 440)
            let highlight = i % 3 == 0
            let x = highlight ? 489 + (y - 460) * 0.32 * sin(t * 43.2) : Double((i * 157) % 809) - 70
            let w = 28 + 26 * sin(t + cycle)
            c.setFillColor(color(highlight ? 0xFFDE99 : 0xFFE6D1, highlight ? 0.76 - (y-510)/630 : 0.18))
            c.fillEllipse(in: CGRect(x: x - w/2 + sin(t + cycle)*17, y: y + cos(t + cycle)*4,
                                     width: w * (highlight ? 1 : 2), height: 1 + t.truncatingRemainder(dividingBy: 4)))
        }
        for i in 0..<4 {
            let t = Double(i)
            let x = 170 + 53*t + 30*sin(cycle+t/3), y = 315 + 38*cos(1+t) + 8*cos(cycle+t)
            let rise = 9 * sin(t+cycle*3)
            shape(0x352C46, [(x-16,y-rise),(x,y-3),(x+18,y-rise-3),(x,y+3)])
        }
        c.translateBy(x: 232 + sin(cycle)*49, y: 635 + cos(cycle*2)*4)
        c.rotate(by: sin(cycle * 2) * 0.035)
        shape(0x44354C, [(-73,9),(58,9),(84,20),(-103,20)])
        shape(0x241F36, [(-118,-14),(89,-15),(59,12),(-76,12)])
        shape(0xFFB36B, [(-115,-14),(88,-15),(75,-10),(-106,-8)])
        shape(0x362639, [(0,-188),(3,-188),(3,-10),(0,-10)])
        shape(0xFFF1CA, [(-5,-181),(-5,-25),(-111,-27)])
        shape(0xFED498, [(9,-144),(85,-29),(9,-25)])
        shape(0xE85540, [(1,-188),(-38,-182),(1,-176)])
    }

    /// Build a small H.264 movie on demand without library or network access.
    static func makeMovie(at url: URL) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 720, AVVideoHeightKey: 960
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: 720, kCVPixelBufferHeightKey as String: 960,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ])
        let failure = ExportError.exportFailed(String(localized: "Could not build the sample. Try a video from your library."))
        guard writer.canAdd(input) else { throw failure }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? failure }
        writer.startSession(atSourceTime: .zero)
        defer { if writer.status == .writing { writer.cancelWriting() } }
        guard let pool = adaptor.pixelBufferPool else { throw failure }
        for i in 0..<90 {
            try Task.checkCancellation()
            let deadline = ContinuousClock.now + .seconds(10)
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing, ContinuousClock.now < deadline else { throw writer.error ?? failure }
                try await Task.sleep(for: .milliseconds(5))
            }
            var buffer: CVPixelBuffer?
            guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess, let buffer else { throw failure }
            try autoreleasepool {
                CVPixelBufferLockBaseAddress(buffer, [])
                defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
                guard let c = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: 720, height: 960,
                                        bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                        space: CGColorSpaceCreateDeviceRGB(),
                                        bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)
                else { throw failure }
                c.translateBy(x: 0, y: 960)
                c.scaleBy(x: 1, y: -1)
                paint(c, size: CGSize(width: 720, height: 960), phase: Double(i)/90)
            }
            guard adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(i), timescale: 30)) else {
                throw writer.error ?? failure
            }
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: 3, timescale: 1))
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? failure }
    }
}
