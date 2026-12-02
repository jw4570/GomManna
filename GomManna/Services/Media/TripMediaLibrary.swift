import Foundation
import Photos
import AVFoundation
import UIKit
import UniformTypeIdentifiers

@MainActor enum TripMediaLibrary {
    static func contains(_ date: Date?, trip: TripSummary) -> Bool {
        trip.containsCaptureDate(date)
    }
    static func assets(trip: TripSummary) async throws -> [PHAsset] {
        let permission = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard permission == .authorized || permission == .limited else { throw LibraryError.permission }
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "creationDate >= %@ AND creationDate <= %@ AND (mediaType == %d OR mediaType == %d)",
            NSDate(timeIntervalSince1970: Double(trip.createdAtMs)/1000), NSDate(timeIntervalSince1970: Double(trip.endedAtMs)/1000), PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        let result = PHAsset.fetchAssets(with: options)
        var assets: [PHAsset] = []
        result.enumerateObjects { asset, _, _ in assets.append(asset) }
        return assets
    }
    struct Original {
        let data: Data
        let contentType: String
    }
    // PHAssetResource .photo/.video represents the unmodified original, including EXIF/GPS.
    static func bytes(_ asset: PHAsset, trip: TripSummary) async throws -> Original {
        guard contains(asset.creationDate, trip: trip) else { throw LibraryError.period }
        let video = asset.mediaType == .video
        guard let resource = PHAssetResource.assetResources(for: asset).first(where: { $0.type == (video ? .video : .photo) }),
              let mime = UTType(resource.uniformTypeIdentifier)?.preferredMIMEType,
              ["image/jpeg", "image/png", "image/heic", "image/heif", "video/mp4", "video/quicktime"].contains(mime) else { throw LibraryError.format }
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true
        let buffer = OriginalBuffer(limit: (video ? 200 : 50)*1024*1024)
        let data: Data = try await withCheckedThrowingContinuation { continuation in
            PHAssetResourceManager.default().requestData(for: resource, options: options) { chunk in
                buffer.append(chunk)
            } completionHandler: { error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume(with: buffer.result()) }
            }
        }
        try Task.checkCancellation()
        return Original(data: data, contentType: mime)
    }
    static func save(url: URL, video: Bool, capturedAt: Int64) async throws {
        let permission = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard permission == .authorized || permission == .limited else { throw LibraryError.permission }
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.creationDate = Date(timeIntervalSince1970: Double(capturedAt)/1000)
            request.addResource(with: video ? .video : .photo, fileURL: url, options: nil)
        }
    }
    enum LibraryError: LocalizedError {
        case permission, period, read, size, format
        var errorDescription: String? {
            switch self {
            case .permission: "사진 접근 권한이 필요합니다. 기기 설정에서 변경할 수 있습니다."
            case .period: "여행 기간에 촬영한 항목만 선택할 수 있습니다."
            case .format: "지원 형식: JPEG, PNG, HEIC, HEIF, MP4, MOV. Live Photo는 사진만 공유합니다."
            case .read: "파일을 읽을 수 없습니다. iCloud 연결을 확인해 주세요."
            case .size: "사진은 50MB, 동영상은 200MB까지 공유할 수 있습니다."
            }
        }
    }
}

// PhotoKit may deliver chunks on a background queue. Keep memory bounded on oversized originals.
private final class OriginalBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private let limit: Int
    private var data = Data()
    private var oversized = false
    init(limit: Int) { self.limit = limit }
    func append(_ chunk: Data) {
        lock.lock(); defer { lock.unlock() }
        guard !oversized else { return }
        guard chunk.count <= limit - data.count else { oversized = true; data.removeAll(); return }
        data.append(chunk)
    }
    func result() -> Result<Data, Error> {
        lock.lock(); defer { lock.unlock() }
        if oversized { return .failure(TripMediaLibrary.LibraryError.size) }
        if data.isEmpty { return .failure(TripMediaLibrary.LibraryError.read) }
        return .success(data)
    }
}
