import Foundation
import MapKit
import SwiftUI
import Observation

@MainActor
@Observable final class RoutesViewModel {
    struct Segment: Identifiable {
        let id: String
        let points: [RoutePointDTO]
        var coordinates: [CLLocationCoordinate2D] { points.map { .init(latitude: $0.latitude, longitude: $0.longitude) } }
    }
    let roomID: UUID
    let session: AppSession
    var selectedMemberID: UUID?
    private(set) var points: [RoutePointDTO] = []
    var loading = false
    var error: String?
    var camera: MapCameraPosition = .automatic
    private var hasPositioned = false
    private var requestRevision = 0

    init(roomID: UUID, session: AppSession) { self.roomID = roomID; self.session = session }
    var members: [RoomMember] { session.current?.room.id == roomID ? session.current?.room.members ?? [] : [] }
    var selectedEpoch: Int64 { members.first { $0.id == selectedMemberID }?.sharingEpoch ?? -1 }
    var segments: [Segment] {
        let groups = Dictionary(grouping: points) { "\($0.memberID)-\($0.sharingEpoch)" }
        return groups.map { Segment(id: $0.key, points: $0.value.sorted { $0.pointID < $1.pointID }) }.sorted { $0.id < $1.id }
    }
    func clear() { requestRevision += 1; points = []; hasPositioned = false }
    func load() async {
        guard let shared = session.repositories.shared else { return }
        let selected = selectedMemberID
        let revision = requestRevision
        let dataRevision = session.dataRevision
        let epoch = members.first { $0.id == selected }?.sharingEpoch
        loading = points.isEmpty
        defer { loading = false }
        do {
            let token = try await session.repositories.auth.accessToken()
            let result = try await shared.route(roomID: roomID, memberID: selected, token: token)
            try Task.checkCancellation()
            guard selectedMemberID == selected, requestRevision == revision, dataRevision == session.dataRevision else { return }
            if let selected {
                guard let member = members.first(where: { $0.id == selected }), member.isSharing, member.sharingEpoch == epoch else { points = []; return }
                points = result.filter { $0.sharingEpoch == member.sharingEpoch }
            } else { points = result }
            if !hasPositioned, let last = points.last {
                camera = .region(.init(center: .init(latitude: last.latitude, longitude: last.longitude), span: .init(latitudeDelta: 0.02, longitudeDelta: 0.02)))
                hasPositioned = true
            }
            error = nil
        } catch {
            if !error.isRequestCancellation { points = []; self.error = session.describe(error) }
        }
    }
    func deleteMyRoute() async {
        do {
            try await session.deleteOwnData(roomID: roomID, routeOnly: true)
            clear(); await load()
        } catch { if !error.isRequestCancellation { self.error = session.describe(error) } }
    }
}
