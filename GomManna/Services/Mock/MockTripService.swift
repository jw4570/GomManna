import Foundation

/// Preview와 Mock 전환에서도 같은 여행 기록 API 계약을 사용합니다.
@MainActor
final class MockTripService: TripServiceProtocol {
    let source: MockAPIService
    private var consent: [String: Bool] { get { source.tripConsents } set { source.tripConsents = newValue } }
    private func consentKey(_ roomID: UUID, _ userID: UUID) -> String { "\(roomID):\(userID)" }
    private var fixture: TripDetailData?
    private var fixturePoints: [UUID: [RoutePointDTO]] = [:]
    private var fixtureNotes: [TripNote] = []
    init(source: MockAPIService) { self.source = source }
    private func seed(token: String) throws {
        let user = try source.actor(token)
        guard fixture == nil else { return }
        let now = source.now, rid = UUID()
        let trip = TripSummary(roomID: rid, title: "함께 걸은 서울 · 샘플", createdAtMs: now - 7_200_000,
                               endedAtMs: now - 3_600_000, expiresAtMs: now + 86_400_000)
        let members = ["나", "샘플 토끼", "샘플 여우"].enumerated().map { i, name in
            TripMember(memberID: UUID(), userID: i == 0 ? user : UUID(), nickname: name,
                       animalIcon: ["bear", "rabbit", "fox"][i], joinedAtMs: trip.createdAtMs, leftAtMs: nil, historyShared: i != 0)
        }
        for (i, m) in members.enumerated() {
            var route: [RoutePointDTO] = []
            for j in 0..<90 {
                let latitude = 37.568 + Double(i) * 0.001 - Double(j) * 0.00001
                let longitude = 126.977 + Double(j) * 0.00008
                let timestamp = trip.createdAtMs + Int64(j) * 40_000
                route.append(RoutePointDTO(pointID: Int64(i * 1000 + j + 1), memberID: m.id,
                    latitude: latitude, longitude: longitude, accuracyM: 5,
                    capturedAtMs: timestamp, receivedAtMs: timestamp, sharingEpoch: 1, sequence: Int64(j + 1)))
            }
            fixturePoints[m.id] = route
            fixtureNotes.append(TripNote(recordID: Int64(i + 1), memberID: m.id,
                note: NoteDTO(noteID: UUID(), text: ["함께한 여행의 기록이에요.", "청계천에서 잠시 쉬었어요.", "다음에도 같이 걸어요!"][i],
                    writtenAtMs: trip.createdAtMs + Int64(i + 1) * 900_000,
                    origin: nil, sharingEpoch: 1, photoAvailable: false, photoUploadedAtMs: nil, photoPath: nil)))
        }
        fixture = TripDetailData(trip: trip, members: members, marks: [])
    }
    func list(offset: Int, token: String) async throws -> [TripSummary] {
        try seed(token: token)
        let user = try source.actor(token)
        var result = fixture.map { [$0.trip] } ?? []
        result += source.rooms.values.filter { $0.room.status == "ended" && source.pastMembers[$0.room.roomID, default: []].contains { $0.member.userID == user } }.compactMap {
            guard let end = $0.room.endedAtMs else { return nil }
            return TripSummary(roomID: $0.room.roomID, title: $0.room.title, createdAtMs: $0.room.createdAtMs, endedAtMs: end, expiresAtMs: end + 172_800_000)
        }
        return Array(result.filter { !$0.hasExpired }.sorted { $0.endedAtMs > $1.endedAtMs }.dropFirst(offset).prefix(20))
    }
    func detail(id: UUID, token: String) async throws -> TripDetailData {
        try seed(token: token)
        if let f = fixture, f.trip.id == id, !f.trip.hasExpired {
            let user = try source.actor(token)
            return TripDetailData(trip: f.trip, members: f.members.map { m in
                TripMember(memberID: m.id, userID: m.userID, nickname: m.nickname, animalIcon: m.animalIcon,
                    joinedAtMs: m.joinedAtMs, leftAtMs: m.leftAtMs, historyShared: m.userID == user ? consent[consentKey(id, user)] ?? false : m.historyShared)
            }, marks: f.marks)
        }
        guard let trip = try await list(offset: 0, token: token).first(where: { $0.id == id }) else { throw URLError(.fileDoesNotExist) }
        let members = source.pastMembers[id, default: []].map { r in
            TripMember(memberID: r.member.memberID, userID: r.member.userID, nickname: r.member.nickname,
                animalIcon: source.icons[r.member.userID] ?? "bear", joinedAtMs: r.member.joinedAtMs, leftAtMs: nil, historyShared: consent[consentKey(id, r.member.userID)] ?? false)
        }
        return TripDetailData(trip: trip, members: members, marks: [])
    }
    func sharing(id: UUID, token: String) async throws -> Bool { let user = try source.actor(token); return consent[consentKey(id, user)] ?? false }
    func setSharing(id: UUID, enabled: Bool, token: String) async throws { let user = try source.actor(token); consent[consentKey(id, user)] = enabled }
    func route(id: UUID, memberID: UUID, after: Int64, token: String) async throws -> RoutePageDTO {
        let detail = try await detail(id: id, token: token)
        let user = try source.actor(token)
        guard let m = detail.members.first(where: { $0.id == memberID }), m.userID == user || m.historyShared else { throw APIRequestError(statusCode: 403, message: "공유하지 않은 기록입니다.") }
        let points = (id == fixture?.trip.id ? fixturePoints[memberID, default: []] : source.savedRoutes[id]?[memberID] ?? []).filter { $0.pointID > after }
        return RoutePageDTO(points: Array(points.prefix(500)), nextAfterID: points.count > 500 ? points[499].pointID : nil)
    }
    func notes(id: UUID, after: Int64, token: String) async throws -> TripNotesPage {
        let detail = try await detail(id: id, token: token), user = try source.actor(token)
        let allowed = Set(detail.members.filter { $0.userID == user || $0.historyShared }.map(\.id))
        let values = ((id == fixture?.trip.id ? fixtureNotes : []) + source.tripAlbum[id, default: []])
            .filter { $0.id > after && allowed.contains($0.memberID) }.sorted { $0.id < $1.id }
        return TripNotesPage(notes: Array(values.prefix(200)), nextAfterID: values.count > 200 ? values[199].id : nil)
    }
    func uploadOriginal(id: UUID, capturedAt: Int64, contentType: String, data: Data, token: String) async throws -> TripNote {
        let formats = ["image/jpeg":"jpg", "image/png":"png", "image/heic":"heic", "image/heif":"heif", "video/mp4":"mp4", "video/quicktime":"mov"]
        guard let suffix = formats[contentType] else { throw APIRequestError(statusCode: 400, message: "지원하지 않는 원본 형식이에요.") }
        var record = try await uploadMedia(id: id, capturedAt: capturedAt, video: contentType.hasPrefix("video/"), data: data, token: token)
        record.mediaExtension = suffix
        if let index = source.tripAlbum[id]?.firstIndex(where: { $0.id == record.id }) { source.tripAlbum[id]?[index] = record }
        return record
    }
    func uploadMedia(id: UUID, capturedAt: Int64, video: Bool, data: Data, token: String) async throws -> TripNote {
        let detail = try await detail(id: id, token: token), user = try source.actor(token)
        guard capturedAt >= detail.trip.createdAtMs, capturedAt <= detail.trip.endedAtMs,
              let member = detail.members.first(where: { $0.userID == user }), !data.isEmpty,
              data.count <= (video ? 200 : 50)*1024*1024 else { throw APIRequestError(statusCode: 400, message: "여행 기간의 미디어만 공유할 수 있어요.") }
        source.nextTripAlbumID += 1
        var value = TripNote(recordID: source.nextTripAlbumID, memberID: member.id,
            note: NoteDTO(noteID: UUID(), text: video ? "여행 동영상" : "여행 사진", writtenAtMs: capturedAt, origin: nil,
                          sharingEpoch: 1, photoAvailable: true, photoUploadedAtMs: source.now, photoPath: nil))
        value.mediaType = video ? "video" : "photo"
        source.tripAlbum[id, default: []].append(value)
        source.tripAlbumBytes[id, default: [:]][value.id] = data
        return value
    }
    func photo(id: UUID, recordID: Int64, token: String) async throws -> Data {
        let visible = try await notes(id: id, after: recordID - 1, token: token)
        guard visible.notes.contains(where: { $0.id == recordID }), let bytes = source.tripAlbumBytes[id]?[recordID] else { throw URLError(.fileDoesNotExist) }
        return bytes
    }
    func deleteNote(id: UUID, recordID: Int64, token: String) async throws {
        let detail = try await detail(id: id, token: token), user = try source.actor(token)
        guard let n = (fixtureNotes + source.tripAlbum[id, default: []]).first(where: { $0.id == recordID }), detail.members.contains(where: { $0.id == n.memberID && $0.userID == user }) else { throw APIRequestError(statusCode: 403, message: "본인의 기록만 삭제할 수 있어요.") }
        fixtureNotes.removeAll { $0.id == recordID }
        source.tripAlbum[id]?.removeAll { $0.id == recordID }
        source.tripAlbumBytes[id]?[recordID] = nil
    }
}
