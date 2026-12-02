import Foundation
import Observation

@MainActor @Observable final class EndedTripViewModel {
    private(set) var trip: TripSummary?
    private(set) var error: String?
    private var loading = false

    func load(roomID: UUID, session: AppSession) async {
        guard !loading, trip == nil else { return }
        loading = true; error = nil
        defer { loading = false }
        do {
            guard let repository = session.repositories.trips else { throw URLError(.unsupportedURL) }
            let token = try await session.repositories.auth.accessToken()
            let detail = try await repository.service.detail(id: roomID, token: token)
            try Task.checkCancellation()
            trip = detail.trip
        } catch {
            if !error.isRequestCancellation { self.error = session.describe(error) }
        }
    }
}
