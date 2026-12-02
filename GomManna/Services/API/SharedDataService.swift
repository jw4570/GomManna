import Foundation

/// 서버 API.md 6~9절. 모든 작업은 Bearer 토큰의 본인 권한으로 처리합니다.
@MainActor
protocol SharedDataServiceProtocol {
    func fetchUser(token: String) async throws -> UserDTO
    func updateProfile(animal: String, token: String) async throws -> UserDTO
    func deleteAccount(token: String) async throws
    func deleteRoomData(roomID: UUID, routeOnly: Bool, token: String) async throws
    func updateDevice(roomID: UUID, status: DeviceStatusRequest, token: String) async throws -> DeviceStatusDTO
    func fetchMarks(roomID: UUID, token: String) async throws -> [MarkDTO]
    func saveMark(roomID: UUID, mark: MapMark, existing: Bool, token: String) async throws -> MarkDTO
    func deleteMark(roomID: UUID, markID: UUID, token: String) async throws
    func fetchRoute(roomID: UUID, memberID: UUID?, after: Int64, token: String) async throws -> RoutePageDTO
}

struct SharedDataService: SharedDataServiceProtocol {
    let client: APIClient
    init(baseURL: URL, session: URLSession = .shared) { client = APIClient(baseURL: baseURL, session: session) }
    func fetchUser(token: String) async throws -> UserDTO {
        try await client.send(client.request(path: "v1/me", token: token), as: UserData.self).user
    }
    func updateProfile(animal: String, token: String) async throws -> UserDTO {
        struct Body: Encodable { let animal_icon: String }
        return try await client.send(client.jsonRequest(path: "v1/me/profile", method: "PUT", token: token,
            body: Body(animal_icon: animal)), as: UserData.self).user
    }
    func deleteAccount(token: String) async throws {
        _ = try await client.send(client.request(path: "v1/me", method: "DELETE", token: token), as: DeletionData.self)
    }
    func deleteRoomData(roomID: UUID, routeOnly: Bool, token: String) async throws {
        _ = try await client.send(client.request(path: "v1/rooms/\(roomID)/me/\(routeOnly ? "route" : "data")",
            method: "DELETE", token: token), as: DeletionData.self)
    }
    func updateDevice(roomID: UUID, status: DeviceStatusRequest, token: String) async throws -> DeviceStatusDTO {
        try await client.send(client.jsonRequest(path: "v1/rooms/\(roomID)/device-status", method: "PUT", token: token,
            body: status), as: DeviceStatusData.self).deviceStatus
    }
    func fetchMarks(roomID: UUID, token: String) async throws -> [MarkDTO] {
        try await client.send(client.request(path: "v1/rooms/\(roomID)/marks", token: token), as: MarksData.self).marks
    }
    func saveMark(roomID: UUID, mark: MapMark, existing: Bool, token: String) async throws -> MarkDTO {
        struct Create: Encodable { let name: String; let latitude: Double; let longitude: Double }
        struct Rename: Encodable { let name: String }
        let path = "v1/rooms/\(roomID)/marks"
        let request = try existing
            ? client.jsonRequest(path: "\(path)/\(mark.serverID ?? mark.id)", method: "PUT", token: token, body: Rename(name: mark.name))
            : client.jsonRequest(path: path, method: "POST", token: token, body: Create(name: mark.name, latitude: mark.latitude, longitude: mark.longitude))
        return try await client.send(request, as: MarkData.self).mark
    }
    func deleteMark(roomID: UUID, markID: UUID, token: String) async throws {
        _ = try await client.send(client.request(path: "v1/rooms/\(roomID)/marks/\(markID)", method: "DELETE", token: token), as: EmptyData.self)
    }
    func fetchRoute(roomID: UUID, memberID: UUID?, after: Int64, token: String) async throws -> RoutePageDTO {
        let target = memberID.map { "members/\($0)" } ?? "me"
        var request = client.request(path: "v1/rooms/\(roomID)/\(target)/route", token: token)
        request.url?.append(queryItems: [URLQueryItem(name: "after_id", value: String(after)), URLQueryItem(name: "limit", value: "500")])
        return try await client.send(request, as: RoutePageDTO.self)
    }
}
