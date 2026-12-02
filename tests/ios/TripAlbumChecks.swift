import Foundation
@MainActor enum TripAlbumChecks {
    static func run() async throws {
        let source = MockAPIService(), repos = AppRepositories.mock(service: MockAPIService())
        _ = source
        let token = try await repos.auth.accessToken(), service = repos.trips!.service
        let trip = try await service.list(offset: 0, token: token)[0]
        precondition(!trip.containsCaptureDate(nil))
        precondition(!trip.containsCaptureDate(Date(timeIntervalSince1970: Double(trip.createdAtMs-1)/1000)))
        precondition(trip.containsCaptureDate(Date(timeIntervalSince1970: Double(trip.createdAtMs)/1000)))
        precondition(trip.containsCaptureDate(Date(timeIntervalSince1970: Double(trip.endedAtMs)/1000)))
        precondition(!trip.containsCaptureDate(Date(timeIntervalSince1970: Double(trip.endedAtMs+1)/1000)))
        let data = Data([1,2,3])
        let uploaded = try await service.uploadMedia(id: trip.id, capturedAt: trip.createdAtMs, video: true, data: data, token: token)
        precondition(uploaded.isVideo)
        let bytes = try await service.photo(id: trip.id, recordID: uploaded.id, token: token)
        precondition(bytes == data)
        do { _ = try await service.uploadMedia(id: trip.id, capturedAt: trip.endedAtMs+1, video: false, data: data, token: token); preconditionFailure() }
        catch { precondition((error as? APIRequestError)?.statusCode == 400) }
        let original = try await service.uploadOriginal(id: trip.id, capturedAt: trip.createdAtMs, contentType: "video/quicktime", data: data, token: token)
        precondition(original.isVideo && original.fileSuffix == ".mov")
        let originalBytes = try await service.photo(id: trip.id, recordID: original.id, token: token)
        precondition(originalBytes == data)
        try await service.deleteNote(id: trip.id, recordID: original.id, token: token)
        try await service.deleteNote(id: trip.id, recordID: uploaded.id, token: token)
        do { _ = try await service.photo(id: trip.id, recordID: uploaded.id, token: token); preconditionFailure() } catch { }
        print("PASS: travel media date boundaries, unknown dates excluded, video typing, upload/download and deletion")
    }
}
