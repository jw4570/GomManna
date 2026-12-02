import Foundation

@MainActor
final class SharedDataRepository {
    let service: any SharedDataServiceProtocol
    init(service: any SharedDataServiceProtocol) { self.service = service }
    func user(token: String) async throws -> UserDTO { try await service.fetchUser(token: token) }
    func profile(_ animal: AnimalCharacter, token: String) async throws -> UserDTO { try await service.updateProfile(animal: animal.rawValue, token: token) }
    func deleteAccount(token: String) async throws { try await service.deleteAccount(token: token) }
    func deleteData(roomID: UUID, routeOnly: Bool, token: String) async throws { try await service.deleteRoomData(roomID: roomID, routeOnly: routeOnly, token: token) }
    func marks(roomID: UUID, token: String) async throws -> [MapMark] { try await service.fetchMarks(roomID: roomID, token: token).map(MapMark.init) }
    func save(roomID: UUID, mark: MapMark, existing: Bool, token: String) async throws -> MapMark { MapMark(try await service.saveMark(roomID: roomID, mark: mark, existing: existing, token: token)) }
    func deleteMark(roomID: UUID, markID: UUID, token: String) async throws { try await service.deleteMark(roomID: roomID, markID: markID, token: token) }
    func route(roomID: UUID, memberID: UUID?, token: String) async throws -> [RoutePointDTO] {
        var points: [RoutePointDTO] = []
        var after: Int64 = 0
        repeat {
            try Task.checkCancellation()
            let page = try await service.fetchRoute(roomID: roomID, memberID: memberID, after: after, token: token)
            points.append(contentsOf: page.points)
            guard let next = page.nextAfterID else { return points }
            guard next > after else { throw URLError(.cannotParseResponse) }
            after = next
        } while true
    }
}
