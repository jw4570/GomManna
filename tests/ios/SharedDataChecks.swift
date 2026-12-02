import Foundation

private final class SharedResponseProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var responseBody = Data()
    nonisolated(unsafe) static var responseHeaders: [String: String] = [:]
    nonisolated(unsafe) static var lastURL: URL?
    nonisolated override class func canInit(with request: URLRequest) -> Bool { true }
    nonisolated override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    nonisolated override func startLoading() {
        Self.lastURL = request.url
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: Self.responseHeaders)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.responseBody)
        client?.urlProtocolDidFinishLoading(self)
    }
    nonisolated override func stopLoading() {}
}

enum SharedDataChecks {
    @MainActor static func run() async throws {
        let service = MockAPIService()
        service.testNow = 1_794_000_000_000
        let hostGuest = try await service.createGuest()
        let friend = try await service.createGuest()
        let outsider = try await service.createGuest()
        let membership = try await service.createRoom(title: "공유 데이터 검증", nickname: "방장", token: hostGuest.token)
        let roomID = membership.room.roomID
        let joined = try await service.joinRoom(inviteCode: membership.room.inviteCode, nickname: "친구", token: friend.token)
        _ = try await service.updateProfile(animal: "fox", token: friend.token)
        let members = try await service.fetchMembers(roomID: roomID, token: hostGuest.token)
        precondition(members.first(where: { $0.userID == friend.userID })?.animalIcon == "fox")

        let sharing = try await service.updateSharing(roomID: roomID, enabled: true, token: friend.token)
        func location(_ latitude: Double, _ sequence: Int64) async throws {
            _ = try await service.updateLocation(roomID: roomID,
                location: LocationRequest(latitude: latitude, longitude: 127, accuracyM: 5,
                    capturedAtMs: service.now, sharingEpoch: sharing.sharingEpoch, sequence: sequence), token: friend.token)
        }
        try await location(37.5, 1)
        service.testNow! += 5_000
        try await location(37.50001, 2)
        var page = try await service.fetchRoute(roomID: roomID, memberID: nil, after: 0, token: friend.token)
        precondition(page.points.count == 1, "작은 GPS 흔들림은 이력에서 제외")
        service.testNow! += 5_000
        try await location(37.5003, 3)
        page = try await service.fetchRoute(roomID: roomID, memberID: nil, after: 0, token: friend.token)
        precondition(page.points.count == 2, "20m 이상 이동 저장")
        service.testNow! += 60_000
        try await location(37.5003, 4)
        page = try await service.fetchRoute(roomID: roomID, memberID: nil, after: 0, token: friend.token)
        precondition(page.points.count == 3, "정지 중 60초 경과 저장")
        _ = try await service.updateDevice(roomID: roomID,
            status: DeviceStatusRequest(batteryPercent: 3, isCharging: false, sharingEpoch: sharing.sharingEpoch), token: friend.token)
        let visible = try await service.fetchMembers(roomID: roomID, token: hostGuest.token)
        precondition(visible.first(where: { $0.userID == friend.userID })?.deviceStatus?.batteryPercent == 3)
        let repository = SharedDataRepository(service: service)
        let draft = MapMark(name: "입구", latitude: 37.5, longitude: 127)
        let mark = try await repository.save(roomID: roomID, mark: draft, existing: false, token: friend.token)
        var renamed = mark; renamed.name = "정문"
        _ = try await repository.save(roomID: roomID, mark: renamed, existing: true, token: hostGuest.token)
        do { _ = try await repository.marks(roomID: roomID, token: outsider.token); preconditionFailure("외부 접근 허용") }
        catch let e as APIRequestError { precondition(e.statusCode == 403) }
        let ownHostMark = try await repository.save(roomID: roomID, mark: draft, existing: false, token: hostGuest.token)
        do { try await repository.deleteMark(roomID: roomID, markID: ownHostMark.id, token: friend.token); preconditionFailure("타인 마킹 삭제 허용") }
        catch let e as APIRequestError { precondition(e.statusCode == 403) }
        _ = try await service.updateSharing(roomID: roomID, enabled: false, token: friend.token)
        let hidden = try await service.fetchMembers(roomID: roomID, token: hostGuest.token)
        precondition(hidden.first(where: { $0.userID == friend.userID })?.deviceStatus == nil)
        let hiddenRoute = try await service.fetchRoute(roomID: roomID, memberID: joined.member.memberID, after: 0, token: hostGuest.token)
        precondition(hiddenRoute.points.isEmpty)
        try await service.leaveRoom(roomID: roomID, token: friend.token)
        let ownAfterLeave = try await repository.route(roomID: roomID, memberID: nil, token: friend.token)
        precondition(ownAfterLeave.count == 3)
        service.savedRoutes[roomID]?[joined.member.memberID] = (1...501).map { id in
            RoutePointDTO(pointID: Int64(id), memberID: joined.member.memberID, latitude: 37.5, longitude: 127,
                accuracyM: 5, capturedAtMs: service.now, receivedAtMs: service.now,
                sharingEpoch: id <= 250 ? 1 : 2, sequence: Int64(id))
        }
        let allPages = try await repository.route(roomID: roomID, memberID: nil, token: friend.token)
        precondition(allPages.count == 501 && allPages.last?.pointID == 501, "경로의 다음 페이지 누락 방지")
        try await repository.deleteData(roomID: roomID, routeOnly: false, token: friend.token)
        let deletedRoute = try await repository.route(roomID: roomID, memberID: nil, token: friend.token)
        let remainingMarks = try await repository.marks(roomID: roomID, token: hostGuest.token)
        precondition(deletedRoute.isEmpty && remainingMarks.count == 1 && remainingMarks[0].creatorUserID == hostGuest.userID)

        let suite = "GomManna.shared-check.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let tokenStore = MockTokenStore(token: hostGuest.token)
        let repositories = AppRepositories(auth: AuthRepository(service: service, tokenStore: tokenStore),
            rooms: RoomRepository(service: service), sharing: SharingRepository(service: service),
            locations: LocationRepository(service: service), notes: NoteRepository(service: service),
            photos: PhotoRepository(service: service), health: HealthRepository(service: service), shared: repository)
        let session = AppSession(repositories: repositories, defaults: defaults)
        await session.prepare()
        let room = try await repositories.rooms.fetchRoom(roomID: roomID, currentUserID: hostGuest.userID, token: hostGuest.token)
        session.enter(room)
        precondition(session.savedRooms.count == 1)
        try await session.deleteAccount()
        precondition(session.current == nil && session.user == nil && session.savedRooms.isEmpty && session.recoveryNeeded)
        let removedToken = try tokenStore.read()
        precondition(removedToken == nil)
        do { _ = try await repositories.auth.accessToken(); preconditionFailure("삭제 후 자동 계정 생성") }
        catch let e as APIRequestError { precondition(e.statusCode == 401) }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SharedResponseProtocol.self]
        let network = URLSession(configuration: configuration)
        defer { network.invalidateAndCancel() }
        let token = "header-check-\(UUID())"
        let expiry: Int64 = 1_900_000_000_000
        SharedResponseProtocol.responseHeaders = ["X-Session-Expires-At-Ms": String(expiry)]
        SharedResponseProtocol.responseBody = Data("{\"ok\":true,\"data\":{\"points\":[],\"next_after_id\":null}}".utf8)
        let api = SharedDataService(baseURL: URL(string: "https://example.invalid")!, session: network)
        _ = try await api.fetchRoute(roomID: roomID, memberID: nil, after: 123, token: token)
        precondition(SharedResponseProtocol.lastURL?.query?.contains("after_id=123") == true)
        precondition(SessionExpiryStore.shared.expiry(token: token)?.timeIntervalSince1970 == Double(expiry) / 1000)
        SessionExpiryStore.shared.remove(token: token)
        SessionExpiryStore.shared.record(token: token, milliseconds: expiry + 1000)
        precondition(SessionExpiryStore.shared.expiry(token: token) == nil, "삭제 뒤 늦은 응답은 만료 캐시를 복원하지 않음")
        let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(DeviceStatusRequest(batteryPercent: nil, isCharging: nil, sharingEpoch: 1))) as! [String: Any]
        precondition(encoded["battery_percent"] is NSNull && encoded["is_charging"] is NSNull)
        print("PASS: shared marks permissions, server profile, battery privacy, 20m/60s routes, left-room deletion, account cleanup, expiry header and nullable battery")
    }
}
