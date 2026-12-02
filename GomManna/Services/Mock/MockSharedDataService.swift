import Foundation
import CoreLocation

extension MockAPIService {
    func fetchUser(token: String) async throws -> UserDTO {
        let id = try actor(token)
        return UserDTO(userID: id, createdAtMs: now, animalIcon: icons[id] ?? "bear")
    }
    func updateProfile(animal: String, token: String) async throws -> UserDTO {
        let id = try actor(token)
        guard AnimalCharacter(rawValue: animal) != nil else { throw failure(400, "INVALID_ARGUMENT", "잘못된 동물이에요.") }
        icons[id] = animal
        return try await fetchUser(token: token)
    }
    func deleteAccount(token: String) async throws {
        let user = try actor(token)
        for id in Array(rooms.keys) {
            let all = (rooms[id]?.members ?? []) + (pastMembers[id] ?? [])
            for m in all where m.member.userID == user {
                savedRoutes[id]?[m.member.memberID] = nil
                devices[m.member.memberID] = nil
            }
            rooms[id]?.members.removeAll { $0.member.userID == user }
            pastMembers[id]?.removeAll { $0.member.userID == user }
            savedMarks[id]?.removeAll { $0.creatorUserID == user }
            if let room = rooms[id], room.room.hostID == user {
                let old = room.room
                rooms[id]?.room = RoomDTO(roomID: id, title: old.title,
                    hostID: room.members.first?.member.userID ?? user, inviteCode: old.inviteCode,
                    status: room.members.isEmpty ? "ended" : old.status, createdAtMs: old.createdAtMs,
                    endedAtMs: room.members.isEmpty ? now : old.endedAtMs)
            }
        }
        icons[user] = nil
        users = users.filter { $0.value != user }
    }
    func deleteRoomData(roomID: UUID, routeOnly: Bool, token: String) async throws {
        let user = try actor(token)
        guard rooms[roomID] != nil else { throw failure(404, "NOT_FOUND", "정리된 모임이에요.") }
        let all = (rooms[roomID]?.members ?? []) + (pastMembers[roomID] ?? [])
        guard all.contains(where: { $0.member.userID == user }) else { throw failure(403, "FORBIDDEN", "본인의 데이터만 삭제할 수 있어요.") }
        for m in all where m.member.userID == user { savedRoutes[roomID]?[m.member.memberID] = nil }
        guard !routeOnly else { return }
        savedMarks[roomID]?.removeAll { $0.creatorUserID == user }
        func clear(_ m: inout MemberRecord) {
            guard m.member.userID == user else { return }
            let old = m.member
            m.member = MemberDTO(memberID: old.memberID, roomID: roomID, userID: user, nickname: old.nickname,
                isSharing: false, sharingEpoch: old.sharingEpoch + 1, joinedAtMs: old.joinedAtMs,
                locationStatus: .off, location: nil, note: nil)
            m.location = nil; m.note = nil; m.photo = nil; devices[old.memberID] = nil
        }
        if var r = rooms[roomID] { for i in r.members.indices { clear(&r.members[i]) }; rooms[roomID] = r }
        if var members = pastMembers[roomID] { for i in members.indices { clear(&members[i]) }; pastMembers[roomID] = members }
    }
    func updateDevice(roomID: UUID, status: DeviceStatusRequest, token: String) async throws -> DeviceStatusDTO {
        let r = try authorized(roomID, token)
        let i = try memberIndex(r, token)
        try checkSharing(r.members[i], epoch: status.sharingEpoch)
        let value = DeviceStatusDTO(batteryPercent: status.batteryPercent, isCharging: status.isCharging,
            updatedAtMs: now, sharingEpoch: status.sharingEpoch, status: "recent")
        devices[r.members[i].member.memberID] = value
        return value
    }
    func fetchMarks(roomID: UUID, token: String) async throws -> [MarkDTO] {
        let r = try authorized(roomID, token)
        return (savedMarks[roomID] ?? []).filter { mark in r.members.contains { $0.member.userID == mark.creatorUserID } }
    }
    func saveMark(roomID: UUID, mark: MapMark, existing: Bool, token: String) async throws -> MarkDTO {
        let r = try authorized(roomID, token); let user = try actor(token)
        let name = mark.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...60).contains(name.count) else { throw failure(400, "INVALID_ARGUMENT", "마킹 이름은 1~60글자예요.") }
        if existing {
            guard let i = savedMarks[roomID]?.firstIndex(where: { $0.markID == (mark.serverID ?? mark.id) }), let old = savedMarks[roomID]?[i] else {
                throw failure(404, "NOT_FOUND", "삭제된 마킹이에요.")
            }
            guard user == old.creatorUserID || user == r.room.hostID else { throw failure(403, "FORBIDDEN", "작성자와 방장만 수정할 수 있어요.") }
            let updated = MarkDTO(markID: old.markID, roomID: roomID, creatorUserID: old.creatorUserID, name: name,
                latitude: old.latitude, longitude: old.longitude, createdAtMs: old.createdAtMs, updatedAtMs: now)
            savedMarks[roomID]?[i] = updated; return updated
        }
        guard (savedMarks[roomID]?.count ?? 0) < 200 else { throw failure(409, "CONFLICT", "마킹은 200개까지예요.") }
        let value = MarkDTO(markID: UUID(), roomID: roomID, creatorUserID: user, name: name,
            latitude: mark.latitude, longitude: mark.longitude, createdAtMs: now, updatedAtMs: now)
        savedMarks[roomID, default: []].append(value); return value
    }
    func deleteMark(roomID: UUID, markID: UUID, token: String) async throws {
        let r = try authorized(roomID, token); let user = try actor(token)
        guard let m = savedMarks[roomID]?.first(where: { $0.markID == markID }) else { throw failure(404, "NOT_FOUND", "삭제된 마킹이에요.") }
        guard m.creatorUserID == user || r.room.hostID == user else { throw failure(403, "FORBIDDEN", "작성자와 방장만 삭제할 수 있어요.") }
        savedMarks[roomID]?.removeAll { $0.markID == markID }
    }
    func recordRoute(roomID: UUID, member: MemberDTO, location: LocationDTO) {
        let last = savedRoutes[roomID]?[member.memberID]?.last
        if let last, last.sharingEpoch == location.sharingEpoch {
            let distance = (try? DistanceService().calculate(
                from: CLLocationCoordinate2D(latitude: last.latitude, longitude: last.longitude),
                to: CLLocationCoordinate2D(latitude: location.latitude, longitude: location.longitude))) ?? 0
            if distance < 20 && now - last.receivedAtMs < 60_000 { return }
        }
        let point = RoutePointDTO(pointID: nextPoint, memberID: member.memberID, latitude: location.latitude,
            longitude: location.longitude, accuracyM: location.accuracyM, capturedAtMs: location.capturedAtMs,
            receivedAtMs: now, sharingEpoch: location.sharingEpoch, sequence: location.sequence)
        nextPoint += 1
        savedRoutes[roomID, default: [:]][member.memberID, default: []].append(point)
    }
    func fetchRoute(roomID: UUID, memberID: UUID?, after: Int64, token: String) async throws -> RoutePageDTO {
        let user = try actor(token)
        guard let r = rooms[roomID] else { throw failure(404, "NOT_FOUND", "정리된 모임이에요.") }
        let all = r.members + (pastMembers[roomID] ?? [])
        guard let target = all.first(where: { memberID == nil ? $0.member.userID == user : $0.member.memberID == memberID }) else { throw failure(404, "NOT_FOUND", "참가 기록이 없어요.") }
        var points = savedRoutes[roomID]?[target.member.memberID] ?? []
        if target.member.userID != user {
            _ = try authorized(roomID, token)
            points = r.members.contains(where: { $0.member.memberID == target.member.memberID }) && target.member.isSharing
                ? points.filter { $0.sharingEpoch == target.member.sharingEpoch } : []
        }
        points = points.filter { $0.pointID > after }
        return RoutePageDTO(points: Array(points.prefix(500)), nextAfterID: points.count > 500 ? points[499].pointID : nil)
    }
}
