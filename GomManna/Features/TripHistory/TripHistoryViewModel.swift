import Foundation
import Observation

@MainActor @Observable final class TripHistoryViewModel {
    let session: AppSession
    var trips: [TripSummary] = []
    var loading = false
    var error: String?
    var hasMore = true
    private var offset = 0
    init(session: AppSession) { self.session = session }
    func load(reset: Bool = true) async {
        guard !loading, let repo = session.repositories.trips else { return }
        loading = true
        defer { loading = false }
        if reset { offset = 0; trips = []; hasMore = true }
        do {
            let token = try await session.repositories.auth.accessToken()
            let page = try await repo.service.list(offset: offset, token: token)
            try Task.checkCancellation()
            offset += page.count; hasMore = page.count == 20
            let ids = Set(trips.map(\.id))
            trips += page.filter { !$0.hasExpired && !ids.contains($0.id) }
            error = nil
        } catch {
            if !error.isRequestCancellation { self.error = session.describe(error) }
        }
    }
}
