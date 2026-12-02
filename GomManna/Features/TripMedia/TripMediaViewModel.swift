import Foundation
import Observation
import Photos

@MainActor @Observable final class TripMediaViewModel {
    var assets: [PHAsset] = []
    var selected: Set<String> = []
    var busy = false
    var progress = ""
    var message: String?
    var error: String?
    func load(trip: TripSummary) async {
        busy = true; defer { busy = false }
        do { assets = try await TripMediaLibrary.assets(trip: trip); error = nil }
        catch { self.error = error.localizedDescription }
    }
    func upload(model: TripDetailViewModel) async {
        guard !busy, let repo = model.session.repositories.trips else { return }
        busy = true; error = nil; message = nil
        defer { busy = false }
        let chosen = assets.filter { selected.contains($0.localIdentifier) }
        var done = 0
        do {
            let token = try await model.session.repositories.auth.accessToken()
            for asset in chosen {
                try Task.checkCancellation()
                guard !model.trip.hasExpired, let date = asset.creationDate, TripMediaLibrary.contains(date, trip: model.trip) else { throw TripMediaLibrary.LibraryError.period }
                progress = "\(done + 1)/\(chosen.count) 공유 중…"
                let original = try await TripMediaLibrary.bytes(asset, trip: model.trip)
                _ = try await repo.service.uploadOriginal(id: model.trip.id, capturedAt: Int64(date.timeIntervalSince1970*1000), contentType: original.contentType, data: original.data, token: token)
                selected.remove(asset.localIdentifier); done += 1
            }
            message = "\(done)개 공유 완료"
        } catch { if !error.isRequestCancellation { self.error = "\(done)개 완료. " + model.session.describe(error) } }
        await model.load()
    }
    func downloadAll(model: TripDetailViewModel) async {
        guard !busy, let repo = model.session.repositories.trips else { return }
        busy = true; error = nil; message = nil
        defer { busy = false }
        var done = 0
        do {
            let token = try await model.session.repositories.auth.accessToken()
            let detail = try await repo.service.detail(id: model.trip.id, token: token)
            let available = try await repo.notes(id: model.trip.id, token: token)
            let allowed = Set(detail.members.filter { !model.session.contentSafety.isBlocked($0.userID) }.map(\.id))
            let records = available.filter { $0.note.photoAvailable && allowed.contains($0.memberID) }
            for record in records {
                try Task.checkCancellation()
                progress = "\(done + 1)/\(records.count) 저장 중…"
                let bytes = try await repo.service.photo(id: model.trip.id, recordID: record.id, token: token)
                // Revalidate after network I/O and before an irreversible local save.
                let latest = try await repo.notes(id: model.trip.id, token: token)
                guard !model.trip.hasExpired, latest.contains(where: { $0.id == record.id && $0.note.photoUploadedAtMs == record.note.photoUploadedAtMs }),
                      let owner = detail.members.first(where: { $0.id == record.memberID }), !model.session.contentSafety.isBlocked(owner.userID) else { throw URLError(.resourceUnavailable) }
                let suffix = record.mediaExtension == nil && bytes.starts(with: [137, 80, 78, 71]) ? ".png" : record.fileSuffix
                let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + suffix)
                do {
                    try bytes.write(to: url, options: .atomic)
                    try await TripMediaLibrary.save(url: url, video: record.isVideo, capturedAt: record.note.writtenAtMs)
                } catch { try? FileManager.default.removeItem(at: url); throw error }
                try? FileManager.default.removeItem(at: url); done += 1
            }
            message = "\(done)개 저장 완료"
        } catch { if !error.isRequestCancellation { self.error = "\(done)개 저장 완료. " + model.session.describe(error) } }
    }
}
