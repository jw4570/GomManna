import Foundation

@MainActor
protocol TripServiceProtocol {
    func list(offset: Int, token: String) async throws -> [TripSummary]
    func detail(id: UUID, token: String) async throws -> TripDetailData
    func sharing(id: UUID, token: String) async throws -> Bool
    func setSharing(id: UUID, enabled: Bool, token: String) async throws
    func route(id: UUID, memberID: UUID, after: Int64, token: String) async throws -> RoutePageDTO
    func notes(id: UUID, after: Int64, token: String) async throws -> TripNotesPage
    func photo(id: UUID, recordID: Int64, token: String) async throws -> Data
    func uploadMedia(id: UUID, capturedAt: Int64, video: Bool, data: Data, token: String) async throws -> TripNote
    func uploadOriginal(id: UUID, capturedAt: Int64, contentType: String, data: Data, token: String) async throws -> TripNote
    func deleteNote(id: UUID, recordID: Int64, token: String) async throws
}
struct TripService: TripServiceProtocol {
    let client: APIClient
    init(baseURL: URL, session: URLSession = .shared) { client = APIClient(baseURL: baseURL, session: session) }
    func list(offset: Int, token: String) async throws -> [TripSummary] {
        var r = client.request(path: "v1/me/trips", token: token)
        r.url?.append(queryItems: [.init(name: "offset", value: String(offset)), .init(name: "limit", value: "20")])
        return try await client.send(r, as: TripsPage.self).trips
    }
    func detail(id: UUID, token: String) async throws -> TripDetailData {
        try await client.send(client.request(path: "v1/trips/\(id)", token: token), as: TripDetailData.self)
    }
    func sharing(id: UUID, token: String) async throws -> Bool {
        try await client.send(client.request(path: "v1/rooms/\(id)/trip-sharing", token: token), as: TripSharingData.self).historyShared
    }
    func setSharing(id: UUID, enabled: Bool, token: String) async throws {
        struct Body: Encodable { let enabled: Bool }
        _ = try await client.send(client.jsonRequest(path: "v1/rooms/\(id)/trip-sharing", method: "PUT", token: token,
            body: Body(enabled: enabled)), as: TripSharingData.self)
    }
    func route(id: UUID, memberID: UUID, after: Int64, token: String) async throws -> RoutePageDTO {
        var r = client.request(path: "v1/trips/\(id)/members/\(memberID)/route", token: token)
        r.url?.append(queryItems: [.init(name: "after_id", value: String(after)), .init(name: "limit", value: "500")])
        return try await client.send(r, as: RoutePageDTO.self)
    }
    func notes(id: UUID, after: Int64, token: String) async throws -> TripNotesPage {
        var r = client.request(path: "v1/trips/\(id)/notes", token: token)
        r.url?.append(queryItems: [.init(name: "after_id", value: String(after)), .init(name: "limit", value: "200")])
        return try await client.send(r, as: TripNotesPage.self)
    }
    func photo(id: UUID, recordID: Int64, token: String) async throws -> Data {
        var r = client.request(path: "v1/trips/\(id)/notes/\(recordID)/photo", token: token)
        r.timeoutInterval = 600
        r.setValue("image/*, video/*", forHTTPHeaderField: "Accept")
        return try await client.bytes(r).0
    }
    func uploadMedia(id: UUID, capturedAt: Int64, video: Bool, data: Data, token: String) async throws -> TripNote {
        try await uploadOriginal(id: id, capturedAt: capturedAt, contentType: video ? "video/mp4" : "image/jpeg", data: data, token: token)
    }
    func uploadOriginal(id: UUID, capturedAt: Int64, contentType: String, data: Data, token: String) async throws -> TripNote {
        var request = client.request(path: "v1/trips/\(id)/photos", method: "POST", token: token, body: data, contentType: contentType)
        request.url?.append(queryItems: [.init(name: "captured_at_ms", value: String(capturedAt))])
        request.timeoutInterval = 600
        return try await client.send(request, as: TripUploadedMedia.self).record
    }
    func deleteNote(id: UUID, recordID: Int64, token: String) async throws {
        _ = try await client.send(client.request(path: "v1/trips/\(id)/notes/\(recordID)", method: "DELETE", token: token), as: DeletionData.self)
    }
}

extension TripServiceProtocol {
    func uploadOriginal(id: UUID, capturedAt: Int64, contentType: String, data: Data, token: String) async throws -> TripNote {
        throw APIRequestError(statusCode: 501, message: "원본 공유 API가 아직 지원되지 않아요.")
    }
    func uploadMedia(id: UUID, capturedAt: Int64, video: Bool, data: Data, token: String) async throws -> TripNote {
        throw APIRequestError(statusCode: 501, message: "여행 미디어 업로드 API가 아직 배포되지 않았어요.")
    }
}
