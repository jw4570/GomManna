import SwiftUI
import Foundation
import MapKit
import Observation

@MainActor @Observable final class TripDetailViewModel {
    let trip: TripSummary
    let session: AppSession
    private(set) var snapshot: TripSnapshot?
    private(set) var segments: [TripSegment] = []
    var loading = false
    var error: String?
    var progress = 0.0
    var playing = false
    var expired = false
    var camera: MapCameraPosition = .automatic
    private var revision = 0
    init(trip: TripSummary, session: AppSession) { self.trip = trip; self.session = session }
    var time: Int64 {
        guard let snapshot else { return trip.createdAtMs }
        return snapshot.start + Int64(Double(snapshot.end - snapshot.start) * min(1, max(0, progress)))
    }
    var visibleNotes: [TripNote] { snapshot?.notes.sorted { $0.note.writtenAtMs < $1.note.writtenAtMs } ?? [] }
    func clear() { revision += 1; playing = false; snapshot = nil; segments = []; progress = 0 }
    func readSnapshot() async throws -> TripSnapshot {
        guard !trip.hasExpired, let repo = session.repositories.trips else { throw URLError(.fileDoesNotExist) }
        let token = try await session.repositories.auth.accessToken()
        let user = try await session.repositories.shared?.user(token: token)
        guard let userID = user?.userID ?? session.user?.userID else { throw URLError(.userAuthenticationRequired) }
        let detail = try await repo.service.detail(id: trip.id, token: token)
        guard !detail.trip.hasExpired else { throw URLError(.fileDoesNotExist) }
        let allowed = detail.members.filter { !session.contentSafety.isBlocked($0.userID) && ($0.userID == userID || $0.historyShared) }
        let ids = Set(allowed.map(\.id))
        let notes = try await repo.notes(id: trip.id, token: token).filter { ids.contains($0.memberID) }.sorted { ($0.note.writtenAtMs, $0.id) < ($1.note.writtenAtMs, $1.id) }
        var points: [RoutePointDTO] = []
        for member in allowed {
            try Task.checkCancellation()
            points += try await repo.routes(id: trip.id, memberID: member.id, token: token)
        }
        try Task.checkCancellation()
        let marks = detail.marks.filter { mark in allowed.contains { $0.userID == mark.creatorUserID } }
        var photos: [Int64: Data] = [:]
        for note in notes where note.note.photoAvailable && !note.isVideo {
            try Task.checkCancellation()
            let bytes = try await repo.service.photo(id: trip.id, recordID: note.id, token: token)
            let decoded = try await MemberPhotoDecoder.shared.decode(bytes, maximumPixelSize: 960)
            photos[note.id] = UIImage(cgImage: decoded).jpegData(compressionQuality: 0.7)
        }
        return TripSnapshot(detail: TripDetailData(trip: detail.trip, members: detail.members, marks: marks), userID: userID,
                            points: points, notes: notes, photos: photos)
    }
    func load() async {
        guard !loading else { return }
        let oldProgress = progress
        let wasPlaying = playing
        clear(); loading = true
        let request = revision
        defer { loading = false }
        do {
            let result = try await readSnapshot()
            guard revision == request else { return }
            snapshot = result; segments = result.segments; progress = oldProgress; playing = wasPlaying; expired = false; error = nil
            let rect = result.points.reduce(MKMapRect.null) { value, p in
                let point = MKMapPoint(CLLocationCoordinate2D(latitude: p.latitude, longitude: p.longitude))
                return value.union(MKMapRect(x: point.x, y: point.y, width: 1, height: 1))
            }
            if !rect.isNull { camera = .rect(rect.insetBy(dx: -max(rect.width * 0.15, 500), dy: -max(rect.height * 0.15, 500))) }
        } catch {
            guard revision == request else { return }
            if trip.hasExpired || (error as? APIRequestError)?.statusCode == 404 { expired = true }
            if !error.isRequestCancellation { self.error = expired ? "삭제되었거나 보관 기한이 지난 여행입니다." : session.describe(error) }
        }
    }
    func delete(_ note: TripNote) async {
        guard let repo = session.repositories.trips else { return }
        do {
            let token = try await session.repositories.auth.accessToken()
            try await repo.service.deleteNote(id: trip.id, recordID: note.id, token: token)
            session.dataRevision += 1
            await load()
        } catch { if !error.isRequestCancellation { self.error = session.describe(error) } }
    }
}
