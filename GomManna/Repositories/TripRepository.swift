import Foundation

@MainActor
final class TripRepository {
    let service: any TripServiceProtocol
    init(service: any TripServiceProtocol) { self.service = service }
    func routes(id: UUID, memberID: UUID, token: String) async throws -> [RoutePointDTO] {
        var result: [RoutePointDTO] = [], after: Int64 = 0
        while true {
            try Task.checkCancellation()
            let page = try await service.route(id: id, memberID: memberID, after: after, token: token)
            result += page.points
            guard let next = page.nextAfterID else { return result }
            guard next > after else { throw URLError(.cannotParseResponse) }
            after = next
        }
    }
    func notes(id: UUID, token: String) async throws -> [TripNote] {
        var result: [TripNote] = [], after: Int64 = 0
        while true {
            try Task.checkCancellation()
            let page = try await service.notes(id: id, after: after, token: token)
            result += page.notes
            guard let next = page.nextAfterID else { return result }
            guard next > after else { throw URLError(.cannotParseResponse) }
            after = next
        }
    }
}
