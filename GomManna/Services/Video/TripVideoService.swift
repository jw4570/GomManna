import Foundation
import MapKit
import UIKit
import AVFoundation

/// Streams frames into a temporary MP4; never keeps the whole movie in memory.
@MainActor
final class TripVideoService {
    static let palette: [UIColor] = [.brown, .systemTeal, .systemOrange, .systemPurple, .systemBlue, .systemPink, .systemGreen, .systemIndigo]
    func render(_ trip: TripSnapshot, duration: Int, progress: (Double) -> Void) async throws -> URL {
        guard !trip.points.isEmpty, !trip.detail.trip.hasExpired else { throw URLError(.resourceUnavailable) }
        let width = 720, height = 1280, fps = 24, frames = max(2, duration * fps)
        let rect = trip.points.reduce(MKMapRect.null) { rect, p in
            let point = MKMapPoint(CLLocationCoordinate2D(latitude: p.latitude, longitude: p.longitude))
            return rect.union(MKMapRect(x: point.x, y: point.y, width: 1, height: 1))
        }
        let options = MKMapSnapshotter.Options()
        options.mapRect = rect.insetBy(dx: -max(rect.width * 0.12, 700), dy: -max(rect.height * 0.12, 700))
        options.size = CGSize(width: width, height: 880)
        options.scale = 1
        options.traitCollection = UITraitCollection(userInterfaceStyle: .light)
        let snapshotter = MKMapSnapshotter(options: options)
        let map = try await withTaskCancellationHandler {
            try await snapshotter.start()
        } onCancel: { Task { @MainActor in snapshotter.cancel() } }
        try Task.checkCancellation()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("GomManna-\(UUID()).mp4")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 2_500_000]
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ])
        guard writer.canAdd(input) else { throw URLError(.cannotCreateFile) }
        writer.add(input)
        var completed = false
        defer {
            if !completed { writer.cancelWriting(); try? FileManager.default.removeItem(at: url) }
        }
        guard writer.startWriting() else { throw writer.error ?? URLError(.cannotCreateFile) }
        writer.startSession(atSourceTime: .zero)
        let segments = trip.segments
        let photos = trip.photos.compactMapValues { UIImage(data: $0) }
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format)
        for frame in 0..<frames {
            try Task.checkCancellation()
            guard !trip.detail.trip.hasExpired else { throw URLError(.resourceUnavailable) }
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing else { throw writer.error ?? URLError(.cannotWriteToFile) }
                try await Task.sleep(for: .milliseconds(5))
            }
            let time = trip.start + Int64(Double(trip.end - trip.start) * Double(frame) / Double(frames - 1))
            try autoreleasepool {
                let image = renderer.image { context in
                    draw(trip: trip, segments: segments, photos: photos, time: time, map: map, in: context.cgContext)
                }
                guard let pool = adaptor.pixelBufferPool, let cgImage = image.cgImage else { throw URLError(.cannotCreateFile) }
                var value: CVPixelBuffer?
                guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &value) == kCVReturnSuccess, let buffer = value else { throw URLError(.cannotCreateFile) }
                CVPixelBufferLockBaseAddress(buffer, [])
                defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
                guard let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height,
                    bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue) else { throw URLError(.cannotCreateFile) }
                ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
                guard adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(frame), timescale: Int32(fps))) else {
                    throw writer.error ?? URLError(.cannotWriteToFile)
                }
            }
            progress(Double(frame + 1) / Double(frames))
            await Task.yield()
        }
        input.markAsFinished()
        await writer.finishWriting()
        try Task.checkCancellation()
        guard writer.status == .completed else { throw writer.error ?? URLError(.cannotWriteToFile) }
        completed = true
        return url
    }
    private func draw(trip: TripSnapshot, segments: [TripSegment], photos: [Int64: UIImage], time: Int64, map: MKMapSnapshotter.Snapshot, in ctx: CGContext) {
        UIColor(red: 0.99, green: 0.98, blue: 0.95, alpha: 1).setFill()
        ctx.fill(CGRect(x: 0, y: 0, width: 720, height: 1280))
        let ink = UIColor(red: 0.43, green: 0.29, blue: 0.21, alpha: 1)
        func text(_ string: String, rect: CGRect, size: CGFloat, bold: Bool = false, color: UIColor? = nil) {
            let paragraph = NSMutableParagraphStyle(); paragraph.lineBreakMode = .byTruncatingTail
            (string as NSString).draw(in: rect, withAttributes: [.font: bold ? UIFont.boldSystemFont(ofSize: size) : UIFont.systemFont(ofSize: size), .foregroundColor: color ?? ink, .paragraphStyle: paragraph])
        }
        text(trip.detail.trip.title, rect: CGRect(x: 32, y: 78, width: 656, height: 55), size: 37, bold: true)
        text(Date(timeIntervalSince1970: Double(time) / 1000).formatted(.dateTime.month().day().hour().minute()),
             rect: CGRect(x: 32, y: 142, width: 656, height: 36), size: 25)
        // Draw the complete original snapshot, preserving MapKit's attribution.
        map.image.draw(in: CGRect(x: 0, y: 200, width: 720, height: 880))
        ctx.saveGState()
        ctx.clip(to: CGRect(x: 0, y: 200, width: 720, height: 880))
        for segment in segments {
            let index = trip.detail.members.firstIndex { $0.id == segment.memberID } ?? 0
            let color = Self.palette[index % Self.palette.count]
            let points = segment.visiblePoints(at: time)
            if points.count > 1 {
                ctx.beginPath()
                for (i, p) in points.enumerated() {
                    var pos = map.point(for: .init(latitude: p.latitude, longitude: p.longitude)); pos.y += 200
                    if i == 0 { ctx.move(to: pos) } else { ctx.addLine(to: pos) }
                }
                ctx.setStrokeColor(color.cgColor); ctx.setLineWidth(5); ctx.setLineCap(.round); ctx.setLineJoin(.round); ctx.strokePath()
            }
            if TripTimeline.isLatest(segment, among: segments, at: time), let position = TripTimeline.position(in: segment, at: time),
               let member = trip.detail.members.first(where: { $0.id == segment.memberID }) {
                var point = map.point(for: .init(latitude: position.latitude, longitude: position.longitude)); point.y += 200
                let circle = CGRect(x: point.x - 22, y: point.y - 22, width: 44, height: 44)
                ctx.setFillColor(UIColor.white.cgColor); ctx.fillEllipse(in: circle)
                ctx.setStrokeColor(color.cgColor); ctx.setLineWidth(3); ctx.strokeEllipse(in: circle)
                let bear = UIImage(named: "Bear-" + TravelColor.forUser(member.userID).rawValue)
                bear?.draw(in: circle.insetBy(dx: 3, dy: 3))
            }
        }
        for mark in trip.detail.marks where mark.createdAtMs <= time {
            var point = map.point(for: .init(latitude: mark.latitude, longitude: mark.longitude)); point.y += 200
            ctx.setFillColor(ink.cgColor);ctx.fillEllipse(in: CGRect(x: point.x - 5, y: point.y - 5, width: 10, height: 10))
            text(mark.name, rect: CGRect(x: point.x + 9, y: point.y - 12, width: 170, height: 28), size: 19, bold: true)
        }
        if let record = trip.notes.filter({ $0.note.writtenAtMs <= time }).max(by: { $0.note.writtenAtMs < $1.note.writtenAtMs }), let origin = record.note.origin {
            let location = map.point(for: .init(latitude: origin.latitude, longitude: origin.longitude))
            let x = max(12, min(468, location.x - 120)), y = max(210, min(870, location.y + 200 - 135))
            let image = photos[record.id]
            let bubble = CGRect(x: x, y: y, width: 240, height: image == nil ? 64 : 152)
            UIColor.white.withAlphaComponent(0.95).setFill(); UIBezierPath(roundedRect: bubble, cornerRadius: 12).fill()
            text(record.note.text, rect: bubble.insetBy(dx: 10, dy: 8), size: 16)
            if let image { image.draw(in: CGRect(x: x + 10, y: y + 48, width: 220, height: 92)) }
        }
        ctx.restoreGState()
        if let record = trip.notes.filter({ $0.note.writtenAtMs <= time }).max(by: { $0.note.writtenAtMs < $1.note.writtenAtMs }) {
            let author = trip.detail.members.first { $0.id == record.memberID }?.nickname ?? "멤버"
            let photo = photos[record.id]
            let textX: CGFloat = photo == nil ? 28 : 210
            if let photo { photo.draw(in: CGRect(x: 28, y: 1100, width: 160, height: 100)) }
            text(author, rect: CGRect(x: textX, y: 1102, width: 690 - textX, height: 30), size: 20, bold: true)
            text(record.note.text, rect: CGRect(x: textX, y: 1136, width: 690 - textX, height: 66), size: 23)
        }
        text("우리 곧, 만나요", rect: CGRect(x: 28, y: 1220, width: 664, height: 38), size: 23, bold: true)
    }
}
